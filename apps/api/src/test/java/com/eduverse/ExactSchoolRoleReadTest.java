package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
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
@Import(ExactSchoolRoleReadTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class ExactSchoolRoleReadTest {
    private static final UUID TARGET=UUID.fromString("a1400000-0000-4000-8000-000000000001");
    private static final String MANAGER="synthetic-exact-role-manager",PEER="synthetic-exact-role-peer",READER="synthetic-exact-role-reader";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic role read only");};}}
    record Fixture(UUID school,UUID role,String actor){
        String base(){return "/api/v1/schools/"+school+"/roles";}
        String path(){return base()+"/"+TARGET;}
    }
    @Test void knownRoleBeyondListCapUsesExistingAuthorityAndNeverExposesMembers()throws Exception{
        var f=fixture(MANAGER,true);var peer=fixture(PEER,false);
        var list=json.readTree(mvc.perform(get(f.base()).with(jwt().jwt(j->j.subject(MANAGER)))).andExpect(status().isOk())
            .andExpect(jsonPath("$.length()").value(200)).andReturn().getResponse().getContentAsString());
        for(var item:list)assertThat(item.path("id").asText()).isNotEqualTo(TARGET.toString());
        var exact=json.readTree(read(f,MANAGER).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.id").value(TARGET.toString())).andExpect(jsonPath("$.label").value("zz-known-role"))
            .andExpect(jsonPath("$.revision").value(7)).andExpect(jsonPath("$.permissions.length()").value(2))
            .andExpect(jsonPath("$.permissions[0]").value("calendar.read"))
            .andExpect(jsonPath("$.permissions[1]").value("learning.courses.manage")).andReturn().getResponse().getContentAsString());
        assertThat(exact.size()).isEqualTo(4);
        assertThat(exact.toString()).doesNotContain(MANAGER,READER,"subject","members","grantable");
        read(peer,PEER).andExpect(status().isOk()).andExpect(jsonPath("$.id").value(TARGET.toString()))
            .andExpect(jsonPath("$.label").value("zz-peer-role")).andExpect(jsonPath("$.permissions[0]").value("students.read"));
        read(peer,MANAGER).andExpect(status().isForbidden());read(f,READER).andExpect(status().isForbidden());
        mvc.perform(get(f.path())).andExpect(status().isUnauthorized());
        mvc.perform(get(f.base()+"/"+UUID.randomUUID()).with(jwt().jwt(j->j.subject(MANAGER)))).andExpect(status().isNotFound());
        mvc.perform(get(f.path()+"?unknown=1").with(jwt().jwt(j->j.subject(MANAGER)))).andExpect(status().isBadRequest());
        mvc.perform(get(f.path()).param("unknown","1").with(jwt().jwt(j->j.subject(MANAGER)))).andExpect(status().isBadRequest());
        assertUnchanged(f,true);assertUnchanged(peer,false);
    }
    @Test void actualTenantRoleLockWaitThenManagerGrantLossDeniesCurrentExactRead()throws Exception{
        var f=fixture(MANAGER,false);
        try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            exec(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","roles:"+f.school());
            var pending=pool.submit(()->read(f,MANAGER).andReturn().getResponse().getStatus());
            try{
                await(blocker,"tenant_lock");
                try(var c=db()){exec(c,"delete from role_permission where school_id=? and role_id=? and permission='schools.roles.manage'",f.school(),f.role());}
            }finally{blocker.rollback();}
            assertThat(pending.get(20,TimeUnit.SECONDS)).isEqualTo(403);
        }
        read(f,MANAGER).andExpect(status().isForbidden());
        assertUnchanged(f,false);
    }
    private ResultActions read(Fixture f,String actor)throws Exception{return mvc.perform(get(f.path()).with(jwt().jwt(j->j.subject(actor))));}
    private static Fixture fixture(String actor,boolean wide)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID(),readerRole=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic role read','#164E63','UTC','en-IN',false)",school,"synthetic-role-read-"+school);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'learning',false,1)",school);
            exec(c,"insert into school_membership(school_id,subject) values (?,?),(?,?)",school,actor,school,READER);
            exec(c,"insert into school_role(school_id,id,label,revision) values (?,?,'00-manager',0),(?,?,'01-reader',0),(?,?,?,7)",
                school,role,school,readerRole,school,TARGET,wide?"zz-known-role":"zz-peer-role");
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?),(?,?,?)",school,actor,role,school,READER,readerRole);
            exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'schools.roles.manage'),(?,?,'students.read')",school,role,school,readerRole);
            if(wide){
                exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'calendar.read'),(?,?,'learning.courses.manage')",school,TARGET,school,TARGET);
                // More roles than the existing list cap. All IDs are
                // synthetic and globally random; the target remains exact.
                for(int i=0;i<201;i++)exec(c,"insert into school_role(school_id,id,label) values (?,?,?)",school,UUID.randomUUID(),"aa-%03d".formatted(i));
            }else exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'students.read')",school,TARGET);
            c.commit();
        }
        return new Fixture(school,role,actor);
    }
    private static void assertUnchanged(Fixture f,boolean wide)throws Exception{
        try(var c=db()){
            assertThat(count(c,"select count(*) from school_role where school_id=? and id=? and revision=7 and label=?",f.school(),TARGET,wide?"zz-known-role":"zz-peer-role")).isEqualTo(1);
            assertThat(count(c,"select count(*) from role_permission where school_id=? and role_id=?",f.school(),TARGET)).isEqualTo(wide?2:1);
            assertThat(count(c,"select count(*) from membership_role where school_id=?",f.school())).isEqualTo(2);
            assertThat(count(c,"select count(*) from membership_role where school_id=? and role_id=?",f.school(),TARGET)).isZero();
            assertThat(count(c,"select count(*) from audit_event where school_id=?",f.school())).isZero();
        }
    }
    private static void await(Connection blocker,String marker)throws Exception{
        long pid=count(blocker,"select pg_backend_pid()"),deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(blocker,"select count(*) from pg_stat_activity where ?=any(pg_blocking_pids(pid)) and wait_event_type='Lock' and query ilike ?",pid,"%"+marker+"%")==0){
            if(System.nanoTime()>=deadline)throw new AssertionError("No exact blocked statement: "+marker);
            Thread.sleep(25);exec(blocker,"select pg_stat_clear_snapshot()");
        }
    }
    private static Connection db()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static long count(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var r=p.executeQuery()){r.next();return r.getLong(1);}}
    }
    private static void exec(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
}
