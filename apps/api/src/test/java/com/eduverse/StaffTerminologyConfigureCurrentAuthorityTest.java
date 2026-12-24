package com.eduverse;

import java.sql.Connection;
import java.sql.DriverManager;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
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
@Import(StaffTerminologyConfigureCurrentAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class StaffTerminologyConfigureCurrentAuthorityTest {
    private static final String CONFIG="synthetic-terminology-configure",READER="synthetic-terminology-read",PEER="synthetic-terminology-peer";
    @Autowired MockMvc mvc;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture only");};}}
    record Fixture(UUID school,UUID configureRole,String actor){
        String root(){return "/api/v1/schools/"+school+"/staff-terminology";}
    }

    @Test void exactReceiptPreservesClosedOptionsAndNoOpWithoutOtherChanges()throws Exception{
        var f=fixture(CONFIG);var peer=fixture(PEER);var peerBefore=stored(peer);var branding=school(f);
        var initial=stored(f);
        write(f,READER,0,"GRADE","DIVISION").andExpect(status().isForbidden());
        write(f,PEER,0,"GRADE","DIVISION").andExpect(status().isForbidden());
        write(f,CONFIG,0,"CLASS","SECTION").andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.revision").value(0));
        assertThat(stored(f)).isEqualTo(initial);
        write(f,CONFIG,0,"GRADE","DIVISION").andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.revision").value(1))
            .andExpect(jsonPath("$.schoolLocale").value("en-IN")).andExpect(jsonPath("$.appliesToLocale").value(true))
            .andExpect(jsonPath("$.profile.classTerm").value("GRADE")).andExpect(jsonPath("$.profile.sectionTerm").value("DIVISION"))
            .andExpect(jsonPath("$.labels.classSingular").value("Grade")).andExpect(jsonPath("$.labels.classPlural").value("Grades"))
            .andExpect(jsonPath("$.labels.sectionSingular").value("Division")).andExpect(jsonPath("$.labels.sectionPlural").value("Divisions"));
        read(f,READER).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1))
            .andExpect(jsonPath("$.profile.classTerm").value("GRADE"));
        var saved=stored(f);
        write(f,CONFIG,0,"GRADE","DIVISION").andExpect(status().isConflict());
        write(f,CONFIG,1,"GRADE","DIVISION").andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1));
        assertThat(stored(f)).isEqualTo(saved);
        assertThat(school(f)).isEqualTo(branding);
        try(var c=db()){
            assertThat(count(c,"select count(*) from audit_event where school_id=? and action='school.staff-terminology.changed' and actor_subject=? and resource_id=?",f.school(),CONFIG,f.school())).isOne();
        }
        assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    @Test void realProfileNoOpAndStaleWaitCannotReturnAfterConfigureGrantLoss()throws Exception{
        for(String mode:List.of("no-op","stale","row-update","audit-insert","audit-update")){
            var f=fixture(CONFIG);var peer=fixture(PEER);
            if(!mode.equals("audit-insert"))write(f,CONFIG,0,"GRADE","DIVISION").andExpect(status().isOk());
            var before=stored(f);var peerBefore=stored(peer);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                String marker;
                if(mode.equals("row-update")){
                    exec(blocker,"select school_id from school_staff_terminology where school_id=? for update",f.school());
                    marker="%update school_staff_terminology%";
                }else if(mode.startsWith("audit")){
                    exec(blocker,"lock table audit_event in access exclusive mode");
                    marker="%insert into audit_event%";
                }else{
                    exec(blocker,"lock table school_staff_terminology in access exclusive mode");
                    marker="%left join school_staff_terminology%";
                }
                var pending=pool.submit(()->switch(mode){
                    case "no-op"->write(f,CONFIG,1,"GRADE","DIVISION").andReturn().getResponse();
                    case "stale"->write(f,CONFIG,0,"GRADE","DIVISION").andReturn().getResponse();
                    case "audit-insert"->write(f,CONFIG,0,"GRADE","DIVISION").andReturn().getResponse();
                    default->write(f,CONFIG,1,"COHORT","GROUP").andReturn().getResponse();
                });
                try{
                    await(observer,pid,marker,pending);
                    try(var other=db()){
                        switch(mode){
                            case "audit-update"->exec(other,"update school_module_setting set enabled=false where school_id=? and module_key='staff_terminology'",f.school());
                            case "row-update"->exec(other,"update school_membership set active=false where school_id=? and subject=?",f.school(),CONFIG);
                            default->exec(other,"delete from role_permission where school_id=? and role_id=? and permission='staff_terminology.configure'",f.school(),f.configureRole());
                        }
                    }
                }finally{blocker.rollback();}
                var denied=pending.get(30,TimeUnit.SECONDS);
                assertThat(denied.getStatus()).as(mode).isEqualTo(403);
                assertThat(denied.getContentAsString()).doesNotContain("schoolLocale","classTerm","sectionTerm","GRADE","COHORT");
            }
            assertThat(stored(f)).isEqualTo(before);
            assertThat(stored(peer)).isEqualTo(peerBefore);
        }
    }

    private ResultActions write(Fixture f,String actor,int revision,String cls,String section)throws Exception{
        return mvc.perform(put(f.root()).with(jwt().jwt(j->j.subject(actor))).contentType("application/json").content("""
            {"expectedRevision":%d,"expectedSchoolLocale":"en-IN","classTerm":"%s","sectionTerm":"%s"}
            """.formatted(revision,cls,section)));
    }
    private ResultActions read(Fixture f,String actor)throws Exception{
        return mvc.perform(get(f.root()).with(jwt().jwt(j->j.subject(actor))));
    }
    private static Fixture fixture(String actor)throws Exception{
        UUID school=UUID.randomUUID(),config=UUID.randomUUID(),reader=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic terminology','#164E63','UTC','en-IN',false)",school,"synth-terminology-config-"+school);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'staff_terminology',true,1)",school);
            exec(c,"insert into school_membership(school_id,subject) values (?,?),(?,?)",school,actor,school,READER);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic configure'),(?,?,'Synthetic read')",school,config,school,reader);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?),(?,?,?)",school,actor,config,school,READER,reader);
            exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'staff_terminology.configure'),(?,?,'staff_terminology.read')",school,config,school,reader);
            c.commit();
        }
        return new Fixture(school,config,actor);
    }
    private static String school(Fixture f)throws Exception{
        try(var c=db();var p=c.prepareStatement("select to_jsonb(s)::text from school s where id=?")){
            p.setObject(1,f.school());try(var r=p.executeQuery()){r.next();return r.getString(1);}
        }
    }
    private static List<String> stored(Fixture f)throws Exception{
        var result=new ArrayList<String>();result.add(school(f));
        try(var c=db()){
            // Only compare non-authorization state. The revocation itself is intentional.
            for(String table:List.of("school_staff_terminology","academic_year","academic_class","audit_event")){
                try(var p=c.prepareStatement("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                    p.setObject(1,f.school());try(var r=p.executeQuery()){r.next();result.add(r.getString(1));}
                }
            }
        }
        return List.copyOf(result);
    }
    private static void await(Connection observer,long blocker,String marker,Future<?> pending)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(observer,"select count(*) from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and wait_event_type='Lock' and query ilike ?",blocker,marker)==0){
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected terminology wait: "+marker);
            Thread.sleep(50);exec(observer,"select pg_stat_clear_snapshot()");
        }
    }
    private static Connection db()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static void exec(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static long count(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var r=p.executeQuery()){r.next();return r.getLong(1);}}
    }
}
