package com.eduverse;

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
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(AdmissionCaseMoveAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class AdmissionCaseMoveAuthorityTest {
    private static final String MANAGER="synthetic-admission-move-manager",OPEN_ONLY="synthetic-admission-move-open",
        PEER="synthetic-admission-move-peer";
    private static final UUID PIPELINE=UUID.fromString("a1330000-0000-4000-8000-000000000001"),
        CASE=UUID.fromString("a1330000-0000-4000-8000-000000000002"),
        FOREIGN=UUID.fromString("a1330000-0000-4000-8000-000000000003");
    @Autowired MockMvc mvc;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic test claims only");};}
    }
    record Fixture(UUID school,UUID managerRole,UUID openRole,String manager){}

    @Test void exactOpenAndTerminalPermissionsAndOriginalGraphAndPeerRemain()throws Exception{
        var a=fixture(MANAGER);var b=fixture(PEER);
        try(var c=db()){exec(c,"insert into admission_case(school_id,id,pipeline_id,reference,applicant_name,stage_key) values (?,?,?,'foreign','Peer-only applicant','entry')",b.school(),FOREIGN,PIPELINE);}
        move(a.school(),FOREIGN,MANAGER,"review",0).andExpect(status().isNotFound());
        move(b.school(),CASE,MANAGER,"review",0).andExpect(status().isForbidden());
        move(a.school(),CASE,OPEN_ONLY,"admitted",0).andExpect(status().isUnprocessableEntity());
        move(a.school(),CASE,OPEN_ONLY,"review",0).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_JSON))
            .andExpect(jsonPath("$.stageKey").value("review")).andExpect(jsonPath("$.revision").value(1));
        move(a.school(),CASE,MANAGER,"review",0).andExpect(status().isConflict());
        move(a.school(),CASE,OPEN_ONLY,"admitted",1).andExpect(status().isForbidden());
        assertState(a,"review",1,2,1);
        move(a.school(),CASE,MANAGER,"admitted",1).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_JSON))
            .andExpect(jsonPath("$.stageKey").value("admitted")).andExpect(jsonPath("$.outcome").value("ADMITTED"))
            .andExpect(jsonPath("$.revision").value(2));
        assertState(a,"admitted",2,3,2);
        try(var c=db()){
            assertThat(count(c,"select count(*) from admission_case_history where school_id=? and case_id=? and revision=2 and previous_stage='review' and next_stage='admitted'",a.school(),CASE)).isEqualTo(1);
            assertThat(count(c,"select count(*) from audit_event where school_id=? and action='admissions.case.decided'",a.school())).isEqualTo(1);
        }
        assertState(b,"entry",0,1,0);
    }

    @Test void moveRequiresExactJsonIntegerRevisionAndLeavesRejectedRequestsUnchanged()throws Exception{
        var a=fixture(MANAGER);
        for(String token:List.of("\"0\"","0.0","false","null","-1","9007199254740991")){
            mvc.perform(post("/api/v1/schools/"+a.school()+"/admission-cases/"+CASE+"/moves")
                .with(jwt().jwt(j->j.subject(MANAGER))).contentType(MediaType.APPLICATION_JSON)
                .content("{\"targetStage\":\"review\",\"expectedRevision\":"+token+"}"))
                .andExpect(status().isBadRequest());
        }
        assertState(a,"entry",0,1,0);
        move(a.school(),CASE,MANAGER,"review",0).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.revision").value(1));
        assertState(a,"review",1,2,1);
    }

    @Test void actualCaseRowWaitAndLateTransitionGrantLossCannotMove()throws Exception{
        var a=fixture(MANAGER);
        try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            int pid=pid(blocker);
            exec(blocker,"select id from admission_case where school_id=? and id=? for update",a.school(),CASE);
            var moving=pool.submit(()->move(a.school(),CASE,MANAGER,"review",0).andReturn().getResponse().getStatus());
            try{
                // The short single-table SELECT is the native row lock;
                // the exact blocker PID proves the wait before stage read.
                await(pid,"select id from admission_case",1);
                try(var independent=db()){
                    exec(independent,"delete from role_permission where school_id=? and role_id=? and permission='admissions.transition'",a.school(),a.managerRole());
                }
            }finally{blocker.rollback();}
            assertThat(moving.get(30,TimeUnit.SECONDS)).isEqualTo(403);
        }
        assertState(a,"entry",0,1,0);
    }

    @Test void twoSameRevisionMovesReallyWaitThenOneSucceedsAndOneIsStale()throws Exception{
        var a=fixture(MANAGER);
        try(var blocker=db();var pool=Executors.newFixedThreadPool(2)){
            blocker.setAutoCommit(false);
            int pid=pid(blocker);
            exec(blocker,"select id from admission_case where school_id=? and id=? for update",a.school(),CASE);
            var one=pool.submit(()->move(a.school(),CASE,MANAGER,"review",0).andReturn().getResponse().getStatus());
            var two=pool.submit(()->move(a.school(),CASE,OPEN_ONLY,"review",0).andReturn().getResponse().getStatus());
            try{
                // The first waiter may hold the tuple lock while waiting for
                // the blocker transaction; the second then queues on that
                // same tuple. Follow this exact blocker chain, not an
                // assumption that both wait on the original transactionid.
                awaitCaseWaiters(pid,2);
            }finally{blocker.rollback();}
            assertThat(List.of(one.get(30,TimeUnit.SECONDS),two.get(30,TimeUnit.SECONDS))).containsExactlyInAnyOrder(200,409);
        }
        assertState(a,"review",1,2,1);
        try(var c=db()){
            assertThat(count(c,"select count(*) from admission_case_history where school_id=? and case_id=? and revision=1 and previous_stage='entry' and next_stage='review'",a.school(),CASE)).isEqualTo(1);
            assertThat(count(c,"select count(*) from audit_event where school_id=? and action='admissions.case.moved'",a.school())).isEqualTo(1);
        }
    }

    @Test void actualTargetStageForeignKeyWaitAndLateTerminalGrantLossRollBackMoveHistoryAndAudit()throws Exception{
        var a=fixture(MANAGER);
        move(a.school(),CASE,OPEN_ONLY,"review",0).andExpect(status().isOk());
        assertState(a,"review",1,2,1);
        try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            int pid=pid(blocker);
            // A normal application stage definition is immutable. Owner-only
            // row lock deterministically forces the native stage FK wait
            // without modifying any graph or globally blocking other schools.
            exec(blocker,"select stage_key from admission_stage where school_id=? and pipeline_id=? and stage_key='admitted' for update",
                a.school(),PIPELINE);
            var moving=pool.submit(()->move(a.school(),CASE,MANAGER,"admitted",1).andReturn().getResponse().getStatus());
            try{
                await(pid,"update admission_case set stage_key",1);
                try(var independent=db()){
                    exec(independent,"delete from role_permission where school_id=? and role_id=? and permission='admissions.decide'",a.school(),a.managerRole());
                }
            }finally{blocker.rollback();}
            assertThat(moving.get(30,TimeUnit.SECONDS)).isEqualTo(403);
        }
        assertState(a,"review",1,2,1);
        try(var c=db()){
            assertThat(count(c,"select count(*) from audit_event where school_id=? and action='admissions.case.decided'",a.school())).isZero();
            assertThat(count(c,"select count(*) from admission_case_history where school_id=? and case_id=? and revision=2",a.school(),CASE)).isZero();
        }
    }

    private ResultActions move(UUID school,UUID id,String actor,String target,long revision)throws Exception{
        return mvc.perform(post("/api/v1/schools/"+school+"/admission-cases/"+id+"/moves")
            .with(jwt().jwt(j->j.subject(actor))).contentType(MediaType.APPLICATION_JSON)
            .content("{\"targetStage\":\""+target+"\",\"expectedRevision\":"+revision+"}"));
    }

    private static Fixture fixture(String manager)throws Exception{
        UUID school=UUID.randomUUID(),managerRole=UUID.randomUUID(),openRole=UUID.randomUUID();
        try(var c=db()){
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale) values (?,?,'Synthetic move school','#123456','UTC','en-IN')",
                school,"synthetic-move-"+school);
            for(String actor:List.of(manager,OPEN_ONLY)){
                UUID role=actor.equals(manager)?managerRole:openRole;
                exec(c,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
                exec(c,"insert into school_role(school_id,id,label) values (?,?,?)",school,role,actor);
                exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,actor,role);
                for(String grant:List.of("admissions.read","admissions.transition","admissions.decide")){
                    if(actor.equals(OPEN_ONLY)&&grant.equals("admissions.decide"))continue;
                    exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,grant);
                }
            }
            exec(c,"insert into admission_pipeline(school_id,id,label) values (?,?,'Synthetic pipeline')",school,PIPELINE);
            exec(c,"insert into admission_stage(school_id,pipeline_id,stage_key,label,entry_point,outcome,sort_order) values "
                +"(?,?,'entry','Entry',true,'OPEN',0),(?,?,'review','Review',false,'OPEN',1),(?,?,'admitted','Admitted',false,'ADMITTED',2)",
                school,PIPELINE,school,PIPELINE,school,PIPELINE);
            exec(c,"insert into admission_transition(school_id,pipeline_id,from_stage,to_stage) values "
                +"(?,?,'entry','review'),(?,?,'review','admitted')",school,PIPELINE,school,PIPELINE);
            exec(c,"insert into admission_case(school_id,id,pipeline_id,reference,applicant_name,stage_key) values (?,?,?,'synthetic-case','Synthetic Applicant','entry')",
                school,CASE,PIPELINE);
            exec(c,"insert into admission_case_history(school_id,case_id,revision,actor_subject,previous_stage,next_stage) values (?,?,0,?,null,'entry')",
                school,CASE,manager);
        }
        return new Fixture(school,managerRole,openRole,manager);
    }

    private static void assertState(Fixture f,String stage,long revision,long history,long audit)throws Exception{
        try(var c=db()){
            assertThat(count(c,"select count(*) from admission_case where school_id=? and id=? and pipeline_id=? and reference='synthetic-case' and applicant_name='Synthetic Applicant' and stage_key=? and revision=?",
                f.school(),CASE,PIPELINE,stage,revision)).isEqualTo(1);
            assertThat(count(c,"select count(*) from admission_case_history where school_id=? and case_id=?",f.school(),CASE)).isEqualTo(history);
            assertThat(count(c,"select count(*) from audit_event where school_id=?",f.school())).isEqualTo(audit);
        }
    }
    private static int pid(Connection c)throws Exception{return (int)count(c,"select pg_backend_pid()");}
    private static void await(int blocker,String query,int expected)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        try(var observer=db()){
            while(System.nanoTime()<deadline){
                if(count(observer,"select count(*) from pg_stat_activity where wait_event_type='Lock' and ?=any(pg_blocking_pids(pid)) and query ilike ?",
                    blocker,"%"+query+"%")>=expected)return;
                Thread.sleep(25);
            }
        }
        throw new AssertionError("No expected PostgreSQL wait: "+query);
    }
    private static void awaitCaseWaiters(int blocker,int expected)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        try(var observer=db()){
            while(System.nanoTime()<deadline){
                if(count(observer,"""
                    with recursive waiting(pid) as (
                        select cast(? as integer)
                        union
                        select a.pid from pg_stat_activity a join waiting w on w.pid=any(pg_blocking_pids(a.pid))
                        where a.wait_event_type='Lock' and a.query ilike '%select id from admission_case%'
                    )
                    select count(*)-1 from waiting
                    """,blocker)>=expected)return;
                Thread.sleep(25);
            }
        }
        throw new AssertionError("Two exact case waiters did not join blocker chain");
    }
    private static long count(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){
            for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);
            try(var r=p.executeQuery()){if(!r.next())throw new AssertionError("Missing count");return r.getLong(1);}
        }
    }
    private static void exec(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
}
