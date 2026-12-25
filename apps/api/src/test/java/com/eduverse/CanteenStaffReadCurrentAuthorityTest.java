package com.eduverse;

import java.sql.Connection;
import java.sql.DriverManager;
import java.time.LocalDate;
import java.time.LocalTime;
import java.time.OffsetDateTime;
import java.time.ZoneId;
import java.time.ZoneOffset;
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
import org.springframework.web.server.ResponseStatusException;
import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc(print=MockMvcPrint.NONE,printOnlyOnFailure=false)
@Import(CanteenStaffReadCurrentAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class CanteenStaffReadCurrentAuthorityTest {
    private static final UUID FIRST=id(1),DISABLED=id(2),DRAFT_ROW=id(3),WITHDRAWN=id(4),MISSING=id(5);
    private static final String READER="synthetic-canteen-read",MANAGER="synthetic-canteen-category",DRAFT="synthetic-canteen-draft",
        PUBLISHER="synthetic-canteen-publish",BOTH="synthetic-canteen-read-and-category",PEER="synthetic-canteen-peer";
    @Autowired MockMvc mvc;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture only");};}}
    record Fixture(UUID school,UUID readRole,UUID manageRole,UUID draftRole){
        String categories(){return "/api/v1/schools/"+school+"/canteen/categories";}
        String category(UUID id){return categories()+"/"+id;}
        String menus(UUID id){return category(id)+"/menus";}
    }

    @Test void exactStaffScopesAndWithdrawnMenuHistoryKeepOriginalPlannedFoodSnapshot()throws Exception{
        var f=fixture(READER);var peer=fixture(PEER);var before=stored(f);var peerBefore=stored(peer);
        for(String actor:List.of(READER,MANAGER,BOTH)){
            categories(f,actor,null,1).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].id").value(FIRST.toString()));
            categories(f,actor,FIRST,1).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1))
                .andExpect(jsonPath("$[0].id").value(DISABLED.toString())).andExpect(jsonPath("$[0].enabled").value(false));
            categories(f,actor,DISABLED,1).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        }
        for(String actor:List.of(READER,MANAGER,DRAFT,BOTH)){
            context(f,actor,DISABLED).andExpect(status().isOk()).andExpect(jsonPath("$.id").value(DISABLED.toString()))
                .andExpect(jsonPath("$.label").value("Synthetic renamed "+READER)).andExpect(jsonPath("$.enabled").value(false))
                .andExpect(jsonPath("$.revision").doesNotExist());
            context(f,actor,MISSING).andExpect(status().isNotFound());
        }
        categories(f,DRAFT,null,10).andExpect(status().isForbidden());
        categories(f,PUBLISHER,null,10).andExpect(status().isForbidden());
        context(f,PUBLISHER,DISABLED).andExpect(status().isForbidden());
        menus(f,READER,DISABLED,null,1).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1))
            .andExpect(jsonPath("$[0].id").value(DRAFT_ROW.toString())).andExpect(jsonPath("$[0].state").value("DRAFT"));
        menus(f,READER,DISABLED,DRAFT_ROW,1).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1))
            .andExpect(jsonPath("$[0].id").value(WITHDRAWN.toString())).andExpect(jsonPath("$[0].state").value("WITHDRAWN"));
        detail(f,READER,DISABLED,WITHDRAWN).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.categoryLabel").value("Synthetic original "+READER))
            .andExpect(jsonPath("$.servingOn").value("2025-01-01")).andExpect(jsonPath("$.state").value("WITHDRAWN"))
            .andExpect(jsonPath("$.revision").value(2)).andExpect(jsonPath("$.startsAt").value("08:00"))
            .andExpect(jsonPath("$.endsAt").value("09:00")).andExpect(jsonPath("$.foods[0]").value("Rice"))
            .andExpect(jsonPath("$.foods[1]").value("Lentils")).andExpect(jsonPath("$.publisherSubject").doesNotExist());
        current(f,READER,DISABLED,"2025-01-01").andExpect(status().isOk()).andExpect(jsonPath("$.current.id").value(DRAFT_ROW.toString()))
            .andExpect(jsonPath("$.current.state").value("DRAFT"));
        current(f,READER,DISABLED,"2025-01-02").andExpect(status().isOk()).andExpect(jsonPath("$.current").value(org.hamcrest.Matchers.nullValue()));
        detail(f,READER,FIRST,WITHDRAWN).andExpect(status().isNotFound());
        detail(f,READER,DISABLED,MISSING).andExpect(status().isNotFound());
        menus(f,READER,MISSING,null,10).andExpect(status().isNotFound());
        current(f,READER,MISSING,"2025-01-01").andExpect(status().isNotFound());
        for(String actor:List.of(MANAGER,DRAFT,PUBLISHER,PEER)){
            menus(f,actor,DISABLED,null,10).andExpect(status().isForbidden());
            detail(f,actor,DISABLED,WITHDRAWN).andExpect(status().isForbidden());
            current(f,actor,DISABLED,"2025-01-01").andExpect(status().isForbidden());
        }
        detail(peer,PEER,DISABLED,WITHDRAWN).andExpect(status().isOk()).andExpect(jsonPath("$.categoryLabel").value("Synthetic original "+PEER));
        assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    @Test void realCategoryAndExactMenuWaitsReproveCurrentIndependentGrants()throws Exception{
        for(String gate:List.of("categories","context","missingContext","menusMissing","menus","detailRow","missingDetail","missingDateCategory","fallback")){
            var f=fixture(READER);var peer=fixture(PEER);var before=stored(f);var peerBefore=stored(peer);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                String marker;
                if(List.of("categories","context","missingContext","menusMissing","missingDateCategory","fallback").contains(gate)){
                    exec(blocker,"lock table school_canteen_category in access exclusive mode");marker="%from school_canteen_category%";
                }else if(gate.equals("detailRow")){
                    exec(blocker,"select id from school_canteen_menu where school_id=? and id=? for update",f.school(),WITHDRAWN);
                    marker="%from school_canteen_menu%for share%";
                }else{
                    exec(blocker,"lock table school_canteen_menu in access exclusive mode");marker="%from school_canteen_menu%";
                }
                var pending=pool.submit(()->switch(gate){
                    case "categories"->categories(f,MANAGER,null,10).andReturn().getResponse();
                    case "context"->context(f,DRAFT,DISABLED).andReturn().getResponse();
                    case "missingContext"->context(f,MANAGER,MISSING).andReturn().getResponse();
                    case "menusMissing"->menus(f,READER,MISSING,null,10).andReturn().getResponse();
                    case "menus"->menus(f,READER,DISABLED,DRAFT_ROW,1).andReturn().getResponse();
                    case "missingDetail"->detail(f,READER,DISABLED,MISSING).andReturn().getResponse();
                    case "missingDateCategory"->current(f,READER,MISSING,"2025-01-01").andReturn().getResponse();
                    case "fallback"->context(f,BOTH,DISABLED).andReturn().getResponse();
                    default->detail(f,READER,DISABLED,WITHDRAWN).andReturn().getResponse();
                });
                try{
                    await(observer,pid,marker,pending);
                    try(var c=db()){
                        switch(gate){
                            case "categories","missingContext"->exec(c,"delete from role_permission where school_id=? and role_id=? and permission='canteen.categories.manage'",f.school(),f.manageRole());
                            case "context"->exec(c,"delete from role_permission where school_id=? and role_id=? and permission='canteen.menus.manage'",f.school(),f.draftRole());
                            case "menus"->exec(c,"update school_module_setting set enabled=false where school_id=? and module_key='canteen'",f.school());
                            case "detailRow"->exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),READER);
                            default->exec(c,"delete from role_permission where school_id=? and role_id=? and permission='canteen.read'",f.school(),f.readRole());
                        }
                    }
                }finally{blocker.rollback();}
                var response=pending.get(30,TimeUnit.SECONDS);
                if(gate.equals("fallback")){
                    assertThat(response.getStatus()).isEqualTo(200);
                    assertThat(response.getContentAsString()).contains("Synthetic renamed "+READER);
                }else{
                    assertThat(response.getStatus()).as(gate).isEqualTo(403);
                    assertThat(response.getContentAsString()).doesNotContain("Synthetic original","Synthetic renamed","Rice","Lentils","categoryLabel");
                }
            }
            assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        }
    }

    @Test void exactExistingDraftDateAndFutureStartGuardsReapplyAtReceiptWithoutWallClockSleeps(){
        var zone=ZoneId.of("Pacific/Kiritimati");
        var day=LocalDate.of(2028,1,2);
        var schedule=SchoolCanteenService.schedule(day,LocalTime.of(8,0),LocalTime.of(9,30),zone);
        var before=schedule.start().minusMinutes(1);
        SchoolCanteenService.requireDraftDate(day,zone,before);
        SchoolCanteenService.requireDraftStart(schedule,before);
        assertThatThrownBy(()->SchoolCanteenService.requireDraftStart(schedule,schedule.start()))
            .isInstanceOf(ResponseStatusException.class)
            .satisfies(error->assertThat(((ResponseStatusException)error).getStatusCode().value()).isEqualTo(409));
        var nextDay=OffsetDateTime.parse("2028-01-03T00:00:00+14:00");
        assertThatThrownBy(()->SchoolCanteenService.requireDraftDate(day,zone,nextDay))
            .isInstanceOf(ResponseStatusException.class)
            .satisfies(error->assertThat(((ResponseStatusException)error).getStatusCode().value()).isEqualTo(400));
        SchoolCanteenService.requireDraftDate(day.plusDays(90),zone,before);
        assertThatThrownBy(()->SchoolCanteenService.requireDraftDate(day.plusDays(91),zone,before))
            .isInstanceOf(ResponseStatusException.class)
            .satisfies(error->assertThat(((ResponseStatusException)error).getStatusCode().value()).isEqualTo(400));
    }

    @Test void privateDraftOnlyAuthorReceiptAndExactReaderPreserveSchoolLocalPlan()throws Exception{
        var f=fixture(READER);var peer=fixture(PEER);var peerBefore=stored(peer);
        var day=LocalDate.now(ZoneOffset.UTC).plusDays(2);
        var created=create(f,DRAFT,FIRST,day).andExpect(status().isCreated()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.state").value("DRAFT")).andExpect(jsonPath("$.revision").value(0))
            .andExpect(jsonPath("$.foods").doesNotExist()).andReturn().getResponse();
        var menu=UUID.fromString(new com.fasterxml.jackson.databind.ObjectMapper().readTree(created.getContentAsString()).get("id").asText());
        detail(f,DRAFT,FIRST,menu).andExpect(status().isForbidden());
        detail(f,READER,FIRST,menu).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.id").value(menu.toString())).andExpect(jsonPath("$.categoryLabel").value("Synthetic first"))
            .andExpect(jsonPath("$.servingOn").value(day.toString())).andExpect(jsonPath("$.startsAt").value("08:00"))
            .andExpect(jsonPath("$.endsAt").value("09:30")).andExpect(jsonPath("$.timezone").value("UTC"))
            .andExpect(jsonPath("$.foods[0]").value("Toast")).andExpect(jsonPath("$.foods[1]").value("Rice"))
            .andExpect(jsonPath("$.state").value("DRAFT")).andExpect(jsonPath("$.revision").value(0));
        detail(peer,PEER,FIRST,menu).andExpect(status().isNotFound());
        assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    @Test void realDraftAuditWaitReprovesCurrentGrantMembershipAndModuleBeforeReceipt()throws Exception{
        for(String gate:List.of("grant","membership","module")){
            var f=fixture(READER);var peer=fixture(PEER);var before=stored(f);var peerBefore=stored(peer);
            var day=LocalDate.now(ZoneOffset.UTC).plusDays(2);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                exec(blocker,"lock table audit_event in access exclusive mode");
                var pending=pool.submit(()->create(f,DRAFT,FIRST,day).andReturn().getResponse());
                try{
                    await(observer,pid,"%insert into audit_event%",pending);
                    try(var c=db()){
                        switch(gate){
                            case "grant"->exec(c,"delete from role_permission where school_id=? and role_id=? and permission='canteen.menus.manage'",f.school(),f.draftRole());
                            case "membership"->exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),DRAFT);
                            default->exec(c,"update school_module_setting set enabled=false where school_id=? and module_key='canteen'",f.school());
                        }
                    }
                }finally{blocker.rollback();}
                var response=pending.get(30,TimeUnit.SECONDS);
                assertThat(response.getStatus()).as(gate).isEqualTo(403);
                assertThat(response.getContentAsString()).doesNotContain("Toast","Rice","categoryLabel","revision");
            }
            assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        }
    }

    private ResultActions create(Fixture f,String actor,UUID category,LocalDate day)throws Exception{
        var body="{\"servingOn\":\""+day+"\",\"startsAt\":\"08:00\",\"endsAt\":\"09:30\",\"foods\":[\"Toast\",\"Rice\"]}";
        return mvc.perform(post(f.menus(category)).contentType("application/json").content(body).with(jwt().jwt(j->j.subject(actor))));
    }

    private ResultActions categories(Fixture f,String actor,UUID after,int limit)throws Exception{
        var r=get(f.categories()).queryParam("limit",Integer.toString(limit)).with(jwt().jwt(j->j.subject(actor)));
        if(after!=null)r.queryParam("after",after.toString());return mvc.perform(r);
    }
    private ResultActions menus(Fixture f,String actor,UUID cat,UUID after,int limit)throws Exception{
        var r=get(f.menus(cat)).queryParam("limit",Integer.toString(limit)).with(jwt().jwt(j->j.subject(actor)));
        if(after!=null)r.queryParam("after",after.toString());return mvc.perform(r);
    }
    private ResultActions context(Fixture f,String actor,UUID cat)throws Exception{
        return mvc.perform(get(f.category(cat)+"/context").with(jwt().jwt(j->j.subject(actor))));
    }
    private ResultActions detail(Fixture f,String actor,UUID cat,UUID menu)throws Exception{
        return mvc.perform(get(f.menus(cat)+"/"+menu).with(jwt().jwt(j->j.subject(actor))));
    }
    private ResultActions current(Fixture f,String actor,UUID cat,String day)throws Exception{
        return mvc.perform(get(f.category(cat)+"/current-on-date").queryParam("day",day).with(jwt().jwt(j->j.subject(actor))));
    }
    private static Fixture fixture(String reader)throws Exception{
        UUID school=UUID.randomUUID(),read=UUID.randomUUID(),manage=UUID.randomUUID(),draft=UUID.randomUUID(),pub=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic planned menu','#164E63','UTC','en-IN',false)",school,"synth-canteen-read-"+school);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'canteen',true,1)",school);
            exec(c,"insert into school_membership(school_id,subject) values (?,?),(?,?),(?,?),(?,?),(?,?)",school,reader,school,MANAGER,school,DRAFT,school,PUBLISHER,school,BOTH);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic read'),(?,?,'Synthetic category'),(?,?,'Synthetic draft'),(?,?,'Synthetic publisher')",school,read,school,manage,school,draft,school,pub);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?),(?,?,?),(?,?,?),(?,?,?),(?,?,?),(?,?,?)",school,reader,read,school,MANAGER,manage,school,DRAFT,draft,school,PUBLISHER,pub,school,BOTH,read,school,BOTH,manage);
            exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'canteen.read'),(?,?,'canteen.categories.manage'),(?,?,'canteen.menus.manage'),(?,?,'canteen.menus.publish')",school,read,school,manage,school,draft,school,pub);
            exec(c,"insert into school_canteen_category(school_id,id,code,label,enabled,revision) values (?,?,'FIRST','Synthetic first',true,0),(?,?,'DISABLED',?,false,2)",school,FIRST,school,DISABLED,"Synthetic renamed "+reader);
            exec(c,"insert into school_canteen_menu(school_id,id,category_id,category_label,serving_on,starts_at,ends_at,timezone,starts_instant,ends_instant,foods,author_subject,editor_subject,publisher_subject,state,revision) values (?,?,?,?,date '2025-01-01',time '08:00',time '09:00','UTC',cast('2025-01-01T08:00:00Z' as timestamptz),cast('2025-01-01T09:00:00Z' as timestamptz),cast(? as jsonb),?,?,null,'DRAFT',0),(?,?,?,?,date '2025-01-01',time '08:00',time '09:00','UTC',cast('2025-01-01T08:00:00Z' as timestamptz),cast('2025-01-01T09:00:00Z' as timestamptz),cast(? as jsonb),?,?,?,'WITHDRAWN',2)",school,DRAFT_ROW,DISABLED,"Synthetic renamed "+reader,"[\"Toast\"]",DRAFT,DRAFT,school,WITHDRAWN,DISABLED,"Synthetic original "+reader,"[\"Rice\",\"Lentils\"]",DRAFT,DRAFT,PUBLISHER);
            c.commit();
        }
        return new Fixture(school,read,manage,draft);
    }
    private static List<String> stored(Fixture f)throws Exception{
        try(var c=db()){
            var result=new ArrayList<String>();
            for(String table:List.of("school_canteen_category","school_canteen_menu","audit_event")){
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
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected canteen staff read wait: "+marker);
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
    private static UUID id(int n){return UUID.fromString("a1950000-0000-4000-8000-%012d".formatted(n));}
}
