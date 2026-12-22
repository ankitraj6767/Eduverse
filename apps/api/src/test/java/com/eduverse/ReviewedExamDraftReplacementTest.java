package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.time.LocalDate;
import java.util.List;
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

@SpringBootTest(properties="eduverse.exams.reviewed-draft-replacement-enabled=true")
@AutoConfigureMockMvc
@Import(ReviewedExamDraftReplacementTest.ClaimsOnly.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class ReviewedExamDraftReplacementTest{
    private static final UUID A=id(1),B=id(2),RACE=id(3),POLICY=id(4),LATE=id(5),PARTIAL=id(6),PUBLISHED=id(7),
        YEAR=id(8),TERM=id(9),CLASS=id(10),SUBJECT=id(11),ORIGINAL=id(12),OTHER=id(13),ROLE=id(14),READ_ROLE=id(15),CLOSURE=id(16);
    private static final String ADMIN="synthetic-exam-draft-manager",PEER="synthetic-exam-draft-peer",READER="synthetic-exam-draft-reader";
    private LocalDate today;
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture only");};}
    }
    @BeforeAll void seed()throws Exception{
        try(var db=owner()){
            db.setAutoCommit(false);
            try(var stmt=db.prepareStatement("select (clock_timestamp() at time zone 'UTC')::date");var rows=stmt.executeQuery()){
                rows.next();today=rows.getObject(1,LocalDate.class);
            }
            for(UUID school:List.of(A,B,RACE,POLICY,LATE,PARTIAL,PUBLISHED)){
                execute(db,"insert into school(id,slug,display_name,brand_color,timezone,locale) values (?,?,'Synthetic exam draft','#164E63','UTC','en-IN')",
                    school,"synthetic-exam-replacement-"+school.toString().substring(34));
                execute(db,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'exams',true,1),(?,'calendar',true,1)",school,school);
                execute(db,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',?,?)",school,YEAR,today.minusDays(2),today.plusDays(40));
                execute(db,"insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values (?,?,?,'Synthetic term',?,?)",school,YEAR,TERM,today.minusDays(2),today.plusDays(40));
                execute(db,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A')",school,YEAR,CLASS);
                execute(db,"insert into academic_subject(school_id,year_id,id,code,label) values (?,?,?,'SYN','Synthetic subject')",school,YEAR,SUBJECT);
                String actor=school.equals(B)?PEER:ADMIN;
                execute(db,"insert into school_membership(school_id,subject) values (?,?),(?,?)",school,actor,school,READER);
                execute(db,"insert into school_role(school_id,id,label) values (?,?,'Synthetic exam manage'),(?,?,'Synthetic exam read')",school,ROLE,school,READ_ROLE);
                execute(db,"insert into membership_role values (?,?,?),(?,?,?)",school,actor,ROLE,school,READER,READ_ROLE);
                execute(db,"insert into role_permission values (?,?,'exams.manage'),(?,?,'exams.read'),(?,?,'exams.read')",
                    school,ROLE,school,ROLE,school,READ_ROLE);
                exam(db,school,ORIGINAL,today.plusDays(3),540,600,school.equals(PUBLISHED)?"PUBLISHED":"DRAFT",school.equals(PUBLISHED)?1:0);
                exam(db,school,OTHER,today.plusDays(5),540,600,"PUBLISHED",1);
            }
            execute(db,"insert into school_calendar_event(school_id,year_id,class_id,id,title,event_kind,starts_on,ends_on,state,revision) values (?,?,?,?,'Synthetic closure','CLOSURE',?,?,'PUBLISHED',1)",
                B,YEAR,CLASS,CLOSURE,today.plusDays(6),today.plusDays(6));
            db.commit();
        }
    }
    @Test void exactFutureDraftReplacementKeepsOriginalAndOtherExamAndHistoricalReceiptAfterPublication()throws Exception{
        var review=review(A,ADMIN,today.plusDays(3),"09:15","10:15");
        String wire=input(review);
        assertThat(review.path("schoolId").asText()).isEqualTo(A.toString());
        // The peer school deliberately reuses ORIGINAL UUID, but the
        // reviewed actor and school proof cannot be transferred to it.
        req(post(path(B)+"/reviewed-replacement"),PEER,wire).andExpect(status().isConflict());
        unchanged(B);
        // A review cannot survive mutable school zone changes.
        try(var db=owner()){execute(db,"update school set timezone='Asia/Kolkata' where id=?",A);}
        req(post(path(A)+"/reviewed-replacement"),ADMIN,wire).andExpect(status().isConflict());
        try(var db=owner()){execute(db,"update school set timezone='UTC' where id=?",A);}
        var receipt=body(req(post(path(A)+"/reviewed-replacement"),ADMIN,wire).andExpect(status().isCreated())
            .andExpect(header().string("Cache-Control","no-store")));
        assertThat(receipt.path("schoolId").asText()).isEqualTo(A.toString());
        UUID replacement=UUID.fromString(receipt.path("replacementId").asText());
        assertThat(replacement).isNotEqualTo(ORIGINAL);
        assertThat(receipt.path("scope").path("room").asText()).isEqualTo("Room A");
        assertThat(receipt.path("target").path("startsAt").asText()).isEqualTo("09:15");
        assertOriginal(A,"CANCELLED",1);assertOther(A);assertThat(rows(A)).isEqualTo(3);
        try(var db=owner()){
            assertThat(count(db,"select count(*) from exam_session where school_id=? and id=? and state='DRAFT' and revision=0 and starts_minute=555 and ends_minute=615",A,replacement)).isEqualTo(1);
            assertThat(count(db,"select count(*) from exam_mark_policy where school_id=?",A)).isZero();
        }
        assertThat(body(req(post(path(A)+"/reviewed-replacement"),ADMIN,wire).andExpect(status().isOk()))).isEqualTo(receipt);
        assertThat(body(receipt(A,ADMIN,review).andExpect(status().isOk()))).isEqualTo(receipt);
        req(put(base(A)+"/"+replacement+"/state"),ADMIN,"{\"state\":\"PUBLISHED\",\"expectedRevision\":0}").andExpect(status().isOk());
        try(var db=owner()){execute(db,"update school set timezone='Asia/Kolkata' where id=?",A);}
        assertThat(body(receipt(A,ADMIN,review).andExpect(status().isOk()))).isEqualTo(receipt);
        assertThat(body(req(post(path(A)+"/reviewed-replacement"),ADMIN,wire).andExpect(status().isOk()))).isEqualTo(receipt);
        assertThat(audits(A,"exams.session.created")).isEqualTo(1);assertThat(audits(A,"exams.session.cancelled")).isEqualTo(1);
    }
    @Test void strictScopeFutureUnpublishedAndNativeOverlapClosureValidationNeverMutate()throws Exception{
        String proposal=proposal(today.plusDays(4),"11:00","12:00");
        req(post(path(B)+"/replacement-review"),ADMIN,proposal).andExpect(status().isForbidden());
        req(post(path(B)+"/replacement-review"),READER,proposal).andExpect(status().isForbidden());
        req(post(path(PUBLISHED)+"/replacement-review"),ADMIN,proposal).andExpect(status().isConflict());
        req(post(path(B)+"/replacement-review"),PEER,proposal(today,"11:00","12:00")).andExpect(status().isConflict());
        req(post(path(B)+"/replacement-review"),PEER,proposal(today.plusDays(3),"09:00","10:00")).andExpect(status().isConflict());
        req(post(path(B)+"/replacement-review"),PEER,proposal(today.plusDays(5),"09:30","10:30")).andExpect(status().isConflict());
        req(post(path(B)+"/replacement-review"),PEER,proposal(today.plusDays(6),"11:00","12:00")).andExpect(status().isLocked());
        req(post(path(B)+"/replacement-review"),PEER,proposal(today.plusDays(41),"11:00","12:00")).andExpect(status().isBadRequest());
        var r=review(B,PEER,today.plusDays(4),"11:00","12:00");
        assertThat(r.path("schoolId").asText()).isEqualTo(B.toString());String wire=input(r);
        req(post(path(B)+"/reviewed-replacement?unknown=1"),PEER,wire).andExpect(status().isBadRequest());
        req(post(path(B)+"/reviewed-replacement").param("unknown","1"),PEER,wire).andExpect(status().isBadRequest());
        req(post(path(B)+"/reviewed-replacement"),PEER,wire.substring(0,wire.length()-1)+",\"targetDay\":\""+today.plusDays(4)+"\"}").andExpect(status().isBadRequest());
        req(post(path(B)+"/reviewed-replacement"),PEER,wire.replace("11:00","11:30")).andExpect(status().isConflict());
        receipt(B,PEER,r).andExpect(status().isNotFound());
        unchanged(B);
    }
    @Test void concurrentExactReviewedReplacementCommitsOneDraftAndOneHistoricalReplay()throws Exception{
        String wire=input(review(RACE,ADMIN,today.plusDays(4),"11:00","12:00"));
        try(var blocker=owner();var pool=Executors.newFixedThreadPool(2)){
            blocker.setAutoCommit(false);execute(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:exam-draft-replacement:"+RACE+":"+ORIGINAL);
            var one=pool.submit(()->req(post(path(RACE)+"/reviewed-replacement"),ADMIN,wire).andReturn().getResponse().getStatus());
            var two=pool.submit(()->req(post(path(RACE)+"/reviewed-replacement"),ADMIN,wire).andReturn().getResponse().getStatus());
            try{await(blocker,"exam_replacement_lock");}finally{blocker.rollback();}
            assertThat(List.of(one.get(15,TimeUnit.SECONDS),two.get(15,TimeUnit.SECONDS))).containsExactlyInAnyOrder(201,200);
        }
        assertOriginal(RACE,"CANCELLED",1);assertOther(RACE);assertThat(rows(RACE)).isEqualTo(3);
        assertThat(audits(RACE,"exams.session.created")).isEqualTo(1);assertThat(audits(RACE,"exams.session.cancelled")).isEqualTo(1);
    }
    @Test void actualOriginalRowWaitAndNewMarkPolicyBlockReplacementWithoutChangingOldDraft()throws Exception{
        String wire=input(review(POLICY,ADMIN,today.plusDays(4),"11:00","12:00"));
        try(var blocker=owner();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);execute(blocker,"select id from exam_session where school_id=? and id=? for update",POLICY,ORIGINAL);
            var waiting=pool.submit(()->req(post(path(POLICY)+"/reviewed-replacement"),ADMIN,wire).andReturn().getResponse().getStatus());
            try{
                await(blocker,"select id from exam_session");
                execute(blocker,"insert into exam_mark_policy(school_id,exam_id,maximum_points) values (?,?,100)",POLICY,ORIGINAL);
                blocker.commit();
            }finally{blocker.rollback();}
            assertThat(waiting.get(15,TimeUnit.SECONDS)).isEqualTo(409);
        }
        unchanged(POLICY);
        req(post(path(POLICY)+"/replacement-review"),ADMIN,proposal(today.plusDays(4),"11:00","12:00")).andExpect(status().isConflict());
    }
    @Test void actualLateCreationAuditWaitRevocationRollsBackOriginalCancellationAndNewDraft()throws Exception{
        var r=review(LATE,ADMIN,today.plusDays(4),"11:00","12:00");String wire=input(r);
        UUID op=UUID.fromString(r.path("operationId").asText()),dest=ReviewedExamDraftReplacementService.derived("destination",ADMIN,LATE,ORIGINAL,op),
            marker=ReviewedExamDraftReplacementService.derived("creation",ADMIN,LATE,ORIGINAL,op);
        try(var blocker=owner();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            execute(blocker,"insert into audit_event(id,school_id,actor_subject,action,resource_id) values (?,?,?,'exams.session.created',?)",marker,LATE,ADMIN,dest);
            var waiting=pool.submit(()->req(post(path(LATE)+"/reviewed-replacement"),ADMIN,wire).andReturn().getResponse().getStatus());
            try{
                await(blocker,"insert into audit_event");
                try(var other=owner()){execute(other,"delete from role_permission where school_id=? and role_id=? and permission='exams.manage'",LATE,ROLE);}
            }finally{blocker.rollback();}
            assertThat(waiting.get(15,TimeUnit.SECONDS)).isEqualTo(403);
        }
        unchanged(LATE);
    }
    @Test void partialMarkerCannotPretendAReplacementOccurred()throws Exception{
        var r=review(PARTIAL,ADMIN,today.plusDays(4),"11:00","12:00");
        UUID op=UUID.fromString(r.path("operationId").asText()),marker=ReviewedExamDraftReplacementService.derived("cancellation",ADMIN,PARTIAL,ORIGINAL,op);
        try(var db=owner()){execute(db,"insert into audit_event(id,school_id,actor_subject,action,resource_id) values (?,?,?,'exams.session.cancelled',?)",marker,PARTIAL,ADMIN,ORIGINAL);}
        req(post(path(PARTIAL)+"/reviewed-replacement"),ADMIN,input(r)).andExpect(status().isConflict());
        receipt(PARTIAL,ADMIN,r).andExpect(status().isConflict());
        assertOriginal(PARTIAL,"DRAFT",0);assertOther(PARTIAL);assertThat(rows(PARTIAL)).isEqualTo(2);
    }
    private static String base(UUID school){return "/api/v1/schools/"+school+"/exam-sessions";}
    private static String path(UUID school){return base(school)+"/"+ORIGINAL;}
    private ResultActions req(MockHttpServletRequestBuilder request,String actor,String body)throws Exception{
        if(body!=null)request.contentType(MediaType.APPLICATION_JSON).content(body);
        return mvc.perform(request.with(jwt().jwt(j->j.subject(actor))));
    }
    private JsonNode body(ResultActions r)throws Exception{return json.readTree(r.andReturn().getResponse().getContentAsString());}
    private String proposal(LocalDate day,String start,String end)throws Exception{
        return json.writeValueAsString(json.createObjectNode().put("targetDay",day.toString()).put("startsAt",start).put("endsAt",end));}
    private JsonNode review(UUID school,String actor,LocalDate day,String start,String end)throws Exception{
        return body(req(post(path(school)+"/replacement-review"),actor,proposal(day,start,end)).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")));
    }
    private String input(JsonNode r)throws Exception{
        var target=r.path("target");
        return json.writeValueAsString(json.createObjectNode().put("targetDay",target.path("examOn").asText()).put("startsAt",target.path("startsAt").asText())
            .put("endsAt",target.path("endsAt").asText()).put("reviewedTimezone",r.path("reviewedTimezone").asText())
            .put("reviewedSchoolDay",r.path("reviewedSchoolDay").asText()).put("expectedFingerprint",r.path("fingerprint").asText())
            .put("operationId",r.path("operationId").asText()));
    }
    private ResultActions receipt(UUID school,String actor,JsonNode r)throws Exception{
        var t=r.path("target");return req(get(path(school)+"/replacement-receipt/"+r.path("operationId").asText())
            .param("targetDay",t.path("examOn").asText()).param("startsAt",t.path("startsAt").asText()).param("endsAt",t.path("endsAt").asText())
            .param("reviewedTimezone",r.path("reviewedTimezone").asText()).param("reviewedSchoolDay",r.path("reviewedSchoolDay").asText())
            .param("expectedFingerprint",r.path("fingerprint").asText()),actor,null);
    }
    private static void exam(Connection db,UUID school,UUID exam,LocalDate day,int start,int end,String state,long revision)throws Exception{
        execute(db,"insert into exam_session(school_id,year_id,term_id,class_id,subject_id,id,title,exam_on,starts_minute,ends_minute,room,room_key,state,revision) values (?,?,?,?,?,?,'Synthetic exam',?,?,?,'Room A','room a',?,?)",
            school,YEAR,TERM,CLASS,SUBJECT,exam,day,start,end,state,revision);
    }
    private static void unchanged(UUID school)throws Exception{
        assertOriginal(school,"DRAFT",0);assertOther(school);assertThat(rows(school)).isEqualTo(2);
        assertThat(audits(school,"exams.session.created")).isZero();assertThat(audits(school,"exams.session.cancelled")).isZero();
    }
    private static void assertOriginal(UUID school,String state,long revision)throws Exception{
        try(var db=owner()){assertThat(count(db,"select count(*) from exam_session where school_id=? and id=? and state=? and revision=? and starts_minute=540 and ends_minute=600",school,ORIGINAL,state,revision)).isEqualTo(1);}
    }
    private static void assertOther(UUID school)throws Exception{
        try(var db=owner()){assertThat(count(db,"select count(*) from exam_session where school_id=? and id=? and state='PUBLISHED' and revision=1",school,OTHER)).isEqualTo(1);}
    }
    private static long rows(UUID school)throws Exception{try(var db=owner()){return count(db,"select count(*) from exam_session where school_id=?",school);}}
    private static long audits(UUID school,String action)throws Exception{try(var db=owner()){return count(db,"select count(*) from audit_event where school_id=? and action=?",school,action);}}
    private static void await(Connection blocker,String query)throws Exception{
        long pid=count(blocker,"select pg_backend_pid()"),deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(blocker,"select count(*) from pg_stat_activity where ?=any(pg_blocking_pids(pid)) and query ilike ?",pid,"%"+query+"%")==0){
            if(System.nanoTime()>=deadline)throw new AssertionError("No expected wait: "+query);
            Thread.sleep(25);execute(blocker,"select pg_stat_clear_snapshot()");
        }
    }
    private static Connection owner()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static long count(Connection db,String sql,Object...args)throws Exception{try(var p=db.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var rows=p.executeQuery()){rows.next();return rows.getLong(1);}}}
    private static void execute(Connection db,String sql,Object...args)throws Exception{try(var p=db.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}}
    private static UUID id(int n){return UUID.fromString("a132f0be-8f27-4018-8000-%012d".formatted(n));}
}

@SpringBootTest
@AutoConfigureMockMvc
@Import(ReviewedExamDraftReplacementTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class ReviewedExamDraftReplacementDefaultOffTest{
    @Autowired MockMvc mvc;
    @Test void reviewedRoutesAreAbsentUnlessExplicitlyEnabled()throws Exception{
        String path="/api/v1/schools/a132f0be-8f27-4018-8000-000000000901/exam-sessions/a132f0be-8f27-4018-8000-000000000902";
        String actor="synthetic-exam-disabled";
        mvc.perform(post(path+"/replacement-review").with(jwt().jwt(j->j.subject(actor))).contentType(MediaType.APPLICATION_JSON)
            .content("{\"targetDay\":\"2099-01-01\",\"startsAt\":\"09:00\",\"endsAt\":\"10:00\"}")).andExpect(status().isNotFound());
        String op="a132f0be-8f27-4018-8000-000000000903",fp="a".repeat(64);
        mvc.perform(post(path+"/reviewed-replacement").with(jwt().jwt(j->j.subject(actor))).contentType(MediaType.APPLICATION_JSON)
            .content("{\"targetDay\":\"2099-01-01\",\"startsAt\":\"09:00\",\"endsAt\":\"10:00\",\"reviewedTimezone\":\"UTC\",\"reviewedSchoolDay\":\"2098-12-31\",\"expectedFingerprint\":\""+fp+"\",\"operationId\":\""+op+"\"}"))
            .andExpect(status().isNotFound());
        mvc.perform(get(path+"/replacement-receipt/"+op).with(jwt().jwt(j->j.subject(actor)))
            .param("targetDay","2099-01-01").param("startsAt","09:00").param("endsAt","10:00")
            .param("reviewedTimezone","UTC").param("reviewedSchoolDay","2098-12-31").param("expectedFingerprint",fp))
            .andExpect(status().isNotFound());
    }
}
