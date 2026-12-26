package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.Set;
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

/** Synthetic campus creation observation only; no physical assignment or campus-grant behavior. */
@SpringBootTest
@AutoConfigureMockMvc(print=MockMvcPrint.NONE,printOnlyOnFailure=false)
@Import(CampusCatalogueCreationObservationTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
class CampusCatalogueCreationObservationTest {
    private static final UUID EXISTING=UUID.fromString("a7940000-0000-4000-8000-000000000001");
    private static final String MANAGER="synthetic-campus-observe-manager", READER="synthetic-campus-observe-reader";
    private static final String INPUT="{\"code\":\" west_01 \",\"label\":\" Cafe\u0301 West \"}";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic campus creation only");};}}
    record Fixture(UUID school,UUID managerRole){
        String root(){return "/api/v1/schools/"+school+"/campuses";}
    }

    @Test void canonicalMatchingObservationIsPrivateAndReadOnly()throws Exception{
        var f=fixture();var peer=fixture();
        var peerBefore=snapshot(peer);
        var created=wire(create(f,MANAGER,INPUT),201);
        observe(f,MANAGER,INPUT).andExpect(status().isForbidden());
        observe(f,READER,INPUT).andExpect(status().isForbidden());
        grantRead(f);
        var before=snapshot(f);
        var observed=wire(observe(f,MANAGER,INPUT),200);
        fields(observed,"id","revision");
        assertThat(observed).isEqualTo(created);
        assertThat(wire(observe(f,MANAGER,"{\"code\":\"WEST_01\",\"label\":\"Café West\"}"),200)).isEqualTo(created);
        observe(f,MANAGER,"{\"code\":\"WEST_01\",\"label\":\"Different label\"}").andExpect(status().isNotFound()).andExpect(header().string("Cache-Control","no-store"));
        grantRead(peer);
        observe(peer,MANAGER,INPUT).andExpect(status().isNotFound()).andExpect(header().string("Cache-Control","no-store"));
        assertThat(snapshot(f)).isEqualTo(before);
        assertThat(snapshot(peer)).isEqualTo(peerBefore);
    }

    @Test void pastRevisionOrRetiredRowNeverMatchesInitialObservation()throws Exception{
        var f=fixture();
        grantRead(f);
        var id=wire(create(f,MANAGER,INPUT),201).get("id").asText();
        mvc.perform(put(f.root()+"/"+id+"/label").with(jwt().jwt(j->j.subject(MANAGER))).contentType(MediaType.APPLICATION_JSON)
            .content("{\"label\":\"New Label\",\"expectedRevision\":0}")).andExpect(status().isOk());
        var before=snapshot(f);
        observe(f,MANAGER,INPUT).andExpect(status().isNotFound());
        observe(f,MANAGER,"{\"code\":\"WEST_01\",\"label\":\"New Label\"}").andExpect(status().isNotFound());
        assertThat(snapshot(f)).isEqualTo(before);
        var other=wire(create(f,MANAGER,"{\"code\":\"OTHER\",\"label\":\"Other Campus\"}"),201).get("id").asText();
        mvc.perform(put(f.root()+"/"+other+"/retirement").with(jwt().jwt(j->j.subject(MANAGER))).contentType(MediaType.APPLICATION_JSON)
            .content("{\"expectedRevision\":0}")).andExpect(status().isOk());
        before=snapshot(f);
        observe(f,MANAGER,"{\"code\":\"OTHER\",\"label\":\"Other Campus\"}").andExpect(status().isNotFound());
        assertThat(snapshot(f)).isEqualTo(before);
    }

    @Test void malformedInputAndDisabledModuleDoNotObserve()throws Exception{
        var f=fixture();grantRead(f);
        var before=snapshot(f);
        for(String invalid:List.of("{\"code\":\"a\",\"code\":\"b\",\"label\":\"Site\"}",
                "{\"code\":\"a\",\"label\":\"Site\",\"extra\":true}",
                "{\"code\":\"invalid slash\",\"label\":\"Site\"}")){
            observe(f,MANAGER,invalid).andExpect(status().isBadRequest());
        }
        try(var c=db()){
            exec(c,"update school_module_setting set enabled=false,revision=revision+1 where school_id=? and module_key='campuses'",f.school());
        }
        observe(f,MANAGER,INPUT).andExpect(status().isForbidden());
        assertThat(snapshot(f)).isEqualTo(before);
    }

    @Test void realWaitReprovesBothGrantsSchoolAndMembershipBeforeReturning()throws Exception{
        for(String lost:List.of("campuses.directory.read","campuses.directory.manage","member","school")){
            var f=fixture();var peer=fixture();grantRead(f);
            var created=wire(create(f,MANAGER,INPUT),201);
            var before=snapshot(f);var peerBefore=snapshot(peer);
            try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);
                exec(blocker,"lock table school_campus in access exclusive mode");
                var pending=pool.submit(()->observe(f,MANAGER,INPUT).andReturn().getResponse());
                try{
                    await(blocker,"school_campus where school_id");
                    try(var owner=db()){
                        exec(owner,"set lock_timeout='5s'");
                        if(lost.startsWith("campuses."))exec(owner,"delete from role_permission where school_id=? and role_id=? and permission=?",f.school(),f.managerRole(),lost);
                        else if(lost.equals("member"))exec(owner,"update school_membership set active=false where school_id=? and subject=?",f.school(),MANAGER);
                        else exec(owner,"update school set active=false where id=?",f.school());
                    }
                }finally{blocker.rollback();}
                assertThat(pending.get(30,TimeUnit.SECONDS).getStatus()).isEqualTo(403);
            }
            assertThat(snapshot(f)).isEqualTo(before);
            assertThat(snapshot(peer)).isEqualTo(peerBefore);
            try(var owner=db()){
                if(lost.startsWith("campuses."))exec(owner,"insert into role_permission(school_id,role_id,permission) values(?,?,?)",f.school(),f.managerRole(),lost);
                else if(lost.equals("member"))exec(owner,"update school_membership set active=true where school_id=? and subject=?",f.school(),MANAGER);
                else exec(owner,"update school set active=true where id=?",f.school());
            }
            assertThat(wire(observe(f,MANAGER,INPUT),200)).isEqualTo(created);
            assertThat(snapshot(f)).isEqualTo(before);
        }
    }

    @Test void realRowWaitObservesLaterRevisionInsteadOfStaleInitialState()throws Exception{
        var f=fixture();grantRead(f);
        var id=UUID.fromString(wire(create(f,MANAGER,INPUT),201).get("id").asText());
        try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            exec(blocker,"update school_campus set label='New Site',revision=revision+1 where school_id=? and id=?",f.school(),id);
            var pending=pool.submit(()->observe(f,MANAGER,INPUT).andReturn().getResponse());
            try{
                await(blocker,"school_campus where school_id");
                blocker.commit();
            }finally{blocker.rollback();}
            assertThat(pending.get(30,TimeUnit.SECONDS).getStatus()).isEqualTo(404);
        }
        var before=snapshot(f);
        observe(f,MANAGER,"{\"code\":\"WEST_01\",\"label\":\"New Site\"}").andExpect(status().isNotFound());
        assertThat(snapshot(f)).isEqualTo(before);
        try(var c=db()){
            assertThat(count(c,"select count(*) from audit_event where school_id=?",f.school())).isEqualTo(1);
        }
    }

    @Test void realModuleWaitReprovesEnabledStateBeforeObservation()throws Exception{
        var f=fixture();grantRead(f);
        var created=wire(create(f,MANAGER,INPUT),201);
        var before=snapshot(f);
        try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            exec(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:school-module:"+f.school()+":campuses");
            var pending=pool.submit(()->observe(f,MANAGER,INPUT).andReturn().getResponse());
            try{
                await(blocker,"pg_advisory_xact_lock_shared");
                exec(blocker,"update school_module_setting set enabled=false,revision=revision+1 where school_id=? and module_key='campuses'",f.school());
                blocker.commit();
            }finally{blocker.rollback();}
            assertThat(pending.get(30,TimeUnit.SECONDS).getStatus()).isEqualTo(403);
        }
        assertThat(snapshot(f)).isEqualTo(before);
        try(var c=db()){
            exec(c,"update school_module_setting set enabled=true,revision=revision+1 where school_id=? and module_key='campuses'",f.school());
        }
        assertThat(wire(observe(f,MANAGER,INPUT),200)).isEqualTo(created);
        assertThat(snapshot(f)).isEqualTo(before);
    }

    private ResultActions observe(Fixture f,String actor,String input)throws Exception{
        return mvc.perform(post(f.root()+"/creation/observation").with(jwt().jwt(j->j.subject(actor))).contentType(MediaType.APPLICATION_JSON).content(input));
    }

    private static void grantRead(Fixture f)throws Exception{
        try(var c=db()){exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'campuses.directory.read')",f.school(),f.managerRole());}
    }

    private ResultActions create(Fixture f,String actor,String input)throws Exception{
        return mvc.perform(post(f.root()).with(jwt().jwt(j->j.subject(actor))).contentType(MediaType.APPLICATION_JSON).content(input));
    }
    private ResultActions read(Fixture f,UUID id,String actor)throws Exception{
        return mvc.perform(get(f.root()+"/"+id).with(jwt().jwt(j->j.subject(actor))));
    }
    private com.fasterxml.jackson.databind.JsonNode wire(ResultActions result,int status)throws Exception{
        var response=result.andExpect(status().is(status)).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_JSON)).andReturn().getResponse();
        assertThat(response.getHeader("Content-Range")).isNull();
        assertThat(response.getContentAsByteArray().length).isBetween(1,4096);
        return json.reader().with(com.fasterxml.jackson.core.JsonParser.Feature.STRICT_DUPLICATE_DETECTION)
            .with(com.fasterxml.jackson.databind.DeserializationFeature.FAIL_ON_TRAILING_TOKENS).readTree(response.getContentAsByteArray());
    }
    private static void fields(com.fasterxml.jackson.databind.JsonNode node,String...expected){
        assertThat(node.isObject()).isTrue();
        var names=new HashSet<String>();node.fieldNames().forEachRemaining(names::add);
        assertThat(names).isEqualTo(Set.of(expected));
    }
    private static Fixture fixture()throws Exception{
        UUID school=UUID.randomUUID(),manager=UUID.randomUUID(),reader=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic campus creation','#164E63','UTC','en-IN',false)",school,"synthetic-campus-observe-"+school);
            exec(c,"insert into school_membership(school_id,subject) values (?,?),(?,?)",school,MANAGER,school,READER);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic manager'),(?,?,'Synthetic reader')",school,manager,school,reader);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?),(?,?,?)",school,MANAGER,manager,school,READER,reader);
            exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'campuses.directory.manage'),(?,?,'campuses.directory.read')",school,manager,school,reader);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'campuses',true,1)",school);
            exec(c,"insert into school_campus(school_id,id,code,label) values (?,?,'EXISTING','Synthetic existing campus')",school,EXISTING);
            c.commit();return new Fixture(school,manager);
        }
    }
    private static List<String> snapshot(Fixture f)throws Exception{
        try(var c=db()){
            List<String> result=new ArrayList<>();
            for(String table:List.of("school_campus","audit_event","student","student_placement","membership_role","school_campus_access_grant")){
                try(var p=c.prepareStatement("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                    p.setObject(1,f.school());
                    try(var rows=p.executeQuery()){rows.next();result.add(rows.getString(1));}
                }
            }
            return List.copyOf(result);
        }
    }
    private static void await(Connection blocker,String marker)throws Exception{
        long pid=count(blocker,"select pg_backend_pid()"),deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(blocker,"select count(*) from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and usename='edu_app' and datname=current_database() and wait_event_type='Lock' and query ilike ?",pid,"%"+marker+"%")==0){
            if(System.nanoTime()>=deadline)throw new AssertionError("No exact blocked campus observation");
            Thread.sleep(25);exec(blocker,"select pg_stat_clear_snapshot()");
        }
    }
    private static Connection db()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static long count(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var rows=p.executeQuery()){rows.next();return rows.getLong(1);}}
    }
    private static void exec(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
}
