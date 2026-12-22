package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.sql.Connection;
import java.sql.DriverManager;
import java.time.LocalDate;
import java.time.ZoneOffset;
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
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(ReviewedConferenceRescheduleTest.ClaimsOnly.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class ReviewedConferenceRescheduleTest{
    private static final UUID A=id(1),B=id(2),CONFLICT=id(3),RACE=id(4),WAIT=id(5),COLLISION=id(6),WAIT_TEACHER=id(18),PARTIAL=id(19),AUDIT_ONLY=id(20),
        YEAR=id(7),CLS=id(8),OTHER_CLASS=id(9),CHILD=id(10),SIBLING=id(11),PEER_CHILD=id(12),
        SOURCE=id(13),TARGET=id(14),ALTERNATIVE=id(15),OTHER_TEACHER_SLOT=id(16),OTHER_CLASS_SLOT=id(17);
    private static final String GUARDIAN="synthetic-reschedule-guardian",PEER="synthetic-reschedule-peer",
        TEACHER="synthetic-reschedule-teacher-private",OTHER_TEACHER="synthetic-reschedule-other-private";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture only");};}
    }
    @BeforeAll void seed()throws Exception{
        try(var db=owner()){
            db.setAutoCommit(false);
            LocalDate today=LocalDate.now(ZoneOffset.UTC);
            for(UUID school:List.of(A,B,CONFLICT,RACE,WAIT,COLLISION,WAIT_TEACHER,PARTIAL,AUDIT_ONLY)){
                execute(db,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic conference reschedule','#164E63','UTC','en-IN',false)",school,"synthetic-conference-reschedule-"+school.toString().substring(34));
                execute(db,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'conferences',true,1)",school);
                execute(db,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',?,?)",school,YEAR,today.minusDays(10),today.plusDays(50));
                execute(db,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A'),(?,?,?,'Synthetic other','B')",school,YEAR,CLS,school,YEAR,OTHER_CLASS);
                for(String subject:List.of(GUARDIAN,PEER,TEACHER,OTHER_TEACHER))
                    execute(db,"insert into school_membership(school_id,subject) values (?,?)",school,subject);
                for(UUID child:List.of(CHILD,SIBLING,PEER_CHILD)){
                    execute(db,"insert into student(school_id,id,student_number,display_name) values (?,?,?,'Synthetic learner')",school,child,"SYN-"+child.toString().substring(30));
                    execute(db,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,YEAR,child,child.equals(SIBLING)?OTHER_CLASS:CLS);
                    execute(db,"insert into guardian_relationship(school_id,student_id,subject) values (?,?,?)",school,child,child.equals(PEER_CHILD)?PEER:GUARDIAN);
                }
                execute(db,"insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values (?,?,?,?,false),(?,?,?,?,false),(?,?,?,?,false)",
                    school,YEAR,CLS,TEACHER,school,YEAR,OTHER_CLASS,TEACHER,school,YEAR,CLS,OTHER_TEACHER);
                LocalDate day=today.plusDays(2);
                slot(db,school,SOURCE,CLS,TEACHER,day,9);
                slot(db,school,TARGET,CLS,TEACHER,day,10);
                slot(db,school,ALTERNATIVE,CLS,TEACHER,day,11);
                slot(db,school,OTHER_TEACHER_SLOT,CLS,OTHER_TEACHER,day,12);
                slot(db,school,OTHER_CLASS_SLOT,OTHER_CLASS,TEACHER,day,13);
            }
            db.commit();
        }
    }
    @Test void atomicMoveAndHistoricalReceiptDoNotRebookAfterExplicitCancellation()throws Exception{
        UUID original=book(A,CHILD,SOURCE,GUARDIAN);
        var review=review(A,CHILD,original,TARGET,GUARDIAN).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.source.localStart").value("09:00"))
            .andExpect(jsonPath("$.target.localStart").value("10:00")).andReturn().getResponse().getContentAsString();
        assertThat(review).doesNotContain(TEACHER,"guardianSubject","studentId");
        String input=body(json.readTree(review));
        var first=move(A,CHILD,original,TARGET,GUARDIAN,input).andExpect(status().isCreated())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.destinationCancelled").value(false))
            .andReturn().getResponse().getContentAsString();
        var receipt=json.readTree(first);UUID dest=UUID.fromString(receipt.path("destinationBookingId").asText());
        assertThat(dest).isNotEqualTo(original);
        assertThat(json.readTree(move(A,CHILD,original,TARGET,GUARDIAN,input).andExpect(status().isOk())
            .andReturn().getResponse().getContentAsString())).isEqualTo(receipt);
        review(A,CHILD,original,TARGET,GUARDIAN).andExpect(status().isOk())
            .andExpect(jsonPath("$.recordedReceipt.destinationBookingId").value(dest.toString()));
        assertFacts(A,original,0,1,2,1,1);
        mvc.perform(put(base(A,CHILD)+"/reservations/"+dest+"/cancel").with(auth(GUARDIAN))).andExpect(status().isOk());
        move(A,CHILD,original,TARGET,GUARDIAN,input).andExpect(status().isOk()).andExpect(jsonPath("$.destinationCancelled").value(true));
        assertFacts(A,original,0,0,2,2,1);
        review(A,SIBLING,original,TARGET,GUARDIAN).andExpect(status().isNotFound());
        review(A,CHILD,original,TARGET,PEER).andExpect(status().isNotFound());
        review(B,CHILD,original,TARGET,GUARDIAN).andExpect(status().isNotFound());
        try(var db=owner()){
            execute(db,"update school_membership set active=false where school_id=? and subject=?",A,GUARDIAN);
            try{move(A,CHILD,original,TARGET,GUARDIAN,input).andExpect(status().isNotFound());}
            finally{execute(db,"update school_membership set active=true where school_id=? and subject=?",A,GUARDIAN);}
        }
    }
    @Test void wrongScopeStaleReviewAndOccupiedTargetLeaveSourceAndPeerUntouched()throws Exception{
        UUID original=book(CONFLICT,CHILD,SOURCE,GUARDIAN);
        review(CONFLICT,CHILD,original,OTHER_TEACHER_SLOT,GUARDIAN).andExpect(status().isNotFound());
        review(CONFLICT,CHILD,original,OTHER_CLASS_SLOT,GUARDIAN).andExpect(status().isNotFound());
        review(CONFLICT,CHILD,original,SOURCE,GUARDIAN).andExpect(status().isNotFound());
        String input=body(json.readTree(review(CONFLICT,CHILD,original,TARGET,GUARDIAN).andExpect(status().isOk())
            .andReturn().getResponse().getContentAsString()));
        for(String malformed:List.of("{}","{\"expectedFingerprint\":\""+ "A".repeat(64)+"\"}",input+" {}",input.replace("expectedFingerprint","extra"),
            input.replace("{","{\"expectedFingerprint\":\""+"a".repeat(64)+"\",")))
            move(CONFLICT,CHILD,original,TARGET,GUARDIAN,malformed).andExpect(status().isBadRequest());
        mvc.perform(post(path(CONFLICT,CHILD,original,TARGET)).param("unreviewed","1").with(auth(GUARDIAN))
            .contentType(MediaType.APPLICATION_JSON).content(input)).andExpect(status().isBadRequest());
        mvc.perform(post(path(CONFLICT,CHILD,original,TARGET)).queryParam("unreviewed","1").with(auth(GUARDIAN))
            .contentType(MediaType.APPLICATION_JSON).content(input)).andExpect(status().isBadRequest());
        mvc.perform(get(path(CONFLICT,CHILD,original,TARGET)).param("unreviewed","1").with(auth(GUARDIAN))).andExpect(status().isBadRequest());
        mvc.perform(get(path(CONFLICT,CHILD,original,TARGET)+"?unreviewed=1").with(auth(GUARDIAN))).andExpect(status().isBadRequest());
        move(CONFLICT,CHILD,original,ALTERNATIVE,GUARDIAN,input).andExpect(status().isConflict());
        UUID peer=book(CONFLICT,PEER_CHILD,TARGET,PEER);
        move(CONFLICT,CHILD,original,TARGET,GUARDIAN,input).andExpect(status().isConflict());
        assertFacts(CONFLICT,original,1,1,1,0,0);
        try(var db=owner()){assertThat(count(db,"select count(*) from school_conference_booking where school_id=? and id=? and cancelled_at is null",CONFLICT,peer)).isEqualTo(1);}
    }
    @Test void exactDestinationCollisionIsNotHistoricalRecovery()throws Exception{
        UUID original=book(COLLISION,CHILD,SOURCE,GUARDIAN);
        var r=json.readTree(review(COLLISION,CHILD,original,TARGET,GUARDIAN).andExpect(status().isOk())
            .andReturn().getResponse().getContentAsString());
        UUID deterministic=destination(r.path("fingerprint").asText());
        try(var db=owner()){
            execute(db,"insert into school_conference_booking(school_id,id,slot_id,student_id,guardian_subject) values (?,?,?,?,?)",
                COLLISION,deterministic,ALTERNATIVE,PEER_CHILD,PEER);
        }
        move(COLLISION,CHILD,original,TARGET,GUARDIAN,body(r)).andExpect(status().isConflict());
        assertFacts(COLLISION,original,1,1,1,0,0);
    }
    @Test void matchingDestinationWithoutLinkageAuditOrAuditWithoutDestinationIsNeverAReceipt()throws Exception{
        UUID original=book(PARTIAL,CHILD,SOURCE,GUARDIAN);
        var r=json.readTree(review(PARTIAL,CHILD,original,TARGET,GUARDIAN).andExpect(status().isOk())
            .andReturn().getResponse().getContentAsString());
        UUID deterministic=destination(r.path("fingerprint").asText());
        mvc.perform(put(base(PARTIAL,CHILD)+"/reservations/"+original+"/cancel").with(auth(GUARDIAN))).andExpect(status().isOk());
        try(var db=owner()){
            execute(db,"insert into school_conference_booking(school_id,id,slot_id,student_id,guardian_subject) values (?,?,?,?,?)",
                PARTIAL,deterministic,TARGET,CHILD,GUARDIAN);
        }
        review(PARTIAL,CHILD,original,TARGET,GUARDIAN).andExpect(status().isConflict());
        move(PARTIAL,CHILD,original,TARGET,GUARDIAN,body(r)).andExpect(status().isConflict());
        assertFacts(PARTIAL,original,0,1,1,1,0);
        UUID other=book(AUDIT_ONLY,CHILD,SOURCE,GUARDIAN);
        var auditReview=json.readTree(review(AUDIT_ONLY,CHILD,other,TARGET,GUARDIAN).andExpect(status().isOk())
            .andReturn().getResponse().getContentAsString());
        String fp=auditReview.path("fingerprint").asText();
        try(var db=owner()){
            execute(db,"insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id) values (?,?,?,'conferences.reservation.rescheduled',?,?)",
                deterministic("eduverse-conference-rescheduled-audit-id-v1:",fp),AUDIT_ONLY,GUARDIAN,destination(fp),other);
        }
        move(AUDIT_ONLY,CHILD,other,TARGET,GUARDIAN,body(auditReview)).andExpect(status().isConflict());
        assertFacts(AUDIT_ONLY,other,1,1,1,0,1);
    }
    @Test void twoConcurrentExactMoveRequestsRecordOneReplacement()throws Exception{
        UUID original=book(RACE,CHILD,SOURCE,GUARDIAN);
        String input=body(json.readTree(review(RACE,CHILD,original,TARGET,GUARDIAN).andExpect(status().isOk())
            .andReturn().getResponse().getContentAsString()));
        try(var blocker=owner();var pool=Executors.newFixedThreadPool(2)){
            blocker.setAutoCommit(false);
            execute(blocker,"select id from school_conference_slot where school_id=? and id=? for update",RACE,TARGET);
            var a=pool.submit(()->move(RACE,CHILD,original,TARGET,GUARDIAN,input).andReturn().getResponse());
            var b=pool.submit(()->move(RACE,CHILD,original,TARGET,GUARDIAN,input).andReturn().getResponse());
            try{await(blocker,"school_conference_slot");}finally{blocker.rollback();}
            var first=a.get(15,TimeUnit.SECONDS);var second=b.get(15,TimeUnit.SECONDS);
            assertThat(List.of(first.getStatus(),second.getStatus())).containsExactlyInAnyOrder(201,200);
            assertThat(json.readTree(first.getContentAsString())).isEqualTo(json.readTree(second.getContentAsString()));
        }
        assertFacts(RACE,original,0,1,2,1,1);
    }
    @Test void lateNativeDestinationFkWaitLosesGuardianOrFacilitatorMembershipAndRollsBackOriginalCancellation()throws Exception{
        for(UUID school:List.of(WAIT,WAIT_TEACHER)){
            String revoked=school.equals(WAIT)?GUARDIAN:TEACHER;
            UUID original=book(school,CHILD,SOURCE,GUARDIAN);
            String input=body(json.readTree(review(school,CHILD,original,TARGET,GUARDIAN).andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString()));
            try(var blocker=owner();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);
                execute(blocker,"select id from student where school_id=? and id=? for update",school,CHILD);
                var pending=pool.submit(()->move(school,CHILD,original,TARGET,GUARDIAN,input).andReturn().getResponse());
                boolean deactivated=false;
                try{
                    await(blocker,"insert into school_conference_booking");
                    try(var other=owner()){
                        execute(other,"update school_membership set active=false where school_id=? and subject=?",school,revoked);
                        deactivated=true;
                    }
                    blocker.rollback();
                    assertThat(pending.get(15,TimeUnit.SECONDS).getStatus()).isEqualTo(school.equals(WAIT)?404:409);
                    assertFacts(school,original,1,1,1,0,0);
                    try(var db=owner()){
                        assertThat(count(db,"select revision from school_conference_slot where school_id=? and id=?",school,SOURCE)).isEqualTo(1);
                        assertThat(count(db,"select revision from school_conference_slot where school_id=? and id=?",school,TARGET)).isZero();
                        assertThat(count(db,"select count(*) from school_conference_booking where school_id=? and slot_id=?",school,TARGET)).isZero();
                    }
                }finally{
                    blocker.rollback();
                    if(deactivated)try(var other=owner()){execute(other,"update school_membership set active=true where school_id=? and subject=?",school,revoked);}
                }
            }
        }
    }
    private void assertFacts(UUID school,UUID original,int oldActive,int allActive,int created,int cancelled,int moved)throws Exception{
        try(var db=owner()){
            assertThat(count(db,"select count(*) from school_conference_booking where school_id=? and id=? and cancelled_at is null",school,original)).isEqualTo(oldActive);
            assertThat(count(db,"select count(*) from school_conference_booking where school_id=? and guardian_subject=? and cancelled_at is null",school,GUARDIAN)).isEqualTo(allActive);
            assertThat(count(db,"select count(*) from audit_event where school_id=? and actor_subject=? and action='conferences.reservation.created'",school,GUARDIAN)).isEqualTo(created);
            assertThat(count(db,"select count(*) from audit_event where school_id=? and actor_subject=? and action='conferences.reservation.cancelled'",school,GUARDIAN)).isEqualTo(cancelled);
            assertThat(count(db,"select count(*) from audit_event where school_id=? and actor_subject=? and action='conferences.reservation.rescheduled'",school,GUARDIAN)).isEqualTo(moved);
        }
    }
    private UUID book(UUID school,UUID child,UUID slot,String actor)throws Exception{
        return UUID.fromString(json.readTree(mvc.perform(post(base(school,child)+"/slots/"+slot+"/reservation").with(auth(actor)))
            .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString()).path("id").asText());
    }
    private ResultActions review(UUID school,UUID child,UUID original,UUID target,String actor)throws Exception{
        return mvc.perform(get(path(school,child,original,target)).with(auth(actor)));
    }
    private ResultActions move(UUID school,UUID child,UUID original,UUID target,String actor,String body)throws Exception{
        return mvc.perform(post(path(school,child,original,target)).with(auth(actor)).contentType(MediaType.APPLICATION_JSON).content(body));
    }
    private static String body(JsonNode review){return "{\"expectedFingerprint\":\""+review.path("fingerprint").asText()+"\"}";}
    private static String base(UUID school,UUID child){return "/api/v1/schools/"+school+"/my-conferences/children/"+child;}
    private static String path(UUID school,UUID child,UUID original,UUID target){return base(school,child)+"/reservations/"+original+"/reschedule/"+target;}
    private static org.springframework.test.web.servlet.request.RequestPostProcessor auth(String actor){return jwt().jwt(j->j.subject(actor));}
    private static void slot(Connection db,UUID school,UUID id,UUID cls,String facilitator,LocalDate day,int hour)throws Exception{
        var start=day.atTime(hour,0).atOffset(ZoneOffset.UTC);
        execute(db,"insert into school_conference_slot(school_id,year_id,class_id,id,facilitator_subject,facilitator_label,label,timezone,service_on,starts_at,ends_at) values (?,?,?,?,?,'Synthetic teacher','Synthetic meeting','UTC',?,?,?)",
            school,YEAR,cls,id,facilitator,day,start,start.plusMinutes(20));
    }
    private static UUID destination(String fp)throws Exception{return deterministic("eduverse-conference-rescheduled-id-v1:",fp);}
    private static UUID deterministic(String namespace,String fp)throws Exception{
        byte[] d=MessageDigest.getInstance("SHA-256").digest((namespace+fp).getBytes(StandardCharsets.US_ASCII));
        d[6]=(byte)((d[6]&15)|128);d[8]=(byte)((d[8]&63)|128);
        var b=ByteBuffer.wrap(d);return new UUID(b.getLong(),b.getLong());
    }
    private static void await(Connection blocker,String query)throws Exception{
        long pid=count(blocker,"select pg_backend_pid()"),deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(blocker,"select count(*) from pg_stat_activity where ?=any(pg_blocking_pids(pid)) and query ilike ?",pid,"%"+query+"%")==0){
            if(System.nanoTime()>=deadline)throw new AssertionError("No expected wait: "+query);
            Thread.sleep(25);execute(blocker,"select pg_stat_clear_snapshot()");
        }
    }
    private static Connection owner()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static long count(Connection db,String sql,Object...args)throws Exception{
        try(var p=db.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var rows=p.executeQuery()){rows.next();return rows.getLong(1);}}
    }
    private static void execute(Connection db,String sql,Object...args)throws Exception{
        try(var p=db.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static UUID id(int n){return UUID.fromString("a132f04d-8f27-4018-8000-%012d".formatted(n));}
}
