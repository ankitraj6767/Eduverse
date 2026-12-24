package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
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
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

/** Existing private category metadata creation only. Ticket and queue state are canaries. */
@SpringBootTest
@AutoConfigureMockMvc(print=MockMvcPrint.NONE,printOnlyOnFailure=false)
@Import(HelpdeskCategoryCreateCurrentAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class HelpdeskCategoryCreateCurrentAuthorityTest {
    static final UUID FIRST=id(1),CATEGORY=id(2),TICKET=id(3);
    static final String MANAGER="synthetic-category-create-manager",PEER="synthetic-category-create-peer",
        QUEUE="synthetic-category-create-queue",OWNER="synthetic-category-create-owner";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic category creation identities");};}}
    record Fixture(UUID school,UUID role,String manager){
        String path(){return "/api/v1/schools/"+school+"/helpdesk/categories";}
    }

    @Test void exactCurrentManagerPrivateCreateAndReadbackPreserveExistingTicketHistoryAndPeer()throws Exception{
        var f=fixture(MANAGER);var peer=fixture(PEER);
        var before=stored(f);var peerBefore=stored(peer);
        denied(create(f,QUEUE,"NEW","Unauthorized synthetic category"),403);
        denied(create(peer,MANAGER,"NEW","Unauthorized synthetic category"),403);
        var created=wire(create(f,MANAGER," new_01 "," Synthetic new category "),201);
        UUID id=UUID.fromString(created.get("id").asText());
        assertThat(id).isNotIn(FIRST,CATEGORY,TICKET);
        assertThat(created).isEqualTo(json.createObjectNode().put("id",id.toString()).put("code","NEW_01")
            .put("label","Synthetic new category").put("enabled",true).put("revision",0));
        var read=wire(mvc.perform(get(f.path()+"/"+id).with(auth(MANAGER))),200);
        assertThat(read).isEqualTo(created);
        mvc.perform(get(peer.path()+"/"+id).with(auth(PEER))).andExpect(status().isNotFound());
        var saved=stored(f);
        denied(create(f,MANAGER,"NEW_01","Duplicate synthetic category"),409);
        assertThat(stored(f)).isEqualTo(saved);assertThat(stored(peer)).isEqualTo(peerBefore);
        assertThat(saved.get(1)).isEqualTo(before.get(1));assertThat(saved.get(2)).isEqualTo(before.get(2));
        try(var c=db()){
            assertThat(count(c,"select count(*) from helpdesk_category where school_id=?",f.school())).isEqualTo(3);
            assertThat(count(c,"select count(*) from audit_event where school_id=? and resource_id=? and actor_subject=? and action='helpdesk.category.created' and target_subject is null and target_resource_id is null",f.school(),id,MANAGER)).isEqualTo(1);
            assertThat(count(c,"select count(*) from audit_event where school_id=?",f.school())).isEqualTo(1);
        }
    }

    @Test void actualBlockedCreateAndDuplicateAbsenceReproveCurrentAuthorityBeforeInsertOrConflict()throws Exception{
        late("relation","grant","NEW_01");
        late("relation","member","DEVICE");
    }
    @Test void actualAuditWaitLateGrantMemberModuleOrSchoolLossRollsBackCreation()throws Exception{
        for(String lost:List.of("grant","member","module","school"))late("audit",lost,"NEW_01");
    }
    @Test void actualModuleKeyWaitReprovesCurrentModuleBeforeCategoryWrite()throws Exception{
        late("key","module","NEW_01");
    }

    private void late(String gate,String lost,String code)throws Exception{
        var f=fixture(MANAGER);var peer=fixture(PEER);
        var before=stored(f);var peerBefore=stored(peer);
        try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            String marker;
            if(gate.equals("key")){
                marker="pg_advisory_xact_lock_shared";
                exec(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:school-module:"+f.school()+":helpdesk");
            }else if(gate.equals("relation")){
                marker="insert into helpdesk_category";exec(blocker,"lock table helpdesk_category in access exclusive mode");
            }else{
                marker="insert into audit_event";exec(blocker,"lock table audit_event in access exclusive mode");
            }
            var pending=pool.submit(()->create(f,MANAGER,code,"Synthetic late denied category").andReturn());
            try{
                await(blocker,marker);
                try(var owner=db()){
                    exec(owner,"set lock_timeout='5s'");
                    switch(lost){
                        case "grant" -> exec(owner,"delete from role_permission where school_id=? and role_id=? and permission='helpdesk.categories.manage'",f.school(),f.role());
                        case "member" -> exec(owner,"update school_membership set active=false where school_id=? and subject=?",f.school(),MANAGER);
                        case "module" -> exec(owner,"update school_module_setting set enabled=false where school_id=? and module_key='helpdesk'",f.school());
                        case "school" -> exec(owner,"update school set active=false where id=?",f.school());
                        default -> throw new AssertionError("Unexpected authority witness");
                    }
                }
            }finally{blocker.rollback();}
            assertDenied(pending.get(30,TimeUnit.SECONDS),403);
        }
        assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        try(var c=db()){
            assertThat(count(c,"select count(*) from helpdesk_category where school_id=?",f.school())).isEqualTo(2);
            assertThat(count(c,"select count(*) from audit_event where school_id=?",f.school())).isZero();
            switch(lost){
                case "grant" -> exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'helpdesk.categories.manage')",f.school(),f.role());
                case "member" -> exec(c,"update school_membership set active=true where school_id=? and subject=?",f.school(),MANAGER);
                case "module" -> exec(c,"update school_module_setting set enabled=true where school_id=? and module_key='helpdesk'",f.school());
                case "school" -> exec(c,"update school set active=true where id=?",f.school());
                default -> throw new AssertionError("Unexpected authority witness");
            }
        }
        if(code.equals("DEVICE")){
            denied(create(f,MANAGER,code,"Still duplicate"),409);
            assertThat(stored(f)).isEqualTo(before);
        }else wire(create(f,MANAGER,code,"Synthetic restored category"),201);
        assertThat(stored(peer)).isEqualTo(peerBefore);
        var after=stored(f);
        assertThat(after.get(1)).isEqualTo(before.get(1));assertThat(after.get(2)).isEqualTo(before.get(2));
    }
    private ResultActions create(Fixture f,String actor,String code,String label)throws Exception{
        return mvc.perform(post(f.path()).with(auth(actor)).contentType("application/json")
            .content(json.writeValueAsString(Map.of("code",code,"label",label))));
    }
    private static org.springframework.test.web.servlet.request.RequestPostProcessor auth(String actor){return jwt().jwt(j->j.subject(actor));}
    private com.fasterxml.jackson.databind.JsonNode wire(ResultActions result,int status)throws Exception{
        var response=result.andExpect(status().is(status)).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(content().contentTypeCompatibleWith(org.springframework.http.MediaType.APPLICATION_JSON)).andReturn().getResponse();
        assertThat(response.getHeader("Content-Range")).isNull();
        assertThat(response.getContentAsByteArray().length).isBetween(1,4096);
        var node=json.reader().with(com.fasterxml.jackson.core.JsonParser.Feature.STRICT_DUPLICATE_DETECTION)
            .with(com.fasterxml.jackson.databind.DeserializationFeature.FAIL_ON_TRAILING_TOKENS).readTree(response.getContentAsByteArray());
        fields(node,"id","code","label","enabled","revision");
        return node;
    }
    private void denied(ResultActions result,int status)throws Exception{assertDenied(result.andReturn(),status);}
    private void assertDenied(org.springframework.test.web.servlet.MvcResult result,int status)throws Exception{
        var response=result.getResponse();assertThat(response.getStatus()).isEqualTo(status);
        assertThat(response.getHeader("Cache-Control")).isEqualTo("no-store");
        assertThat(org.springframework.http.MediaType.parseMediaType(response.getContentType())
            .isCompatibleWith(org.springframework.http.MediaType.APPLICATION_PROBLEM_JSON)).isTrue();
        var node=json.readTree(response.getContentAsByteArray());
        fields(node,"type","title","status","instance");
        assertThat(node.get("type").asText()).isEqualTo("about:blank");
        assertThat(node.get("title").asText()).isEqualTo(status==409?"Conflict":"Forbidden");
        assertThat(node.get("status").isIntegralNumber()&&node.get("status").asInt()==status).isTrue();
        assertThat(node.get("instance").asText()).isEqualTo(result.getRequest().getRequestURI());
    }
    private static void fields(com.fasterxml.jackson.databind.JsonNode node,String...expected){
        assertThat(node.isObject()).isTrue();
        var names=new java.util.HashSet<String>();node.fieldNames().forEachRemaining(names::add);
        assertThat(names).isEqualTo(java.util.Set.of(expected));
    }
    private static Fixture fixture(String manager)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID(),queueRole=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic category','#164E63','UTC','en-IN',false)",school,"synth-help-create-"+school);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'helpdesk',true,1)",school);
            exec(c,"insert into school_membership(school_id,subject) values (?,?),(?,?),(?,?)",school,manager,school,QUEUE,school,OWNER);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic manager'),(?,?,'Synthetic queue')",school,role,school,queueRole);
            exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'helpdesk.categories.manage'),(?,?,'helpdesk.queue.read'),(?,?,'helpdesk.queue.manage')",school,role,school,queueRole,school,queueRole);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?),(?,?,?)",school,manager,role,school,QUEUE,queueRole);
            exec(c,"insert into helpdesk_category(school_id,id,code,label) values (?,?,'FIRST','Synthetic first category'),(?,?,'DEVICE','Synthetic original category')",school,FIRST,school,CATEGORY);
            exec(c,"insert into helpdesk_ticket(school_id,id,creator_subject,category_id,category_label,title,body) values (?,?,?,?,'Synthetic original category','Synthetic ticket','Synthetic original body')",school,TICKET,OWNER,CATEGORY);
            exec(c,"insert into helpdesk_ticket_message(school_id,ticket_id,id,seq,author_subject,author_kind,operation_id,body) values (?,?,?,1,?,'MEMBER',?,'Synthetic original note')",school,TICKET,id(5),OWNER,id(6));
            c.commit();return new Fixture(school,role,manager);
        }
    }
    private static List<String> stored(Fixture f)throws Exception{
        try(var c=db()){
            var out=new java.util.ArrayList<String>();
            for(String table:List.of("helpdesk_category","helpdesk_ticket","helpdesk_ticket_message","audit_event")){
                try(var p=c.prepareStatement("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                    p.setObject(1,f.school());try(var r=p.executeQuery()){r.next();out.add(r.getString(1));}
                }
            }return List.copyOf(out);
        }
    }
    private static void await(Connection blocker,String marker)throws Exception{
        long pid=count(blocker,"select pg_backend_pid()"),deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(blocker,"select count(*) from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and usename='edu_app' and datname=current_database() and wait_event_type='Lock' and query ilike ?",pid,"%"+marker+"%")==0){
            if(System.nanoTime()>=deadline)throw new AssertionError("No exact blocked category creation");
            Thread.sleep(25);exec(blocker,"select pg_stat_clear_snapshot()");
        }
    }
    private static Connection db()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static void exec(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static long count(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var r=p.executeQuery()){r.next();return r.getLong(1);}}
    }
    private static UUID id(int n){return UUID.fromString("a7960000-0000-4000-8000-%012d".formatted(n));}
}
