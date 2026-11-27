package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.SQLException;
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
import static org.assertj.core.api.Assertions.*;
import static org.hamcrest.Matchers.nullValue;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(SchoolHomepageSnapshotsTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class SchoolHomepageSnapshotsTest {
    private static final UUID CEDAR=id(1),WILLOW=id(2),PRIVATE=id(3),INACTIVE=id(4);
    private static final String ROOT="/api/v1/schools/"+CEDAR+"/website/homepage";
    private static final String PUB="/api/v1/public/schools/synthetic-homepage-cedar/homepage";
    private static final String AUTHOR="homepage-synthetic-editor",REVIEWER="homepage-synthetic-publisher",
        BRAND="homepage-synthetic-brand-user";
    private static final String FIRST="""
      [{"kind":"FAQ","heading":" School questions ","entries":[{"question":"What can I explore here?","answer":"Learn about the school."}]},
       {"kind":"ABOUT","heading":"About Cedar","body":"We learn together."},
       {"kind":"ADMISSIONS","heading":"Admissions","body":"Review our admissions information."}]
      """.strip();
    private static final String SECOND="""
        [{"kind":"ABOUT","heading":"Unpublished Cedar draft","body":"A private alternative."}]
        """.strip();
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt { @Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic identities");};} }

    @BeforeAll
    void seed()throws Exception{
        try(var c=db();var s=c.createStatement()){
            for(UUID school:List.of(CEDAR,WILLOW,PRIVATE,INACTIVE)){
                String name=school.equals(CEDAR)?"cedar":school.equals(WILLOW)?"willow":school.equals(PRIVATE)?"private":"inactive";
                s.execute("insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled,active) values ('"+school+
                    "','synthetic-homepage-"+name+"','Synthetic school','#123456','Asia/Kolkata','en-IN',"+!school.equals(PRIVATE)+","+!school.equals(INACTIVE)+")");
                grant(s,school,AUTHOR,"website.homepage.draft","website.homepage.publish");
                grant(s,school,REVIEWER,"website.homepage.publish");grant(s,school,BRAND,"schools.brand.configure");
            }
        }
    }

    @Test
    void exactPublicGateReviewedPointersAndImmutablePrivateSnapshots()throws Exception{
        mvc.perform(get(ROOT)).andExpect(status().isUnauthorized());
        mvc.perform(get(ROOT+"/capabilities")).andExpect(status().isUnauthorized());
        mvc.perform(get(PUB)).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.slug").value("synthetic-homepage-cedar")).andExpect(jsonPath("$.blocks.length()").value(0));
        mvc.perform(get(PUB.replace("cedar","private"))).andExpect(status().isNotFound());
        mvc.perform(get(PUB.replace("cedar","inactive"))).andExpect(status().isNotFound());
        mvc.perform(get(PUB.replace("cedar","unknown"))).andExpect(status().isNotFound());
        mvc.perform(post(PUB)).andExpect(status().isUnauthorized());
        mvc.perform(get(PUB+"/versions")).andExpect(status().isUnauthorized());
        // Existing anonymous branding remains separately available.
        mvc.perform(get(PUB.substring(0,PUB.lastIndexOf('/')))).andExpect(status().isOk()).andExpect(jsonPath("$.slug").value("synthetic-homepage-cedar"));
        act(get(ROOT),AUTHOR,null).andExpect(status().isForbidden());
        act(get(ROOT+"/capabilities"),AUTHOR,null).andExpect(status().isForbidden());
        for(UUID school:List.of(CEDAR,WILLOW,PRIVATE,INACTIVE))execute("insert into school_module_setting(school_id,module_key,enabled,revision) values ('"+
            school+"','website',true,1)");
        act(get(ROOT+"/capabilities"),AUTHOR,null).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.enabled").value(true)).andExpect(jsonPath("$.length()").value(1));
        act(get(ROOT+"/capabilities"),REVIEWER,null).andExpect(status().isOk());
        act(get(ROOT+"/capabilities"),BRAND,null).andExpect(status().isForbidden());
        act(get(ROOT.replace(CEDAR.toString(),INACTIVE.toString())+"/capabilities"),AUTHOR,null).andExpect(status().isForbidden());
        act(get(ROOT),AUTHOR,null).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(0))
            .andExpect(jsonPath("$.draft").value(nullValue())).andExpect(jsonPath("$.published").value(nullValue()))
            .andExpect(jsonPath("$.canDraft").value(true)).andExpect(jsonPath("$.canPublish").value(false));
        act(get(ROOT),BRAND,null).andExpect(status().isForbidden());
        act(put(ROOT+"/draft"),REVIEWER,save(FIRST,0)).andExpect(status().isForbidden());
        for(String invalid:List.of(
            "[{\"kind\":\"ABOUT\",\"heading\":\"About\",\"body\":\"<b>Markup</b>\"}]",
            "[{\"kind\":\"ABOUT\",\"heading\":\"About\",\"body\":\"Contact school.example for more\"}]",
            "[{\"kind\":\"ABOUT\",\"heading\":\"About\",\"body\":\"See https://example.test\"}]",
            "[{\"kind\":\"ABOUT\",\"heading\":\"About\",\"body\":\"See //example.test\"}]",
            "[{\"kind\":\"ABOUT\",\"heading\":\"About\",\"body\":\"Contact editor@example.test\"}]",
            "[{\"kind\":\"ABOUT\",\"heading\":\"About\",\"body\":\"Trailing\\u2028line separator\"}]",
            "[{\"kind\":\"FAQ\",\"heading\":\"Help\",\"entries\":[]}]",
            "[{\"kind\":\"FAQ\",\"heading\":\"Help\",\"entries\":[{\"question\":\"Q?\",\"answer\":\"A\",\"tracking\":\"id\"}]}]",
            SECOND.replace("\"kind\":\"ABOUT\"","\"kind\":\"ABOUT\",\"kind\":\"ABOUT\""),
            SECOND.replace("\"kind\":\"ABOUT\"","\"kind\":\"GALLERY\""),
            SECOND.replace("]"," , "+SECOND.substring(1)))) {
            act(put(ROOT+"/draft"),AUTHOR,save(invalid,0)).andExpect(status().isBadRequest());
        }
        assertThat(race(put(ROOT+"/draft"),AUTHOR,save(FIRST,0),put(ROOT+"/draft"),AUTHOR,save(FIRST,0))).containsExactlyInAnyOrder(200,409);
        var initial=parse(act(get(ROOT),REVIEWER,null).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1))
            .andExpect(jsonPath("$.canPublish").value(true)).andExpect(jsonPath("$.canDraft").value(false)));
        String first=initial.get("draft").get("id").asText();
        assertThat(count("select count(*) from school_homepage_snapshot where school_id='"+CEDAR+"'")).isOne();
        assertThat(stored(first)).contains("About Cedar");
        mvc.perform(get(PUB)).andExpect(jsonPath("$.blocks.length()").value(0));
        act(put(ROOT+"/publish"),AUTHOR,transition(first,1)).andExpect(status().isConflict());
        act(put(ROOT+"/publish"),REVIEWER,transition(first,0)).andExpect(status().isConflict());
        act(put(ROOT+"/publish"),REVIEWER,transition(UUID.randomUUID().toString(),1)).andExpect(status().isConflict());
        assertThat(race(put(ROOT+"/publish"),REVIEWER,transition(first,1),put(ROOT+"/publish"),REVIEWER,transition(first,1)))
            .containsExactlyInAnyOrder(200,409);
        var read=mvc.perform(get(PUB)).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.blocks[0].kind").value("FAQ")).andExpect(jsonPath("$.blocks[0].heading").value("School questions"))
            .andExpect(jsonPath("$.blocks[0].entries[0].answer").value("Learn about the school."))
            .andExpect(jsonPath("$.blocks[1].kind").value("ABOUT")).andExpect(jsonPath("$.blocks[2].kind").value("ADMISSIONS"));
        var payload=parse(read);var keys=new ArrayList<String>();payload.fieldNames().forEachRemaining(keys::add);
        assertThat(keys).containsExactlyInAnyOrder("slug","blocks");
        assertThat(payload.toString()).doesNotContain(first,CEDAR.toString(),AUTHOR,REVIEWER,"revision","author","\"id\"");
        mvc.perform(get(PUB.replace("cedar","willow"))).andExpect(jsonPath("$.blocks.length()").value(0));
        String privateRoot=ROOT.replace(CEDAR.toString(),PRIVATE.toString());
        String hidden=snapshotId(act(put(privateRoot+"/draft"),AUTHOR,save(FIRST,0)).andExpect(status().isOk()));
        act(put(privateRoot+"/publish"),REVIEWER,transition(hidden,1)).andExpect(status().isConflict());
        mvc.perform(get(PUB.replace("cedar","private"))).andExpect(status().isNotFound());
        act(put(ROOT+"/publish"),REVIEWER,transition(hidden,2)).andExpect(status().isConflict());

        String prior=stored(first);
        String second=snapshotId(act(put(ROOT+"/draft"),AUTHOR,save(SECOND,2)).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(3)));
        assertThat(second).isNotEqualTo(first);
        mvc.perform(get(PUB)).andExpect(jsonPath("$.blocks[1].heading").value("About Cedar"));
        assertThat(stored(first)).isEqualTo(prior);
        try(var app=appDb();var statement=app.createStatement()) {
            assertThatThrownBy(()->statement.executeUpdate("update school_homepage_snapshot set blocks='[]'::jsonb where school_id='"+CEDAR+"' and id='"+first+"'"))
                .isInstanceOf(SQLException.class);
        }
        execute("update school set public_enabled=false where id='"+CEDAR+"'");
        mvc.perform(get(PUB)).andExpect(status().isNotFound());
        act(put(ROOT+"/publish"),REVIEWER,transition(second,3)).andExpect(status().isConflict());
        execute("update school set public_enabled=true where id='"+CEDAR+"'");
        mvc.perform(get(PUB)).andExpect(jsonPath("$.blocks[1].heading").value("About Cedar"));
        execute("update school_module_setting set enabled=false where school_id='"+CEDAR+"' and module_key='website'");
        mvc.perform(get(PUB)).andExpect(jsonPath("$.blocks.length()").value(0));
        act(get(ROOT+"/capabilities"),AUTHOR,null).andExpect(status().isForbidden());
        execute("update school_module_setting set enabled=true where school_id='"+CEDAR+"' and module_key='website'");
        act(put(ROOT+"/withdraw"),REVIEWER,transition(second,3)).andExpect(status().isConflict());
        act(put(ROOT+"/withdraw"),REVIEWER,transition(first,2)).andExpect(status().isConflict());
        act(put(ROOT+"/withdraw"),REVIEWER,transition(first,3)).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(4))
            .andExpect(jsonPath("$.snapshotId").value(nullValue()));
        mvc.perform(get(PUB)).andExpect(jsonPath("$.blocks.length()").value(0));
        assertThat(count("select count(*) from school_homepage_snapshot where school_id='"+CEDAR+"'")).isEqualTo(2);
        act(put(ROOT+"/publish"),REVIEWER,transition(second,4)).andExpect(status().isOk());
        mvc.perform(get(PUB)).andExpect(jsonPath("$.blocks[0].heading").value("Unpublished Cedar draft"));
        String empty=snapshotId(act(put(ROOT+"/draft"),AUTHOR,save("[]",5)).andExpect(status().isOk()));
        act(put(ROOT+"/publish"),REVIEWER,transition(empty,6)).andExpect(status().isConflict());
        mvc.perform(get(PUB)).andExpect(jsonPath("$.blocks.length()").value(1));
    }

    private List<Integer> race(MockHttpServletRequestBuilder a,String x,String text,MockHttpServletRequestBuilder b,String y,String payload)throws Exception{
        var ready=new CountDownLatch(2);var go=new CountDownLatch(1);
        try(var pool=Executors.newFixedThreadPool(2)){
            var one=pool.submit(()->raced(a,x,text,ready,go));var two=pool.submit(()->raced(b,y,payload,ready,go));
            assertThat(ready.await(10,TimeUnit.SECONDS)).isTrue();go.countDown();
            return List.of(one.get(10,TimeUnit.SECONDS),two.get(10,TimeUnit.SECONDS));
        }
    }
    private int raced(MockHttpServletRequestBuilder req,String actor,String body,CountDownLatch ready,CountDownLatch go)throws Exception{
        ready.countDown();if(!go.await(10,TimeUnit.SECONDS))throw new AssertionError("Race start timeout");
        return act(req,actor,body).andReturn().getResponse().getStatus();
    }
    private static String save(String blocks,long rev){return "{\"blocks\":"+blocks+",\"expectedRevision\":"+rev+"}";}
    private static String transition(String id,long rev){return "{\"snapshotId\":\""+id+"\",\"expectedRevision\":"+rev+"}";}
    private JsonNode parse(ResultActions actions)throws Exception{return json.readTree(actions.andReturn().getResponse().getContentAsString());}
    private String snapshotId(ResultActions r)throws Exception{return parse(r).get("snapshotId").asText();}
    private ResultActions act(MockHttpServletRequestBuilder req,String actor,String body)throws Exception{
        if(body!=null)req.contentType(MediaType.APPLICATION_JSON).content(body);
        return mvc.perform(req.with(jwt().jwt(j->j.subject(actor))));
    }
    private static UUID id(long n){return new UUID(0xa750000000004000L,0x8000000000000000L+n);}
    private static Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static Connection appDb()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_DB_USER"),System.getenv("EDU_DB_PASSWORD"));
    }
    private static void execute(String sql)throws Exception{try(var c=db();var s=c.createStatement()){s.executeUpdate(sql);}}
    private static long count(String sql)throws Exception{
        try(var c=db();var s=c.createStatement();var r=s.executeQuery(sql)){if(!r.next())throw new AssertionError("Count absent");return r.getLong(1);}
    }
    private static String stored(String snapshot)throws Exception{
        try(var c=db();var s=c.createStatement();var r=s.executeQuery("select blocks::text from school_homepage_snapshot where school_id='"+CEDAR+"' and id='"+snapshot+"'")){
            if(!r.next())throw new AssertionError("Snapshot not found");return r.getString(1);}
    }
    private static void grant(java.sql.Statement s,UUID school,String actor,String... permissions)throws Exception{
        UUID role=UUID.randomUUID();
        s.execute("insert into school_membership(school_id,subject) values ('"+school+"','"+actor+"')");
        s.execute("insert into school_role(school_id,id,label) values ('"+school+"','"+role+"','"+actor+"')");
        s.execute("insert into membership_role values ('"+school+"','"+actor+"','"+role+"')");
        for(String p:permissions)s.execute("insert into role_permission values ('"+school+"','"+role+"','"+p+"')");
    }
}
