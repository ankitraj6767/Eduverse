package com.eduverse;

import java.sql.Connection;
import java.sql.DriverManager;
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
@Import(FeePlanPublicationLateAuthorityTest.ClaimsOnly.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class FeePlanPublicationLateAuthorityTest {
    private static final UUID ROW=id(1),AUDIT=id(2),NORMAL=id(3),ROLE=id(4),YEAR=id(5),PLAN=id(6);
    private static final String ACTOR="synthetic-fee-publication-late-manager";
    @Autowired MockMvc mvc;

    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture only");};}
    }

    @BeforeAll void seed()throws Exception{
        try(var db=owner()){
            db.setAutoCommit(false);
            for(var school:List.of(ROW,AUDIT,NORMAL)){
                execute(db,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic fee school','#164E63','UTC','en-IN',false)",
                    school,"synthetic-fee-publication-"+school.toString().substring(34));
                execute(db,"insert into school_membership(school_id,subject) values (?,?)",school,ACTOR);
                execute(db,"insert into school_role(school_id,id,label) values (?,?,'Synthetic finance manager')",school,ROLE);
                execute(db,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,ACTOR,ROLE);
                execute(db,"insert into role_permission(school_id,role_id,permission) values (?,?,'fees.manage')",school,ROLE);
                execute(db,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',date '2031-01-01',date '2031-12-31')",school,YEAR);
                execute(db,"insert into fee_plan(school_id,id,year_id,label,currency,published) values (?,?,?,'Synthetic tuition','INR',?)",
                    school,PLAN,YEAR,school.equals(AUDIT));
                execute(db,"insert into fee_plan_line(school_id,plan_id,position,label,amount_minor,due_on) values (?, ?, 1, 'Synthetic installment', 12345, date '2031-06-01')",school,PLAN);
            }
            db.commit();
        }
    }

    @Test void exactPlanRowWaitThenGrantLossRollsBackPublication(){
        deniedAfterWait(ROW,false,true);
    }

    @Test void actualLateAuditWaitThenGrantLossRollsBackClosure(){
        deniedAfterWait(AUDIT,true,false);
    }

    private void deniedAfterWait(UUID school,boolean audit,boolean desired){
        try(var blocker=owner();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            if(audit)execute(blocker,"lock table audit_event in access exclusive mode");
            else execute(blocker,"select id from fee_plan where school_id=? and id=? for update",school,PLAN);
            var pending=pool.submit(()->save(school,desired,0).andReturn().getResponse().getStatus());
            try{
                await(blocker,audit?"insert into audit_event":"update fee_plan set published");
                try(var other=owner()){
                    execute(other,"delete from membership_role where school_id=? and subject=? and role_id=?",school,ACTOR,ROLE);
                }
            }finally{blocker.rollback();}
            assertThat(pending.get(15,TimeUnit.SECONDS)).isEqualTo(403);
            assertStored(school,!desired,0,0);
        }catch(Exception failure){throw new IllegalStateException(failure);}
    }

    @Test void nativeAuthorizedPublicationClosureNoOpAndCasRemainUnchanged()throws Exception{
        save(NORMAL,true,0).andExpect(status().isOk()).andExpect(jsonPath("$.plan.revision").value(1))
            .andExpect(jsonPath("$.plan.published").value(true)).andExpect(jsonPath("$.totalMinor").value(12345));
        save(NORMAL,false,0).andExpect(status().isConflict());
        save(NORMAL,true,1).andExpect(status().isOk()).andExpect(jsonPath("$.plan.revision").value(2))
            .andExpect(jsonPath("$.plan.published").value(true));
        save(NORMAL,false,2).andExpect(status().isOk()).andExpect(jsonPath("$.plan.revision").value(3))
            .andExpect(jsonPath("$.plan.published").value(false)).andExpect(jsonPath("$.totalMinor").value(12345));
        assertStored(NORMAL,false,3,3);
        try(var db=owner()){
            assertThat(count(db,"select count(*) from audit_event where school_id=? and resource_id=? and actor_subject=? and action='fees.plan.published'",NORMAL,PLAN,ACTOR)).isEqualTo(2);
            assertThat(count(db,"select count(*) from audit_event where school_id=? and resource_id=? and actor_subject=? and action='fees.plan.closed'",NORMAL,PLAN,ACTOR)).isEqualTo(1);
        }
    }

    private ResultActions save(UUID school,boolean published,long expected)throws Exception{
        return mvc.perform(put("/api/v1/schools/"+school+"/fee-plans/"+PLAN+"/publication").with(jwt().jwt(j->j.subject(ACTOR)))
            .contentType(MediaType.APPLICATION_JSON).content("""
                {"published":%s,"expectedRevision":%d}
                """.formatted(published,expected)));
    }

    private static void assertStored(UUID school,boolean published,long revision,long events)throws Exception{
        try(var db=owner()){
            assertThat(count(db,"select count(*) from fee_plan where school_id=? and id=? and year_id=? and class_id is null and label='Synthetic tuition' and currency='INR' and published=? and revision=?",school,PLAN,YEAR,published,revision)).isEqualTo(1);
            assertThat(count(db,"select count(*) from fee_plan_line where school_id=? and plan_id=?",school,PLAN)).isEqualTo(1);
            assertThat(count(db,"select count(*) from fee_plan_line where school_id=? and plan_id=? and position=1 and label='Synthetic installment' and amount_minor=12345 and due_on=date '2031-06-01'",school,PLAN)).isEqualTo(1);
            assertThat(count(db,"select count(*) from audit_event where school_id=? and resource_id=? and action in ('fees.plan.published','fees.plan.closed')",school,PLAN)).isEqualTo(events);
        }
    }

    private static void await(Connection blocker,String marker)throws Exception{
        long pid=count(blocker,"select pg_backend_pid()"),deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(blocker,"select count(*) from pg_stat_activity where ?=any(pg_blocking_pids(pid)) and query ilike ?",pid,"%"+marker+"%")==0){
            if(System.nanoTime()>=deadline)throw new AssertionError("No expected blocked statement: "+marker);
            Thread.sleep(25);execute(blocker,"select pg_stat_clear_snapshot()");
        }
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
        try(var p=db.prepareStatement(sql)){
            for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();
        }
    }
    private static UUID id(int n){return UUID.fromString("a132f0b1-8f27-4018-8000-%012d".formatted(n));}
}
