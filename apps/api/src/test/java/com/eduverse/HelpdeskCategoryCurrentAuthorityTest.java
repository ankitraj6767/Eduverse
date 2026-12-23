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

@SpringBootTest
@AutoConfigureMockMvc(print=MockMvcPrint.NONE,printOnlyOnFailure=false)
@Import(HelpdeskCategoryCurrentAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class HelpdeskCategoryCurrentAuthorityTest {
    static final UUID FIRST=id(1),CATEGORY=id(2),TICKET=id(3),UNKNOWN=id(4);
    static final String MANAGER="synthetic-category-manager",PEER="synthetic-category-peer",
        QUEUE="synthetic-category-queue",OWNER="synthetic-category-owner";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic category identities");};}}
    record Fixture(UUID school,UUID role,String manager){
        String path(){return "/api/v1/schools/"+school+"/helpdesk/categories";}
    }

    @Test void exactKnownCategoryPrivateReadBeyondPageAndOrdinaryRevisionUpdateKeepTicketSnapshot()throws Exception{
        var f=fixture(MANAGER);var peer=fixture(PEER);var before=stored(f);var peerBefore=stored(peer);
        list(f,MANAGER,1).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].id").value(FIRST.toString()));
        var exact=read(f,MANAGER,CATEGORY).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.id").value(CATEGORY.toString())).andExpect(jsonPath("$.code").value("DEVICE"))
            .andExpect(jsonPath("$.label").value("Synthetic original category")).andExpect(jsonPath("$.enabled").value(true))
            .andExpect(jsonPath("$.revision").value(0)).andReturn().getResponse();
        var keys=new java.util.HashSet<String>();json.readTree(exact.getContentAsString()).fieldNames().forEachRemaining(keys::add);
        assertThat(keys).containsExactlyInAnyOrder("id","code","label","enabled","revision");
        read(f,MANAGER,UNKNOWN).andExpect(status().isNotFound()).andExpect(content().string(""));
        read(f,QUEUE,CATEGORY).andExpect(status().isForbidden()).andExpect(content().string(""));
        read(peer,MANAGER,CATEGORY).andExpect(status().isForbidden()).andExpect(content().string(""));
        mvc.perform(get(f.path()+"/"+CATEGORY).queryParam("extra","1").with(auth(MANAGER))).andExpect(status().isBadRequest());
        mvc.perform(get(f.path()+"/"+CATEGORY).content("unexpected").with(auth(MANAGER))).andExpect(status().isBadRequest());
        assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        save(f,MANAGER,CATEGORY,0,"  Synthetic revised category  ",false).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.code").value("DEVICE"))
            .andExpect(jsonPath("$.label").value("Synthetic revised category")).andExpect(jsonPath("$.enabled").value(false))
            .andExpect(jsonPath("$.revision").value(1));
        var revised=stored(f);
        save(f,MANAGER,CATEGORY,0,"Stale synthetic overwrite",true).andExpect(status().isConflict());
        save(f,QUEUE,CATEGORY,1,"Unauthorized synthetic overwrite",true).andExpect(status().isForbidden());
        save(f,MANAGER,UNKNOWN,0,"Missing category",true).andExpect(status().isNotFound());
        assertThat(stored(f)).isEqualTo(revised);
        // Existing native same-value save is an ordinary revision transition, not changed into a no-op.
        save(f,MANAGER,CATEGORY,1,"Synthetic revised category",false).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(2));
        read(f,MANAGER,CATEGORY).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(2))
            .andExpect(jsonPath("$.enabled").value(false));
        assertThat(stored(f).get(1)).isEqualTo(before.get(1));assertThat(stored(f).get(2)).isEqualTo(before.get(2));assertThat(stored(peer)).isEqualTo(peerBefore);
        try(var c=db()){
            assertThat(count(c,"select count(*) from audit_event where school_id=? and action='helpdesk.category.updated' and resource_id=?",f.school(),CATEGORY)).isEqualTo(2);
            assertThat(count(c,"select count(*) from helpdesk_ticket where school_id=? and id=? and category_label='Synthetic original category' and state='OPEN' and revision=0",f.school(),TICKET)).isOne();
        }
    }

    @Test void actualKeyAndCategoryReadWaitRequireCurrentAuthorityIncludingAbsentSelection()throws Exception{
        for(String gate:List.of("key","page","point","absent")){
            var f=fixture(MANAGER);var before=stored(f);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                String marker;
                if(gate.equals("key")){
                    marker="%module_lock%";exec(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:school-module:"+f.school()+":helpdesk");
                }else{
                    marker="%from helpdesk_category%";exec(blocker,"lock table helpdesk_category in access exclusive mode");
                }
                var pending=pool.submit(()->(gate.equals("page")?list(f,MANAGER,100):
                    read(f,MANAGER,gate.equals("absent")?UNKNOWN:CATEGORY)).andReturn().getResponse());
                try{
                    await(observer,pid,marker,pending);
                    try(var c=db()){
                        switch(gate){
                            case "point"->exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),MANAGER);
                            case "page"->exec(c,"update school_module_setting set enabled=false where school_id=? and module_key='helpdesk'",f.school());
                            default->revoke(c,f);
                        }
                    }
                }finally{blocker.rollback();}
                var denied=pending.get(30,TimeUnit.SECONDS);
                assertThat(denied.getStatus()).isEqualTo(403);
                assertThat(denied.getContentAsString()).doesNotContain("Synthetic original category","DEVICE");
                if(!gate.equals("page"))assertThat(denied.getHeader("Cache-Control")).isEqualTo("no-store");
            }
            assertThat(stored(f)).isEqualTo(before);
        }
    }

    @Test void actualCategoryRowAndLateAuditWaitLossRollBackEntireSave()throws Exception{
        for(String gate:List.of("row","auditRole","auditMember","auditModule","auditSchool")){
            var f=fixture(MANAGER);var peer=fixture(PEER);var before=stored(f);var peerBefore=stored(peer);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                String marker;
                if(gate.equals("row")){
                    marker="%from helpdesk_category%for update%";
                    exec(blocker,"select id from helpdesk_category where school_id=? and id=? for update",f.school(),CATEGORY);
                }else{
                    marker="%insert into audit_event%";exec(blocker,"lock table audit_event in access exclusive mode");
                }
                var pending=pool.submit(()->save(f,MANAGER,CATEGORY,0,"Synthetic forbidden change",false).andReturn().getResponse());
                try{
                    await(observer,pid,marker,pending);
                    try(var c=db()){
                        switch(gate){
                            case "auditMember"->exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),MANAGER);
                            case "auditModule"->exec(c,"update school_module_setting set enabled=false where school_id=? and module_key='helpdesk'",f.school());
                            case "auditSchool"->exec(c,"update school set active=false where id=?",f.school());
                            default->revoke(c,f);
                        }
                    }
                }finally{blocker.rollback();}
                var denied=pending.get(30,TimeUnit.SECONDS);
                assertThat(denied.getStatus()).as(gate).isEqualTo(403);
                assertThat(denied.getContentAsString()).doesNotContain("Synthetic forbidden change","Synthetic original category");
            }
            assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        }
    }
    private ResultActions list(Fixture f,String actor,int limit)throws Exception{
        return mvc.perform(get(f.path()).queryParam("limit",Integer.toString(limit)).with(auth(actor)));
    }
    private ResultActions read(Fixture f,String actor,UUID category)throws Exception{return mvc.perform(get(f.path()+"/"+category).with(auth(actor)));}
    private ResultActions save(Fixture f,String actor,UUID category,long revision,String label,boolean enabled)throws Exception{
        return mvc.perform(put(f.path()+"/"+category).with(auth(actor)).contentType("application/json")
            .content(json.writeValueAsString(Map.of("expectedRevision",revision,"label",label,"enabled",enabled))));
    }
    private static org.springframework.test.web.servlet.request.RequestPostProcessor auth(String actor){return jwt().jwt(j->j.subject(actor));}
    private static void revoke(Connection c,Fixture f)throws Exception{
        exec(c,"delete from role_permission where school_id=? and role_id=? and permission='helpdesk.categories.manage'",f.school(),f.role());
    }
    private static Fixture fixture(String manager)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID(),queueRole=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic category','#164E63','UTC','en-IN',false)",school,"synth-help-category-"+school);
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
    private static void await(Connection observer,long blocker,String marker,java.util.concurrent.Future<?> pending)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(observer,"select count(*) from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and query ilike ?",blocker,marker)==0){
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected category wait: "+marker);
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
    private static UUID id(int n){return UUID.fromString("a17c0000-0000-4000-8000-%012d".formatted(n));}
}
