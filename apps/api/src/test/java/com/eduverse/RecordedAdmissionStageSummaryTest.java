package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.util.ArrayList;
import java.util.HashSet;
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
@Import(RecordedAdmissionStageSummaryTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class RecordedAdmissionStageSummaryTest {
    private static final UUID PIPELINE=id(1),OTHER_PIPELINE=id(2),UNKNOWN=id(3),A=id(11),B=id(12),C=id(13),D=id(14),OTHER=id(15);
    private static final String ACTOR="synthetic-stage-summary-reader",PEER="synthetic-stage-summary-peer";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic recorded stage identities");};}}
    record Fixture(UUID school,UUID role,String actor){
        String path(UUID pipeline){return "/api/v1/schools/"+school+"/admission-pipelines/"+pipeline+"/recorded-stage-summary";}
        String exact(){return path(PIPELINE);}
    }

    @Test void exactCurrentConfiguredStageCountsZeroAndActualMoveWithoutReadingApplicantIdentity()throws Exception{
        var f=fixture(ACTOR,List.of("admissions.read","admissions.transition","admissions.decide"));
        var peer=fixture(PEER,List.of("admissions.read"));
        seedCase(f,PIPELINE,A,"waiting");seedCase(f,PIPELINE,B,"waiting");seedCase(f,PIPELINE,C,"admitted");seedCase(f,PIPELINE,D,"declined");
        seedCase(f,OTHER_PIPELINE,OTHER,"waiting");seedCase(peer,PIPELINE,A,"admitted");
        var before=snapshot(f);var peerBefore=snapshot(peer);
        var result=read(f,PIPELINE,ACTOR).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.schoolId").value(f.school().toString())).andExpect(jsonPath("$.pipelineId").value(PIPELINE.toString()))
            .andExpect(jsonPath("$.recordedCaseCount").value(4)).andExpect(jsonPath("$.stages.length()").value(4))
            .andExpect(jsonPath("$.stages[0].stageKey").value("waiting")).andExpect(jsonPath("$.stages[0].outcome").value("OPEN"))
            .andExpect(jsonPath("$.stages[0].recordedCaseCount").value(2)).andExpect(jsonPath("$.stages[1].recordedCaseCount").value(1))
            .andExpect(jsonPath("$.stages[2].recordedCaseCount").value(1)).andExpect(jsonPath("$.stages[3].recordedCaseCount").value(0))
            .andReturn().getResponse().getContentAsString();
        var body=json.readTree(result);var keys=new HashSet<String>();body.fieldNames().forEachRemaining(keys::add);
        assertThat(keys).containsExactlyInAnyOrder("schoolId","pipelineId","recordedCaseCount","stages");
        keys.clear();body.path("stages").get(0).fieldNames().forEachRemaining(keys::add);
        assertThat(keys).containsExactlyInAnyOrder("stageKey","stageLabel","outcome","recordedCaseCount");
        assertThat(result).doesNotContain(A.toString(),B.toString(),C.toString(),D.toString(),OTHER.toString(),"Synthetic applicant","SYN-CASE","applicantName","reference","enrolled");
        read(f,OTHER_PIPELINE,ACTOR).andExpect(status().isOk()).andExpect(jsonPath("$.recordedCaseCount").value(1));
        read(peer,PIPELINE,PEER).andExpect(status().isOk()).andExpect(jsonPath("$.recordedCaseCount").value(1))
            .andExpect(jsonPath("$.stages[0].recordedCaseCount").value(0)).andExpect(jsonPath("$.stages[1].recordedCaseCount").value(1));
        read(peer,PIPELINE,ACTOR).andExpect(status().isForbidden());
        read(f,UNKNOWN,ACTOR).andExpect(status().isNotFound()).andExpect(header().string("Cache-Control","no-store"));
        assertThat(snapshot(f)).isEqualTo(before);assertThat(snapshot(peer)).isEqualTo(peerBefore);
        // Move through the actual existing scoped API, then check the new current
        // observation. The prior cohort response is not a historical report.
        mvc.perform(post("/api/v1/schools/"+f.school()+"/admission-cases/"+A+"/moves").with(jwt().jwt(j->j.subject(ACTOR)))
            .contentType(MediaType.APPLICATION_JSON).content("{\"targetStage\":\"admitted\",\"expectedRevision\":0}"))
            .andExpect(status().isOk()).andExpect(jsonPath("$.outcome").value("ADMITTED"));
        var after=snapshot(f);
        read(f,PIPELINE,ACTOR).andExpect(status().isOk()).andExpect(jsonPath("$.recordedCaseCount").value(4))
            .andExpect(jsonPath("$.stages[0].recordedCaseCount").value(1)).andExpect(jsonPath("$.stages[1].recordedCaseCount").value(2));
        assertThat(snapshot(f)).isEqualTo(after);assertThat(snapshot(peer)).isEqualTo(peerBefore);
    }

    @Test void knownEmptyStagesAreRealZeroAndOtherGrantsNeverAuthorizeReport()throws Exception{
        var f=fixture(ACTOR,List.of("admissions.read"));var before=snapshot(f);
        read(f,PIPELINE,ACTOR).andExpect(status().isOk()).andExpect(jsonPath("$.recordedCaseCount").value(0))
            .andExpect(jsonPath("$.stages.length()").value(4)).andExpect(jsonPath("$.stages[0].recordedCaseCount").value(0));
        for(String grant:List.of("admissions.configure","admissions.transition","admissions.intake")){
            var denied=fixture(ACTOR,List.of(grant));read(denied,PIPELINE,ACTOR).andExpect(status().isForbidden());
        }
        mvc.perform(get(f.exact())).andExpect(status().isUnauthorized());
        mvc.perform(get(f.exact()).queryParam("date","2001-01-02").with(jwt().jwt(j->j.subject(ACTOR)))).andExpect(status().isBadRequest());
        mvc.perform(get(f.exact()).param("unknown","1").with(jwt().jwt(j->j.subject(ACTOR)))).andExpect(status().isBadRequest());
        assertThat(snapshot(f)).isEqualTo(before);
    }

    @Test void completeCapOrNeutralConflictNeverPartial()throws Exception{
        var f=fixture(ACTOR,List.of("admissions.read"));
        try(var c=db()){
            exec(c,"""
                insert into admission_case(school_id,id,pipeline_id,reference,applicant_name,stage_key)
                select ?,md5('synthetic-stage-summary-'||n)::uuid,?,'LOAD-'||n,'Synthetic applicant','waiting'
                from generate_series(1,10000) n
                """,f.school(),PIPELINE);
        }
        var before=snapshot(f);
        read(f,PIPELINE,ACTOR).andExpect(status().isOk()).andExpect(jsonPath("$.recordedCaseCount").value(10000))
            .andExpect(jsonPath("$.stages[0].recordedCaseCount").value(10000)).andExpect(jsonPath("$.stages[1].recordedCaseCount").value(0));
        assertThat(snapshot(f)).isEqualTo(before);
        seedCase(f,PIPELINE,A,"admitted");var after=snapshot(f);
        var denied=read(f,PIPELINE,ACTOR).andExpect(status().isConflict()).andExpect(header().string("Cache-Control","no-store"))
            .andReturn().getResponse().getContentAsString();
        assertThat(denied).doesNotContain("recordedCaseCount","stages","Synthetic applicant");
        assertThat(snapshot(f)).isEqualTo(after);
    }

    @Test void actualCaseTableWaitRechecksCurrentRoleAndMembershipBeforeDisclosure()throws Exception{
        for(boolean memberLoss:List.of(false,true)){
            var f=fixture(ACTOR,List.of("admissions.read"));seedCase(f,PIPELINE,A,"waiting");var before=snapshot(f);
            try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                exec(blocker,"lock table admission_case in access exclusive mode");
                var pending=pool.submit(()->read(f,PIPELINE,ACTOR).andReturn().getResponse());
                try{
                    long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(12);
                    while(count(blocker,"""
                        select count(*) from pg_stat_activity a join pg_locks l on l.pid=a.pid and l.database=a.datid
                        where l.locktype='relation' and l.relation='admission_case'::regclass and l.mode='AccessShareLock'
                            and not l.granted and a.usename='edu_app' and a.wait_event_type='Lock'
                            and ?=any(pg_blocking_pids(a.pid))
                        """,pid)==0){
                        if(System.nanoTime()>=deadline)throw new AssertionError("Expected exact admission case summary read wait");
                        Thread.sleep(20);exec(blocker,"select pg_stat_clear_snapshot()");
                    }
                    try(var owner=db()){
                        if(memberLoss)exec(owner,"update school_membership set active=false where school_id=? and subject=?",f.school(),ACTOR);
                        else exec(owner,"delete from role_permission where school_id=? and role_id=? and permission='admissions.read'",f.school(),f.role());
                    }
                }finally{blocker.rollback();}
                var result=pending.get(30,TimeUnit.SECONDS);
                assertThat(result.getStatus()).isEqualTo(403);assertThat(result.getHeader("Cache-Control")).isEqualTo("no-store");
                assertThat(result.getContentAsString()).doesNotContain("recordedCaseCount","stages",A.toString(),"Synthetic applicant");
            }
            assertThat(snapshot(f)).isEqualTo(before);
        }
    }

    private ResultActions read(Fixture f,UUID pipeline,String actor)throws Exception{
        return mvc.perform(get(f.path(pipeline)).with(jwt().jwt(j->j.subject(actor))));
    }
    private static Fixture fixture(String actor,List<String> permissions)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic stage summary','#164E63','UTC','en-IN',false)",school,"synth-stage-report-"+school);
            exec(c,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic admission reader')",school,role);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,actor,role);
            for(String grant:permissions)exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,grant);
            for(UUID pipeline:List.of(PIPELINE,OTHER_PIPELINE)){
                exec(c,"insert into admission_pipeline(school_id,id,label) values (?,?,'Synthetic pipeline')",school,pipeline);
                String[] stages={"waiting","admitted","declined","withdrawn"};
                String[] outcomes={"OPEN","ADMITTED","REJECTED","WITHDRAWN"};
                for(int n=0;n<stages.length;n++){
                    exec(c,"insert into admission_stage(school_id,pipeline_id,stage_key,label,entry_point,outcome,sort_order) values (?,?,?,?,?,?,?)",
                        school,pipeline,stages[n],"Synthetic "+stages[n],n==0,outcomes[n],n);
                    if(n>0)exec(c,"insert into admission_transition(school_id,pipeline_id,from_stage,to_stage) values (?,?,'waiting',?)",school,pipeline,stages[n]);
                }
            }
            c.commit();return new Fixture(school,role,actor);
        }
    }
    private static void seedCase(Fixture f,UUID pipeline,UUID caseId,String stage)throws Exception{
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into admission_case(school_id,id,pipeline_id,reference,applicant_name,stage_key) values (?,?,?,?,'Synthetic applicant',?)",
                f.school(),caseId,pipeline,"SYN-CASE-"+caseId.toString().substring(24),stage);
            exec(c,"insert into admission_case_history(school_id,case_id,revision,actor_subject,previous_stage,next_stage) values (?,?,0,?,null,?)",
                f.school(),caseId,f.actor(),stage);
            c.commit();
        }
    }
    private static List<String> snapshot(Fixture f)throws Exception{
        try(var c=db()){
            var result=new ArrayList<String>();
            for(String table:List.of("admission_pipeline","admission_stage","admission_case","admission_case_history","admission_enrollment","student","audit_event")){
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
    private static UUID id(int n){return UUID.fromString("a1530000-0000-4000-8000-%012d".formatted(n));}
}
