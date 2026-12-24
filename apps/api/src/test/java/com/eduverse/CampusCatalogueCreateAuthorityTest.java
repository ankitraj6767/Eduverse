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

/** Synthetic campus catalogue registration only; no physical assignment or campus-grant behavior. */
@SpringBootTest
@AutoConfigureMockMvc(print=MockMvcPrint.NONE,printOnlyOnFailure=false)
@Import(CampusCatalogueCreateAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
class CampusCatalogueCreateAuthorityTest {
    private static final UUID EXISTING=UUID.fromString("a7930000-0000-4000-8000-000000000001");
    private static final String MANAGER="synthetic-campus-create-manager", READER="synthetic-campus-create-reader";
    private static final String INPUT="{\"code\":\" west_01 \",\"label\":\" Cafe\u0301 West \"}";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic campus creation only");};}}
    record Fixture(UUID school,UUID managerRole){
        String root(){return "/api/v1/schools/"+school+"/campuses";}
    }

    @Test void manageOnlyCreatePrivateReceiptAndExactReaderProjectionPreservePeerAndAudit()throws Exception {
        var f=fixture();var peer=fixture();
        var peerBefore=snapshot(peer);
        create(f,READER,INPUT).andExpect(status().isForbidden());
        var created=wire(create(f,MANAGER,INPUT),201);
        fields(created,"id","revision");
        assertThat(created.get("revision").isIntegralNumber()&&created.get("revision").asLong()==0).isTrue();
        UUID id=UUID.fromString(created.get("id").asText());
        assertThat(id).isNotEqualTo(EXISTING);
        read(f,id,MANAGER).andExpect(status().isForbidden());
        var actual=wire(read(f,id,READER),200);
        fields(actual,"id","code","label","state","revision");
        assertThat(actual).isEqualTo(json.createObjectNode().put("id",id.toString()).put("code","WEST_01")
            .put("label","Café West").put("state","ACTIVE").put("revision",0));
        var saved=snapshot(f);
        create(f,MANAGER,"{\"code\":\"WEST_01\",\"label\":\"Different label\"}").andExpect(status().isConflict());
        assertThat(snapshot(f)).isEqualTo(saved);
        assertThat(snapshot(peer)).isEqualTo(peerBefore);
        read(peer,id,READER).andExpect(status().isNotFound());
        try(var c=db()){
            assertThat(count(c,"select count(*) from school_campus where school_id=?",f.school())).isEqualTo(2);
            assertThat(count(c,"select count(*) from audit_event where school_id=? and actor_subject=? and action='campus.created' and resource_id=? and target_subject is null and target_resource_id is null",f.school(),MANAGER,id)).isEqualTo(1);
            assertThat(count(c,"select count(*) from audit_event where school_id=?",f.school())).isEqualTo(1);
        }
    }

    @Test void lateAuditWaitRollsBackCreateOnCurrentManageGrantMemberOrSchoolLoss()throws Exception{
        for(String lost:List.of("grant","member","school")){
            var f=fixture();var peer=fixture();
            var before=snapshot(f);var peerBefore=snapshot(peer);
            try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);
                exec(blocker,"lock table audit_event in access exclusive mode");
                var pending=pool.submit(()->create(f,MANAGER,INPUT).andReturn().getResponse());
                try{
                    await(blocker,"insert into audit_event");
                    try(var owner=db()){
                        exec(owner,"set lock_timeout='5s'");
                        if(lost.equals("grant"))exec(owner,"delete from role_permission where school_id=? and role_id=? and permission='campuses.directory.manage'",f.school(),f.managerRole());
                        else if(lost.equals("member"))exec(owner,"update school_membership set active=false where school_id=? and subject=?",f.school(),MANAGER);
                        else exec(owner,"update school set active=false where id=?",f.school());
                    }
                }finally{blocker.rollback();}
                assertThat(pending.get(30,TimeUnit.SECONDS).getStatus()).isEqualTo(403);
            }
            assertThat(snapshot(f)).isEqualTo(before);assertThat(snapshot(peer)).isEqualTo(peerBefore);
            try(var c=db()){
                assertThat(count(c,"select count(*) from school_campus where school_id=? and code='WEST_01'",f.school())).isZero();
                assertThat(count(c,"select count(*) from audit_event where school_id=?",f.school())).isZero();
                if(lost.equals("grant"))exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'campuses.directory.manage')",f.school(),f.managerRole());
                else if(lost.equals("member"))exec(c,"update school_membership set active=true where school_id=? and subject=?",f.school(),MANAGER);
                else exec(c,"update school set active=true where id=?",f.school());
            }
            var res=wire(create(f,MANAGER,INPUT),201);fields(res,"id","revision");
            assertThat(snapshot(peer)).isEqualTo(peerBefore);
        }
    }

    @Test void realModuleWaitReprovesDisabledCatalogueBeforeWrite()throws Exception {
        var f=fixture();var peer=fixture();
        var before=snapshot(f);var peerBefore=snapshot(peer);
        try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            exec(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:school-module:"+f.school()+":campuses");
            var pending=pool.submit(()->create(f,MANAGER,INPUT).andReturn().getResponse());
            try{
                await(blocker,"pg_advisory_xact_lock_shared");
                exec(blocker,"update school_module_setting set enabled=false,revision=revision+1 where school_id=? and module_key='campuses'",f.school());
                blocker.commit();
            }finally{blocker.rollback();}
            assertThat(pending.get(30,TimeUnit.SECONDS).getStatus()).isEqualTo(403);
        }
        assertThat(snapshot(f)).isEqualTo(before);assertThat(snapshot(peer)).isEqualTo(peerBefore);
        create(f,MANAGER,INPUT).andExpect(status().isForbidden());
        try(var owner=db()){
            exec(owner,"update school_module_setting set enabled=true,revision=revision+1 where school_id=? and module_key='campuses'",f.school());
        }
        fields(wire(create(f,MANAGER,INPUT),201),"id","revision");
        assertThat(snapshot(peer)).isEqualTo(peerBefore);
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
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic campus creation','#164E63','UTC','en-IN',false)",school,"synthetic-campus-create-"+school);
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
            if(System.nanoTime()>=deadline)throw new AssertionError("No exact blocked campus creation");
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
