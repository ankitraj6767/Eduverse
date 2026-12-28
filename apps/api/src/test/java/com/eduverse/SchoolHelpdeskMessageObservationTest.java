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
@AutoConfigureMockMvc(print=MockMvcPrint.NONE,printOnlyOnFailure=false)
@Import(SchoolHelpdeskMessageObservationTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class SchoolHelpdeskMessageObservationTest {
    static final String OWNER="synthetic-observation-owner",SUPPORT="synthetic-observation-support",
        OTHER="synthetic-observation-other",READER="synthetic-observation-reader",MANAGER="synthetic-observation-manager";
    static final String BODY="Synthetic same text";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic observation identities");};}}
    record Fixture(UUID school,UUID ticket,UUID otherTicket,UUID supportRole,UUID operation,UUID differentOperation,UUID message){
        String path(UUID selected){return "/api/v1/schools/"+school+"/helpdesk/queue/"+selected;}
    }

    @Test void exactOwnOperationIsPrivateAndReadOnlyWithoutMatchingTextOrOtherScope()throws Exception{
        var f=fixture();var peer=fixture();var before=stored(f);var peerBefore=stored(peer);
        var response=observe(f,f.ticket(),SUPPORT,f.operation()).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.schoolId").value(f.school().toString()))
            .andExpect(jsonPath("$.ticketId").value(f.ticket().toString()))
            .andExpect(jsonPath("$.operationId").value(f.operation().toString()))
            .andExpect(jsonPath("$.messageId").value(f.message().toString()))
            .andExpect(jsonPath("$.sequence").value(2))
            .andExpect(jsonPath("$.body").value(BODY)).andReturn().getResponse();
        var keys=new java.util.HashSet<String>();json.readTree(response.getContentAsString()).fieldNames().forEachRemaining(keys::add);
        assertThat(keys).containsExactlyInAnyOrder("schoolId","ticketId","operationId","messageId","sequence","body");
        observe(f,f.ticket(),SUPPORT,f.differentOperation()).andExpect(status().isOk())
            .andExpect(jsonPath("$.sequence").value(3))
            .andExpect(jsonPath("$.messageId").value(org.hamcrest.Matchers.not(f.message().toString())));
        observe(f,f.ticket(),SUPPORT,UUID.randomUUID()).andExpect(status().isNotFound())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(content().string(""));
        observe(f,f.otherTicket(),SUPPORT,f.operation()).andExpect(status().isNotFound()).andExpect(content().string(""));
        observe(peer,f.ticket(),SUPPORT,f.operation()).andExpect(status().isNotFound()).andExpect(content().string(""));
        for(String actor:List.of(OTHER,READER,MANAGER))
            observe(f,f.ticket(),actor,f.operation()).andExpect(status().isForbidden())
                .andExpect(header().string("Cache-Control","no-store")).andExpect(content().string(""));
        var url=f.path(f.ticket())+"/messages/operations/"+f.operation();
        mvc.perform(get(url).queryParam("extra","1").with(auth(SUPPORT))).andExpect(status().isBadRequest()).andExpect(content().string(""));
        mvc.perform(get(url).content("unexpected").with(auth(SUPPORT))).andExpect(status().isBadRequest()).andExpect(content().string(""));
        assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        mvc.perform(put(f.path(f.ticket())+"/resolution").with(auth(SUPPORT)).contentType(MediaType.APPLICATION_JSON)
            .content(json.writeValueAsString(Map.of("resolution","Synthetic conclusion","expectedRevision",1))))
            .andExpect(status().isOk());
        var closed=stored(f);
        observe(f,f.ticket(),SUPPORT,f.operation()).andExpect(status().isForbidden()).andExpect(content().string(""));
        assertThat(stored(f)).isEqualTo(closed);
    }

    @Test void heldParentAndMessageReadReproveCurrentJointAuthorityEvenForAbsentOperation()throws Exception{
        for(String gate:List.of("parent","message","absent")){
            var f=fixture();var before=stored(f);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                String marker;
                if(gate.equals("parent")){
                    marker="%from helpdesk_ticket%for share%";
                    exec(blocker,"select id from helpdesk_ticket where school_id=? and id=? for update",f.school(),f.ticket());
                }else{
                    marker="%from helpdesk_ticket_message%";
                    exec(blocker,"lock table helpdesk_ticket_message in access exclusive mode");
                }
                var pending=pool.submit(()->observe(f,f.ticket(),SUPPORT,gate.equals("absent")?UUID.randomUUID():f.operation()).andReturn().getResponse());
                try{
                    await(observer,pid,marker,pending);
                    try(var c=db()){
                        exec(c,"delete from role_permission where school_id=? and role_id=? and permission='helpdesk.queue.manage'",f.school(),f.supportRole());
                    }
                }finally{blocker.rollback();}
                var denied=pending.get(30,TimeUnit.SECONDS);
                assertThat(denied.getStatus()).as(gate).isEqualTo(403);
                assertThat(denied.getHeader("Cache-Control")).isEqualTo("no-store");
                assertThat(denied.getContentAsString()).isEmpty();
            }
            assertThat(stored(f)).isEqualTo(before);
        }
    }

    private ResultActions observe(Fixture f,UUID ticket,String actor,UUID operation)throws Exception{
        return mvc.perform(get(f.path(ticket)+"/messages/operations/"+operation).with(auth(actor)));
    }
    private static org.springframework.test.web.servlet.request.RequestPostProcessor auth(String actor){return jwt().jwt(j->j.subject(actor));}
    private Fixture fixture()throws Exception{
        UUID school=UUID.randomUUID(),category=UUID.randomUUID(),ticket=UUID.randomUUID(),otherTicket=UUID.randomUUID(),
            supportRole=UUID.randomUUID(),operation=UUID.randomUUID(),different=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic observation school','#164E63','UTC','en-IN',false)",school,"synth-help-observe-"+school);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'helpdesk',true,1)",school);
            for(String actor:List.of(OWNER,SUPPORT,OTHER,READER,MANAGER)){
                exec(c,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
                if(actor.equals(OWNER))continue;
                UUID role=actor.equals(SUPPORT)?supportRole:UUID.randomUUID();
                exec(c,"insert into school_role(school_id,id,label) values (?,?,?)",school,role,actor);
                exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,actor,role);
                if(!actor.equals(MANAGER))exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'helpdesk.queue.read')",school,role);
                if(!actor.equals(READER))exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'helpdesk.queue.manage')",school,role);
            }
            exec(c,"insert into helpdesk_category(school_id,id,code,label) values (?,?,'OBSERVE','Synthetic observation category')",school,category);
            for(UUID item:List.of(ticket,otherTicket))
                exec(c,"insert into helpdesk_ticket(school_id,id,creator_subject,category_id,category_label,title,body) values (?,?,?,?,'Synthetic observation category','Synthetic ticket','Synthetic initial body')",school,item,OWNER,category);
            c.commit();
        }
        var own="/api/v1/schools/"+school+"/my-helpdesk/tickets/"+ticket;
        var staff="/api/v1/schools/"+school+"/helpdesk/queue/";
        var payload=json.writeValueAsString(Map.of("operationId",operation,"body",BODY));
        mvc.perform(post(own+"/messages").with(auth(OWNER)).contentType(MediaType.APPLICATION_JSON).content(payload)).andExpect(status().isCreated());
        for(UUID item:List.of(ticket,otherTicket))
            mvc.perform(put(staff+item+"/claim").with(auth(SUPPORT)).contentType(MediaType.APPLICATION_JSON).content("{\"expectedRevision\":0}")).andExpect(status().isOk());
        var saved=mvc.perform(post(staff+ticket+"/messages").with(auth(SUPPORT)).contentType(MediaType.APPLICATION_JSON).content(payload))
            .andExpect(status().isCreated()).andReturn().getResponse();
        UUID message=UUID.fromString(json.readTree(saved.getContentAsString()).get("id").asText());
        mvc.perform(post(staff+ticket+"/messages").with(auth(SUPPORT)).contentType(MediaType.APPLICATION_JSON)
            .content(json.writeValueAsString(Map.of("operationId",different,"body",BODY)))).andExpect(status().isCreated());
        return new Fixture(school,ticket,otherTicket,supportRole,operation,different,message);
    }
    private static List<String> stored(Fixture f)throws Exception{
        try(var c=db()){
            var out=new java.util.ArrayList<String>();
            for(String table:List.of("helpdesk_ticket","helpdesk_ticket_message","audit_event")){
                try(var p=c.prepareStatement("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                    p.setObject(1,f.school());try(var r=p.executeQuery()){r.next();out.add(r.getString(1));}
                }
            }return List.copyOf(out);
        }
    }
    private static void await(Connection observer,long blocker,String marker,java.util.concurrent.Future<?> pending)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(observer,"select count(*) from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and query ilike ?",blocker,marker)==0){
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("Missing expected observation wait");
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
