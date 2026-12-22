package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.time.OffsetDateTime;
import java.util.HexFormat;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.TestInstance;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest(properties="EDU_PLATFORM_PROVISIONER_SUBJECTS=synthetic-owner-rotation-operator,synthetic-owner-rotation-peer")
@AutoConfigureMockMvc
@Import(ReviewedOwnerInviteRotationTest.ClaimsOnly.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class ReviewedOwnerInviteRotationTest {
    private static final UUID A=id(1),B=id(2),RACE=id(3),CLAIM=id(4),COLLISION=id(5),EXPIRED=id(6),INACTIVE=id(7),LATE=id(13),EXPIRY_WAIT=id(14),
        PRIOR=id(8),ROLE=id(9),OP=id(10),OTHER_OP=id(11),FOREIGN_PRIOR=id(12);
    private static final String OPERATOR="synthetic-owner-rotation-operator",PEER="synthetic-owner-rotation-peer",
        OUTSIDER="synthetic-owner-rotation-outsider",NEW_EMAIL="new-owner@example.invalid",OLD_EMAIL="old-owner@example.invalid",
        OWNER="synthetic-owner-rotation-verified-owner",ACTION="platform.owner-invite.reviewed-rotation";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture only");};}
    }

    @BeforeAll void seed()throws Exception{
        try(var db=owner()){
            db.setAutoCommit(false);
            for(UUID school:List.of(A,B,RACE,CLAIM,COLLISION,EXPIRED,INACTIVE,LATE,EXPIRY_WAIT)){
                execute(db,"insert into school(id,slug,display_name,brand_color,timezone,locale) values (?,?,'Synthetic private owner rotation','#164E63','UTC','en-IN')",
                    school,"synthetic-owner-rotation-"+school.toString().substring(34));
                execute(db,"insert into school_role(school_id,id,label) values (?,?,'School owner')",school,ROLE);
                execute(db,"insert into school_member_invite(school_id,id,email,token_hash,bootstrap_owner_role_id,expires_at) values (?,?,?,?,?,clock_timestamp()+? * interval '1 hour')",
                    school,school.equals(B)?FOREIGN_PRIOR:PRIOR,OLD_EMAIL,sha(school.toString()),ROLE,school.equals(EXPIRED)?-1:48);
            }
            db.commit();
        }
    }

    @Test void exactReviewedRotationIssuesOneSecretAndOffersOnlyRedactedHistory()throws Exception{
        var review=review(A,PRIOR);
        assertThat(review.toString()).doesNotContain(OLD_EMAIL,"token","subject","role");
        String input=input(review,OP);
        var issued=body(req(post(path(A,PRIOR)+"/reviewed-rotation"),OPERATOR,true,input).andExpect(status().isCreated())
            .andExpect(header().string("Cache-Control","no-store")));
        UUID replacement=UUID.fromString(issued.path("id").asText());
        assertThat(issued.path("token").asText()).matches("[A-Za-z0-9_-]{43}");
        assertThat(replacement).isEqualTo(PlatformProvisioningService.rotationId("destination",OPERATOR,A,PRIOR,OP));
        assertThat(issued.toString()).doesNotContain(NEW_EMAIL);
        req(post(path(A,PRIOR)+"/reviewed-rotation"),OPERATOR,true,input).andExpect(status().isConflict());
        var receipt=body(req(get(path(A,PRIOR)+"/rotation-receipt/"+OP),OPERATOR,true,null)
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store")));
        assertThat(receipt.path("replacementInvitationId").asText()).isEqualTo(replacement.toString());
        assertThat(receipt.path("replacementState").asText()).isEqualTo("PENDING");
        assertThat(receipt.toString()).doesNotContain(issued.path("token").asText(),NEW_EMAIL,OLD_EMAIL,"token","subject");
        req(get(path(A,PRIOR)+"/rotation-receipt/"+OP),PEER,true,null).andExpect(status().isNotFound());
        req(get(path(A,PRIOR)+"/rotation-review"),OPERATOR,true,null).andExpect(status().isConflict());
        // A deliberate newly reviewed rotation, never automatic recovery.
        var secondReview=review(A,replacement);
        var second=body(req(post(path(A,replacement)+"/reviewed-rotation"),OPERATOR,true,input(secondReview,OTHER_OP)).andExpect(status().isCreated()));
        req(get(path(A,PRIOR)+"/rotation-receipt/"+OP),OPERATOR,true,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.replacementState").value("RETIRED"));
        assertThat(audits(A,ACTION)).isEqualTo(2);
        assertThat(pending(A)).isEqualTo(1);
        assertThat(members(A)).isZero();
        String redeem="/api/v1/schools/"+A+"/member-invites/redeem";
        mvc.perform(post(redeem).contentType(MediaType.APPLICATION_JSON)
            .content(json.writeValueAsString(json.createObjectNode().put("token",issued.path("token").asText())))
            .with(jwt().jwt(j->j.subject(OWNER).claim("email",NEW_EMAIL).claim("email_verified",true))))
            .andExpect(status().isNotFound());
        mvc.perform(post(redeem).contentType(MediaType.APPLICATION_JSON)
            .content(json.writeValueAsString(json.createObjectNode().put("token",second.path("token").asText())))
            .with(jwt().jwt(j->j.subject(OWNER).claim("email",NEW_EMAIL).claim("email_verified",true))))
            .andExpect(status().isNoContent());
        req(get(path(A,replacement)+"/rotation-receipt/"+OTHER_OP),OPERATOR,true,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.replacementState").value("CLAIMED"));
        assertThat(members(A)).isEqualTo(1);
        try(var db=owner()){
            assertThat(count(db,"select count(*) from membership_role where school_id=? and role_id=? and subject=?",A,ROLE,OWNER)).isEqualTo(1);
            assertThat(count(db,"select count(*) from school_membership where school_id=? and subject=?",A,OPERATOR)).isZero();
        }
    }
    @Test void strictScopeAuthorityStateAndExpiryNeverReplaceWrongInvite()throws Exception{
        var review=review(B,FOREIGN_PRIOR);String input=input(review,OP);
        req(get(path(B,PRIOR)+"/rotation-review"),OPERATOR,true,null).andExpect(status().isNotFound());
        req(get(path(B,FOREIGN_PRIOR)+"/rotation-review"),OUTSIDER,true,null).andExpect(status().isForbidden());
        req(get(path(B,FOREIGN_PRIOR)+"/rotation-review"),OPERATOR,false,null).andExpect(status().isForbidden());
        req(post(path(B,FOREIGN_PRIOR)+"/reviewed-rotation"),OUTSIDER,true,input).andExpect(status().isForbidden());
        req(post(path(B,FOREIGN_PRIOR)+"/reviewed-rotation?unknown=1"),OPERATOR,true,input).andExpect(status().isBadRequest());
        req(post(path(B,FOREIGN_PRIOR)+"/reviewed-rotation").param("unknown","1"),OPERATOR,true,input).andExpect(status().isBadRequest());
        req(get(path(B,FOREIGN_PRIOR)+"/rotation-review").queryParam("unknown","1"),OPERATOR,true,null).andExpect(status().isBadRequest());
        req(post(path(B,FOREIGN_PRIOR)+"/reviewed-rotation"),OPERATOR,true,input.substring(0,input.length()-1)+",\"email\":\"duplicate@example.invalid\"}").andExpect(status().isBadRequest());
        req(post(path(B,FOREIGN_PRIOR)+"/reviewed-rotation"),OPERATOR,true,input.replace("PENDING","EXPIRED")).andExpect(status().isConflict());
        try(var db=owner()){execute(db,"update school_member_invite set expires_at=expires_at+interval '1 minute' where school_id=?",B);}
        req(post(path(B,FOREIGN_PRIOR)+"/reviewed-rotation"),OPERATOR,true,input).andExpect(status().isConflict());
        assertThat(audits(B,ACTION)).isZero();assertThat(pending(B)).isEqualTo(1);
        var expired=review(EXPIRED,PRIOR);assertThat(expired.path("state").asText()).isEqualTo("EXPIRED");
        req(post(path(EXPIRED,PRIOR)+"/reviewed-rotation"),OPERATOR,true,input(expired,OP)).andExpect(status().isCreated());
        assertThat(audits(EXPIRED,ACTION)).isEqualTo(1);assertThat(pending(EXPIRED)).isEqualTo(1);
    }
    @Test void concurrentExactAttemptsCannotInvalidateReplacement()throws Exception{
        String input=input(review(RACE,PRIOR),OP);
        try(var block=owner();var pool=Executors.newFixedThreadPool(2)){
            block.setAutoCommit(false);
            execute(block,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:platform-owner:"+RACE);
            var one=pool.submit(()->req(post(path(RACE,PRIOR)+"/reviewed-rotation"),OPERATOR,true,input).andReturn().getResponse().getStatus());
            var two=pool.submit(()->req(post(path(RACE,PRIOR)+"/reviewed-rotation"),OPERATOR,true,input).andReturn().getResponse().getStatus());
            try{await(block,"bootstrap_lock");}finally{block.rollback();}
            assertThat(List.of(one.get(15,TimeUnit.SECONDS),two.get(15,TimeUnit.SECONDS))).containsExactlyInAnyOrder(201,409);
        }
        assertThat(audits(RACE,ACTION)).isEqualTo(1);assertThat(pending(RACE)).isEqualTo(1);
    }
    @Test void lateClaimOrSchoolDeactivationCannotRotate()throws Exception{
        // Hold the exact invitation; then commit the same durable claimed
        // row plus protected owner assignment before the reviewed lock resumes.
        String input=input(review(CLAIM,PRIOR),OP);
        try(var blocker=owner();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            execute(blocker,"select id from school_member_invite where school_id=? and id=? for update",CLAIM,PRIOR);
            var waiting=pool.submit(()->req(post(path(CLAIM,PRIOR)+"/reviewed-rotation"),OPERATOR,true,input).andReturn().getResponse().getStatus());
            try{
                await(blocker,"for update of i");
                execute(blocker,"update school_member_invite set redeemed_at=now(),redeemed_subject=? where school_id=? and id=?",OWNER,CLAIM,PRIOR);
                execute(blocker,"insert into school_membership(school_id,subject) values (?,?)",CLAIM,OWNER);
                execute(blocker,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",CLAIM,OWNER,ROLE);
                blocker.commit();
            }finally{blocker.rollback();}
            assertThat(waiting.get(15,TimeUnit.SECONDS)).isEqualTo(409);
        }
        assertThat(audits(CLAIM,ACTION)).isZero();assertThat(pending(CLAIM)).isZero();assertThat(members(CLAIM)).isEqualTo(1);
        String inactive=input(review(INACTIVE,PRIOR),OP);
        try(var db=owner()){execute(db,"update school set active=false where id=?",INACTIVE);}
        req(post(path(INACTIVE,PRIOR)+"/reviewed-rotation"),OPERATOR,true,inactive).andExpect(status().isNotFound());
        assertThat(audits(INACTIVE,ACTION)).isZero();
    }
    @Test void partialAuditAndDestinationCollisionNeverRotateOrClaimRecordedReceipt()throws Exception{
        String input=input(review(COLLISION,PRIOR),OP);
        UUID marker=PlatformProvisioningService.rotationId("audit",OPERATOR,COLLISION,PRIOR,OP);
        UUID replacement=PlatformProvisioningService.rotationId("destination",OPERATOR,COLLISION,PRIOR,OP);
        try(var db=owner()){
            execute(db,"insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id) values (?,?,?,?,?,?)",
                marker,COLLISION,OPERATOR,ACTION,PRIOR,replacement);
        }
        req(post(path(COLLISION,PRIOR)+"/reviewed-rotation"),OPERATOR,true,input).andExpect(status().isConflict());
        req(get(path(COLLISION,PRIOR)+"/rotation-receipt/"+OP),OPERATOR,true,null).andExpect(status().isNotFound());
        UUID otherReplacement=PlatformProvisioningService.rotationId("destination",OPERATOR,COLLISION,PRIOR,OTHER_OP);
        try(var db=owner()){
            execute(db,"insert into school_member_invite(school_id,id,email,token_hash) values (?,?,?,?)",
                COLLISION,otherReplacement,OLD_EMAIL,sha(otherReplacement.toString()));
        }
        req(post(path(COLLISION,PRIOR)+"/reviewed-rotation"),OPERATOR,true,input(review(COLLISION,PRIOR),OTHER_OP)).andExpect(status().isConflict());
        assertThat(audits(COLLISION,ACTION)).isEqualTo(1);assertThat(pending(COLLISION)).isEqualTo(1);
    }

    @Test void actualExpiryCrossingAfterLockedObservationCannotInvalidateReviewedPendingCode()throws Exception{
        try(var db=owner()){
            execute(db,"update school_member_invite set expires_at=clock_timestamp()+interval '6 seconds' where school_id=? and id=?",EXPIRY_WAIT,PRIOR);
        }
        var review=review(EXPIRY_WAIT,PRIOR);
        assertThat(review.path("state").asText()).isEqualTo("PENDING");
        String input=input(review,OP);
        OffsetDateTime expires=OffsetDateTime.parse(review.path("expiresAt").asText());
        try(var blocker=owner();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            // The exact prior invite has already been locked, observed and
            // compared before the deterministic marker check reaches this lock.
            execute(blocker,"lock table audit_event in access exclusive mode");
            var waiting=pool.submit(()->req(post(path(EXPIRY_WAIT,PRIOR)+"/reviewed-rotation"),OPERATOR,true,input).andReturn().getResponse().getStatus());
            try{
                await(blocker,"select action from audit_event");
                long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(10);
                while(count(blocker,"select case when clock_timestamp()>=? then 1 else 0 end",expires)==0){
                    if(System.nanoTime()>=deadline)throw new AssertionError("Clock did not reach fixture expiration");
                    Thread.sleep(25);
                }
            }finally{blocker.rollback();}
            assertThat(waiting.get(15,TimeUnit.SECONDS)).isEqualTo(409);
        }
        assertThat(audits(EXPIRY_WAIT,ACTION)).isZero();assertThat(pending(EXPIRY_WAIT)).isEqualTo(1);
        assertThat(review(EXPIRY_WAIT,PRIOR).path("state").asText()).isEqualTo("EXPIRED");
    }

    @Test void lateAuditConflictRollsBackOldRevocationAndNewSecretIssuance()throws Exception{
        String input=input(review(LATE,PRIOR),OP);
        UUID marker=PlatformProvisioningService.rotationId("audit",OPERATOR,LATE,PRIOR,OP);
        UUID replacement=PlatformProvisioningService.rotationId("destination",OPERATOR,LATE,PRIOR,OP);
        try(var blocker=owner();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            execute(blocker,"insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id) values (?,?,?,?,?,?)",
                marker,LATE,OPERATOR,ACTION,PRIOR,replacement);
            var waiting=pool.submit(()->req(post(path(LATE,PRIOR)+"/reviewed-rotation"),OPERATOR,true,input).andReturn().getResponse().getStatus());
            try{await(blocker,"insert into audit_event");blocker.commit();}finally{blocker.rollback();}
            assertThat(waiting.get(15,TimeUnit.SECONDS)).isEqualTo(409);
        }
        assertThat(pending(LATE)).isEqualTo(1);assertThat(audits(LATE,"platform.owner-invite.issued")).isZero();
        try(var db=owner()){
            assertThat(count(db,"select count(*) from school_member_invite where school_id=? and id=? and revoked_at is null",LATE,PRIOR)).isEqualTo(1);
            assertThat(count(db,"select count(*) from school_member_invite where school_id=? and id=?",LATE,replacement)).isZero();
        }
        req(get(path(LATE,PRIOR)+"/rotation-receipt/"+OP),OPERATOR,true,null).andExpect(status().isNotFound());
    }

    private static String path(UUID school,UUID prior){return "/api/v1/platform/schools/"+school+"/owner-invites/"+prior;}
    private ResultActions req(MockHttpServletRequestBuilder request,String actor,boolean role,String body)throws Exception{
        if(body!=null)request.contentType(MediaType.APPLICATION_JSON).content(body);
        return mvc.perform(request.with(jwt().jwt(j->j.subject(actor).claim("realm_access",Map.of("roles",role?List.of("eduverse-platform-admin"):List.of())))));
    }
    private JsonNode review(UUID school,UUID prior)throws Exception{return body(req(get(path(school,prior)+"/rotation-review"),OPERATOR,true,null).andExpect(status().isOk()));}
    private JsonNode body(ResultActions result)throws Exception{return json.readTree(result.andReturn().getResponse().getContentAsString());}
    private String input(JsonNode review,UUID op)throws Exception{return json.writeValueAsString(json.createObjectNode().put("operationId",op.toString())
        .put("expectedExpiresAt",review.path("expiresAt").asText()).put("expectedState",review.path("state").asText()).put("email",NEW_EMAIL));}
    private static long pending(UUID school)throws Exception{try(var db=owner()){return count(db,"select count(*) from school_member_invite where school_id=? and bootstrap_owner_role_id is not null and revoked_at is null and redeemed_at is null",school);}}
    private static long members(UUID school)throws Exception{try(var db=owner()){return count(db,"select count(*) from school_membership where school_id=?",school);}}
    private static long audits(UUID school,String action)throws Exception{try(var db=owner()){return count(db,"select count(*) from audit_event where school_id=? and action=?",school,action);}}
    private static void await(Connection blocker,String query)throws Exception{
        long pid=count(blocker,"select pg_backend_pid()"),deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(blocker,"select count(*) from pg_stat_activity where ?=any(pg_blocking_pids(pid)) and query ilike ?",pid,"%"+query+"%")==0){
            if(System.nanoTime()>=deadline)throw new AssertionError("No expected wait: "+query);
            Thread.sleep(25);execute(blocker,"select pg_stat_clear_snapshot()");
        }
    }
    private static String sha(String text)throws Exception{return HexFormat.of().formatHex(java.security.MessageDigest.getInstance("SHA-256").digest(text.getBytes(java.nio.charset.StandardCharsets.UTF_8)));}
    private static Connection owner()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static long count(Connection db,String sql,Object...args)throws Exception{try(var p=db.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var rows=p.executeQuery()){rows.next();return rows.getLong(1);}}}
    private static void execute(Connection db,String sql,Object...args)throws Exception{try(var p=db.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}}
    private static UUID id(int n){return UUID.fromString("a132f07a-8f27-4018-8000-%012d".formatted(n));}
}
