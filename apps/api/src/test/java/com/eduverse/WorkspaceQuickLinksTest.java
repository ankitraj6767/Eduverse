package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.DriverManager;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.TestInstance;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(WorkspaceQuickLinksTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class WorkspaceQuickLinksTest {
    private static final UUID CEDAR=id(1),WILLOW=id(2),OFF=id(3),MODULES=id(4),RACE=id(5),WAIT=id(6),NO_SOURCE_ROWS=id(7);
    private static final String READ="quick-links-synth-read", CONFIG="quick-links-synth-config", MANAGE="quick-links-synth-acad-manage",
        FULL="quick-links-synth-full", MOD_ADMIN="quick-links-synth-module", WAITING="quick-links-synth-waiter";
    private static final String A="ACADEMIC_SETUP",C="CURRICULUM",E="EXAM_CALENDAR",S="SCHOOL_CALENDAR";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt { @Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic identities");};} }

    @BeforeAll
    void seed()throws Exception{
        for(var school:List.of(CEDAR,WILLOW,OFF,MODULES,RACE,WAIT,NO_SOURCE_ROWS)){
            execute("insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values('%s','quick-links-%s','Synthetic school','#123456','Asia/Kolkata','en-IN',false)"
                .formatted(school,school.toString().substring(32)));
            grant(school,READ,31,"workspace_quick_links.read");
            grant(school,CONFIG,32,"workspace_quick_links.configure");
            grant(school,MANAGE,33,"workspace_quick_links.read","academics.manage");
            grant(school,FULL,34,"workspace_quick_links.read","academics.read","exams.read","calendar.read");
            grant(school,MOD_ADMIN,35,"schools.modules.manage");
            if(!school.equals(OFF))execute("""
                insert into school_module_setting(school_id,module_key,enabled,revision) values('%s','workspace_quick_links',true,1)
                """.formatted(school));
        }
        member(WAIT,WAITING);
        addRole(WAIT,WAITING,41,"workspace_quick_links.read");
        addRole(WAIT,WAITING,42,"exams.read");
        addRole(WAIT,WAITING,43,"calendar.read");
    }

    @Test
    void defaultEmptyAndIndependentGrantsOnlyShowEffectiveCodesInSameSchoolOrder()throws Exception{
        effective(OFF,FULL).andExpect(status().isForbidden());
        configure(OFF,CONFIG,0,List.of(A)).andExpect(status().isForbidden());
        effective(CEDAR,CONFIG).andExpect(status().isForbidden());
        configuration(CEDAR,FULL).andExpect(status().isForbidden());
        configure(CEDAR,FULL,0,List.of(A)).andExpect(status().isForbidden());
        var base=body(configuration(CEDAR,CONFIG).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store")));
        assertThat(fields(base)).containsExactlyInAnyOrder("revision","links");
        assertThat(base.get("revision").asInt()).isZero();
        assertThat(codes(base)).isEmpty();
        configure(CEDAR,CONFIG,0,List.of()).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(0));
        assertThat(audits(CEDAR)).isZero();
        assertThat(scalar("select count(*) from school_workspace_quick_links where school_id='"+CEDAR+"'")).isZero();
        configure(CEDAR,CONFIG,0,List.of(S,A,E,C)).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1));
        var full=body(effective(CEDAR,FULL).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store")));
        assertThat(fields(full)).containsExactly("links");
        assertThat(codes(full)).containsExactly(S,A,E,C);
        assertThat(codes(body(effective(CEDAR,MANAGE).andExpect(status().isOk())))).containsExactly(A);
        assertThat(codes(body(effective(CEDAR,READ).andExpect(status().isOk())))).isEmpty();
        assertThat(codes(body(effective(WILLOW,FULL).andExpect(status().isOk())))).isEmpty();
        assertThat(audits(CEDAR)).isOne();
        assertThat(audits(WILLOW)).isZero();
    }

    @Test
    void existingRealModuleTogglesHidePinsWithoutChangingConfigurationOrGrantingDestination()throws Exception{
        configure(MODULES,CONFIG,0,List.of(E,S,A)).andExpect(status().isOk());
        assertThat(codes(body(effective(MODULES,FULL).andExpect(status().isOk())))).containsExactly(E,S,A);
        act(get("/api/v1/schools/"+MODULES+"/exam-sessions"),CONFIG).andExpect(status().isForbidden());
        toggle(MODULES,"exams",0,false).andExpect(status().isOk());
        assertThat(codes(body(effective(MODULES,FULL).andExpect(status().isOk())))).containsExactly(S,A);
        act(get("/api/v1/schools/"+MODULES+"/exam-sessions"),FULL).andExpect(status().isForbidden());
        toggle(MODULES,"calendar",0,false).andExpect(status().isOk());
        assertThat(codes(body(effective(MODULES,FULL).andExpect(status().isOk())))).containsExactly(A);
        toggle(MODULES,"exams",1,true).andExpect(status().isOk());
        assertThat(codes(body(effective(MODULES,FULL).andExpect(status().isOk())))).containsExactly(E,A);
        assertThat(codes(body(configuration(MODULES,CONFIG).andExpect(status().isOk())))).containsExactly(E,S,A);
        assertThat(audits(MODULES)).isOne();
    }

    @Test
    void invalidUrlsDuplicatesAndStaleExactRepeatsNeverAuditAndRacesHaveOneWinner()throws Exception{
        configure(RACE,CONFIG,0,List.of("https://synthetic.invalid")).andExpect(status().isBadRequest());
        configure(RACE,CONFIG,0,List.of(A,A)).andExpect(status().isBadRequest());
        configure(RACE,CONFIG,0,List.of(A,C,E,S,A)).andExpect(status().isBadRequest());
        act(put(path(RACE)+"/configuration").contentType(MediaType.APPLICATION_JSON).content("""
            {"expectedRevision":0,"links":["ACADEMIC_SETUP"],"title":"Unapproved"}
            """),CONFIG).andExpect(status().isBadRequest());
        assertThat(audits(RACE)).isZero();
        try(var workers=Executors.newFixedThreadPool(2)){
            var go=new CountDownLatch(1);
            var a=workers.submit(()->{gate(go);return configure(RACE,CONFIG,0,List.of(A,E)).andReturn().getResponse().getStatus();});
            var b=workers.submit(()->{gate(go);return configure(RACE,CONFIG,0,List.of(C,S)).andReturn().getResponse().getStatus();});
            go.countDown();
            assertThat(List.of(a.get(10,TimeUnit.SECONDS),b.get(10,TimeUnit.SECONDS))).containsExactlyInAnyOrder(200,409);
        }
        var current=codes(body(configuration(RACE,CONFIG).andExpect(status().isOk())));
        configure(RACE,CONFIG,0,current).andExpect(status().isConflict());
        configure(RACE,CONFIG,1,current).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1));
        assertThat(audits(RACE)).isOne();
    }

    @Test
    void examGrantRevokedDuringRealCalendarLockWaitIsNotInReturnedPins()throws Exception{
        configure(WAIT,CONFIG,0,List.of(E,S)).andExpect(status().isOk());
        try(var work=Executors.newSingleThreadExecutor();var blocker=db()){
            blocker.setAutoCommit(false);
            try(var lock=blocker.prepareStatement("select pg_advisory_xact_lock(hashtextextended(?,0))")){
                lock.setString(1,"eduverse:school-module:"+WAIT+":calendar");lock.executeQuery().close();
            }
            var pending=work.submit(()->effective(WAIT,WAITING).andReturn().getResponse());
            try{
                var until=System.nanoTime()+TimeUnit.SECONDS.toNanos(7);
                boolean waiting=false;
                while(System.nanoTime()<until&&!waiting){
                    waiting=scalar("""
                        select count(*) from pg_stat_activity where datname=current_database() and usename='edu_app'
                         and wait_event_type='Lock' and query ilike '%module_lock%'
                        """)>0;
                    if(!waiting)Thread.sleep(15);
                }
                assertThat(waiting).isTrue();
                execute("delete from membership_role where school_id='%s' and subject='%s' and role_id='%s'".formatted(WAIT,WAITING,id(42)));
            }finally{blocker.commit();}
            var actual=pending.get(10,TimeUnit.SECONDS);
            assertThat(actual.getStatus()).isEqualTo(200);
            assertThat(codes(json.readTree(actual.getContentAsString()))).containsExactly(S);
        }
        assertThat(audits(WAIT)).isOne();
    }

    @Test
    void effectivePinsDoNotTouchAnySourceRecords()throws Exception{
        configure(NO_SOURCE_ROWS,CONFIG,0,List.of(E,S)).andExpect(status().isOk());
        try(var work=Executors.newSingleThreadExecutor();var blocker=db()){
            blocker.setAutoCommit(false);
            try(var sql=blocker.createStatement()){
                sql.execute("lock table exam_session,school_calendar_event in access exclusive mode");
            }
            try{
                var ready=work.submit(()->body(effective(NO_SOURCE_ROWS,FULL).andExpect(status().isOk()))).get(5,TimeUnit.SECONDS);
                assertThat(codes(ready)).containsExactly(E,S);
            }finally{blocker.rollback();}
        }
        assertThat(audits(NO_SOURCE_ROWS)).isOne();
    }

    private ResultActions effective(UUID school,String actor)throws Exception{return act(get(path(school)),actor);}
    private ResultActions configuration(UUID school,String actor)throws Exception{return act(get(path(school)+"/configuration"),actor);}
    private ResultActions configure(UUID school,String actor,int rev,List<String> links)throws Exception{
        var body=json.createObjectNode().put("expectedRevision",rev);var list=body.putArray("links");links.forEach(list::add);
        return act(put(path(school)+"/configuration").contentType(MediaType.APPLICATION_JSON).content(body.toString()),actor);
    }
    private ResultActions toggle(UUID school,String module,int rev,boolean enabled)throws Exception{
        var body=json.createObjectNode().put("expectedRevision",rev).put("enabled",enabled);
        return act(put("/api/v1/schools/"+school+"/modules/"+module).contentType(MediaType.APPLICATION_JSON)
            .content(body.toString()),MOD_ADMIN);
    }
    private ResultActions act(MockHttpServletRequestBuilder request,String actor)throws Exception{
        return mvc.perform(request.with(jwt().jwt(j->j.subject(actor))));
    }
    private JsonNode body(ResultActions result)throws Exception{return json.readTree(result.andReturn().getResponse().getContentAsString());}
    private static List<String> fields(JsonNode node){
        var labels=new java.util.ArrayList<String>();node.fieldNames().forEachRemaining(labels::add);return labels;
    }
    private static List<String> codes(JsonNode node){
        var labels=new java.util.ArrayList<String>();node.get("links").forEach(item->labels.add(item.asText()));return labels;
    }
    private static void gate(CountDownLatch go)throws Exception{if(!go.await(5,TimeUnit.SECONDS))throw new AssertionError("Synthetic gate not released");}
    private static String path(UUID school){return "/api/v1/schools/"+school+"/workspace-quick-links";}
    private static UUID id(int tail){return UUID.fromString("aa880000-0000-0000-0000-%012x".formatted(tail));}
    private static long audits(UUID school)throws Exception{
        return scalar("select count(*) from audit_event where school_id='%s' and action='school.workspace-quick-links.changed'".formatted(school));
    }
    private static long scalar(String sql)throws Exception{
        try(var c=db();var s=c.createStatement();var r=s.executeQuery(sql)){r.next();return r.getLong(1);}
    }
    private static void execute(String sql)throws Exception{try(var c=db();var s=c.createStatement()){s.execute(sql);}}
    private static java.sql.Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static void member(UUID school,String actor)throws Exception{
        execute("insert into school_membership(school_id,subject) values('%s','%s')".formatted(school,actor));
    }
    private static void grant(UUID school,String actor,int roleNo,String... permissions)throws Exception{member(school,actor);addRole(school,actor,roleNo,permissions);}
    private static void addRole(UUID school,String actor,int roleNo,String... permissions)throws Exception{
        UUID role=id(roleNo);
        execute("insert into school_role(school_id,id,label) values('%s','%s','Synthetic quick links %s')".formatted(school,role,roleNo));
        execute("insert into membership_role values('%s','%s','%s')".formatted(school,actor,role));
        for(String permission:permissions)execute("insert into role_permission values('%s','%s','%s')".formatted(school,role,permission));
    }
}
