package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.time.DayOfWeek;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.time.ZoneId;
import java.time.ZoneOffset;
import java.time.temporal.TemporalAdjusters;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Import;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.http.MediaType;
import org.springframework.jdbc.datasource.DataSourceTransactionManager;
import org.springframework.jdbc.datasource.SingleConnectionDataSource;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.security.oauth2.server.resource.authentication.JwtAuthenticationToken;
import org.springframework.security.web.method.annotation.AuthenticationPrincipalArgumentResolver;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.test.util.ReflectionTestUtils;
import org.springframework.transaction.TransactionDefinition;
import org.springframework.transaction.support.TransactionTemplate;
import org.springframework.web.server.ResponseStatusException;
import static org.assertj.core.api.Assertions.assertThat;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@Import(WithdrawalLifecycleServiceTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class WithdrawalLifecycleServiceTest {
    private static final UUID A=id(1),B=id(2),RACE=id(3),YEAR=id(4),FUTURE_YEAR=id(5),CLASS=id(6),PEER_CLASS=id(7),
        FUTURE_CLASS=id(8),LEARNER=id(9),SIBLING=id(10),UNPLACED=id(11),PROMOTED=id(12),AUTHOR_ROLE=id(13),
        REVIEWER_ROLE=id(14),OTHER_ROLE=id(15),RACE_INTENT=id(16),PLAN=id(17),INVOICE=id(18);
    private static final String AUTHOR="synthetic-withdrawal-author",REVIEWER="synthetic-withdrawal-reviewer",
        OTHER="synthetic-withdrawal-other",MODULE="enrollment_withdrawal",DRAFT=MODULE+".draft",APPROVE=MODULE+".approve";
    private static final String TABLES="school_withdrawal_intent,school_withdrawal_intent_revision,school_withdrawal_approval_evidence";
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic claims only");};}
    }

    @Test void exactRevisionDistinctReviewAndImmutableScopeReceiptWithoutDomainChanges()throws Exception{
        fixture((owner,service,today)->{
            seed(owner,A,today);seed(owner,B,today);
            catalog(owner);grant(owner,A);grant(owner,B);
            var source=placement(A,LEARNER,YEAR,CLASS);
            var future=placement(A,LEARNER,FUTURE_YEAR,FUTURE_CLASS);
            var school=school(A,LEARNER);
            role(owner,true);
            expect(503,()->service.draft(AUTHOR,source,today.plusDays(2)));
            flags(service,true,false);
            expect(503,()->service.draft(AUTHOR,source,today.plusDays(2)));
            flags(service,true,true);
            expect(503,()->service.draft(AUTHOR,source,today.plusDays(2)));
            role(owner,false);
            execute(owner,"grant select,insert on "+TABLES+" to edu_app");
            // Column-only UPDATE would evade a table-level UPDATE check
            // and violate append-only evidence; fail closed even with SELECT/INSERT.
            var beforeAcl=state(owner,A);
            execute(owner,"grant update(effective_on) on school_withdrawal_intent_revision to edu_app");
            role(owner,true);
            expect(503,()->service.draft(AUTHOR,source,today.plusDays(2)));
            role(owner,false);
            assertThat(state(owner,A)).isEqualTo(beforeAcl);
            execute(owner,"revoke update(effective_on) on school_withdrawal_intent_revision from edu_app");
            var history=history(owner,A);
            execute(owner,"update school_module_setting set enabled=false where school_id=? and module_key=?",A,MODULE);
            role(owner,true);
            expect(403,()->service.draft(AUTHOR,source,today.plusDays(2)));
            role(owner,false);
            execute(owner,"update school_module_setting set enabled=true where school_id=? and module_key=?",A,MODULE);
            role(owner,true);

            expect(403,()->service.draft(REVIEWER,source,today.plusDays(2)));
            expect(400,()->service.draft(AUTHOR,source,today));
            expect(400,()->service.draft(AUTHOR,source,today.minusDays(1)));
            expect(400,()->service.draft(AUTHOR,source,today.plusDays(21)));
            expect(404,()->service.draft(AUTHOR,placement(A,LEARNER,YEAR,PEER_CLASS),today.plusDays(2)));
            expect(404,()->service.draft(AUTHOR,school(A,id(99)),today.plusDays(2)));
            // A recorded outgoing source transition is an ambiguous exact
            // placement HOLD, not an inferred enrolled/exited status.
            expect(409,()->service.draft(AUTHOR,placement(A,PROMOTED,YEAR,CLASS),today.plusDays(2)));
            var initial=service.draft(AUTHOR,source,today.plusDays(2));
            assertThat(initial.revision()).isEqualTo(1);
            assertThat(initial.effectiveOnset()).isEqualTo(today.plusDays(2).atStartOfDay().atOffset(ZoneOffset.UTC));
            expect(409,()->service.draft(AUTHOR,source,today.plusDays(3)));
            var reviewed=service.revise(AUTHOR,source,initial.intentId(),1,today.plusDays(3));
            assertThat(reviewed.revision()).isEqualTo(2);
            role(owner,false);var before=state(owner,A);role(owner,true);
            expect(409,()->service.approve(REVIEWER,initial,true));
            expect(409,()->service.approve(AUTHOR,reviewed,true));
            expect(400,()->service.approve(REVIEWER,reviewed,false));
            expect(409,()->service.revise(AUTHOR,source,initial.intentId(),1,today.plusDays(4)));
            expect(404,()->service.approve(REVIEWER,withScope(reviewed,placement(B,LEARNER,YEAR,CLASS)),true));
            expect(404,()->service.approve(REVIEWER,withScope(reviewed,placement(A,LEARNER,YEAR,PEER_CLASS)),true));
            expect(409,()->service.approve(REVIEWER,new WithdrawalReview(source,reviewed.intentId(),reviewed.revision(),
                reviewed.authorSubject(),reviewed.reviewedOn(),reviewed.reviewedTimezone(),reviewed.recordedAt(),
                reviewed.effectiveOn().plusDays(1),reviewed.effectiveOnset()),true));
            role(owner,false);
            assertThat(state(owner,A)).isEqualTo(before);
            // Original draft author must still hold current draft authority
            // for a new transition, not for exact historical replay.
            execute(owner,"delete from role_permission where school_id=? and role_id=? and permission=?",A,AUTHOR_ROLE,DRAFT);
            role(owner,true);
            expect(403,()->service.approve(REVIEWER,reviewed,true));
            role(owner,false);assertThat(state(owner,A)).isEqualTo(before);
            execute(owner,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",A,AUTHOR_ROLE,DRAFT);
            role(owner,true);

            var receipt=service.approve(REVIEWER,reviewed,true);
            assertThat(receipt.review()).isEqualTo(reviewed);
            assertThat(receipt.reviewerSubject()).isEqualTo(REVIEWER);
            assertThat(service.approve(REVIEWER,reviewed,true)).isEqualTo(receipt);
            expect(409,()->service.approve(OTHER,reviewed,true));
            expect(409,()->service.revise(AUTHOR,source,reviewed.intentId(),2,today.plusDays(4)));
            role(owner,false);
            assertThat(count(owner,"select count(*) from school_withdrawal_approval_evidence where school_id=?",A)).isEqualTo(1);
            assertThat(count(owner,"select count(*) from audit_event where school_id=? and action='academic.withdrawal.approved'",A)).isEqualTo(1);
            assertThat(count(owner,"select count(*) from audit_event where school_id=? and action='academic.withdrawal.approved' and actor_subject=? and resource_id=? and target_resource_id=?",
                A,REVIEWER,LEARNER,receipt.approvalId())).isEqualTo(1);
            assertThat(history(owner,A)).isEqualTo(history);
            execute(owner,"delete from role_permission where school_id=? and role_id=? and permission=?",A,REVIEWER_ROLE,APPROVE);
            role(owner,true);
            expect(403,()->service.approve(REVIEWER,reviewed,true));
            role(owner,false);
            execute(owner,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",A,REVIEWER_ROLE,APPROVE);
            role(owner,true);

            // Existing future placement remains unchanged; a separate
            // school-wide intent can coexist with the exact class/year exit.
            var whole=service.draft(AUTHOR,school,today.plusDays(4));
            service.approve(REVIEWER,whole,true);
            // School-wide scope never treats prior promotion as an outgoing
            // conflict and never requires a placement for an existing learner.
            var promoted=service.draft(AUTHOR,school(A,PROMOTED),today.plusDays(2));
            service.approve(REVIEWER,promoted,true);
            var futureDraft=service.draft(AUTHOR,future,today.plusDays(31));
            assertThat(futureDraft.scope()).isEqualTo(future);
            var sibling=service.draft(AUTHOR,school(A,SIBLING),today.plusDays(3));
            // Distinct tenant same learner/year/class IDs are independent.
            var peer=service.draft(AUTHOR,placement(B,LEARNER,YEAR,CLASS),today.plusDays(2));
            assertThat(peer.intentId()).isNotEqualTo(reviewed.intentId());
            role(owner,false);
            // V127 permits owner-created competing intent IDs. The runtime
            // service must never choose an arbitrary current intent.
            execute(owner,"insert into school_withdrawal_intent(school_id,student_id,id,scope,scope_key,year_id,class_id) values (?,?,?,'PLACEMENT',?,?,?)",
                B,LEARNER,id(50),YEAR,YEAR,CLASS);
            role(owner,true);
            expect(409,()->service.approve(REVIEWER,peer,true));
            role(owner,false);
            execute(owner,"update school set timezone='America/New_York' where id=?",A);
            role(owner,true);
            expect(409,()->service.approve(REVIEWER,sibling,true));
            // Effective onset is the earliest valid instant in the immutable
            // reviewed zone, including a future daylight-saving transition.
            LocalDate afterDst=LocalDate.of(today.getYear()+1,3,1)
                .with(TemporalAdjusters.dayOfWeekInMonth(2,DayOfWeek.SUNDAY)).plusDays(1);
            var unplaced=service.draft(AUTHOR,school(A,UNPLACED),afterDst);
            assertThat(unplaced.reviewedTimezone()).isEqualTo("America/New_York");
            assertThat(unplaced.effectiveOnset().toInstant())
                .isEqualTo(afterDst.atStartOfDay(ZoneId.of("America/New_York")).toInstant());
            var unplacedReceipt=service.approve(REVIEWER,unplaced,true);
            role(owner,false);
            execute(owner,"update school set timezone='Asia/Kolkata' where id=?",A);
            role(owner,true);
            assertThat(service.approve(REVIEWER,unplaced,true)).isEqualTo(unplacedReceipt);
            assertThat(service.approve(REVIEWER,reviewed,true)).isEqualTo(receipt);
            role(owner,false);
            assertThat(history(owner,A)).isEqualTo(history);
            assertThat(count(owner,"select count(*) from school_withdrawal_approval_evidence where school_id=?",A)).isEqualTo(4);
            assertThat(count(owner,"select count(*) from audit_event where school_id=? and action='academic.withdrawal.approved'",A)).isEqualTo(4);
            assertThat(count(owner,"select count(*) from school_withdrawal_approval_evidence where school_id=?",B)).isZero();
            assertThat(count(owner,"select count(*) from audit_event where school_id=?",B)).isZero();
        });
    }

    @Test void exactPrivateRouteParsesBoundedBodiesAndConfirmsOnlyCurrentReviewerProof()throws Exception{
        fixture((owner,service,today)->{
            seed(owner,A,today);seed(owner,B,today);
            catalog(owner);grant(owner,A);grant(owner,B);
            execute(owner,"grant select,insert on "+TABLES+" to edu_app");
            role(owner,true);flags(service,true,true);
            var json=new ObjectMapper();
            // Real service on the fixture's writable RC transaction and
            // restricted role. No globally committed app ACL or route flag.
            var mvc=MockMvcBuilders.standaloneSetup(new SchoolWithdrawalLifecycle(service,json))
                .setControllerAdvice(new ApiErrors())
                .setCustomArgumentResolvers(new AuthenticationPrincipalArgumentResolver()).build();
            String path="/api/v1/schools/"+A+"/academic-years/"+YEAR+"/classes/"+CLASS+"/students/"+LEARNER+"/withdrawal-intents";
            String valid="{\"effectiveOn\":\""+today.plusDays(2)+"\"}";
            for(String bad:new String[]{valid+" {}",valid.replace("}",",\"actor\":\""+AUTHOR+"\"}"),
                    valid.replace("}",",\"effectiveOn\":\""+today.plusDays(3)+"\"}"),"{\"effectiveOn\":\"2031-02-30\"}"})
                as(mvc,AUTHOR,post(path).contentType(MediaType.APPLICATION_JSON).content(bad))
                    .andExpect(status().isBadRequest()).andExpect(header().string("Cache-Control","no-store"));
            as(mvc,AUTHOR,post(path).param("extra","1").contentType(MediaType.APPLICATION_JSON).content(valid)).andExpect(status().isBadRequest());
            as(mvc,AUTHOR,post(path).contentType(MediaType.APPLICATION_JSON).content(" ".repeat(512)+valid)).andExpect(status().is(413));
            as(mvc,AUTHOR,post(path).contentType(MediaType.APPLICATION_JSON).content(new byte[]{(byte)0xc3,0x28})).andExpect(status().isBadRequest());
            as(mvc,AUTHOR,post(path).contentType("application/json;charset=UTF-16").content(valid)).andExpect(status().isUnsupportedMediaType());
            as(mvc,AUTHOR,post(path).contentType(MediaType.TEXT_PLAIN).content(valid)).andExpect(status().isUnsupportedMediaType());
            as(mvc,AUTHOR,post(path.replace(A.toString(),A.toString().toUpperCase(java.util.Locale.ROOT)))
                .contentType(MediaType.APPLICATION_JSON).content(valid)).andExpect(status().isBadRequest());
            as(mvc,AUTHOR+(char)0xd800,post(path).contentType(MediaType.APPLICATION_JSON).content(valid)).andExpect(status().isUnauthorized());
            var draft=json.readTree(as(mvc,AUTHOR,post(path).contentType(MediaType.APPLICATION_JSON).content(valid))
                .andExpect(status().isCreated()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.studentId").value(LEARNER.toString())).andExpect(jsonPath("$.scope").value("PLACEMENT"))
                .andExpect(jsonPath("$.authorSubject").doesNotExist()).andExpect(jsonPath("$.recordedAt").doesNotExist())
                .andReturn().getResponse().getContentAsString());
            String intentPath=path+"/"+draft.get("intentId").asText(),reviewPath=intentPath+"/review",approvalPath=intentPath+"/approval";
            as(mvc,AUTHOR,get(reviewPath)).andExpect(status().isConflict()).andExpect(header().string("Cache-Control","no-store"));
            as(mvc,REVIEWER,get(reviewPath).param("extra","1")).andExpect(status().isBadRequest());
            as(mvc,REVIEWER,get(reviewPath).content("{}")).andExpect(status().isBadRequest());
            var first=json.readTree(as(mvc,REVIEWER,get(reviewPath)).andExpect(status().isOk())
                .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.intent.authorSubject").doesNotExist())
                .andExpect(jsonPath("$.intent.revision").value(1))
                .andReturn().getResponse().getContentAsString()).get("fingerprint").asText();
            var other=json.readTree(as(mvc,OTHER,get(reviewPath)).andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString()).get("fingerprint").asText();
            assertThat(first).matches("[0-9a-f]{64}").isNotEqualTo(other);
            as(mvc,OTHER,post(approvalPath).contentType(MediaType.APPLICATION_JSON).content(approvalBody(1,first)))
                .andExpect(status().isConflict());
            as(mvc,REVIEWER,get(reviewPath.replace(A.toString(),B.toString()))).andExpect(status().isNotFound());
            as(mvc,AUTHOR,post(intentPath+"/revisions").contentType(MediaType.APPLICATION_JSON)
                .content("{\"expectedRevision\":1,\"effectiveOn\":\""+today.plusDays(3)+"\"}"))
                .andExpect(status().isCreated()).andExpect(jsonPath("$.revision").value(2));
            as(mvc,REVIEWER,post(approvalPath).contentType(MediaType.APPLICATION_JSON).content(approvalBody(1,first)))
                .andExpect(status().isConflict());
            var second=json.readTree(as(mvc,REVIEWER,get(reviewPath)).andExpect(status().isOk())
                .andExpect(jsonPath("$.intent.revision").value(2)).andReturn().getResponse().getContentAsString()).get("fingerprint").asText();
            assertThat(second).isNotEqualTo(first);
            var exact=approvalBody(2,second);
            for(String bad:new String[]{exact.replace("\"expectedRevision\":2","\"expectedRevision\":2.0"),
                    exact.replace("\"confirmed\":true","\"confirmed\":false"),exact.replace("}",",\"reviewer\":\""+REVIEWER+"\"}"),exact+" {}"})
                as(mvc,REVIEWER,post(approvalPath).contentType(MediaType.APPLICATION_JSON).content(bad)).andExpect(status().isBadRequest());
            as(mvc,REVIEWER,post(approvalPath).contentType(MediaType.APPLICATION_JSON).content(approvalBody(2,first)))
                .andExpect(status().isConflict());
            String saved=as(mvc,REVIEWER,post(approvalPath).contentType(MediaType.APPLICATION_JSON).content(exact))
                .andExpect(status().isCreated()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.reviewerSubject").doesNotExist()).andExpect(jsonPath("$.intent.authorSubject").doesNotExist())
                .andExpect(jsonPath("$.intent.revision").value(2)).andReturn().getResponse().getContentAsString();
            assertThat(as(mvc,REVIEWER,post(approvalPath).contentType(MediaType.APPLICATION_JSON).content(exact))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString()).isEqualTo(saved);
            as(mvc,OTHER,post(approvalPath).contentType(MediaType.APPLICATION_JSON).content(exact)).andExpect(status().isConflict());
            as(mvc,REVIEWER,get(reviewPath)).andExpect(status().isConflict());
            role(owner,false);
            var approved=state(owner,A);
            execute(owner,"delete from role_permission where school_id=? and role_id=? and permission=?",A,REVIEWER_ROLE,APPROVE);
            role(owner,true);
            as(mvc,REVIEWER,post(approvalPath).contentType(MediaType.APPLICATION_JSON).content(exact)).andExpect(status().isForbidden());
            role(owner,false);assertThat(state(owner,A)).isEqualTo(approved);
            execute(owner,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",A,REVIEWER_ROLE,APPROVE);
            role(owner,true);
            // School-wide exact known learner without a placement is the
            // separate path, never a discovered class or school roster.
            String whole="/api/v1/schools/"+A+"/students/"+UNPLACED+"/withdrawal-intents";
            var schoolDraft=json.readTree(as(mvc,AUTHOR,post(whole).contentType(MediaType.APPLICATION_JSON).content(valid))
                .andExpect(status().isCreated()).andExpect(jsonPath("$.scope").value("SCHOOL"))
                .andReturn().getResponse().getContentAsString());
            assertThat(schoolDraft.get("yearId").isNull()).isTrue();
            assertThat(schoolDraft.get("classId").isNull()).isTrue();
            String schoolIntent=whole+"/"+schoolDraft.get("intentId").asText();
            var schoolProof=json.readTree(as(mvc,REVIEWER,get(schoolIntent+"/review")).andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString()).get("fingerprint").asText();
            as(mvc,REVIEWER,post(schoolIntent+"/approval").contentType(MediaType.APPLICATION_JSON).content(approvalBody(1,schoolProof)))
                .andExpect(status().isCreated());
            role(owner,false);
            assertThat(count(owner,"select count(*) from school_withdrawal_approval_evidence where school_id=?",A)).isEqualTo(2);
            assertThat(count(owner,"select count(*) from audit_event where school_id=? and action='academic.withdrawal.approved'",A)).isEqualTo(2);
        });
    }

    @Test void exactAuthorAndReviewerRecoveryNeverResendsOrClaimsCurrentEligibility()throws Exception{
        fixture((owner,service,today)->{
            seed(owner,A,today);seed(owner,B,today);
            catalog(owner);grant(owner,A);grant(owner,B);
            execute(owner,"grant select,insert on "+TABLES+" to edu_app");
            execute(owner,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",A,OTHER_ROLE,DRAFT);
            var json=new ObjectMapper();
            var mvc=MockMvcBuilders.standaloneSetup(new SchoolWithdrawalLifecycle(service,json))
                .setControllerAdvice(new ApiErrors())
                .setCustomArgumentResolvers(new AuthenticationPrincipalArgumentResolver()).build();
            String path="/api/v1/schools/"+A+"/academic-years/"+YEAR+"/classes/"+CLASS+"/students/"+LEARNER+"/withdrawal-intents";
            String whole="/api/v1/schools/"+A+"/students/"+UNPLACED+"/withdrawal-intents";
            String current=path+"/current",available=path+"/draft-availability";
            role(owner,true);
            as(mvc,AUTHOR,get(available)).andExpect(status().isServiceUnavailable());
            as(mvc,REVIEWER,get(path+"/review-availability")).andExpect(status().isServiceUnavailable());
            flags(service,true,true);
            as(mvc,REVIEWER,get(path+"/review-availability")).andExpect(status().isNoContent())
                .andExpect(header().string("Cache-Control","no-store")).andExpect(content().string(""));
            as(mvc,REVIEWER,get(whole+"/review-availability")).andExpect(status().isNoContent());
            as(mvc,REVIEWER,get(path.replace(CLASS.toString(),PEER_CLASS.toString())+"/review-availability"))
                .andExpect(status().isNotFound());
            as(mvc,REVIEWER,get(path+"/review-availability").param("intent","anything")).andExpect(status().isBadRequest());
            as(mvc,AUTHOR,get(available)).andExpect(status().isNoContent()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(content().string(""));
            as(mvc,AUTHOR,get(whole+"/draft-availability")).andExpect(status().isNoContent());
            as(mvc,REVIEWER,get(available)).andExpect(status().isForbidden());
            as(mvc,AUTHOR,get(available.replace(CLASS.toString(),PEER_CLASS.toString()))).andExpect(status().isNotFound());
            as(mvc,AUTHOR,get(available).param("probe","other")).andExpect(status().isBadRequest());
            as(mvc,AUTHOR,get(current).content("{}")).andExpect(status().isBadRequest());
            as(mvc,AUTHOR,get(current)).andExpect(status().isNotFound()).andExpect(header().string("Cache-Control","no-store"));
            String valid="{\"effectiveOn\":\""+today.plusDays(2)+"\"}";
            // Simulate lost response: only a GET re-establishes the exact
            // author's newly generated intent ID, never another POST.
            var created=json.readTree(as(mvc,AUTHOR,post(path).contentType(MediaType.APPLICATION_JSON).content(valid))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
            role(owner,false);var before=state(owner,A);role(owner,true);
            assertThat(json.readTree(as(mvc,AUTHOR,get(current)).andExpect(status().isOk())
                .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.authorSubject").doesNotExist())
                .andExpect(jsonPath("$.approvalId").doesNotExist()).andReturn().getResponse().getContentAsString())).isEqualTo(created);
            as(mvc,OTHER,get(current)).andExpect(status().isNotFound());
            as(mvc,OTHER,get(available)).andExpect(status().isNoContent());
            as(mvc,REVIEWER,get(current)).andExpect(status().isForbidden());
            as(mvc,AUTHOR,get(current.replace(CLASS.toString(),PEER_CLASS.toString()))).andExpect(status().isNotFound());
            as(mvc,AUTHOR,get(current.replace(A.toString(),B.toString()))).andExpect(status().isNotFound());
            role(owner,false);assertThat(state(owner,A)).isEqualTo(before);role(owner,true);
            String intent=path+"/"+created.get("intentId").asText();
            String receipt=intent+"/approval/2";
            as(mvc,REVIEWER,get(intent+"/approval/1")).andExpect(status().isNotFound());
            var revised=json.readTree(as(mvc,OTHER,post(intent+"/revisions").contentType(MediaType.APPLICATION_JSON)
                .content("{\"expectedRevision\":1,\"effectiveOn\":\""+today.plusDays(3)+"\"}"))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
            as(mvc,AUTHOR,get(current)).andExpect(status().isNotFound());
            assertThat(json.readTree(as(mvc,OTHER,get(current)).andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString())).isEqualTo(revised);
            var proof=json.readTree(as(mvc,REVIEWER,get(intent+"/review")).andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString()).get("fingerprint").asText();
            var saved=json.readTree(as(mvc,REVIEWER,post(intent+"/approval").contentType(MediaType.APPLICATION_JSON)
                .content(approvalBody(2,proof))).andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
            role(owner,false);var recorded=state(owner,A);
            // Historical recovery is not a new eligibility decision. A
            // different current zone and former author's revoked grant do
            // not make the recorded review/approval change.
            execute(owner,"update school set timezone='Asia/Kolkata' where id=?",A);
            execute(owner,"delete from role_permission where school_id=? and role_id=? and permission=?",A,OTHER_ROLE,DRAFT);
            role(owner,true);
            assertThat(json.readTree(as(mvc,REVIEWER,get(receipt)).andExpect(status().isOk())
                .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.reviewerSubject").doesNotExist())
                .andReturn().getResponse().getContentAsString())).isEqualTo(saved);
            as(mvc,AUTHOR,get(receipt)).andExpect(status().isNotFound());
            as(mvc,OTHER,get(receipt)).andExpect(status().isNotFound());
            as(mvc,REVIEWER,get(intent+"/approval/1")).andExpect(status().isNotFound());
            as(mvc,REVIEWER,get(receipt.replace(CLASS.toString(),PEER_CLASS.toString()))).andExpect(status().isNotFound());
            as(mvc,REVIEWER,get(receipt.replace(A.toString(),B.toString()))).andExpect(status().isNotFound());
            for(String bad:List.of("0","02","-1","2.0","9007199254740992"))
                as(mvc,REVIEWER,get(intent+"/approval/"+bad)).andExpect(status().isBadRequest());
            as(mvc,REVIEWER,get(receipt).param("extra","1")).andExpect(status().isBadRequest());
            as(mvc,OTHER,get(current)).andExpect(status().isForbidden());
            role(owner,false);
            execute(owner,"update school_membership set active=false where school_id=? and subject=?",A,REVIEWER);
            role(owner,true);
            as(mvc,REVIEWER,get(receipt)).andExpect(status().isForbidden()).andExpect(header().string("Cache-Control","no-store"));
            as(mvc,REVIEWER,get(path+"/review-availability")).andExpect(status().isForbidden());
            role(owner,false);
            assertThat(state(owner,A)).isEqualTo(recorded);
            assertThat(count(owner,"select count(*) from audit_event where school_id=? and action='academic.withdrawal.approved'",A)).isEqualTo(1);
            execute(owner,"update school_module_setting set enabled=false where school_id=? and module_key=?",A,MODULE);
            role(owner,true);
            as(mvc,AUTHOR,get(available)).andExpect(status().isForbidden());
        });
    }

    private static String approvalBody(long revision,String fingerprint){
        return "{\"expectedRevision\":"+revision+",\"fingerprint\":\""+fingerprint+"\",\"confirmed\":true}";
    }
    private static ResultActions as(MockMvc mvc,String actor,MockHttpServletRequestBuilder request)throws Exception{
        var context=SecurityContextHolder.createEmptyContext();
        context.setAuthentication(new JwtAuthenticationToken(Jwt.withTokenValue("synthetic").header("alg","none").subject(actor).build()));
        SecurityContextHolder.setContext(context);
        try{return mvc.perform(request);}finally{SecurityContextHolder.clearContext();}
    }

    @Test void actualExclusiveGateThenApprovalRevisionFkWaitRevocationRollsBackTerminalEvidenceAndAudit()throws Exception{
        WithdrawalReview exact;
        // Only exact synthetic school/learner/roles and review data commit to
        // permit actual competitor locks. Runtime catalog, role grants and
        // V127 ACL remain uncommitted in the worker and always roll back.
        try(var setup=owner()){
            setup.setAutoCommit(false);
            LocalDate today=LocalDate.now(ZoneOffset.UTC);seed(setup,RACE,today);
            var db=JdbcClient.create(new SingleConnectionDataSource(setup,true));
            OffsetDateTime observed=db.sql("select clock_timestamp()").query(OffsetDateTime.class).single();
            LocalDate day=observed.atZoneSameInstant(ZoneOffset.UTC).toLocalDate();
            exact=new WithdrawalReview(school(RACE,UNPLACED),RACE_INTENT,1,AUTHOR,day,"UTC",observed,
                day.plusDays(2),day.plusDays(2).atStartOfDay().atOffset(ZoneOffset.UTC));
            execute(setup,"insert into school_withdrawal_intent(school_id,student_id,id,scope,scope_key) values (?,?,?,'SCHOOL',?)",
                RACE,UNPLACED,RACE_INTENT,UNPLACED);
            execute(setup,"""
                insert into school_withdrawal_intent_revision(school_id,student_id,intent_id,revision,prior_revision,
                    author_subject,reviewed_on,reviewed_timezone,recorded_at,effective_on,effective_onset)
                values (?,?,?,1,null,?,?,'UTC',?,?,?)
                """,RACE,UNPLACED,RACE_INTENT,AUTHOR,exact.reviewedOn(),exact.recordedAt(),exact.effectiveOn(),exact.effectiveOnset());
            setup.commit();
        }
        try{
            List<String> before;
            try(var owner=owner()){before=state(owner,RACE);}
            try(var gate=owner();var revision=owner();var worker=Executors.newSingleThreadExecutor()){
                gate.setAutoCommit(false);revision.setAutoCommit(false);
                execute(gate,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:enrollment-cutover:"+RACE);
                execute(revision,"select revision from school_withdrawal_intent_revision where school_id=? and student_id=? and intent_id=? and revision=1 for update",
                    RACE,UNPLACED,RACE_INTENT);
                var pending=worker.submit(()->{
                    try(var owner=owner()){
                        var ds=new SingleConnectionDataSource(owner,true);
                        var denied=assertThrows(ResponseStatusException.class,()->transaction(ds).executeWithoutResult(status->{
                            try{
                                try{
                                    catalog(owner);grant(owner,RACE);execute(owner,"grant select,insert on "+TABLES+" to edu_app");role(owner,true);
                                }catch(Exception failure){throw new IllegalStateException(failure);}
                                var db=JdbcClient.create(ds);
                                var service=new SchoolWithdrawalLifecycleService(db,new SchoolService(db));flags(service,true,true);
                                service.approveReviewed(REVIEWER,exact.scope(),exact.intentId(),exact.revision(),
                                    WithdrawalReviewFingerprint.fingerprint(REVIEWER,exact),true);
                            }finally{status.setRollbackOnly();}
                        }));
                        return denied.getStatusCode().value();
                    }
                });
                try{
                    await(gate,"enrollment_cutover_lock");
                    assertThat(count(gate,"select case when pg_try_advisory_xact_lock(hashtextextended(?,0)) then 1 else 0 end",
                        "roles:"+RACE)).isEqualTo(1);
                    assertThat(count(gate,"select case when pg_try_advisory_xact_lock(hashtextextended(?,0)) then 1 else 0 end",
                        "eduverse:placement-writer:"+RACE+":"+UNPLACED)).isEqualTo(1);
                    gate.rollback();
                    // Exact approval INSERT waits on its immutable revision
                    // FK after current reviewer/author proof. Revoke active
                    // reviewer membership in an independent trusted fixture.
                    await(revision,"insert into school_withdrawal_approval_evidence");
                    try(var admin=owner()){
                        execute(admin,"update school_membership set active=false where school_id=? and subject=?",RACE,REVIEWER);
                    }
                }finally{gate.rollback();revision.rollback();}
                assertThat(pending.get(15,TimeUnit.SECONDS)).isEqualTo(403);
            }
            try(var owner=owner()){
                assertNoActivation(owner);
                assertThat(state(owner,RACE)).isEqualTo(before);
                assertThat(count(owner,"select count(*) from school_withdrawal_approval_evidence where school_id=?",RACE)).isZero();
                assertThat(count(owner,"select count(*) from audit_event where school_id=?",RACE)).isZero();
            }
        }finally{
            try(var owner=owner()){
                owner.setAutoCommit(false);
                for(String table:List.of("school_withdrawal_intent_revision","school_withdrawal_intent","fee_invoice_line","fee_invoice","fee_plan",
                        "class_attendance","student_promotion","student_placement","membership_role","school_role","school_membership",
                        "student","academic_class","academic_year"))
                    execute(owner,"delete from "+table+" where school_id=?",RACE);
                execute(owner,"delete from school where id=?",RACE);owner.commit();
            }
        }
    }

    @FunctionalInterface interface Work {
        void run(Connection owner,SchoolWithdrawalLifecycleService service,LocalDate today)throws Exception;
    }
    private void fixture(Work work)throws Exception{
        try(var owner=owner()){
            assertNoActivation(owner);
            var ds=new SingleConnectionDataSource(owner,true);
            transaction(ds).executeWithoutResult(status->{
                try{
                    var db=JdbcClient.create(ds);
                    var service=new SchoolWithdrawalLifecycleService(db,new SchoolService(db));
                    LocalDate today=db.sql("select (clock_timestamp() at time zone 'UTC')::date").query(LocalDate.class).single();
                    work.run(owner,service,today);
                }catch(Exception failure){throw new IllegalStateException(failure);}
                finally{status.setRollbackOnly();}
            });
        }
        try(var owner=owner()){
            assertNoActivation(owner);
            assertThat(count(owner,"select count(*) from school where id in (?,?)",A,B)).isZero();
        }
    }
    private static TransactionTemplate transaction(SingleConnectionDataSource ds){
        var template=new TransactionTemplate(new DataSourceTransactionManager(ds));
        template.setIsolationLevel(TransactionDefinition.ISOLATION_READ_COMMITTED);return template;
    }
    private static WithdrawalScope school(UUID school,UUID student){
        return new WithdrawalScope(school,student,WithdrawalScopeKind.SCHOOL,null,null);
    }
    private static WithdrawalScope placement(UUID school,UUID student,UUID year,UUID clazz){
        return new WithdrawalScope(school,student,WithdrawalScopeKind.PLACEMENT,year,clazz);
    }
    private static WithdrawalReview withScope(WithdrawalReview source,WithdrawalScope scope){
        return new WithdrawalReview(scope,source.intentId(),source.revision(),source.authorSubject(),source.reviewedOn(),
            source.reviewedTimezone(),source.recordedAt(),source.effectiveOn(),source.effectiveOnset());
    }
    private static void flags(SchoolWithdrawalLifecycleService service,boolean local,boolean cross){
        ReflectionTestUtils.setField(service,"lifecycleEnabled",local);
        ReflectionTestUtils.setField(service,"crossDomainGatesApproved",cross);
    }
    private static void expect(int status,Runnable action){
        var denied=assertThrows(ResponseStatusException.class,action::run);
        assertThat(denied.getStatusCode().value()).isEqualTo(status);
    }
    private static void role(Connection db,boolean app)throws Exception{execute(db,app?"set local role edu_app":"reset role");}
    private static void catalog(Connection db)throws Exception{
        execute(db,"insert into school_module_catalog(module_key,default_enabled) values (?,false)",MODULE);
        for(String permission:List.of(DRAFT,APPROVE))
            execute(db,"insert into permission_catalog(permission,group_name,label,delegable) values (?,'Enrollment withdrawal',?,true)",permission,permission);
    }
    private static void grant(Connection db,UUID school)throws Exception{
        execute(db,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,?,true,1)",school,MODULE);
        for(UUID role:List.of(AUTHOR_ROLE,REVIEWER_ROLE,OTHER_ROLE)){
            for(String grant:List.of("academics.manage","students.read",APPROVE))
                execute(db,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,grant);
        }
        execute(db,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,AUTHOR_ROLE,DRAFT);
    }
    private static void seed(Connection db,UUID school,LocalDate today)throws Exception{
        execute(db,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic reviewed withdrawal','#164E63','UTC','en-IN',false)",
            school,"synthetic-reviewed-withdrawal-"+school.toString().substring(34));
        execute(db,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',?,?),(?,?,'Synthetic future',?,?)",
            school,YEAR,today.minusDays(30),today.plusDays(20),school,FUTURE_YEAR,today.plusDays(30),today.plusDays(90));
        execute(db,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Source','A'),(?,?,?,'Source','B'),(?,?,?,'Future','A')",
            school,YEAR,CLASS,school,YEAR,PEER_CLASS,school,FUTURE_YEAR,FUTURE_CLASS);
        for(UUID student:List.of(LEARNER,SIBLING,UNPLACED,PROMOTED)){
            execute(db,"insert into student(school_id,id,student_number,display_name) values (?,?,?,'Synthetic learner')",
                school,student,"SYNTH-"+student.toString().substring(34));
            if(!student.equals(UNPLACED))
                execute(db,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,YEAR,student,CLASS);
        }
        for(UUID student:List.of(LEARNER,PROMOTED))
            execute(db,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,FUTURE_YEAR,student,FUTURE_CLASS);
        execute(db,"insert into student_promotion(school_id,student_id,source_year_id,target_year_id,target_class_id) values (?,?,?,?,?)",
            school,PROMOTED,YEAR,FUTURE_YEAR,FUTURE_CLASS);
        execute(db,"insert into class_attendance(school_id,year_id,class_id,session_date,student_id,status,revision) values (?,?,?,?,?,'PRESENT',1)",
            school,YEAR,CLASS,today.minusDays(3),LEARNER);
        execute(db,"insert into fee_plan(school_id,id,year_id,class_id,label,currency) values (?,?,?,?,'Synthetic fee','INR')",school,PLAN,YEAR,CLASS);
        execute(db,"insert into fee_invoice(school_id,id,plan_id,student_id,reference,currency,state,revision,issued_at) values (?,?,?,?,'SYNTH-WITHDRAWAL','INR','ISSUED',1,now())",
            school,INVOICE,PLAN,LEARNER);
        execute(db,"insert into fee_invoice_line(school_id,invoice_id,position,label,amount_minor,due_on) values (?,?,1,'Synthetic fee',1000,?)",school,INVOICE,today.minusDays(2));
        for(String actor:List.of(AUTHOR,REVIEWER,OTHER)){
            UUID role=actor.equals(AUTHOR)?AUTHOR_ROLE:actor.equals(REVIEWER)?REVIEWER_ROLE:OTHER_ROLE;
            execute(db,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
            execute(db,"insert into school_role(school_id,id,label) values (?,?,?)",school,role,actor);
            execute(db,"insert into membership_role values (?,?,?)",school,actor,role);
        }
    }
    private static List<String> history(Connection db,UUID school)throws Exception{
        return fingerprints(db,school,List.of("student","student_placement","student_promotion","class_attendance","fee_invoice","fee_invoice_line"));
    }
    private static List<String> state(Connection db,UUID school)throws Exception{
        var state=new ArrayList<String>(history(db,school));
        state.addAll(fingerprints(db,school,List.of("school_withdrawal_intent","school_withdrawal_intent_revision","school_withdrawal_approval_evidence","audit_event")));
        return List.copyOf(state);
    }
    private static List<String> fingerprints(Connection db,UUID school,List<String> tables)throws Exception{
        var result=new ArrayList<String>();
        for(String table:tables)
            try(var p=db.prepareStatement("select coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                p.setObject(1,school);try(var rows=p.executeQuery()){rows.next();result.add(rows.getString(1));}
            }
        return result;
    }
    private static void await(Connection blocker,String part)throws Exception{
        long pid=count(blocker,"select pg_backend_pid()"),deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(blocker,"select count(*) from pg_stat_activity where ?=any(pg_blocking_pids(pid)) and query ilike ?",pid,"%"+part+"%")==0){
            if(System.nanoTime()>=deadline)throw new AssertionError("No expected PG wait: "+part);
            Thread.sleep(25);execute(blocker,"select pg_stat_clear_snapshot()");
        }
    }
    private static void assertNoActivation(Connection db)throws Exception{
        for(String table:TABLES.split(",")){
            assertThat(count(db,"select count(*) where has_table_privilege('edu_app',?,'SELECT')",table)).isZero();
            assertThat(count(db,"select count(*) where has_table_privilege('edu_app',?,'INSERT')",table)).isZero();
            assertThat(count(db,"select count(*) where has_any_column_privilege('edu_app',?,'UPDATE')",table)).isZero();
        }
        assertThat(count(db,"select count(*) from school_module_catalog where module_key=?",MODULE)).isZero();
        assertThat(count(db,"select count(*) from permission_catalog where permission in (?,?)",DRAFT,APPROVE)).isZero();
    }
    private static Connection owner()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static long count(Connection db,String sql,Object...args)throws Exception{
        try(var p=db.prepareStatement(sql)){
            for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);
            try(var rows=p.executeQuery()){rows.next();return rows.getLong(1);}
        }
    }
    private static void execute(Connection db,String sql,Object...args)throws Exception{
        try(var p=db.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static UUID id(int n){return UUID.fromString("a127f00f-8f27-4018-8000-%012d".formatted(n));}
}
