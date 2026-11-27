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
@Import(StaffTerminologyTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class StaffTerminologyTest {
    private static final UUID CEDAR=id(1),WILLOW=id(2),OFF=id(3),LOCALE=id(4),RACE=id(5),WAIT=id(6);
    private static final String READER="terminology-synthetic-reader", CONFIG="terminology-synthetic-config",
        BRAND="terminology-synthetic-brand", MEMBER="terminology-synthetic-member";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt { @Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic identities");};} }

    @BeforeAll
    void seed()throws Exception{
        for(var school:List.of(CEDAR,WILLOW,OFF,LOCALE,RACE,WAIT)){
            execute("insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values('%s','%s','Synthetic school','#123456','Asia/Kolkata','en-IN',true)"
                .formatted(school,slug(school)));
            grant(school,READER,31,"staff_terminology.read");
            grant(school,CONFIG,32,"staff_terminology.configure");
            grant(school,BRAND,33,"schools.brand.configure");
            grant(school,MEMBER,34,"academics.read");
            if(!school.equals(OFF))execute("""
                insert into school_module_setting(school_id,module_key,enabled,revision) values('%s','staff_terminology',true,1)
                """.formatted(school));
        }
    }

    @Test
    void enDefaultsIndependentAccessAndExactSchoolIsolation()throws Exception{
        read(OFF,READER).andExpect(status().isForbidden());
        write(OFF,CONFIG,0,"en-IN","COHORT","GROUP").andExpect(status().isForbidden());
        read(CEDAR,BRAND).andExpect(status().isForbidden());
        read(CEDAR,MEMBER).andExpect(status().isForbidden());
        write(CEDAR,READER,0,"en-IN","COHORT","GROUP").andExpect(status().isForbidden());
        write(CEDAR,BRAND,0,"en-IN","COHORT","GROUP").andExpect(status().isForbidden());
        var baseline=body(read(CEDAR,CONFIG).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store")));
        assertThat(fields(baseline)).containsExactlyInAnyOrder("revision","schoolLocale","appliesToLocale","profile","labels");
        assertThat(baseline.at("/labels/classSingular").asText()).isEqualTo("Class");
        assertThat(baseline.at("/labels/sectionPlural").asText()).isEqualTo("Sections");
        assertThat(baseline.get("revision").asInt()).isZero();
        write(CEDAR,CONFIG,0,"en-IN","CLASS","SECTION").andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(0));
        assertThat(profiles(CEDAR)).isZero();
        assertThat(audits(CEDAR)).isZero();
        var before=publicSchool(CEDAR);
        write(CEDAR,CONFIG,0,"en-IN","COHORT","GROUP").andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1));
        read(CEDAR,READER).andExpect(status().isOk()).andExpect(jsonPath("$.labels.classPlural").value("Cohorts"))
            .andExpect(jsonPath("$.labels.sectionSingular").value("Group"));
        read(WILLOW,READER).andExpect(status().isOk()).andExpect(jsonPath("$.labels.classPlural").value("Classes"))
            .andExpect(jsonPath("$.revision").value(0));
        assertThat(publicSchool(CEDAR)).isEqualTo(before);
        assertThat(scalar("select brand_revision from school where id='"+CEDAR+"'")).isZero();
        assertThat(audits(CEDAR)).isOne();
    }

    @Test
    void unsupportedStoredLocaleFallsBackWithoutDroppingProfileOrImplyingTranslation()throws Exception{
        write(LOCALE,CONFIG,0,"en-IN","GRADE","DIVISION").andExpect(status().isOk());
        brand(LOCALE,0,"hi-IN").andExpect(status().isOk());
        read(LOCALE,READER).andExpect(status().isOk()).andExpect(jsonPath("$.schoolLocale").value("hi-IN"))
            .andExpect(jsonPath("$.appliesToLocale").value(false)).andExpect(jsonPath("$.profile.classTerm").value("GRADE"))
            .andExpect(jsonPath("$.profile.sectionTerm").value("DIVISION")).andExpect(jsonPath("$.labels.classPlural").value("Classes"))
            .andExpect(jsonPath("$.labels.sectionPlural").value("Sections")).andExpect(jsonPath("$.revision").value(1));
        write(LOCALE,CONFIG,1,"en-IN","GRADE","DIVISION").andExpect(status().isConflict()); // even unchanged choice needs exact review
        write(LOCALE,CONFIG,1,"hi-IN","GRADE","DIVISION").andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1));
        assertThat(audits(LOCALE)).isOne();
        brand(LOCALE,1,"en-GB").andExpect(status().isOk());
        read(LOCALE,READER).andExpect(status().isOk()).andExpect(jsonPath("$.appliesToLocale").value(true))
            .andExpect(jsonPath("$.labels.classPlural").value("Grades")).andExpect(jsonPath("$.labels.sectionPlural").value("Divisions"))
            .andExpect(jsonPath("$.revision").value(1));
        assertThat(audits(LOCALE)).isOne();
    }

    @Test
    void rejectedRawTextAndConcurrentStaleRevisionDoNotAudit()throws Exception{
        write(RACE,CONFIG,0,"en-IN","<b>Unapproved name</b>","GROUP").andExpect(status().isBadRequest());
        write(RACE,CONFIG,0,"en_IN","CLASS","SECTION").andExpect(status().isBadRequest());
        act(put(path(RACE)).contentType(MediaType.APPLICATION_JSON).content("""
            {"expectedRevision":"0","expectedSchoolLocale":"en-IN","classTerm":"GRADE","sectionTerm":"GROUP"}
            """),CONFIG).andExpect(status().isBadRequest());
        act(put(path(RACE)).contentType(MediaType.APPLICATION_JSON).content("""
            {"expectedRevision":0,"expectedSchoolLocale":"en-IN","classTerm":"GRADE","sectionTerm":"GROUP","text":"Unapproved"}
            """),CONFIG).andExpect(status().isBadRequest());
        assertThat(audits(RACE)).isZero();
        try(var workers=Executors.newFixedThreadPool(2)){
            var go=new CountDownLatch(1);
            var a=workers.submit(()->{gate(go);return write(RACE,CONFIG,0,"en-IN","YEAR_GROUP","DIVISION").andReturn().getResponse().getStatus();});
            var b=workers.submit(()->{gate(go);return write(RACE,CONFIG,0,"en-IN","COHORT","GROUP").andReturn().getResponse().getStatus();});
            go.countDown();
            assertThat(List.of(a.get(10,TimeUnit.SECONDS),b.get(10,TimeUnit.SECONDS))).containsExactlyInAnyOrder(200,409);
        }
        var exact=body(read(RACE,READER).andExpect(status().isOk()));
        String cls=exact.at("/profile/classTerm").asText(),section=exact.at("/profile/sectionTerm").asText();
        write(RACE,CONFIG,0,"en-IN",cls,section).andExpect(status().isConflict());
        write(RACE,CONFIG,1,"en-IN",cls,section).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1));
        assertThat(audits(RACE)).isOne();
    }

    @Test
    void localeReviewCannotSilentlyRebaseAfterSchoolRowWait()throws Exception{
        try(var worker=Executors.newSingleThreadExecutor();var blocker=db()){
            blocker.setAutoCommit(false);
            try(var sql=blocker.createStatement()){
                sql.executeUpdate("update school set locale='hi-IN' where id='%s'".formatted(WAIT));
            }
            var pending=worker.submit(()->write(WAIT,CONFIG,0,"en-IN","GRADE","DIVISION").andReturn().getResponse().getStatus());
            try{
                var until=System.nanoTime()+TimeUnit.SECONDS.toNanos(7);
                boolean waiting=false;
                while(System.nanoTime()<until&&!waiting){
                    waiting=scalar("""
                        select count(*) from pg_stat_activity where datname=current_database() and usename='edu_app'
                         and wait_event_type='Lock' and query ilike '%select locale from school%' and query ilike '%for share%'
                        """)>0;
                    if(!waiting)Thread.sleep(15);
                }
                assertThat(waiting).isTrue();
            }finally{blocker.commit();}
            assertThat(pending.get(10,TimeUnit.SECONDS)).isEqualTo(409);
        }
        assertThat(audits(WAIT)).isZero();
        assertThat(profiles(WAIT)).isZero();
        read(WAIT,READER).andExpect(status().isOk()).andExpect(jsonPath("$.schoolLocale").value("hi-IN"))
            .andExpect(jsonPath("$.appliesToLocale").value(false)).andExpect(jsonPath("$.revision").value(0));
    }

    private ResultActions read(UUID school,String actor)throws Exception{return act(get(path(school)),actor);}
    private ResultActions write(UUID school,String actor,int revision,String locale,String cls,String section)throws Exception{
        var body=json.createObjectNode().put("expectedRevision",revision).put("expectedSchoolLocale",locale)
            .put("classTerm",cls).put("sectionTerm",section);
        return act(put(path(school)).contentType(MediaType.APPLICATION_JSON).content(body.toString()),actor);
    }
    private ResultActions brand(UUID school,int revision,String locale)throws Exception{
        var body=json.createObjectNode().put("displayName","Synthetic school").put("brandColor","#123456")
            .put("expectedRevision",revision).put("locale",locale).put("timezone","Asia/Kolkata").put("publicEnabled",true);
        return act(put("/api/v1/schools/"+school+"/branding").contentType(MediaType.APPLICATION_JSON).content(body.toString()),BRAND);
    }
    private JsonNode publicSchool(UUID school)throws Exception{
        return body(mvc.perform(get("/api/v1/public/schools/"+slug(school))).andExpect(status().isOk()));
    }
    private ResultActions act(MockHttpServletRequestBuilder request,String actor)throws Exception{
        return mvc.perform(request.with(jwt().jwt(j->j.subject(actor))));
    }
    private JsonNode body(ResultActions result)throws Exception{return json.readTree(result.andReturn().getResponse().getContentAsString());}
    private static List<String> fields(JsonNode node){
        var fields=new java.util.ArrayList<String>();node.fieldNames().forEachRemaining(fields::add);return fields;
    }
    private static void gate(CountDownLatch go)throws Exception{if(!go.await(5,TimeUnit.SECONDS))throw new AssertionError("Synthetic gate not released");}
    private static String slug(UUID school){return "term-labels-"+school.toString().substring(32);}
    private static String path(UUID school){return "/api/v1/schools/"+school+"/staff-terminology";}
    private static UUID id(int tail){return UUID.fromString("aa870000-0000-0000-0000-%012x".formatted(tail));}
    private static long profiles(UUID school)throws Exception{return scalar("select count(*) from school_staff_terminology where school_id='"+school+"'");}
    private static long audits(UUID school)throws Exception{
        return scalar("select count(*) from audit_event where school_id='%s' and action='school.staff-terminology.changed'".formatted(school));
    }
    private static long scalar(String sql)throws Exception{
        try(var c=db();var s=c.createStatement();var r=s.executeQuery(sql)){r.next();return r.getLong(1);}
    }
    private static void execute(String sql)throws Exception{try(var c=db();var s=c.createStatement()){s.execute(sql);}}
    private static java.sql.Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static void grant(UUID school,String actor,int roleNo,String... permissions)throws Exception{
        UUID role=id(roleNo);
        execute("insert into school_membership(school_id,subject) values('%s','%s')".formatted(school,actor));
        execute("insert into school_role(school_id,id,label) values('%s','%s','Synthetic terminology %s')".formatted(school,role,roleNo));
        execute("insert into membership_role values('%s','%s','%s')".formatted(school,actor,role));
        for(String permission:permissions)execute("insert into role_permission values('%s','%s','%s')".formatted(school,role,permission));
    }
}
