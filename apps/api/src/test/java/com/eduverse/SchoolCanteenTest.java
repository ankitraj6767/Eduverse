package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.DriverManager;
import java.sql.SQLException;
import java.time.LocalDate;
import java.time.LocalTime;
import java.time.ZoneId;
import java.util.ArrayList;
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
import org.springframework.web.server.ResponseStatusException;
import static org.assertj.core.api.Assertions.*;
import static org.hamcrest.Matchers.nullValue;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(SchoolCanteenTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class SchoolCanteenTest {
    private static final UUID CEDAR=id(1),WILLOW=id(2);
    private static final String ROOT="/api/v1/schools/"+CEDAR, CATS=ROOT+"/canteen/categories", MINE=ROOT+"/my-canteen/menus";
    private static final String CAT="canteen-synth-category", READ="canteen-synth-reader", DRAFT="canteen-synth-editor", PUBLISH="canteen-synth-publisher",
        DUAL="canteen-synth-both", DESK="canteen-synth-review-desk", MEMBER="canteen-synth-member";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    private LocalDate today;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt { @Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic identities");};} }

    @BeforeAll
    void seed()throws Exception{
        try(var c=db();var s=c.createStatement()){
            try(var r=s.executeQuery("select (clock_timestamp() at time zone 'Pacific/Kiritimati')::date")){
                if(!r.next())throw new AssertionError("Missing school clock");today=r.getObject(1,LocalDate.class);
            }
            for(UUID school:List.of(CEDAR,WILLOW)){
                s.execute("insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values ('"+school+
                    "','synthetic-canteen-"+(school.equals(CEDAR)?"cedar":"willow")+"','Synthetic school','#123456','Pacific/Kiritimati','en-IN',false)");
                grant(s,school,CAT,"canteen.categories.manage");grant(s,school,READ,"canteen.read");
                grant(s,school,DRAFT,"canteen.menus.manage");grant(s,school,PUBLISH,"canteen.menus.publish");
                grant(s,school,DUAL,"canteen.menus.manage","canteen.menus.publish","canteen.read");
                grant(s,school,DESK,"canteen.read","canteen.menus.manage","canteen.menus.publish");
                s.execute("insert into school_membership(school_id,subject) values ('"+school+"','"+MEMBER+"')");
            }
        }
    }

    @Test
    void reviewedImmutableMenusAndPreciseSchoolTime()throws Exception{
        mvc.perform(get(MINE+"/random")).andExpect(status().isUnauthorized());
        act(get(ROOT+"/canteen/capabilities"),CAT,null).andExpect(status().isForbidden());
        act(get(ROOT+"/my-canteen/capabilities"),MEMBER,null).andExpect(jsonPath("$.enabled").value(false))
            .andExpect(jsonPath("$.schoolToday").value(nullValue()));
        var tomorrow=today.plusDays(1);
        act(get(MINE).param("from",tomorrow.toString()).param("to",tomorrow.toString()),MEMBER,null).andExpect(status().isForbidden());
        for(UUID school:List.of(CEDAR,WILLOW))execute("insert into school_module_setting(school_id,module_key,enabled,revision) values ('"
            +school+"','canteen',true,1)");
        act(get(ROOT+"/canteen/capabilities"),PUBLISH,null).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.canPublish").value(true)).andExpect(jsonPath("$.canDraft").value(false))
            .andExpect(jsonPath("$.schoolToday").value(today.toString())).andExpect(jsonPath("$.timezone").value("Pacific/Kiritimati"));
        act(get(ROOT+"/my-canteen/capabilities"),MEMBER,null).andExpect(status().isOk()).andExpect(jsonPath("$.enabled").value(true))
            .andExpect(jsonPath("$.disclaimer").value(SchoolCanteenService.DISCLAIMER))
            .andExpect(jsonPath("$.schoolToday").value(today.toString())).andExpect(jsonPath("$.length()").value(3));
        act(get(ROOT+"/my-canteen/capabilities"),"canteen-unlinked-user",null).andExpect(jsonPath("$.enabled").value(false));
        act(get(CATS),DRAFT,null).andExpect(status().isForbidden());
        act(post(CATS),READ,category("LUNCH","Lunch")).andExpect(status().isForbidden());
        act(post(CATS),CAT,category("LUNCH","Allergen-free Lunch")).andExpect(status().isBadRequest());
        String group=identifier(act(post(CATS),CAT,category(" lunch ","Lunch")).andExpect(status().isCreated()));
        String times=CATS+"/"+group+"/menus";
        String groupTwo=identifier(act(post(CATS),CAT,category("SNACK","Snack")).andExpect(status().isCreated()));
        act(post(CATS),CAT,category("LUNCH","Duplicate lunch")).andExpect(status().isConflict());
        act(get(CATS),CAT,null).andExpect(status().isOk()).andExpect(jsonPath("$[?(@.code == 'LUNCH')].label").isArray());
        act(get(times),DRAFT,null).andExpect(status().isForbidden());
        String categoryDetail=CATS+"/"+group;
        long initialCategoryAudit=count("select count(*) from audit_event where school_id='"+CEDAR+"' and resource_id='"+group+"'");
        var observedCategory=parse(act(get(categoryDetail),CAT,null).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")));
        assertThat(observedCategory).isEqualTo(json.readTree("""
            {"id":"%s","code":"LUNCH","label":"Lunch","enabled":true,"revision":0}
            """.formatted(group)));
        assertThat(count("select count(*) from audit_event where school_id='"+CEDAR+"' and resource_id='"+group+"'"))
            .isEqualTo(initialCategoryAudit);
        for(String actor:List.of(READ,DRAFT,PUBLISH,MEMBER))
            act(get(categoryDetail),actor,null).andExpect(status().isForbidden());
        act(get(categoryDetail.replace(CEDAR.toString(),WILLOW.toString())),CAT,null).andExpect(status().isNotFound());
        String context=CATS+"/"+group+"/context";
        act(get(context),DRAFT,null).andExpect(status().isOk()).andExpect(jsonPath("$.id").value(group))
            .andExpect(jsonPath("$.label").value("Lunch")).andExpect(jsonPath("$.enabled").value(true))
            .andExpect(jsonPath("$.length()").value(3));
        act(get(context),CAT,null).andExpect(status().isOk());
        act(get(context),READ,null).andExpect(status().isOk());
        act(get(context),PUBLISH,null).andExpect(status().isForbidden());
        act(get(context.replace(CEDAR.toString(),WILLOW.toString())),DRAFT,null).andExpect(status().isNotFound());
        String good=draft(tomorrow,"11:30","12:30","[\"Lemon rice\",\"Roasted chickpeas\"]");
        act(post(times),PUBLISH,good).andExpect(status().isForbidden());
        act(post(times.replace(CEDAR.toString(),WILLOW.toString())),DRAFT,good).andExpect(status().isNotFound());
        for(String bad:List.of(draft(today.minusDays(1),"11:30","12:30","[\"Rice\"]"),draft(today.plusDays(91),"11:30","12:30","[\"Rice\"]"),
            draft(tomorrow,"24:00","12:30","[\"Rice\"]"),draft(tomorrow,"11:30","10:30","[\"Rice\"]"),
            draft(tomorrow,"11:30","20:30","[\"Rice\"]"),draft(tomorrow,"11:30","12:30","[]"),
            draft(tomorrow,"11:30","12:30","[\"Peanut-free rice\"]"),draft(tomorrow,"11:30","12:30","[\"Rice ₹50\"]"),
            draft(tomorrow,"11:30","12:30","[\"Rice\",\"rice\"]"),draft(tomorrow,"11:30","12:30","[\"Rice\\u200bsoup\"]"),
            good.replace("}",",\"price\":100}"),good.replace("}",",\"foods\":[\"Dup\"]}"))){
            act(post(times),DRAFT,bad).andExpect(status().isBadRequest());
        }
        // Check the per-category/day partial key under real competing transactions.
        assertThat(race(post(times),DRAFT,good,post(times),DRAFT,good)).containsExactlyInAnyOrder(201,409);
        String menu=parse(act(get(times),READ,null).andExpect(status().isOk())).get(0).get("id").asText();
        var exact=times+"/"+menu;var flags=exact+"/actions";
        String servingLookup=CATS+"/"+group+"/current-on-date";
        long beforeDraftRead=count("select count(*) from audit_event where school_id='"+CEDAR+"' and resource_id='"+menu+"'");
        var knownDraft=parse(act(get(servingLookup).param("day",tomorrow.toString()),READ,null)
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store")));
        assertThat(knownDraft).isEqualTo(json.readTree("""
            {"schoolId":"%s","categoryId":"%s","servingOn":"%s","current":{"id":"%s","state":"DRAFT","revision":0}}
            """.formatted(CEDAR,group,tomorrow,menu)));
        assertThat(count("select count(*) from audit_event where school_id='"+CEDAR+"' and resource_id='"+menu+"'"))
            .isEqualTo(beforeDraftRead);
        for(String actor:List.of(CAT,DRAFT,PUBLISH,MEMBER))
            act(get(servingLookup).param("day",tomorrow.toString()),actor,null).andExpect(status().isForbidden());
        for(String invalidDate:List.of("2027-02-30","2027-04-01+05:30","2027-04-01Z","+10000-04-01","1899-12-31"," 2027-04-01 "))
            act(get(servingLookup).param("day",invalidDate),READ,null).andExpect(status().isBadRequest());
        act(get(servingLookup).param("day",tomorrow.toString(),tomorrow.toString()),READ,null)
            .andExpect(status().isBadRequest());
        act(get(servingLookup.replace(CEDAR.toString(),WILLOW.toString())).param("day",tomorrow.toString()),READ,null)
            .andExpect(status().isNotFound());
        var emptySibling=parse(act(get(CATS+"/"+groupTwo+"/current-on-date").param("day",tomorrow.toString()),READ,null)
            .andExpect(status().isOk()));
        assertThat(emptySibling.has("current")).isTrue();
        assertThat(emptySibling.get("current").isNull()).isTrue();
        act(get(flags),DRAFT,null).andExpect(status().isForbidden());
        act(get(flags),READ,null).andExpect(status().isForbidden());
        act(get(flags),PUBLISH,null).andExpect(status().isForbidden());
        act(get(flags),DESK,null).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.canEdit").value(true)).andExpect(jsonPath("$.canPublish").value(true))
            .andExpect(jsonPath("$.canAbandon").value(true)).andExpect(jsonPath("$.canWithdraw").value(false))
            .andExpect(jsonPath("$.length()").value(4));
        act(get(flags.replace(CEDAR.toString(),WILLOW.toString())),DESK,null).andExpect(status().isNotFound());
        act(get(MINE+"/"+menu),MEMBER,null).andExpect(status().isNotFound());
        act(get(MINE).param("from",tomorrow.toString()).param("to",tomorrow.toString()),MEMBER,null).andExpect(jsonPath("$.length()").value(0));
        act(get(exact.replace(group,groupTwo)),READ,null).andExpect(status().isNotFound());
        act(get(exact),READ,null).andExpect(status().isOk()).andExpect(jsonPath("$.state").value("DRAFT"))
            .andExpect(jsonPath("$.timezone").value("Pacific/Kiritimati"));
        act(put(exact+"/state"),DRAFT,state("PUBLISHED",0)).andExpect(status().isForbidden());
        execute("update school set timezone='UTC' where id='"+CEDAR+"'");
        act(get(flags),DESK,null).andExpect(jsonPath("$.canPublish").value(false));
        act(put(exact+"/state"),PUBLISH,state("PUBLISHED",0)).andExpect(status().isConflict());
        act(put(exact),DUAL,edit("11:30","12:30","[\"Lemon rice\",\"Roasted chickpeas\"]",0)).andExpect(status().isOk())
            .andExpect(jsonPath("$.revision").value(1)).andExpect(jsonPath("$.length()").value(3));
        act(get(flags),DUAL,null).andExpect(jsonPath("$.canPublish").value(false));
        act(get(flags),DESK,null).andExpect(jsonPath("$.canPublish").value(true));
        act(put(exact+"/state"),DUAL,state("PUBLISHED",1)).andExpect(status().isConflict());
        act(put(exact+"/state"),PUBLISH,state("PUBLISHED",0)).andExpect(status().isConflict());
        act(put(exact+"/state"),PUBLISH,state("PUBLISHED",1)).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(2));
        act(get(flags),DESK,null).andExpect(jsonPath("$.canWithdraw").value(true)).andExpect(jsonPath("$.canEdit").value(false));
        act(get(servingLookup).param("day",tomorrow.toString()),READ,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.current.id").value(menu)).andExpect(jsonPath("$.current.state").value("PUBLISHED"))
            .andExpect(jsonPath("$.current.revision").value(2));
        assertThatThrownBy(()->execute("update school_canteen_menu set state='WITHDRAWN',revision=3,foods='[\"Injected\"]'::jsonb where school_id='"+
            CEDAR+"' and id='"+menu+"'")).isInstanceOf(SQLException.class);
        act(put(exact),DRAFT,edit("11:30","12:30","[\"Changed rice\"]",2)).andExpect(status().isConflict());
        var visible=parse(act(get(MINE+"/"+menu),MEMBER,null).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.startsAt").value("11:30")).andExpect(jsonPath("$.endsAt").value("12:30"))
            .andExpect(jsonPath("$.servingOn").value(tomorrow.toString())).andExpect(jsonPath("$.timezone").value("UTC"))
            .andExpect(jsonPath("$.foods[0]").value("Lemon rice")).andExpect(jsonPath("$.categoryLabel").value("Lunch")));
        var keys=new ArrayList<String>();visible.fieldNames().forEachRemaining(keys::add);
        assertThat(keys).containsExactlyInAnyOrder("id","categoryLabel","servingOn","startsAt","endsAt","timezone","foods","disclaimer");
        assertThat(visible.toString()).doesNotContain(DRAFT,DUAL,PUBLISH);
        act(get(MINE+"/"+menu),"canteen-unlinked-user",null).andExpect(status().isForbidden());
        act(get(MINE.replace(CEDAR.toString(),WILLOW.toString())+"/"+menu),MEMBER,null).andExpect(status().isNotFound());
        act(get(MINE).param("from",tomorrow.toString()).param("to",tomorrow.plusDays(31).toString()),MEMBER,null).andExpect(status().isBadRequest());
        act(get(MINE).param("from",tomorrow.toString()).param("to",tomorrow.toString()),MEMBER,null)
            .andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1));
        var following=tomorrow.plusDays(1);
        String draftId=identifier(act(post(times),DRAFT,draft(following,"11:30","12:30","[\"Dal rice\"]")).andExpect(status().isCreated()));
        act(put(CATS+"/"+group),CAT,editCategory("Renamed Lunch",false,0)).andExpect(status().isOk());
        long editedCategoryAudit=count("select count(*) from audit_event where school_id='"+CEDAR+"' and resource_id='"+group+"'");
        var editedCategory=parse(act(get(categoryDetail),CAT,null).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")));
        assertThat(editedCategory).isEqualTo(json.readTree("""
            {"id":"%s","code":"LUNCH","label":"Renamed Lunch","enabled":false,"revision":1}
            """.formatted(group)));
        assertThat(count("select count(*) from audit_event where school_id='"+CEDAR+"' and resource_id='"+group+"'"))
            .isEqualTo(editedCategoryAudit);
        act(get(context),DRAFT,null).andExpect(jsonPath("$.enabled").value(false));
        act(get(times+"/"+draftId+"/actions"),DESK,null).andExpect(jsonPath("$.canPublish").value(false))
            .andExpect(jsonPath("$.canAbandon").value(true));
        act(post(times),DRAFT,draft(following.plusDays(1),"11:30","12:30","[\"Dal rice\"]")).andExpect(status().isConflict());
        act(put(times+"/"+draftId+"/state"),PUBLISH,state("PUBLISHED",0)).andExpect(status().isConflict());
        execute("update school set timezone='Pacific/Kiritimati' where id='"+CEDAR+"'");
        act(get(MINE+"/"+menu),MEMBER,null).andExpect(status().isOk()).andExpect(jsonPath("$.categoryLabel").value("Lunch"))
            .andExpect(jsonPath("$.timezone").value("UTC"));
        act(put(exact+"/state"),DRAFT,state("WITHDRAWN",2)).andExpect(status().isForbidden());
        act(put(exact+"/state"),PUBLISH,state("WITHDRAWN",2)).andExpect(status().isOk());
        act(get(flags),DESK,null).andExpect(jsonPath("$.canAbandon").value(false)).andExpect(jsonPath("$.canWithdraw").value(false));
        act(get(MINE+"/"+menu),MEMBER,null).andExpect(status().isNotFound());
        act(put(exact+"/state"),PUBLISH,state("PUBLISHED",3)).andExpect(status().isConflict());
        act(put(times+"/"+draftId+"/state"),DRAFT,state("WITHDRAWN",0)).andExpect(status().isOk());
        act(put(CATS+"/"+group),CAT,editCategory("Renamed Lunch",true,1)).andExpect(status().isOk());
        var withdrawnDay=parse(act(get(servingLookup).param("day",tomorrow.toString()),READ,null).andExpect(status().isOk()));
        assertThat(withdrawnDay.has("current")).isTrue();
        assertThat(withdrawnDay.get("current").isNull()).isTrue();
        String replacement=identifier(act(post(times),DRAFT,good).andExpect(status().isCreated()));
        assertThat(replacement).isNotEqualTo(menu);
        act(get(servingLookup).param("day",tomorrow.toString()),READ,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.current.id").value(replacement)).andExpect(jsonPath("$.current.state").value("DRAFT"));
        assertThat(count("select count(*) from audit_event where school_id='"+CEDAR+"' and resource_id='"+menu+"'")).isEqualTo(4);
        execute("update school_membership set active=false where school_id='"+CEDAR+"' and subject='"+MEMBER+"'");
        act(get(ROOT+"/my-canteen/capabilities"),MEMBER,null).andExpect(jsonPath("$.enabled").value(false))
            .andExpect(jsonPath("$.schoolToday").value(nullValue()));
    }

    @Test
    void categoryCreationReturnsExactReceiptWithIndependentManagerGrant()throws Exception{
        UUID school=UUID.randomUUID(),peer=UUID.randomUUID();
        String manager="canteen-category-exact-manager",reader="canteen-category-exact-reader";
        for(UUID id:List.of(school,peer)){
            try(var c=db();var statement=c.createStatement()){
                statement.execute("insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values ('"+
                    id+"','synthetic-canteen-category-"+id+"','Synthetic category school','#123456','UTC','en-IN',false)");
                statement.execute("insert into school_module_setting(school_id,module_key,enabled,revision) values ('"+
                    id+"','canteen',true,1)");
                grant(statement,id,id.equals(school)?manager:manager+"-peer","canteen.categories.manage");
                grant(statement,id,reader,"canteen.read");
            }
        }
        String path="/api/v1/schools/"+school+"/canteen/categories";
        String peerPath="/api/v1/schools/"+peer+"/canteen/categories";
        act(post(path),reader,category("DENIED","Denied")).andExpect(status().isForbidden());
        act(post(peerPath),manager,category("DENIED","Denied")).andExpect(status().isForbidden());
        var saved=parse(act(post(path),manager,category(" meal_01 "," Lunch category "))
            .andExpect(status().isCreated()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_JSON)));
        UUID id=UUID.fromString(saved.get("id").asText());
        assertThat(id.version()).isEqualTo(4);
        assertThat(saved).isEqualTo(json.createObjectNode().put("id",id.toString()).put("revision",0));
        var categories=parse(act(get(path),manager,null).andExpect(status().isOk()));
        assertThat(categories).isEqualTo(json.createArrayNode().add(json.createObjectNode()
            .put("id",id.toString()).put("code","MEAL_01").put("label","Lunch category")
            .put("enabled",true).put("revision",0)));
        act(post(path),manager,category("MEAL_01","Duplicate")).andExpect(status().isConflict());
        assertThat(count("select count(*) from school_canteen_category where school_id='"+school+"'")).isOne();
        assertThat(count("select count(*) from school_canteen_category where school_id='"+peer+"'")).isZero();
        assertThat(count("select count(*) from audit_event where school_id='"+school+"' and resource_id='"+id+
            "' and actor_subject='"+manager+"' and action='canteen.category.created'")).isOne();
        assertThat(count("select count(*) from audit_event where school_id='"+school+"'")).isOne();
        assertThat(count("select count(*) from audit_event where school_id='"+peer+"'")).isZero();
    }

    @Test
    void rejectsLocalClockGapsAndRepeatedHours(){
        var ny=ZoneId.of("America/New_York");
        assertThatThrownBy(()->SchoolCanteenService.schedule(LocalDate.of(2030,3,10),LocalTime.of(2,30),LocalTime.of(4,0),ny))
            .isInstanceOf(ResponseStatusException.class);
        assertThatThrownBy(()->SchoolCanteenService.schedule(LocalDate.of(2030,11,3),LocalTime.of(1,30),LocalTime.of(3,0),ny))
            .isInstanceOf(ResponseStatusException.class);
        assertThat(SchoolCanteenService.schedule(LocalDate.of(2030,3,10),LocalTime.of(3,30),LocalTime.of(4,0),ny).start().getOffset().toString())
            .isEqualTo("-04:00");
    }
    private List<Integer> race(MockHttpServletRequestBuilder a,String x,String input,MockHttpServletRequestBuilder b,String y,String payload)throws Exception {
        var ready=new CountDownLatch(2);var go=new CountDownLatch(1);
        try(var pool=Executors.newFixedThreadPool(2)){
            var one=pool.submit(()->raced(a,x,input,ready,go));var two=pool.submit(()->raced(b,y,payload,ready,go));
            assertThat(ready.await(10,TimeUnit.SECONDS)).isTrue();go.countDown();
            return List.of(one.get(10,TimeUnit.SECONDS),two.get(10,TimeUnit.SECONDS));
        }
    }
    private int raced(MockHttpServletRequestBuilder req,String actor,String payload,CountDownLatch ready,CountDownLatch go)throws Exception{
        ready.countDown();if(!go.await(10,TimeUnit.SECONDS))throw new AssertionError("Start timed out");
        return act(req,actor,payload).andReturn().getResponse().getStatus();
    }
    private static String category(String code,String label){return "{\"code\":\""+code+"\",\"label\":\""+label+"\"}";}
    private static String editCategory(String label,boolean enabled,long rev){
        return "{\"label\":\""+label+"\",\"enabled\":"+enabled+",\"expectedRevision\":"+rev+"}";
    }
    private static String draft(LocalDate day,String start,String end,String foods){
        return "{\"servingOn\":\""+day+"\",\"startsAt\":\""+start+"\",\"endsAt\":\""+end+"\",\"foods\":"+foods+"}";
    }
    private static String edit(String start,String end,String foods,long revision){
        return "{\"startsAt\":\""+start+"\",\"endsAt\":\""+end+"\",\"foods\":"+foods+",\"expectedRevision\":"+revision+"}";
    }
    private static String state(String state,long revision){return "{\"state\":\""+state+"\",\"expectedRevision\":"+revision+"}";}
    private JsonNode parse(ResultActions result)throws Exception{return json.readTree(result.andReturn().getResponse().getContentAsString());}
    private String identifier(ResultActions result)throws Exception{return parse(result).get("id").asText();}
    private ResultActions act(MockHttpServletRequestBuilder req,String actor,String body)throws Exception{
        if(body!=null)req.contentType(MediaType.APPLICATION_JSON).content(body);
        return mvc.perform(req.with(jwt().jwt(j->j.subject(actor))));
    }
    private static UUID id(long n){return new UUID(0xa720000000004000L,0x8000000000000000L+n);}
    private static java.sql.Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static void execute(String sql)throws Exception{try(var c=db();var s=c.createStatement()){s.executeUpdate(sql);}}
    private static long count(String sql)throws Exception{
        try(var c=db();var s=c.createStatement();var r=s.executeQuery(sql)){if(!r.next())throw new AssertionError("Count absent");return r.getLong(1);}
    }
    private static void grant(java.sql.Statement s,UUID school,String actor,String... permissions)throws Exception{
        UUID role=UUID.randomUUID();
        s.execute("insert into school_membership(school_id,subject) values ('"+school+"','"+actor+"')");
        s.execute("insert into school_role(school_id,id,label) values ('"+school+"','"+role+"','"+actor+"')");
        s.execute("insert into membership_role values ('"+school+"','"+actor+"','"+role+"')");
        for(String p:permissions)s.execute("insert into role_permission values ('"+school+"','"+role+"','"+p+"')");
    }
}
