package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.autoconfigure.web.servlet.MockMvcPrint;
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
@AutoConfigureMockMvc(print=MockMvcPrint.NONE,printOnlyOnFailure=false)
@Import(ReviewedManualTimetablePlacementTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class ReviewedManualTimetablePlacementTest {
    static final UUID YEAR=id(1),CLASS=id(2),TERM=id(3),SUBJECT=id(4);
    static final String MANAGER="synthetic-reviewed-manual-manager",OTHER="synthetic-reviewed-manual-other",
        PEER="synthetic-reviewed-manual-peer",TEACHER="synthetic-reviewed-manual-teacher-secret",READER="synthetic-reviewed-manual-reader";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic timetable identities");};}}
    record Fixture(UUID school,UUID role,String manager){
        ManualTimetableScope scope(){return new ManualTimetableScope(school,YEAR,CLASS,TERM);}
        String base(){return "/api/v1/schools/"+school+"/academic-years/"+YEAR+"/classes/"+CLASS+"/terms/"+TERM+"/timetable";}
        String path(){return base()+"/reviewed-placement";}
    }

    @Test void exactReviewedOperationHasOneCanonicalAuditAndHistoricalRecoveryWithoutTeacherDisclosure()throws Exception{
        var f=fixture(MANAGER);var peer=fixture(PEER);var before=stored(f);var peerBefore=stored(peer);
        String input=proposal(1,"08:00","09:00",TEACHER," Room A ");
        var review=review(f,input,MANAGER);
        assertThat(review.path("observation").asText()).isEqualTo("NO_RECORDED_CLASH");
        assertThat(review.path("room").asText()).isEqualTo("Room A");
        assertThat(review.path("teacherSelected").booleanValue()).isTrue();
        assertThat(review.toString()).doesNotContain(TEACHER,"teacherSubject");
        assertThat(stored(f)).isEqualTo(before);
        UUID nonce=operation(review);
        String body=confirmation(input,review);
        read(f,nonce,MANAGER).andExpect(status().isNotFound());
        confirm(f,body,OTHER).andExpect(status().isConflict());
        confirm(peer,body,PEER).andExpect(status().isConflict());
        confirm(f,body,READER).andExpect(status().isForbidden());
        try(var pool=Executors.newFixedThreadPool(2)){
            var first=pool.submit(()->confirm(f,body,MANAGER).andReturn().getResponse());
            var second=pool.submit(()->confirm(f,body,MANAGER).andReturn().getResponse());
            var one=first.get(30,TimeUnit.SECONDS);var two=second.get(30,TimeUnit.SECONDS);
            assertThat(List.of(one.getStatus(),two.getStatus())).containsExactlyInAnyOrder(201,200);
            assertThat(json.readTree(one.getContentAsString())).isEqualTo(json.readTree(two.getContentAsString()));
        }
        UUID period=ReviewedManualTimetablePlacementService.periodId(MANAGER,f.scope(),nonce);
        UUID audit=ReviewedManualTimetablePlacementService.auditId(MANAGER,f.scope(),nonce);
        assertThat(period.version()).isEqualTo(8);assertThat(audit).isNotEqualTo(period);
        var receipt=read(f,nonce,MANAGER).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.schoolId").value(f.school().toString())).andExpect(jsonPath("$.yearId").value(YEAR.toString()))
            .andExpect(jsonPath("$.classId").value(CLASS.toString())).andExpect(jsonPath("$.termId").value(TERM.toString()))
            .andExpect(jsonPath("$.operationId").value(nonce.toString())).andExpect(jsonPath("$.periodId").value(period.toString()))
            .andReturn().getResponse().getContentAsString();
        assertThat(json.readTree(receipt).size()).isEqualTo(6);
        assertThat(receipt).doesNotContain(TEACHER,"teacherSubject","room","fingerprint");
        read(f,nonce,OTHER).andExpect(status().isNotFound());read(peer,nonce,PEER).andExpect(status().isNotFound());
        read(f,nonce,READER).andExpect(status().isForbidden());
        confirm(f,body.replace("08:00","07:00"),MANAGER).andExpect(status().isConflict());
        confirm(f,body.replace(" Room A ","Room B"),MANAGER).andExpect(status().isConflict());
        try(var c=db()){
            assertThat(count(c,"select count(*) from class_timetable_period where school_id=? and id=? and subject_id=? and weekday=1 and starts_minute=480 and ends_minute=540 and teacher_subject=? and room='Room A' and room_key='room a'",f.school(),period,SUBJECT,TEACHER)).isEqualTo(1);
            assertThat(count(c,"select count(*) from audit_event where school_id=? and id=? and actor_subject=? and action='academic.timetable.period-created' and resource_id=? and target_resource_id=?",f.school(),audit,MANAGER,period,CLASS)).isEqualTo(1);
            assertThat(count(c,"select count(*) from audit_event where school_id=?",f.school())).isEqualTo(1);
            // Historical read/replay does not re-evaluate current eligibility.
            exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),TEACHER);
        }
        var recorded=stored(f);
        assertThat(json.readTree(read(f,nonce,MANAGER).andExpect(status().isOk()).andReturn().getResponse().getContentAsString())).isEqualTo(json.readTree(receipt));
        confirm(f,body,MANAGER).andExpect(status().isOk()).andExpect(jsonPath("$.periodId").value(period.toString()));
        assertThat(stored(f)).isEqualTo(recorded);assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    @Test void staleClashPartialMarkerAndMalformedProofDoNotMutateLegacyCreateRemainsRandom()throws Exception{
        var f=fixture(MANAGER);
        String input=proposal(1,"10:00","11:00",null,"Room C");
        var review=review(f,input,MANAGER);String body=confirmation(input,review);
        var legacy=mvc.perform(post(f.base()).with(auth(MANAGER)).contentType(MediaType.APPLICATION_JSON).content(input))
            .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString();
        UUID legacyId=UUID.fromString(json.readTree(legacy).path("id").asText());assertThat(legacyId.version()).isEqualTo(4);
        var state=stored(f);
        confirm(f,body,MANAGER).andExpect(status().isConflict());
        assertThat(review(f,input,MANAGER).path("observation").asText()).isEqualTo("CLASH");
        read(f,operation(review),MANAGER).andExpect(status().isNotFound());
        for(String malformed:List.of(body+"{}",body.replace("\"weekday\":1","\"weekday\":1.0"),
            body.replace("\"subjectId\":","\"unexpected\":\"x\",\"subjectId\":"),
            body.replace("\"weekday\":1","\"weekday\":1,\"weekday\":1"),
            body.replace(operation(review).toString(),"00000000-0000-0000-0000-000000000000")))
            confirm(f,malformed,MANAGER).andExpect(status().isBadRequest());
        assertThat(stored(f)).isEqualTo(state);
        String fresh=proposal(2,"10:00","11:00",null,null);
        var reviewed=review(f,fresh,MANAGER);UUID op=operation(reviewed);
        UUID marker=ReviewedManualTimetablePlacementService.auditId(MANAGER,f.scope(),op);
        UUID period=ReviewedManualTimetablePlacementService.periodId(MANAGER,f.scope(),op);
        try(var c=db()){
            exec(c,"insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id) values (?,?,?,'academic.timetable.period-created',?,?)",marker,f.school(),MANAGER,period,CLASS);
        }
        var partial=stored(f);
        read(f,op,MANAGER).andExpect(status().isConflict());
        confirm(f,confirmation(fresh,reviewed),MANAGER).andExpect(status().isConflict());
        assertThat(stored(f)).isEqualTo(partial);
    }

    @Test void actualLateCanonicalAuditInsertWaitThenManagerOrTargetLossRollsBackPeriodAndMarker()throws Exception{
        for(boolean managerLoss:List.of(true,false)){
            var f=fixture(MANAGER);
            String input=proposal(1,"08:00","09:00",TEACHER,"Room A");
            var review=review(f,input,MANAGER);UUID nonce=operation(review);
            UUID audit=ReviewedManualTimetablePlacementService.auditId(MANAGER,f.scope(),nonce);
            UUID period=ReviewedManualTimetablePlacementService.periodId(MANAGER,f.scope(),nonce);
            var before=stored(f);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                // Uncommitted exact marker is invisible to the prior SELECT,
                // then makes the final canonical audit unique INSERT really wait.
                exec(blocker,"insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id) values (?,?,?,'academic.timetable.period-created',?,?)",audit,f.school(),MANAGER,period,CLASS);
                var task=pool.submit(()->confirm(f,confirmation(input,review),MANAGER).andReturn().getResponse());
                try{
                    long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
                    while(count(observer,"select count(*) from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and query ilike '%insert into audit_event%'",pid)==0){
                        if(task.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected canonical audit insert wait");
                        Thread.sleep(50);exec(observer,"select pg_stat_clear_snapshot()");
                    }
                    try(var c=db()){
                        if(managerLoss)exec(c,"delete from role_permission where school_id=? and role_id=? and permission='academics.manage'",f.school(),f.role());
                        else exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),TEACHER);
                    }
                }finally{blocker.rollback();}
                var denied=task.get(30,TimeUnit.SECONDS);
                assertThat(denied.getStatus()).isEqualTo(managerLoss?403:404);
                assertThat(denied.getHeader("Cache-Control")).contains("no-store");
                assertThat(denied.getContentAsString()).doesNotContain(period.toString(),audit.toString(),TEACHER,"Room A","periodId","operationId");
            }
            assertThat(stored(f)).isEqualTo(before);
            read(f,nonce,MANAGER).andExpect(managerLoss?status().isForbidden():status().isNotFound());
        }
    }

    private JsonNode review(Fixture f,String body,String actor)throws Exception{
        return json.readTree(mvc.perform(post(f.path()+"/review").with(auth(actor)).contentType(MediaType.APPLICATION_JSON).content(body))
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store")).andReturn().getResponse().getContentAsString());
    }
    private ResultActions confirm(Fixture f,String body,String actor)throws Exception{
        return mvc.perform(post(f.path()+"/confirm").with(auth(actor)).contentType(MediaType.APPLICATION_JSON).content(body));
    }
    private ResultActions read(Fixture f,UUID nonce,String actor)throws Exception{
        return mvc.perform(get(f.path()+"/receipts/"+nonce).with(auth(actor)));
    }
    private String proposal(int day,String start,String end,String teacher,String room)throws Exception{
        var b=json.createObjectNode().put("subjectId",SUBJECT.toString()).put("weekday",day).put("startsAt",start).put("endsAt",end);
        if(teacher!=null)b.put("teacherSubject",teacher);if(room!=null)b.put("room",room);
        return json.writeValueAsString(b);
    }
    private String confirmation(String input,JsonNode review)throws Exception{
        var cmd=(com.fasterxml.jackson.databind.node.ObjectNode)json.readTree(input);
        cmd.put("operationId",review.path("operationId").asText()).put("expectedFingerprint",review.path("expectedFingerprint").asText());
        return json.writeValueAsString(cmd);
    }
    private static UUID operation(JsonNode review){return UUID.fromString(review.path("operationId").asText());}
    private static org.springframework.test.web.servlet.request.RequestPostProcessor auth(String actor){return jwt().jwt(j->j.subject(actor));}

    private static Fixture fixture(String actor)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic reviewed manual','#164E63','UTC','en-IN',false)",school,"synth-review-manual-"+school);
            exec(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',date '2032-01-01',date '2032-12-31')",school,YEAR);
            exec(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A')",school,YEAR,CLASS);
            exec(c,"insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values (?,?,?,'Synthetic term',date '2032-01-01',date '2032-12-31')",school,YEAR,TERM);
            exec(c,"insert into academic_subject(school_id,year_id,id,code,label) values (?,?,?,'SCI','Synthetic science')",school,YEAR,SUBJECT);
            grant(c,school,actor,role,"academics.manage");
            grant(c,school,OTHER,UUID.randomUUID(),"academics.manage");
            grant(c,school,READER,UUID.randomUUID(),"academics.read");
            exec(c,"insert into school_membership(school_id,subject) values (?,?)",school,TEACHER);
            exec(c,"insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values (?,?,?,?,false)",school,YEAR,CLASS,TEACHER);
            c.commit();return new Fixture(school,role,actor);
        }
    }
    private static void grant(Connection c,UUID school,String actor,UUID role,String permission)throws Exception{
        exec(c,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
        exec(c,"insert into school_role(school_id,id,label) values (?,?,?)",school,role,actor);
        exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,actor,role);
        exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,permission);
    }
    private static List<String> stored(Fixture f)throws Exception{
        try(var c=db()){
            var out=new java.util.ArrayList<String>();
            for(String table:List.of("class_timetable_period","school_teacher_substitution","school_timetable_cover_profile","audit_event")){
                try(var p=c.prepareStatement("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                    p.setObject(1,f.school());try(var r=p.executeQuery()){r.next();out.add(r.getString(1));}
                }
            }return List.copyOf(out);
        }
    }
    private static Connection db()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static void exec(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static long count(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var r=p.executeQuery()){r.next();return r.getLong(1);}}
    }
    private static UUID id(int n){return UUID.fromString("a1610000-0000-4000-8000-%012d".formatted(n));}
}
