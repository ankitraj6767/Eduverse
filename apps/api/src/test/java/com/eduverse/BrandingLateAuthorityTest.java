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
@Import(BrandingLateAuthorityTest.ClaimsOnly.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class BrandingLateAuthorityTest {
    private static final UUID ROW=id(1),AUDIT=id(2),NORMAL=id(3),ROLE=id(4);
    private static final String ACTOR="synthetic-branding-late-manager";
    @Autowired MockMvc mvc;

    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture only");};}
    }

    @BeforeAll void seed()throws Exception{
        try(var db=owner()){
            db.setAutoCommit(false);
            for(var school:List.of(ROW,AUDIT,NORMAL)){
                execute(db,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic original','#164E63','UTC','en-IN',false)",
                    school,"synthetic-branding-late-"+school.toString().substring(34));
                execute(db,"insert into school_membership(school_id,subject) values (?,?)",school,ACTOR);
                execute(db,"insert into school_role(school_id,id,label) values (?,?,'Synthetic manager')",school,ROLE);
                execute(db,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,ACTOR,ROLE);
                execute(db,"insert into role_permission(school_id,role_id,permission) values (?,?,'schools.brand.configure')",school,ROLE);
            }
            db.commit();
        }
    }

    @Test void exactSchoolRowWaitThenGrantLossRollsBackBranding(){
        deniedAfterWait(ROW,false);
    }

    @Test void actualLateAuditWaitThenGrantLossRollsBackBranding(){
        deniedAfterWait(AUDIT,true);
    }

    private void deniedAfterWait(UUID school,boolean audit){
        try(var blocker=owner();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            if(audit)execute(blocker,"lock table audit_event in access exclusive mode");
            else execute(blocker,"select id from school where id=? for update",school);
            var pending=pool.submit(()->save(school).andReturn().getResponse().getStatus());
            try{
                await(blocker,audit?"insert into audit_event":"update school set display_name");
                try(var other=owner()){
                    execute(other,"delete from membership_role where school_id=? and subject=? and role_id=?",school,ACTOR,ROLE);
                }
            }finally{blocker.rollback();}
            assertThat(pending.get(15,TimeUnit.SECONDS)).isEqualTo(403);
            assertOriginal(school);
        }catch(Exception failure){throw new IllegalStateException(failure);}
    }

    @Test void nativeAuthorizedCasRemainsUnchanged()throws Exception{
        save(NORMAL).andExpect(status().isOk()).andExpect(jsonPath("$.brandRevision").value(1))
            .andExpect(jsonPath("$.displayName").value("Synthetic changed")).andExpect(jsonPath("$.publicEnabled").value(true));
        save(NORMAL).andExpect(status().isConflict());
        try(var db=owner()){
            assertThat(count(db,"select count(*) from school where id=? and display_name='Synthetic changed' and brand_color='#654321' and timezone='Asia/Kolkata' and locale='en-IN' and public_enabled and brand_revision=1",NORMAL)).isEqualTo(1);
            assertThat(count(db,"select count(*) from audit_event where school_id=? and action='school.branding.updated' and actor_subject=? and resource_id=?",NORMAL,ACTOR,NORMAL)).isEqualTo(1);
        }
    }

    private ResultActions save(UUID school)throws Exception{
        return mvc.perform(put("/api/v1/schools/"+school+"/branding").with(jwt().jwt(j->j.subject(ACTOR)))
            .contentType(MediaType.APPLICATION_JSON).content("""
                {"displayName":"Synthetic changed","brandColor":"#654321","timezone":"Asia/Kolkata","locale":"en-IN","publicEnabled":true,"expectedRevision":0}
                """));
    }

    private static void assertOriginal(UUID school)throws Exception{
        try(var db=owner()){
            assertThat(count(db,"select count(*) from school where id=? and display_name='Synthetic original' and brand_color='#164E63' and timezone='UTC' and locale='en-IN' and not public_enabled and brand_revision=0",school)).isEqualTo(1);
            assertThat(count(db,"select count(*) from audit_event where school_id=? and action='school.branding.updated'",school)).isZero();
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
    private static UUID id(int n){return UUID.fromString("a132f0af-8f27-4018-8000-%012d".formatted(n));}
}
