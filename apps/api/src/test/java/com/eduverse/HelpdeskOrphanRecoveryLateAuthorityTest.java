package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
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
@Import(HelpdeskOrphanRecoveryLateAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class HelpdeskOrphanRecoveryLateAuthorityTest {
    private static final UUID CATEGORY=id(1),TICKET=id(2),OTHER=id(3);
    private static final String OWNER="synthetic-orphan-late-owner",SUPERVISOR="synthetic-orphan-late-supervisor",
        PRIOR="synthetic-orphan-late-prior";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic orphan identities only");};}}
    record Fixture(UUID school,UUID supervisorRole,UUID priorRole){
        String root(){return "/api/v1/schools/"+school;}
        String staff(){return root()+"/helpdesk/queue/"+TICKET;}
        String own(){return root()+"/my-helpdesk/tickets/"+TICKET;}
        String recovery(){return staff()+"/recovery";}
    }

    @Test void exactExistingRecoveryRecordsOneRevisionAndPreservesMemberHistory()throws Exception{
        var f=fixture();var peer=fixture();
        var peerBefore=stored(peer);var before=history(f);
        var response=putRecovery(f).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.id").value(TICKET.toString())).andExpect(jsonPath("$.state").value("OPEN"))
            .andExpect(jsonPath("$.revision").value(2)).andReturn().getResponse();
        var keys=new java.util.HashSet<String>();json.readTree(response.getContentAsString()).fieldNames().forEachRemaining(keys::add);
        assertThat(keys).containsExactlyInAnyOrder("id","state","revision");
        putRecovery(f).andExpect(status().isConflict());
        assertThat(history(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        try(var c=db()){
            assertThat(count(c,"select count(*) from helpdesk_ticket where school_id=? and id=? and state='OPEN' and assigned_subject is null and revision=2 and creator_subject=? and body='Synthetic original report'",f.school(),TICKET,OWNER)).isOne();
            assertThat(count(c,"select count(*) from audit_event where school_id=? and resource_id=? and action='helpdesk.ticket.requeued'",f.school(),TICKET)).isOne();
            assertThat(count(c,"select count(*) from helpdesk_ticket where school_id=? and id=? and state='OPEN' and revision=0",f.school(),OTHER)).isOne();
        }
    }

    @Test void actualAuditWaitReprovesRecoveryAndPreviousManagerTogetherAndRollsBack()throws Exception{
        for(String gate:List.of("grant","member","school","module","prior")){
            var f=fixture();var peer=fixture();var before=stored(f);var peerBefore=stored(peer);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                exec(blocker,"lock table audit_event in access exclusive mode");
                var pending=pool.submit(()->putRecovery(f).andReturn().getResponse());
                try{
                    await(observer,pid,"%insert into audit_event%",pending);
                    try(var c=db()){
                        switch(gate){
                            case "grant"->exec(c,"delete from role_permission where school_id=? and role_id=? and permission='helpdesk.queue.recover'",f.school(),f.supervisorRole());
                            case "member"->exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),SUPERVISOR);
                            case "school"->exec(c,"update school set active=false where id=?",f.school());
                            case "module"->exec(c,"update school_module_setting set enabled=false where school_id=? and module_key='helpdesk'",f.school());
                            case "prior"->exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'helpdesk.queue.manage')",f.school(),f.priorRole());
                        }
                    }
                }finally{blocker.rollback();}
                var denied=pending.get(30,TimeUnit.SECONDS);
                assertThat(denied.getStatus()).as(gate).isEqualTo(gate.equals("prior")?409:403);
                assertThat(denied.getHeader("Cache-Control")).contains("no-store");
                assertThat(denied.getContentAsString()).doesNotContain("Synthetic original report","Synthetic note",PRIOR,"assignedSubject");
            }
            assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
            try(var c=db()){
                assertThat(count(c,"select count(*) from helpdesk_ticket where school_id=? and id=? and state='IN_PROGRESS' and assigned_subject=? and revision=1",f.school(),TICKET,PRIOR)).isOne();
            }
        }
    }

    @Test void missingInitialRecoveryGrantCannotInheritGrantDuringModuleWait()throws Exception{
        var f=fixture();var before=stored(f);
        try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            exec(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:school-module:"+f.school()+":helpdesk");
            try{
                exec(observer,"delete from role_permission where school_id=? and role_id=? and permission='helpdesk.queue.recover'",f.school(),f.supervisorRole());
                var pending=pool.submit(()->putRecovery(f).andReturn().getResponse());
                assertThat(pending.get(10,TimeUnit.SECONDS).getStatus()).isEqualTo(403);
                exec(observer,"insert into role_permission(school_id,role_id,permission) values (?,?,'helpdesk.queue.recover')",f.school(),f.supervisorRole());
            }finally{blocker.rollback();}
        }
        assertThat(stored(f)).isEqualTo(before);
        putRecovery(f).andExpect(status().isOk());
    }

    @Test void initiallyAuthorizedRecoveryCannotRetainGrantAcrossModuleWait()throws Exception{
        var f=fixture();var before=stored(f);
        try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
            exec(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:school-module:"+f.school()+":helpdesk");
            var pending=pool.submit(()->putRecovery(f).andReturn().getResponse());
            try{
                await(observer,pid,"%module_lock%",pending);
                exec(observer,"delete from role_permission where school_id=? and role_id=? and permission='helpdesk.queue.recover'",f.school(),f.supervisorRole());
            }finally{blocker.rollback();}
            assertThat(pending.get(30,TimeUnit.SECONDS).getStatus()).isEqualTo(403);
        }
        assertThat(stored(f)).isEqualTo(before);
    }

    private ResultActions putRecovery(Fixture f)throws Exception{
        return mvc.perform(put(f.recovery()).with(auth(SUPERVISOR)).contentType("application/json")
            .content("{\"expectedRevision\":1}"));
    }
    private Fixture fixture()throws Exception{
        UUID school=UUID.randomUUID(), supervisorRole=UUID.randomUUID(),priorRole=UUID.randomUUID();
        var f=new Fixture(school,supervisorRole,priorRole);
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic orphan recovery','#164E63','UTC','en-IN',false)",school,"synth-orphan-"+school);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'helpdesk',true,1)",school);
            for(String actor:List.of(OWNER,SUPERVISOR,PRIOR))
                exec(c,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic supervisor'),(?,?,'Synthetic prior')",school,supervisorRole,school,priorRole);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?),(?,?,?)",school,SUPERVISOR,supervisorRole,school,PRIOR,priorRole);
            exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'helpdesk.queue.recover'),(?,?,'helpdesk.queue.manage')",school,supervisorRole,school,priorRole);
            exec(c,"insert into helpdesk_category(school_id,id,code,label) values (?,?,'DEVICE','Synthetic category')",school,CATEGORY);
            for(UUID id:List.of(TICKET,OTHER))
                exec(c,"insert into helpdesk_ticket(school_id,id,creator_subject,category_id,category_label,title,body) values (?,?,?,?,'Synthetic category','Synthetic ticket','Synthetic original report')",school,id,OWNER,CATEGORY);
            c.commit();
        }
        mvc.perform(put(f.staff()+"/claim").with(auth(PRIOR)).contentType("application/json").content("{\"expectedRevision\":0}"))
            .andExpect(status().isOk());
        mvc.perform(post(f.own()+"/messages").with(auth(OWNER)).contentType("application/json")
            .content(json.writeValueAsString(java.util.Map.of("operationId",UUID.randomUUID(),"body","Synthetic note")))).andExpect(status().isCreated());
        try(var c=db()){exec(c,"delete from role_permission where school_id=? and role_id=? and permission='helpdesk.queue.manage'",school,priorRole);}
        return f;
    }
    private String history(Fixture f)throws Exception{
        return mvc.perform(get(f.own()+"/messages").with(auth(OWNER))).andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
    }
    private static org.springframework.test.web.servlet.request.RequestPostProcessor auth(String actor){return jwt().jwt(j->j.subject(actor));}
    private static List<String> stored(Fixture f)throws Exception{
        try(var c=db()){
            var out=new java.util.ArrayList<String>();
            for(String table:List.of("helpdesk_category","helpdesk_ticket","helpdesk_ticket_message","audit_event")){
                try(var p=c.prepareStatement("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                    p.setObject(1,f.school());try(var r=p.executeQuery()){r.next();out.add(r.getString(1));}
                }
            }
            return List.copyOf(out);
        }
    }
    private static void await(Connection observer,long blocker,String marker,java.util.concurrent.Future<?> pending)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(observer,"select count(*) from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and query ilike ?",blocker,marker)==0){
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected orphan recovery wait: "+marker);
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
    private static UUID id(int n){return UUID.fromString("b96e0000-0000-4000-8000-%012d".formatted(n));}
}
