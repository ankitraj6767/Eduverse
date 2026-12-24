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
@Import(WorkspaceQuickLinkConfigureCurrentAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class WorkspaceQuickLinkConfigureCurrentAuthorityTest {
    private static final String CONFIG="synthetic-pin-configure",READ="synthetic-pin-read",PEER="synthetic-pin-peer",
        FULL="synthetic-pin-full";
    private static final String S="SCHOOL_CALENDAR",E="EXAM_CALENDAR",A="ACADEMIC_SETUP",C="CURRICULUM";
    @Autowired MockMvc mvc;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture only");};}}
    record Fixture(UUID school,UUID configureRole){
        String root(){return "/api/v1/schools/"+school+"/workspace-quick-links";}
    }

    @Test void exactReceiptPreservesClosedOrderNoOpAndExistingDestinationAccess()throws Exception{
        var f=fixture(CONFIG);var peer=fixture(PEER);var peerBefore=stored(peer);var before=stored(f);
        write(f,READ,0,List.of(E)).andExpect(status().isForbidden());
        write(f,PEER,0,List.of(E)).andExpect(status().isForbidden());
        write(f,CONFIG,0,List.of()).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(0))
            .andExpect(header().string("Cache-Control","no-store"));
        assertThat(stored(f)).isEqualTo(before);
        write(f,CONFIG,0,List.of(S,A,E,C)).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.revision").value(1)).andExpect(jsonPath("$.links.length()").value(4))
            .andExpect(jsonPath("$.links[0]").value(S)).andExpect(jsonPath("$.links[1]").value(A))
            .andExpect(jsonPath("$.links[2]").value(E)).andExpect(jsonPath("$.links[3]").value(C));
        configuration(f,CONFIG).andExpect(status().isOk()).andExpect(jsonPath("$.links[0]").value(S))
            .andExpect(jsonPath("$.links[1]").value(A)).andExpect(jsonPath("$.links[2]").value(E))
            .andExpect(jsonPath("$.links[3]").value(C));
        configuration(f,READ).andExpect(status().isForbidden());
        visible(f,CONFIG).andExpect(status().isForbidden());
        visible(f,READ).andExpect(status().isOk()).andExpect(jsonPath("$.links.length()").value(0));
        visible(f,FULL).andExpect(status().isOk()).andExpect(jsonPath("$.links.length()").value(4))
            .andExpect(jsonPath("$.links[0]").value(S)).andExpect(jsonPath("$.links[1]").value(A))
            .andExpect(jsonPath("$.links[2]").value(E)).andExpect(jsonPath("$.links[3]").value(C));
        var saved=stored(f);
        write(f,CONFIG,0,List.of(S,A,E,C)).andExpect(status().isConflict());
        write(f,CONFIG,1,List.of(S,A,E,C)).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1));
        assertThat(stored(f)).isEqualTo(saved);
        try(var connection=db()){
            assertThat(count(connection,"select count(*) from audit_event where school_id=? and action='school.workspace-quick-links.changed' and actor_subject=? and resource_id=?",f.school(),CONFIG,f.school())).isOne();
        }
        assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    @Test void lateInsertAndAuditWaitsRollbackOrderAndAuditOnCurrentAuthorityLoss()throws Exception{
        for(String mode:List.of("insert","audit-insert","audit-update","row-noop","row-stale")){
            var f=fixture(CONFIG);var peer=fixture(PEER);
            boolean hasPrior=mode.equals("audit-update")||mode.startsWith("row");
            if(hasPrior)write(f,CONFIG,0,List.of(S,A)).andExpect(status().isOk());
            var before=stored(f);var peerBefore=stored(peer);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                String marker;
                if(mode.equals("insert")){
                    exec(blocker,"select id from school where id=? for update",f.school());
                    marker="%insert into school_workspace_quick_links%";
                }else if(mode.startsWith("row")){
                    exec(blocker,"select school_id from school_workspace_quick_links where school_id=? for update",f.school());
                    marker="%from school_workspace_quick_links%for update%";
                }else{
                    exec(blocker,"lock table audit_event in access exclusive mode");
                    marker="%insert into audit_event%";
                }
                var pending=pool.submit(()->switch(mode){
                    case "row-noop"->write(f,CONFIG,1,List.of(S,A)).andReturn().getResponse();
                    case "row-stale"->write(f,CONFIG,0,List.of(S,A)).andReturn().getResponse();
                    case "audit-update"->write(f,CONFIG,1,List.of(E,C)).andReturn().getResponse();
                    default->write(f,CONFIG,0,List.of(E,C)).andReturn().getResponse();
                });
                try{
                    await(observer,pid,marker,pending);
                    try(var other=db()){
                        switch(mode){
                            case "audit-update"->exec(other,"update school_module_setting set enabled=false where school_id=? and module_key='workspace_quick_links'",f.school());
                            case "audit-insert"->exec(other,"update school_membership set active=false where school_id=? and subject=?",f.school(),CONFIG);
                            default->exec(other,"delete from role_permission where school_id=? and role_id=? and permission='workspace_quick_links.configure'",f.school(),f.configureRole());
                        }
                    }
                }finally{blocker.rollback();}
                var denied=pending.get(30,TimeUnit.SECONDS);
                assertThat(denied.getStatus()).as(mode).isEqualTo(403);
                assertThat(denied.getContentAsString()).doesNotContain("\"links\"",S,E,A,C,"\"revision\"");
            }
            assertThat(stored(f)).isEqualTo(before);
            assertThat(stored(peer)).isEqualTo(peerBefore);
        }
    }

    private ResultActions write(Fixture f,String actor,int revision,List<String> links)throws Exception{
        String values=links.stream().map(link->"\""+link+"\"").collect(java.util.stream.Collectors.joining(","));
        return mvc.perform(put(f.root()+"/configuration").with(jwt().jwt(j->j.subject(actor))).contentType("application/json")
            .content("{\"expectedRevision\":"+revision+",\"links\":["+values+"]}"));
    }
    private ResultActions configuration(Fixture f,String actor)throws Exception{
        return mvc.perform(get(f.root()+"/configuration").with(jwt().jwt(j->j.subject(actor))));
    }
    private ResultActions visible(Fixture f,String actor)throws Exception{
        return mvc.perform(get(f.root()).with(jwt().jwt(j->j.subject(actor))));
    }
    private static Fixture fixture(String actor)throws Exception{
        UUID school=UUID.randomUUID(),config=UUID.randomUUID(),read=UUID.randomUUID(),full=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic quick links','#164E63','UTC','en-IN',false)",school,"synth-pin-config-"+school);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'workspace_quick_links',true,1)",school);
            exec(c,"insert into school_membership(school_id,subject) values (?,?),(?,?),(?,?)",school,actor,school,READ,school,FULL);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic configure'),(?,?,'Synthetic read'),(?,?,'Synthetic destinations')",school,config,school,read,school,full);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?),(?,?,?),(?,?,?)",school,actor,config,school,READ,read,school,FULL,full);
            exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'workspace_quick_links.configure'),(?,?,'workspace_quick_links.read')",school,config,school,read);
            for(String grant:List.of("workspace_quick_links.read","academics.read","exams.read","calendar.read")){
                exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,full,grant);
            }
            c.commit();
        }
        return new Fixture(school,config);
    }
    private static List<String> stored(Fixture f)throws Exception{
        try(var c=db()){
            var result=new ArrayList<String>();
            try(var p=c.prepareStatement("select to_jsonb(s)::text from school s where id=?")){
                p.setObject(1,f.school());try(var r=p.executeQuery()){r.next();result.add(r.getString(1));}
            }
            for(String table:List.of("school_workspace_quick_links","academic_year","academic_class","exam_session","school_calendar_event","audit_event")){
                try(var p=c.prepareStatement("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                    p.setObject(1,f.school());try(var r=p.executeQuery()){r.next();result.add(r.getString(1));}
                }
            }
            return List.copyOf(result);
        }
    }
    private static void await(Connection observer,long blocker,String marker,Future<?> pending)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(observer,"select count(*) from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and wait_event_type='Lock' and query ilike ?",blocker,marker)==0){
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected quick links wait: "+marker);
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
