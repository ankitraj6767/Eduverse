package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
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
@Import(OperationalChecklistConfigureCurrentAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class OperationalChecklistConfigureCurrentAuthorityTest {
    private static final String CONFIG="synthetic-routine-configuration",READER="synthetic-routine-configuration-read",
        PEER="synthetic-routine-configuration-peer";
    private static final String A="SHARED_AREAS_READY",B="PRINT_MATERIALS_READY",C="NEXT_DAY_SETUP_READY";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture only");};}}
    record Fixture(UUID school,UUID role){
        String root(){return "/api/v1/schools/"+school+"/operational-checklists/templates";}
        String selected(){return root()+"/OPENING";}
    }

    @Test void exactConfiguredReceiptKeepsOldManifestAndOpenedDayFrozen()throws Exception{
        var f=fixture(CONFIG);var peer=fixture(PEER);var peerBefore=stored(peer);
        write(f,READER,0,List.of(A,B)).andExpect(status().isForbidden());
        write(f,PEER,0,List.of(A,B)).andExpect(status().isForbidden());
        UUID template=createOriginal(f);
        var history=history(f);
        var before=stored(f);
        write(f,CONFIG,1,List.of(A,B)).andExpect(status().isOk()).andExpect(jsonPath("$.id").value(template.toString()))
            .andExpect(jsonPath("$.revision").value(1));
        write(f,CONFIG,0,List.of(A,B)).andExpect(status().isConflict());
        assertThat(stored(f)).isEqualTo(before);
        write(f,CONFIG,1,List.of(C,A)).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.id").value(template.toString())).andExpect(jsonPath("$.revision").value(2))
            .andExpect(jsonPath("$.state").value("ACTIVE")).andExpect(jsonPath("$.itemCodes").doesNotExist());
        mvc.perform(get(f.root()).with(jwt().jwt(j->j.subject(READER)))).andExpect(status().isOk())
            .andExpect(jsonPath("$[0].id").value(template.toString())).andExpect(jsonPath("$[0].version").value(2))
            .andExpect(jsonPath("$[0].itemCodes[0]").value(C)).andExpect(jsonPath("$[0].itemCodes[1]").value(A));
        mvc.perform(get(f.root()).with(jwt().jwt(j->j.subject(CONFIG)))).andExpect(status().isForbidden());
        mvc.perform(get(f.selected()+"/days/2025-01-01").with(jwt().jwt(j->j.subject(READER))))
            .andExpect(status().isOk()).andExpect(jsonPath("$.templateVersion").value(1))
            .andExpect(jsonPath("$.state").value("OPEN")).andExpect(jsonPath("$.revision").value(1))
            .andExpect(jsonPath("$.items[0].code").value(A)).andExpect(jsonPath("$.items[0].checked").value(false))
            .andExpect(jsonPath("$.items[1].code").value(B)).andExpect(jsonPath("$.items[1].checked").value(false));
        assertThat(history(f)).isEqualTo(history);
        try(var c=db()){
            assertThat(count(c,"select count(*) from audit_event where school_id=? and action='checklist.template.configured' and actor_subject=? and resource_id=?",f.school(),CONFIG,template)).isEqualTo(2);
        }
        assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    @Test void realManifestAndAuditRelationWaitsDenyAndRollbackCurrentConfiguration()throws Exception{
        for(String gate:List.of("manifest-noop","item-create","audit-create","audit-append")){
            var f=fixture(CONFIG);var peer=fixture(PEER);
            if(gate.equals("manifest-noop")||gate.equals("audit-append"))createOriginal(f);
            var before=stored(f);var peerBefore=stored(peer);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                String marker;
                if(gate.startsWith("audit")){
                    exec(blocker,"lock table audit_event in access exclusive mode");
                    marker="%insert into audit_event%";
                }else{
                    exec(blocker,"lock table school_checklist_item in access exclusive mode");
                    marker=gate.equals("manifest-noop")?"%from school_checklist_item%":"%insert into school_checklist_item%";
                }
                var pending=pool.submit(()->switch(gate){
                    case "manifest-noop"->write(f,CONFIG,1,List.of(A,B)).andReturn().getResponse();
                    case "audit-append"->write(f,CONFIG,1,List.of(C,A)).andReturn().getResponse();
                    default->write(f,CONFIG,0,List.of(C,A)).andReturn().getResponse();
                });
                try{
                    await(observer,pid,marker,pending);
                    try(var c=db()){
                        switch(gate){
                            case "audit-create"->exec(c,"update school_module_setting set enabled=false where school_id=? and module_key='operational_checklists'",f.school());
                            case "audit-append"->exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),CONFIG);
                            default->exec(c,"delete from role_permission where school_id=? and role_id=? and permission='operational_checklists.configure'",f.school(),f.role());
                        }
                    }
                }finally{blocker.rollback();}
                var denied=pending.get(30,TimeUnit.SECONDS);
                assertThat(denied.getStatus()).as(gate).isEqualTo(403);
                assertThat(denied.getContentAsString()).doesNotContain(A,B,C,"\"revision\"","\"itemCodes\"");
            }
            assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        }
    }

    private UUID createOriginal(Fixture f)throws Exception{
        var response=write(f,CONFIG,0,List.of(A,B)).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1))
            .andExpect(jsonPath("$.itemCodes").doesNotExist()).andReturn().getResponse();
        UUID template=UUID.fromString(json.readTree(response.getContentAsString()).path("id").asText());
        try(var c=db()){
            // Synthetic historical open day without item transitions, not a completion or certification.
            exec(c,"insert into school_checklist_day(school_id,template_id,on_day,id,template_version,state,revision) values (?,?,date '2025-01-01',?,1,'OPEN',1)",
                f.school(),template,UUID.randomUUID());
        }
        return template;
    }

    private ResultActions write(Fixture f,String actor,int revision,List<String> codes)throws Exception{
        String values=codes.stream().map(code->"\""+code+"\"").collect(java.util.stream.Collectors.joining(","));
        return mvc.perform(put(f.selected()).with(jwt().jwt(j->j.subject(actor))).contentType("application/json")
            .content("{\"expectedRevision\":"+revision+",\"itemCodes\":["+values+"]}"));
    }
    private static Fixture fixture(String actor)throws Exception{
        UUID school=UUID.randomUUID(),configure=UUID.randomUUID(),read=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic routine template','#164E63','UTC','en-IN',false)",school,"synth-routine-config-"+school);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'operational_checklists',true,1)",school);
            exec(c,"insert into school_membership(school_id,subject) values (?,?),(?,?)",school,actor,school,READER);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic configure'),(?,?,'Synthetic read')",school,configure,school,read);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?),(?,?,?)",school,actor,configure,school,READER,read);
            exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'operational_checklists.configure'),(?,?,'operational_checklists.read')",school,configure,school,read);
            c.commit();
        }
        return new Fixture(school,configure);
    }
    private static List<String> stored(Fixture f)throws Exception{
        return digest(f,List.of("school_checklist_template","school_checklist_version","school_checklist_item","school_checklist_day","school_checklist_change","audit_event"),false);
    }
    private static List<String> history(Fixture f)throws Exception{
        return digest(f,List.of("school_checklist_version","school_checklist_item","school_checklist_day","school_checklist_change"),true);
    }
    private static List<String> digest(Fixture f,List<String> tables,boolean originalOnly)throws Exception{
        try(var c=db()){
            var result=new ArrayList<String>();
            for(String table:tables){
                String exact=originalOnly&&(table.equals("school_checklist_version")||table.equals("school_checklist_item"))?" and version=1":"";
                try(var p=c.prepareStatement("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?"+exact)){
                    p.setObject(1,f.school());try(var r=p.executeQuery()){r.next();result.add(r.getString(1));}
                }
            }
            return List.copyOf(result);
        }
    }
    private static void await(Connection observer,long blocker,String marker,Future<?> pending)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(observer,"select count(*) from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and wait_event_type='Lock' and query ilike ?",blocker,marker)==0){
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected checklist template wait: "+marker);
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
