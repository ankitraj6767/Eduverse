package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.DriverManager;
import java.time.LocalDate;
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
@Import(OperationalChecklistTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class OperationalChecklistTest {
    private static final UUID CEDAR=id(1),WILLOW=id(2),EDGE=id(3),RACE=id(4),WAIT=id(5),LIFE=id(6),HISTORY=id(7);
    private static final String READER="checklist-synth-reader", CONFIG="checklist-synth-config",
        STAFF="checklist-synth-staff", CLOSE="checklist-synth-close", NOBODY="checklist-synth-nobody";
    private static final String A="SHARED_AREAS_READY", B="PRINT_MATERIALS_READY", C="ROOM_BOOKINGS_REVIEWED", D="NEXT_DAY_SETUP_READY";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt { @Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic identities");};} }

    @BeforeAll
    void seed()throws Exception{
        for(var school:List.of(CEDAR,WILLOW,EDGE,RACE,WAIT,LIFE,HISTORY)){
            execute("insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values('%s','checklist-%s','Synthetic school','#123456','%s','en-IN',false)"
                .formatted(school,school.toString().substring(32),school.equals(EDGE)?"Etc/GMT+12":"Asia/Kolkata"));
            grant(school,READER,"read",1);grant(school,CONFIG,"configure",2);
            grant(school,STAFF,"complete",3);grant(school,CLOSE,"close",4);
            execute("insert into school_membership(school_id,subject) values('%s','%s')".formatted(school,NOBODY));
            if(!school.equals(WILLOW))execute("""
                insert into school_module_setting(school_id,module_key,enabled,revision)
                values('%s','operational_checklists',true,1)
                """.formatted(school));
        }
    }

    @Test
    void historyReadsOnlyExactFrozenItemChangesAtOneAuthorizedRunRevision()throws Exception{
        var date=today(HISTORY);
        String route=day(HISTORY,"OPENING",date);
        create(HISTORY,"OPENING",CONFIG,0,A).andExpect(status().isOk());
        var started=json.readTree(start(route,STAFF,1).andExpect(status().isOk()).andReturn().getResponse().getContentAsString());
        String run=started.path("id").asText();
        act(history(route,run,1),READER).andExpect(status().isOk()).andExpect(jsonPath("$.changes.length()").value(0))
            .andExpect(jsonPath("$.nextAfter").value(org.hamcrest.Matchers.nullValue()));
        mark(route,STAFF,A,1,"CHECKED").andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(2));
        mark(route,STAFF,A,2,"CHECKED").andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(2));
        for(int i=2;i<=13;i++)mark(route,STAFF,A,i,i%2==0?"UNCHECKED":"CHECKED")
            .andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(i+1));
        close(route,CLOSE,14).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(15));
        create(HISTORY,"OPENING",CONFIG,1,C).andExpect(status().isOk());
        long before=audit(HISTORY);
        act(history(route,run,14),READER).andExpect(status().isConflict());
        var page=json.readTree(act(history(route,run,15),READER).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.id").value(run))
            .andExpect(jsonPath("$.day").value(date.toString())).andExpect(jsonPath("$.templateVersion").value(1))
            .andExpect(jsonPath("$.state").value("CLOSED")).andExpect(jsonPath("$.revision").value(15))
            .andExpect(jsonPath("$.nextAfter").value(13)).andReturn().getResponse().getContentAsString()).path("changes");
        assertThat(page.size()).isEqualTo(12);
        for(int i=0;i<12;i++){
            var transition=page.get(i);
            assertThat(transition.size()).isEqualTo(3);
            assertThat(transition.path("revision").asInt()).isEqualTo(i+2);
            assertThat(transition.path("code").asText()).isEqualTo(A);
            assertThat(transition.path("checked").asBoolean()).isEqualTo(i%2==0);
        }
        act(history(route,run,15).param("after","13"),READER).andExpect(status().isOk())
            .andExpect(jsonPath("$.changes.length()").value(1)).andExpect(jsonPath("$.changes[0].revision").value(14))
            .andExpect(jsonPath("$.changes[0].checked").value(true))
            .andExpect(jsonPath("$.nextAfter").value(org.hamcrest.Matchers.nullValue()));
        for(String alias:List.of(date+"+00:00",date+"Z","2090-02-30","0000-01-01"))
            act(history(route.replace(date.toString(),alias),run,15),READER).andExpect(status().isBadRequest())
                .andExpect(result->assertThat(result.getResponse().getContentAsString()).doesNotContain("\"changes\"",A));
        act(history(route,run,15).param("after","14"),READER).andExpect(status().isNotFound());
        act(history(route,run,15).param("after","13","14"),READER).andExpect(status().isBadRequest());
        act(history(route,id(99).toString(),15),READER).andExpect(status().isNotFound());
        act(history(day(HISTORY,"OPENING",date.minusDays(1)),run,15),READER).andExpect(status().isNotFound());
        act(history(day(CEDAR,"OPENING",date),run,15),READER).andExpect(status().isNotFound());
        act(history(route,run,15),STAFF).andExpect(status().isForbidden());
        String member=" where school_id='"+HISTORY+"' and subject='"+READER+"'";
        execute("update school_membership set active=false"+member);
        try{act(history(route,run,15),READER).andExpect(status().isForbidden());}
        finally{execute("update school_membership set active=true"+member);}
        String module=" where school_id='"+HISTORY+"' and module_key='operational_checklists'";
        execute("update school_module_setting set enabled=false"+module);
        try{act(history(route,run,15),READER).andExpect(status().isForbidden());}
        finally{execute("update school_module_setting set enabled=true"+module);}
        act(history(route,run,15).param("after","13"),READER).andExpect(status().isOk());
        assertThat(audit(HISTORY)).isEqualTo(before);
    }

    private static MockHttpServletRequestBuilder history(String route,String run,long revision){
        return get(route+"/history").param("run",run).param("revision",Long.toString(revision));
    }

    @Test
    void optInAndIndependentGrantsAlwaysKeepReceiptsAndTenantExact()throws Exception{
        var date=today(CEDAR);
        act(get(base(WILLOW)+"/capabilities"),READER).andExpect(status().isForbidden());
        create(WILLOW,"OPENING",CONFIG,0,A).andExpect(status().isForbidden());
        act(get(base(CEDAR)+"/capabilities"),NOBODY).andExpect(status().isForbidden());
        var result=act(get(base(CEDAR)+"/capabilities"),CLOSE).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andReturn().getResponse().getContentAsString();
        assertThat(json.readTree(result)).isEqualTo(json.readTree("""
            {"canRead":false,"canConfigure":false,"canComplete":false,"canClose":true,"schoolToday":"%s"}
            """.formatted(date)));
        create(CEDAR,"OPENING",READER,0,A).andExpect(status().isForbidden());
        create(CEDAR,"OPENING",CONFIG,0,A,A).andExpect(status().isBadRequest());
        create(CEDAR,"OPENING",CONFIG,0,"SYNTHETIC PERSON NAME").andExpect(status().isBadRequest());
        act(put(base(CEDAR)+"/templates/OPENING").contentType(MediaType.APPLICATION_JSON)
            .content("{\"expectedRevision\":0,\"itemCodes\":[\""+A+"\"],\"personalNote\":\"Fictional text\"}"),CONFIG)
            .andExpect(status().isBadRequest());
        act(put(base(CEDAR)+"/templates/OPENING").contentType(MediaType.APPLICATION_JSON)
            .content("{\"expectedRevision\":0.4,\"itemCodes\":[\""+A+"\"]}"),CONFIG)
            .andExpect(status().isBadRequest());
        create(CEDAR,"OPENING",CONFIG,0,A).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1))
            .andExpect(jsonPath("$.state").value("ACTIVE")).andExpect(jsonPath("$.itemCodes").doesNotExist());
        act(get(base(CEDAR)+"/templates"),CONFIG).andExpect(status().isForbidden());
        act(get(base(CEDAR)+"/templates"),READER).andExpect(status().isOk()).andExpect(jsonPath("$[0].itemCodes[0]").value(A));
        act(get(base(RACE)+"/templates"),READER).andExpect(status().isOk())
            .andExpect(jsonPath("$[?(@.kind == 'OPENING')]").isEmpty());
        String route=day(CEDAR,"OPENING",date);
        start(route,CLOSE,1).andExpect(status().isForbidden());
        start(route,STAFF,1).andExpect(status().isOk());
        act(get(route),STAFF).andExpect(status().isForbidden());
        act(get(route),READER).andExpect(status().isOk()).andExpect(jsonPath("$.items[0].checked").value(false))
            .andExpect(jsonPath("$.actorSubject").doesNotExist());
        act(get(day(WAIT,"OPENING",date)),READER).andExpect(status().isNotFound());
        act(get(base(RACE)+"/templates"),READER).andExpect(status().isOk());
        assertThat(audit(CEDAR)).isEqualTo(2);
    }

    @Test
    void exactSnapshotsKeepOriginalOrderAndOldDayAfterVersionChangeAndRetirement()throws Exception{
        var date=today(EDGE);
        String original=day(EDGE,"FACILITY_READINESS",date);
        create(EDGE,"FACILITY_READINESS",CONFIG,0,B,A).andExpect(status().isOk());
        start(original,STAFF,1).andExpect(status().isOk());
        create(EDGE,"FACILITY_READINESS",CONFIG,1,B,A).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1));
        create(EDGE,"FACILITY_READINESS",CONFIG,1,C,D).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(2));
        create(EDGE,"FACILITY_READINESS",CONFIG,1,C).andExpect(status().isConflict());
        start(original,STAFF,2).andExpect(status().isConflict());
        start(original,STAFF,1).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1));
        mark(original,STAFF,C,1,"CHECKED").andExpect(status().isNotFound());
        mark(original,STAFF,B,1,"CHECKED").andExpect(status().isOk());
        act(get(original),READER).andExpect(status().isOk())
            .andExpect(jsonPath("$.templateVersion").value(1)).andExpect(jsonPath("$.items[0].code").value(B))
            .andExpect(jsonPath("$.items[0].checked").value(true)).andExpect(jsonPath("$.items[1].code").value(A));
        // A controlled synthetic timezone shift changes the actual statement day, without wall-clock sleeps.
        execute("update school set timezone='Pacific/Kiritimati' where id='%s'".formatted(EDGE));
        var newer=today(EDGE);
        assertThat(newer).isAfter(date);
        act(get(base(EDGE)+"/capabilities"),STAFF).andExpect(status().isOk()).andExpect(jsonPath("$.schoolToday").value(newer.toString()));
        mark(original,STAFF,A,2,"CHECKED").andExpect(status().isConflict());
        start(day(EDGE,"FACILITY_READINESS",newer.plusDays(1)),STAFF,2).andExpect(status().isConflict());
        String newRun=day(EDGE,"FACILITY_READINESS",newer);
        start(newRun,STAFF,2).andExpect(status().isOk());
        act(get(newRun),READER).andExpect(status().isOk())
            .andExpect(jsonPath("$.templateVersion").value(2)).andExpect(jsonPath("$.items[0].code").value(C));
        configureRetire(EDGE,"FACILITY_READINESS",2).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(3));
        start(newRun,STAFF,2).andExpect(status().isOk());
        mark(newRun,STAFF,C,1,"CHECKED").andExpect(status().isOk());
        act(get(original),READER).andExpect(status().isOk()).andExpect(jsonPath("$.items[0].code").value(B));
        create(EDGE,"FACILITY_READINESS",CONFIG,3,A).andExpect(status().isConflict());
        create(EDGE,"SUPPLIES_REVIEW",CONFIG,0,B).andExpect(status().isOk());
        configureRetire(EDGE,"SUPPLIES_REVIEW",1).andExpect(status().isOk());
        start(day(EDGE,"SUPPLIES_REVIEW",newer),STAFF,2).andExpect(status().isConflict());
        assertThat(scalar("select count(*) from school_checklist_version where school_id='"+EDGE+"'")).isEqualTo(3);
        assertThat(scalar("select count(*) from school_checklist_day where school_id='"+EDGE+"'")).isEqualTo(2);
        assertThat(audit(EDGE)).isEqualTo(9);
    }

    @Test
    void reviewedUndoCloseAndTerminalStateHaveExactCasAndNoExtraAudits()throws Exception{
        var date=today(LIFE);
        String route=day(LIFE,"CLOSING",date);
        create(LIFE,"CLOSING",CONFIG,0,B).andExpect(status().isOk());
        start(route,STAFF,1).andExpect(status().isOk());
        close(route,CLOSE,1).andExpect(status().isConflict());
        mark(route,STAFF,B,1,"CHECKED").andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(2));
        mark(route,STAFF,B,1,"CHECKED").andExpect(status().isConflict());
        mark(route,STAFF,B,2,"CHECKED").andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(2));
        mark(route,STAFF,B,2,"UNCHECKED").andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(3));
        close(route,CLOSE,3).andExpect(status().isConflict());
        mark(route,STAFF,B,3,"CHECKED").andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(4));
        close(route,STAFF,4).andExpect(status().isForbidden());
        close(route,CLOSE,4).andExpect(status().isOk()).andExpect(jsonPath("$.state").value("CLOSED"))
            .andExpect(jsonPath("$.revision").value(5)).andExpect(jsonPath("$.items").doesNotExist());
        mark(route,STAFF,B,5,"UNCHECKED").andExpect(status().isConflict());
        close(route,CLOSE,5).andExpect(status().isConflict());
        act(get(route),READER).andExpect(status().isOk()).andExpect(jsonPath("$.state").value("CLOSED"))
            .andExpect(jsonPath("$.items[0].checked").value(true));
        assertThat(scalar("""
            select count(*) from school_checklist_change c join school_checklist_template t on t.school_id=c.school_id and t.id=c.template_id
            where c.school_id='%s' and t.kind='CLOSING'
            """.formatted(LIFE))).isEqualTo(3);
        assertThat(scalar("""
            select count(*) from audit_event a join school_checklist_template t on t.school_id=a.school_id and t.id=a.target_resource_id
            where a.school_id='%s' and t.kind='CLOSING' and a.action like 'checklist.day.%%'
            """.formatted(LIFE))).isEqualTo(5);
    }

    @Test
    void duplicateStartThenConcurrentUndoAndCloseCannotBothChangeOneRevision()throws Exception{
        var route=day(RACE,"FACILITY_READINESS",today(RACE));
        create(RACE,"FACILITY_READINESS",CONFIG,0,A).andExpect(status().isOk());
        try(var workers=Executors.newFixedThreadPool(2)){
            var go=new CountDownLatch(1);
            java.util.concurrent.Callable<String> starter=()->{
                if(!go.await(5,TimeUnit.SECONDS))throw new AssertionError("Synthetic gate not released");
                return start(route,STAFF,1).andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
            };
            var first=workers.submit(starter);var second=workers.submit(starter);go.countDown();
            assertThat(json.readTree(first.get(10,TimeUnit.SECONDS))).isEqualTo(json.readTree(second.get(10,TimeUnit.SECONDS)));
            mark(route,STAFF,A,1,"CHECKED").andExpect(status().isOk());
            var change=new CountDownLatch(1);
            var undo=workers.submit(()->{
                if(!change.await(5,TimeUnit.SECONDS))throw new AssertionError("Synthetic gate not released");
                return mark(route,STAFF,A,2,"UNCHECKED").andReturn().getResponse().getStatus();
            });
            var end=workers.submit(()->{
                if(!change.await(5,TimeUnit.SECONDS))throw new AssertionError("Synthetic gate not released");
                return close(route,CLOSE,2).andReturn().getResponse().getStatus();
            });
            change.countDown();
            assertThat(List.of(undo.get(10,TimeUnit.SECONDS),end.get(10,TimeUnit.SECONDS))).containsExactlyInAnyOrder(200,409);
        }
        assertThat(audit(RACE)).isEqualTo(4);
        assertThat(scalar("select count(*) from school_checklist_day where school_id='"+RACE+"'")).isOne();
        act(get(route),READER).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(3));
    }

    @Test
    void revokingCurrentStaffWhileWaitingOnExactKindBlocksMutationAndAudit()throws Exception{
        String kind="SUPPLIES_REVIEW", route=day(WAIT,kind,today(WAIT));
        create(WAIT,kind,CONFIG,0,A).andExpect(status().isOk());
        try(var worker=Executors.newSingleThreadExecutor();var blocker=db()){
            blocker.setAutoCommit(false);
            try(var lock=blocker.prepareStatement("select pg_advisory_xact_lock(hashtextextended(?,0))")){
                lock.setString(1,"eduverse:operational-checklists:"+WAIT+":"+kind);lock.executeQuery().close();
            }
            var pending=worker.submit(()->start(route,STAFF,1).andReturn().getResponse().getStatus());
            try{
                var deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(7);
                boolean waiting=false;
                while(System.nanoTime()<deadline && !waiting){
                    waiting=scalar("""
                        select count(*) from pg_stat_activity where datname=current_database() and usename='edu_app'
                         and wait_event_type='Lock' and query ilike '%checklist_kind_lock%'
                        """)>0;
                    if(!waiting)Thread.sleep(15);
                }
                assertThat(waiting).isTrue();
                execute("delete from membership_role where school_id='%s' and subject='%s'".formatted(WAIT,STAFF));
            }finally{blocker.commit();}
            assertThat(pending.get(10,TimeUnit.SECONDS)).isEqualTo(403);
        }
        assertThat(audit(WAIT)).isOne();
        assertThat(scalar("select count(*) from school_checklist_day where school_id='"+WAIT+"'")).isZero();
    }

    private ResultActions create(UUID school,String kind,String actor,int rev,String... codes)throws Exception{
        return act(put(base(school)+"/templates/"+kind).contentType(MediaType.APPLICATION_JSON)
            .content("{\"expectedRevision\":"+rev+",\"itemCodes\":"+json.writeValueAsString(codes)+"}"),actor);
    }
    private ResultActions configureRetire(UUID school,String kind,int rev)throws Exception{
        return act(post(base(school)+"/templates/"+kind+"/retire").contentType(MediaType.APPLICATION_JSON).content(revision(rev)),CONFIG);
    }
    private ResultActions start(String route,String actor,int rev)throws Exception{
        return act(put(route+"/start").contentType(MediaType.APPLICATION_JSON).content(revision(rev)),actor);
    }
    private ResultActions close(String route,String actor,int rev)throws Exception{
        return act(post(route+"/close").contentType(MediaType.APPLICATION_JSON).content(revision(rev)),actor);
    }
    private ResultActions mark(String route,String actor,String code,int rev,String state)throws Exception{
        return act(put(route+"/items/"+code).contentType(MediaType.APPLICATION_JSON)
            .content("{\"expectedRevision\":"+rev+",\"state\":\""+state+"\"}"),actor);
    }
    private ResultActions act(MockHttpServletRequestBuilder request,String actor)throws Exception{
        return mvc.perform(request.with(jwt().jwt(j->j.subject(actor))));
    }
    private static String revision(int rev){return "{\"expectedRevision\":"+rev+"}";}
    private static String day(UUID school,String kind,LocalDate date){return base(school)+"/templates/"+kind+"/days/"+date;}
    private static String base(UUID school){return "/api/v1/schools/"+school+"/operational-checklists";}
    private static UUID id(int tail){return UUID.fromString("7b900000-0000-0000-0000-%012x".formatted(tail));}
    private static long audit(UUID school)throws Exception{
        return scalar("select count(*) from audit_event where school_id='%s' and action like 'checklist.%%'".formatted(school));
    }
    private static LocalDate today(UUID school)throws Exception{
        try(var c=db();var s=c.createStatement();var r=s.executeQuery("select (clock_timestamp() at time zone timezone)::date from school where id='"+school+"'")){
            if(!r.next())throw new AssertionError("Missing synthetic school");return r.getObject(1,LocalDate.class);
        }
    }
    private static long scalar(String sql)throws Exception{
        try(var c=db();var s=c.createStatement();var r=s.executeQuery(sql)){r.next();return r.getLong(1);}
    }
    private static void execute(String sql)throws Exception{try(var c=db();var s=c.createStatement()){s.execute(sql);}}
    private static java.sql.Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static void grant(UUID school,String actor,String permission,int tail)throws Exception{
        UUID role=id(tail+20);
        execute("insert into school_membership(school_id,subject) values('%s','%s')".formatted(school,actor));
        execute("insert into school_role(school_id,id,label) values('%s','%s','Synthetic checklist %s')".formatted(school,role,permission));
        execute("insert into membership_role values('%s','%s','%s')".formatted(school,actor,role));
        execute("insert into role_permission values('%s','%s','operational_checklists.%s')".formatted(school,role,permission));
    }
}
