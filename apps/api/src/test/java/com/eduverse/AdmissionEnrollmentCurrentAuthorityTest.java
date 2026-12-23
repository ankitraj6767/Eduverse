package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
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
@Import(AdmissionEnrollmentCurrentAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class AdmissionEnrollmentCurrentAuthorityTest {
    private static final UUID CASE=id(1),PIPELINE=id(2),UNKNOWN=id(3);
    private static final String ACTOR="synthetic-v15-registrar",PEER="synthetic-v15-peer",NUMBER="SYN-V15-EXACT",APPROVER="synthetic-v15-prior-approver";
    private static final String MARKER="X-Eduverse-Enrollment-Scope";
    private static final List<String> WRITE=List.of("admissions.read","admissions.enroll","students.create");
    private static final List<String> ALL=List.of("admissions.read","admissions.enroll","students.create","students.read");
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic V15 enrollment identities");};}}
    record Fixture(UUID school,UUID role,String actor){
        String path(UUID id){return "/api/v1/schools/"+school+"/admission-cases/"+id+"/enrollment";}
        String exact(){return path(CASE);}
    }

    @Test void admittedCaseOneImmutableLinkExactReplayAndSeparatedReadWriteAuthority()throws Exception{
        var f=fixture(ACTOR,true,ALL);var peer=fixture(PEER,true,ALL);
        var peerReceipt=receipt(enroll(peer,NUMBER,1));var peerBefore=snapshot(peer);
        read(f).andExpect(status().isNotFound()).andExpect(header().string("Cache-Control","no-store")).andExpect(header().stringValues(MARKER,"current-v1"));
        mvc.perform(get(f.path(UNKNOWN)).with(jwt().jwt(j->j.subject(ACTOR))))
            .andExpect(status().isNotFound()).andExpect(header().doesNotExist(MARKER));
        mvc.perform(get(f.exact())).andExpect(status().isUnauthorized()).andExpect(header().doesNotExist(MARKER));
        var first=receipt(enroll(f,NUMBER,1));
        var fields=new HashSet<String>();first.fieldNames().forEachRemaining(fields::add);
        assertThat(fields).containsExactlyInAnyOrder("caseId","studentId","studentNumber","enrolledAt");
        assertThat(first.path("caseId").asText()).isEqualTo(CASE.toString());
        assertThat(first.path("studentNumber").asText()).isEqualTo(NUMBER);
        assertThat(first.path("studentId")).isNotEqualTo(peerReceipt.path("studentId"));
        assertThat(receipt(read(f))).isEqualTo(first);
        var after=snapshot(f);
        assertThat(receipt(enroll(f,NUMBER,1))).isEqualTo(first);
        enroll(f,"SYN-V15-OTHER",1).andExpect(status().isConflict()).andExpect(header().doesNotExist(MARKER));
        enroll(f,NUMBER,0).andExpect(status().isConflict()).andExpect(header().doesNotExist(MARKER));
        mvc.perform(get(peer.exact()).with(jwt().jwt(j->j.subject(ACTOR)))).andExpect(status().isForbidden()).andExpect(header().doesNotExist(MARKER));
        mvc.perform(put(peer.exact()).with(jwt().jwt(j->j.subject(ACTOR))).contentType(MediaType.APPLICATION_JSON).content(body(NUMBER,1)))
            .andExpect(status().isForbidden());
        mvc.perform(put(f.path(UNKNOWN)).with(jwt().jwt(j->j.subject(ACTOR))).contentType(MediaType.APPLICATION_JSON).content(body(NUMBER,1)))
            .andExpect(status().isNotFound());
        assertThat(snapshot(f)).isEqualTo(after);assertThat(snapshot(peer)).isEqualTo(peerBefore);
        try(var c=db()){
            var learner=UUID.fromString(first.path("studentId").asText());
            assertThat(count(c,"select count(*) from student where school_id=? and id=? and student_number=?",f.school(),learner,NUMBER)).isEqualTo(1);
            assertThat(count(c,"select count(*) from admission_enrollment where school_id=? and case_id=? and student_id=?",f.school(),CASE,learner)).isEqualTo(1);
            assertThat(count(c,"select count(*) from audit_event where school_id=? and actor_subject=? and action='student.created' and resource_id=?",f.school(),ACTOR,learner)).isEqualTo(1);
            assertThat(count(c,"select count(*) from audit_event where school_id=? and actor_subject=? and action='admissions.case.enrolled' and resource_id=? and target_resource_id=?",f.school(),ACTOR,CASE,learner)).isEqualTo(1);
            assertThat(count(c,"select count(*) from audit_event where school_id=?",f.school())).isEqualTo(2);
            assertThat(count(c,"select count(*) from student_placement where school_id=?",f.school())).isZero();
            assertThat(count(c,"select count(*) from guardian_relationship where school_id=?",f.school())).isZero();
            assertThat(count(c,"select count(*) from fee_invoice where school_id=?",f.school())).isZero();
        }
        // A native writer has never needed students.read; the separate read
        // route still requires it. No widening or hidden new write constraint.
        var writer=fixture(ACTOR,true,WRITE);
        receipt(enroll(writer,NUMBER,1));read(writer).andExpect(status().isForbidden()).andExpect(header().doesNotExist(MARKER));
        var readOnly=fixture(ACTOR,true,List.of("admissions.read","students.read"));
        enroll(readOnly,NUMBER,1).andExpect(status().isForbidden());
        read(readOnly).andExpect(status().isNotFound()).andExpect(header().stringValues(MARKER,"current-v1"));
        var duplicate=fixture(ACTOR,true,ALL);
        try(var c=db()){
            exec(c,"insert into student(school_id,id,student_number,display_name) values (?,?,?,'Synthetic preexisting learner')",duplicate.school(),id(20),NUMBER);
        }
        var duplicateBefore=snapshot(duplicate);
        enroll(duplicate,NUMBER,1).andExpect(status().isConflict());
        assertThat(snapshot(duplicate)).isEqualTo(duplicateBefore);
    }

    @Test void actualWebAcceptNegotiatesAuthorizedAbsentProblemAndRecordedJson()throws Exception{
        var f=fixture(ACTOR,true,ALL);var before=snapshot(f);
        // A canonical Web preflight sends a concrete Accept header. The
        // generic 404 must remain distinguishable from missing school/case.
        var single=mvc.perform(get(f.exact()).with(jwt().jwt(j->j.subject(ACTOR))).accept(MediaType.APPLICATION_JSON))
            .andExpect(status().isNotFound()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(header().stringValues(MARKER,"current-v1")).andReturn().getResponse();
        var singleMedia=MediaType.parseMediaType(single.getContentType());
        // Report only an allowlisted content-type observation, never the
        // response body, credential, school or case identifier.
        if(MediaType.APPLICATION_PROBLEM_JSON.isCompatibleWith(singleMedia))
            System.out.println("V15 authorized absent single JSON Accept: application/problem+json");
        else if(MediaType.APPLICATION_JSON.isCompatibleWith(singleMedia))
            System.out.println("V15 authorized absent single JSON Accept: application/json");
        else throw new AssertionError("Unexpected authorized absent media");
        exactAbsentProblem(f,single);
        var dual=mvc.perform(get(f.exact()).with(jwt().jwt(j->j.subject(ACTOR)))
                .accept(MediaType.APPLICATION_JSON,MediaType.APPLICATION_PROBLEM_JSON))
            .andExpect(status().isNotFound()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(header().stringValues(MARKER,"current-v1"))
            .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_PROBLEM_JSON)).andReturn().getResponse();
        exactAbsentProblem(f,dual);
        assertThat(snapshot(f)).isEqualTo(before);
        mvc.perform(get(f.path(UNKNOWN)).with(jwt().jwt(j->j.subject(ACTOR)))
                .accept(MediaType.APPLICATION_JSON,MediaType.APPLICATION_PROBLEM_JSON))
            .andExpect(status().isNotFound()).andExpect(header().doesNotExist(MARKER));
        var saved=receipt(enroll(f,NUMBER,1));
        var recordedBefore=snapshot(f);
        var observed=receipt(mvc.perform(get(f.exact()).with(jwt().jwt(j->j.subject(ACTOR)))
                .accept(MediaType.APPLICATION_JSON,MediaType.APPLICATION_PROBLEM_JSON))
            .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_JSON)));
        assertThat(observed).isEqualTo(saved);
        assertThat(snapshot(f)).isEqualTo(recordedBefore);
        System.out.println("V15 dual Accept: marked closed absent problem and recorded JSON verified");
    }

    private void exactAbsentProblem(Fixture f,org.springframework.mock.web.MockHttpServletResponse response)throws Exception{
        var problem=json.readTree(response.getContentAsString());
        assertThat(problem.isObject()).isTrue();
        var fields=new HashSet<String>();problem.fieldNames().forEachRemaining(fields::add);
        assertThat(fields).containsExactlyInAnyOrder("type","title","status","instance");
        assertThat(problem.path("type").asText()).isEqualTo("about:blank");
        assertThat(problem.path("title").asText()).isEqualTo("Not Found");
        assertThat(problem.path("status").isIntegralNumber()).isTrue();
        assertThat(problem.path("status").asInt()).isEqualTo(404);
        // The instance is only the exact caller path, not receipt evidence.
        assertThat(problem.path("instance").asText().equals(f.exact())).isTrue();
    }

    @Test void actualCaseRowWaitReadsCurrentConfiguredStageAndRevisionNotJoinedStaleTuple()throws Exception{
        for(long expected:List.of(0L,1L)){
            var f=fixture(ACTOR,false,ALL);
            enroll(f,NUMBER,0).andExpect(status().isUnprocessableEntity());
            try(var holder=db();var pool=Executors.newSingleThreadExecutor()){
                holder.setAutoCommit(false);
                lockCase(holder,f);
                var pending=pool.submit(()->enroll(f,NUMBER,expected).andReturn().getResponse());
                try{
                    awaitCase(holder);
                    // Owner-only synthetic transition under the same case row
                    // lock: configured entry→ADMITTED edge and immutable history.
                    exec(holder,"update admission_case set stage_key='admitted',revision=1 where school_id=? and id=? and revision=0",f.school(),CASE);
                    exec(holder,"insert into admission_case_history(school_id,case_id,revision,actor_subject,previous_stage,next_stage) values (?,?,1,?,'entered','admitted')",f.school(),CASE,APPROVER);
                    holder.commit();
                }finally{holder.rollback();}
                var reply=pending.get(30,TimeUnit.SECONDS);
                assertThat(reply.getStatus()).isEqualTo(expected==0?409:200);
            }
            try(var c=db()){
                assertThat(count(c,"select count(*) from admission_case_history where school_id=? and case_id=?",f.school(),CASE)).isEqualTo(2);
                assertThat(count(c,"select count(*) from student where school_id=?",f.school())).isEqualTo(expected==0?0:1);
                assertThat(count(c,"select count(*) from admission_enrollment where school_id=?",f.school())).isEqualTo(expected==0?0:1);
                assertThat(count(c,"select count(*) from audit_event where school_id=?",f.school())).isEqualTo(expected==0?0:2);
            }
        }
    }

    @Test void actualCaseRowWaitDeniesEveryLostCurrentWriteGrantAndMembership()throws Exception{
        for(String lost:List.of("admissions.read","admissions.enroll","students.create","membership")){
            var f=fixture(ACTOR,true,ALL);var before=snapshot(f);
            try(var holder=db();var pool=Executors.newSingleThreadExecutor()){
                holder.setAutoCommit(false);lockCase(holder,f);
                var pending=pool.submit(()->enroll(f,NUMBER,1).andReturn().getResponse());
                try{awaitCase(holder);lose(f,lost);}finally{holder.rollback();}
                denied(pending.get(30,TimeUnit.SECONDS));
            }
            assertThat(snapshot(f)).isEqualTo(before);
        }
    }

    @Test void actualLateStudentAuditAndEnrollmentInsertWaitRevokeRollsBackAllWrites()throws Exception{
        for(String relation:List.of("audit_event","admission_enrollment")){
            for(String lost:List.of("admissions.read","admissions.enroll","students.create","membership")){
                var f=fixture(ACTOR,true,ALL);var peer=fixture(PEER,true,ALL);
                receipt(enroll(peer,NUMBER,1));var peerBefore=snapshot(peer);var before=snapshot(f);
                try(var holder=db();var pool=Executors.newSingleThreadExecutor()){
                    holder.setAutoCommit(false);
                    // SHARE permits earlier exact receipt SELECT but blocks
                    // the later enrollment INSERT after the learner and its
                    // first audit. ACCESS EXCLUSIVE audit blocks after the
                    // learner INSERT. Neither synthetic wait locks grants.
                    exec(holder,relation.equals("audit_event")?"lock table audit_event in access exclusive mode":
                        "lock table admission_enrollment in share mode");
                    var pending=pool.submit(()->enroll(f,NUMBER,1).andReturn().getResponse());
                    try{awaitRelation(holder,relation,"RowExclusiveLock",relation.equals("audit_event")?"insert into audit_event":"insert into admission_enrollment");lose(f,lost);}
                    finally{holder.rollback();}
                    denied(pending.get(30,TimeUnit.SECONDS));
                }
                assertThat(snapshot(f)).isEqualTo(before);assertThat(snapshot(peer)).isEqualTo(peerBefore);
            }
        }
    }

    @Test void waitingExactReplayAndReadCannotDiscloseExistingReceiptAfterCurrentGrantLoss()throws Exception{
        for(boolean write:List.of(false,true)){
            var f=fixture(ACTOR,true,ALL);var first=receipt(enroll(f,NUMBER,1));var before=snapshot(f);
            try(var holder=db();var pool=Executors.newSingleThreadExecutor()){
                holder.setAutoCommit(false);exec(holder,"lock table admission_enrollment in access exclusive mode");
                var pending=pool.submit(()->(write?enroll(f,NUMBER,1):read(f)).andReturn().getResponse());
                try{awaitRelation(holder,"admission_enrollment","AccessShareLock",write?"select e.case_id":"select c.id as case_id");lose(f,write?"admissions.enroll":"students.read");}
                finally{holder.rollback();}
                denied(pending.get(30,TimeUnit.SECONDS));
            }
            assertThat(snapshot(f)).isEqualTo(before);
            if(write)assertThat(receipt(read(f))).isEqualTo(first);
        }
    }

    private void denied(org.springframework.mock.web.MockHttpServletResponse reply)throws Exception{
        assertThat(reply.getStatus()).isEqualTo(403);
        assertThat(reply.getHeader("Cache-Control")).isEqualTo("no-store");
        assertThat(reply.getHeader(MARKER)).isNull();
        assertThat(reply.getContentAsString()).doesNotContain(NUMBER,"studentId","enrolledAt","Synthetic admitted applicant");
    }
    private ResultActions enroll(Fixture f,String number,long revision)throws Exception{
        return mvc.perform(put(f.exact()).with(jwt().jwt(j->j.subject(f.actor())))
            .contentType(MediaType.APPLICATION_JSON).content(body(number,revision)));
    }
    private ResultActions read(Fixture f)throws Exception{
        return mvc.perform(get(f.exact()).with(jwt().jwt(j->j.subject(f.actor()))));
    }
    private JsonNode receipt(ResultActions response)throws Exception{
        return json.readTree(response.andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store")).andExpect(header().stringValues(MARKER,"current-v1"))
            .andReturn().getResponse().getContentAsString());
    }
    private String body(String number,long revision)throws Exception{
        return json.writeValueAsString(Map.of("studentNumber",number,"expectedRevision",revision));
    }
    private static Fixture fixture(String actor,boolean admitted,List<String> grants)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic V15 enrollment','#164E63','UTC','en-IN',false)",school,"synth-v15-"+school);
            exec(c,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic V15 registrar')",school,role);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,actor,role);
            for(String permission:grants)exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,permission);
            exec(c,"insert into admission_pipeline(school_id,id,label) values (?,?,'Synthetic V15 pipeline')",school,PIPELINE);
            exec(c,"""
                insert into admission_stage(school_id,pipeline_id,stage_key,label,entry_point,outcome,sort_order)
                values (?,?,'entered','Synthetic entry',true,'OPEN',0),(?,?,'admitted','Synthetic admitted',false,'ADMITTED',1)
                """,school,PIPELINE,school,PIPELINE);
            exec(c,"insert into admission_transition(school_id,pipeline_id,from_stage,to_stage) values (?,?,'entered','admitted')",school,PIPELINE);
            exec(c,"insert into admission_case(school_id,id,pipeline_id,reference,applicant_name,stage_key,revision) values (?,?,?,'SYN-V15-CASE','Synthetic admitted applicant',?,?)",
                school,CASE,PIPELINE,admitted?"admitted":"entered",admitted?1:0);
            exec(c,"insert into admission_case_history(school_id,case_id,revision,actor_subject,previous_stage,next_stage) values (?,?,0,?,null,'entered')",school,CASE,APPROVER);
            if(admitted)exec(c,"insert into admission_case_history(school_id,case_id,revision,actor_subject,previous_stage,next_stage) values (?,?,1,?,'entered','admitted')",school,CASE,APPROVER);
            c.commit();
        }
        return new Fixture(school,role,actor);
    }
    private static void lockCase(Connection holder,Fixture f)throws Exception{
        try(var p=holder.prepareStatement("select id from admission_case where school_id=? and id=? for update")){
            p.setObject(1,f.school());p.setObject(2,CASE);try(var r=p.executeQuery()){assertThat(r.next()).isTrue();}
        }
    }
    private static void lose(Fixture f,String lost)throws Exception{
        try(var c=db()){
            if(lost.equals("membership"))exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),f.actor());
            else exec(c,"delete from role_permission where school_id=? and role_id=? and permission=?",f.school(),f.role(),lost);
        }
    }
    private static void awaitCase(Connection holder)throws Exception{
        long pid=count(holder,"select pg_backend_pid()"),deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(holder,"""
            select count(*) from pg_stat_activity where usename='edu_app' and wait_event_type='Lock'
                and query ilike '%select id from admission_case%' and ?=any(pg_blocking_pids(pid))
            """,pid)==0){
            if(System.nanoTime()>=deadline)throw new AssertionError("No exact blocked V15 case");
            Thread.sleep(20);exec(holder,"select pg_stat_clear_snapshot()");
        }
    }
    private static void awaitRelation(Connection holder,String relation,String mode,String marker)throws Exception{
        long pid=count(holder,"select pg_backend_pid()"),deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(holder,"""
            select count(*) from pg_stat_activity a join pg_locks l on l.pid=a.pid and l.database=a.datid
            where l.relation=to_regclass(?) and l.locktype='relation' and l.mode=? and not l.granted
                and a.usename='edu_app' and a.wait_event_type='Lock' and a.query ilike ? and ?=any(pg_blocking_pids(a.pid))
            """,relation,mode,"%"+marker+"%",pid)==0){
            if(System.nanoTime()>=deadline)throw new AssertionError("No exact blocked V15 relation operation");
            Thread.sleep(20);exec(holder,"select pg_stat_clear_snapshot()");
        }
    }
    private static List<String> snapshot(Fixture f)throws Exception{
        try(var c=db()){
            var result=new ArrayList<String>();
            for(String table:List.of("student","admission_case","admission_case_history","admission_enrollment","student_placement","guardian_relationship","fee_invoice","audit_event")){
                try(var p=c.prepareStatement("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                    p.setObject(1,f.school());try(var r=p.executeQuery()){r.next();result.add(r.getString(1));}
                }
            }
            return List.copyOf(result);
        }
    }
    private static Connection db()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static void exec(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static long count(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var r=p.executeQuery()){r.next();return r.getLong(1);}}
    }
    private static UUID id(int n){return UUID.fromString("a1520000-0000-4000-8000-%012d".formatted(n));}
}
