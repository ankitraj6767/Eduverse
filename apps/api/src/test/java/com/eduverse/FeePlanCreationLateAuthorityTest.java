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
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(FeePlanCreationLateAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class FeePlanCreationLateAuthorityTest {
    private static final UUID YEAR=UUID.fromString("a1360000-0000-4000-8000-000000000001"),CLASS=UUID.fromString("a1360000-0000-4000-8000-000000000002");
    private static final String ACTOR="synthetic-fee-create-manager",PEER="synthetic-fee-create-peer",READER="synthetic-fee-create-reader";
    @Autowired MockMvc mvc;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture only");};}}
    record Fixture(UUID school,UUID role,String actor){
        String path(){return "/api/v1/schools/"+school+"/fee-plans";}
    }

    @Test void actualYearForeignKeyWaitThenManageGrantLossRollsBackEntireDraft()throws Exception{
        deniedAfterWait(false);
    }
    @Test void actualLateCreationAuditWaitThenMembershipRevocationRollsBackAllInstallments()throws Exception{
        deniedAfterWait(true);
    }
    private void deniedAfterWait(boolean audit)throws Exception{
        var f=fixture(ACTOR);var peer=fixture(PEER);
        try(var blocker=owner();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            if(audit)execute(blocker,"lock table audit_event in access exclusive mode");
            else execute(blocker,"select id from academic_year where school_id=? and id=? for update",f.school(),YEAR);
            var pending=pool.submit(()->save(f,ACTOR).andReturn().getResponse().getStatus());
            try{
                await(blocker,audit?"insert into audit_event":"insert into fee_plan(");
                try(var other=owner()){
                    if(audit)execute(other,"update school_membership set active=false where school_id=? and subject=?",f.school(),ACTOR);
                    else execute(other,"delete from role_permission where school_id=? and role_id=? and permission='fees.manage'",f.school(),f.role());
                }
            }finally{blocker.rollback();}
            assertThat(pending.get(30,TimeUnit.SECONDS)).isEqualTo(403);
        }
        empty(f);empty(peer);
        if(!audit)mvc.perform(get(f.path()).with(jwt().jwt(j->j.subject(ACTOR)))).andExpect(status().isOk()); // read retained, no create authority
    }

    @Test void actualDuplicateUniqueWaitCannotDiscloseConflictAfterCurrentManageLoss()throws Exception{
        var f=fixture(ACTOR);var peer=fixture(PEER);UUID prior=UUID.randomUUID();
        try(var blocker=owner();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            execute(blocker,"insert into fee_plan(school_id,id,year_id,class_id,label,currency) values (?,?,?,?,'Synthetic tuition','INR')",
                f.school(),prior,YEAR,CLASS);
            var pending=pool.submit(()->save(f,ACTOR).andReturn().getResponse());
            try{
                await(blocker,"insert into fee_plan(");
                try(var c=owner()){
                    execute(c,"delete from role_permission where school_id=? and role_id=? and permission='fees.manage'",f.school(),f.role());
                }
            }finally{blocker.commit();}
            var denied=pending.get(30,TimeUnit.SECONDS);
            assertThat(denied.getStatus()).isEqualTo(403);
            assertThat(denied.getHeader("Cache-Control")).isEqualTo("no-store");
            assertThat(denied.getContentAsString()).doesNotContain("Synthetic tuition","totalMinor");
        }
        try(var c=owner()){
            assertThat(count(c,"select count(*) from fee_plan where school_id=? and id=? and revision=0 and not published",f.school(),prior)).isOne();
            assertThat(count(c,"select count(*) from fee_plan where school_id=?",f.school())).isOne();
            assertThat(count(c,"select count(*) from fee_plan_line where school_id=?",f.school())).isZero();
            assertThat(count(c,"select count(*) from fee_invoice where school_id=?",f.school())).isZero();
            assertThat(count(c,"select count(*) from audit_event where school_id=? and action='fees.plan.created'",f.school())).isZero();
        }
        empty(peer);
    }

    @Test void actualParentRelationWaitReprovesBeforeMissingYearOrClassResponse()throws Exception{
        for(boolean yearWait:List.of(true,false)){
            var f=fixture(ACTOR);var peer=fixture(PEER);
            try(var blocker=owner();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);
                execute(blocker,"lock table "+(yearWait?"academic_year":"academic_class")+" in access exclusive mode");
                UUID missing=UUID.randomUUID();
                var pending=pool.submit(()->save(f,ACTOR,yearWait?missing:YEAR,yearWait?CLASS:missing).andReturn().getResponse());
                try{
                    await(blocker,yearWait?"from academic_year":"from academic_class");
                    try(var c=owner()){
                        execute(c,"delete from role_permission where school_id=? and role_id=? and permission='fees.manage'",f.school(),f.role());
                    }
                }finally{blocker.rollback();}
                var denied=pending.get(30,TimeUnit.SECONDS);
                assertThat(denied.getStatus()).isEqualTo(403);
                assertThat(denied.getHeader("Cache-Control")).isEqualTo("no-store");
            }
            empty(f);empty(peer);
        }
    }

    @Test void authorizedClassSpecificDraftPreservesExactMoneyDatesCurrencyAndPeerScope()throws Exception{
        var f=fixture(ACTOR);var peer=fixture(PEER);
        save(peer,ACTOR).andExpect(status().isForbidden());
        save(f,READER).andExpect(status().isForbidden());
        save(f,ACTOR).andExpect(status().isCreated()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_JSON)).andExpect(jsonPath("$.plan.yearId").value(YEAR.toString()))
            .andExpect(jsonPath("$.plan.classId").value(CLASS.toString()))
            .andExpect(jsonPath("$.plan.label").value("Synthetic tuition"))
            .andExpect(jsonPath("$.plan.currency").value("INR")).andExpect(jsonPath("$.plan.currencyMinorDigits").value(2))
            .andExpect(jsonPath("$.plan.revision").value(0)).andExpect(jsonPath("$.plan.published").value(false))
            .andExpect(jsonPath("$.totalMinor").value(12595))
            .andExpect(jsonPath("$.lines[0].label").value("Synthetic first"))
            .andExpect(jsonPath("$.lines[0].amountMinor").value(12345)).andExpect(jsonPath("$.lines[0].dueOn").value("2032-02-29"))
            .andExpect(jsonPath("$.lines[1].label").value("Synthetic second"))
            .andExpect(jsonPath("$.lines[1].amountMinor").value(250)).andExpect(jsonPath("$.lines[1].dueOn").value("2032-06-01"));
        save(f,ACTOR).andExpect(status().isConflict()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_PROBLEM_JSON));
        try(var io=owner()){
            assertThat(count(io,"select count(*) from fee_plan where school_id=? and year_id=? and class_id=? and label='Synthetic tuition' and currency='INR' and not published and revision=0",f.school(),YEAR,CLASS)).isEqualTo(1);
            assertThat(count(io,"select count(*) from fee_plan_line where school_id=?",f.school())).isEqualTo(2);
            assertThat(count(io,"select count(*) from fee_plan_line where school_id=? and position=1 and label='Synthetic first' and amount_minor=12345 and due_on=date '2032-02-29'",f.school())).isEqualTo(1);
            assertThat(count(io,"select count(*) from fee_plan_line where school_id=? and position=2 and label='Synthetic second' and amount_minor=250 and due_on=date '2032-06-01'",f.school())).isEqualTo(1);
            assertThat(count(io,"select count(*) from audit_event a join fee_plan p on p.school_id=a.school_id and p.id=a.resource_id where a.school_id=? and a.action='fees.plan.created' and a.actor_subject=?",f.school(),ACTOR)).isEqualTo(1);
            assertThat(count(io,"select count(*) from fee_invoice where school_id=?",f.school())).isZero();
        }
        empty(peer);
    }
    private ResultActions save(Fixture f,String actor)throws Exception{return save(f,actor,YEAR,CLASS);}
    private ResultActions save(Fixture f,String actor,UUID year,UUID clazz)throws Exception{
        return mvc.perform(post(f.path()).with(jwt().jwt(j->j.subject(actor))).contentType(MediaType.APPLICATION_JSON).content("""
            {"yearId":"%s","classId":"%s","label":" Synthetic tuition ","currency":"INR","lines":[
                {"label":" Synthetic first ","amountMinor":12345,"dueOn":"2032-02-29"},
                {"label":"Synthetic second","amountMinor":250,"dueOn":"2032-06-01"}]}
            """.formatted(year,clazz)));
    }
    private static Fixture fixture(String actor)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID(),readerRole=UUID.randomUUID();
        try(var io=owner()){
            io.setAutoCommit(false);
            execute(io,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic fee creation','#164E63','UTC','en-IN',false)",school,"synthetic-fee-create-"+school);
            execute(io,"insert into school_membership(school_id,subject) values (?,?),(?,?)",school,actor,school,READER);
            execute(io,"insert into school_role(school_id,id,label) values (?,?,'Synthetic manager'),(?,?,'Synthetic reader')",school,role,school,readerRole);
            execute(io,"insert into membership_role(school_id,subject,role_id) values (?,?,?),(?,?,?)",school,actor,role,school,READER,readerRole);
            for(String permission:List.of("fees.manage","fees.read"))execute(io,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,permission);
            execute(io,"insert into role_permission(school_id,role_id,permission) values (?,?,'fees.read')",school,readerRole);
            execute(io,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',date '2032-01-01',date '2032-12-31')",school,YEAR);
            execute(io,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A')",school,YEAR,CLASS);
            io.commit();
        }
        return new Fixture(school,role,actor);
    }
    private static void empty(Fixture f)throws Exception{
        try(var io=owner()){
            assertThat(count(io,"select count(*) from fee_plan where school_id=?",f.school())).isZero();
            assertThat(count(io,"select count(*) from fee_plan_line where school_id=?",f.school())).isZero();
            assertThat(count(io,"select count(*) from fee_invoice where school_id=?",f.school())).isZero();
            assertThat(count(io,"select count(*) from audit_event where school_id=? and action='fees.plan.created'",f.school())).isZero();
        }
    }
    private static void await(Connection blocker,String marker)throws Exception{
        long pid=count(blocker,"select pg_backend_pid()"),deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(blocker,"select count(*) from pg_stat_activity where ?=any(pg_blocking_pids(pid)) and wait_event_type='Lock' and query ilike ?",pid,"%"+marker+"%")==0){
            if(System.nanoTime()>=deadline)throw new AssertionError("No expected blocked statement: "+marker);
            Thread.sleep(25);execute(blocker,"select pg_stat_clear_snapshot()");
        }
    }
    private static Connection owner()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static long count(Connection io,String sql,Object...args)throws Exception{
        try(var p=io.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var r=p.executeQuery()){r.next();return r.getLong(1);}}
    }
    private static void execute(Connection io,String sql,Object...args)throws Exception{
        try(var p=io.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
}
