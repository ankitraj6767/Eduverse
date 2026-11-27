package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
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
@Import(SchoolStaffSurveysTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class SchoolStaffSurveysTest {
    private static final UUID CEDAR=id(1),WILLOW=id(2);
    private static final String ROOT="/api/v1/schools/"+CEDAR, STAFF=ROOT+"/staff-surveys", MINE=ROOT+"/my-staff-surveys";
    private static final String MANAGE="survey-synthetic-author",RESULTS="survey-synthetic-results",ORDINARY="survey-synthetic-ordinary";
    private static final String QUESTIONS="""
        [{"prompt":"Choose a team process","choices":["Asynchronous","Meeting","Other"]},
         {"prompt":"Choose a planning cadence","choices":["Weekly","Monthly"]},
         {"prompt":"Choose a room setup","choices":["Tables","Rows"]}]
        """.strip();
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt { @Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic identities");};} }

    @BeforeAll
    void seed()throws Exception{
        try(var c=db();var s=c.createStatement()){
            for(UUID school:List.of(CEDAR,WILLOW)) {
                s.execute("insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values ('"+school+
                    "','synthetic-surveys-"+(school.equals(CEDAR)?"cedar":"willow")+"','Synthetic survey school','#123456','Asia/Kolkata','en-IN',false)");
                grant(s,school,MANAGE,"surveys.manage");grant(s,school,RESULTS,"surveys.results.read");
                s.execute("insert into school_membership(school_id,subject) values ('"+school+"','"+ORDINARY+"')");
                for(int i=0;i<12;i++)grant(s,school,actor(i),"surveys.respond");
            }
        }
    }

    @Test
    void immutablePublishedConfidentialBallotsAndWholeItemSuppression()throws Exception{
        mvc.perform(get(STAFF+"/capabilities")).andExpect(status().isUnauthorized());
        act(get(STAFF+"/capabilities"),MANAGE,null).andExpect(status().isForbidden());
        act(get(MINE),actor(0),null).andExpect(status().isForbidden());
        for(UUID school:List.of(CEDAR,WILLOW))execute("insert into school_module_setting(school_id,module_key,enabled,revision) values ('"
            +school+"','surveys',true,1)");
        act(get(STAFF+"/capabilities"),ORDINARY,null).andExpect(status().isForbidden());
        act(get(STAFF+"/capabilities"),MANAGE,null).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.canManage").value(true))
            .andExpect(jsonPath("$.canRespond").value(false)).andExpect(jsonPath("$.canReadResults").value(false))
            .andExpect(jsonPath("$.authorGuidance").value(SchoolStaffSurveyService.GUIDANCE));
        act(get(STAFF+"/capabilities"),actor(0),null).andExpect(status().isOk()).andExpect(jsonPath("$.canRespond").value(true))
            .andExpect(jsonPath("$.privacyNotice").value(SchoolStaffSurveyService.NOTICE));
        act(get(STAFF+"/capabilities"),RESULTS,null).andExpect(status().isOk()).andExpect(jsonPath("$.canReadResults").value(true));
        act(get(MINE),MANAGE,null).andExpect(status().isForbidden());
        act(get(MINE),ORDINARY,null).andExpect(status().isForbidden());
        act(get(MINE).param("limit","101"),actor(0),null).andExpect(status().isBadRequest());
        act(post(STAFF),actor(0),definition("Process survey",QUESTIONS,null)).andExpect(status().isForbidden());
        for(String config:List.of(definition("Process survey","[]",null),
            definition("Process survey","[{\"prompt\":\"One?\",\"choices\":[\"Same\",\"same\"]}]",null),
            definition("Process survey","[{\"prompt\":\"One?\",\"prompt\":\"Two?\",\"choices\":[\"One\",\"Two\"]}]",null),
            definition("Process survey","[{\"prompt\":\"One?\",\"freeText\":\"blocked\",\"choices\":[\"One\",\"Two\"]}]",null),
            definition("Invalid\\u2028title",QUESTIONS,null),definition("x".repeat(121),QUESTIONS,null))){
            act(post(STAFF),MANAGE,config).andExpect(status().isBadRequest());
        }
        String survey=idOf(act(post(STAFF),MANAGE,definition("Initial survey",QUESTIONS,null)).andExpect(status().isCreated()));
        String staff=STAFF+"/"+survey,mine=MINE+"/"+survey;
        act(get(staff),RESULTS,null).andExpect(status().isForbidden());
        act(get(staff.replace(CEDAR.toString(),WILLOW.toString())),MANAGE,null).andExpect(status().isNotFound());
        act(get(mine),actor(0),null).andExpect(status().isNotFound());
        act(get(mine.replace(CEDAR.toString(),WILLOW.toString())),actor(0),null).andExpect(status().isNotFound());
        act(put(staff),MANAGE,definition("Sustainable school processes",QUESTIONS,0L)).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1));
        act(put(staff),MANAGE,definition("Stale edit",QUESTIONS,0L)).andExpect(status().isConflict());
        String immutable=storedDefinition(survey);
        act(put(staff+"/state"),MANAGE,state("OPEN",1)).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(2));
        act(put(staff),MANAGE,definition("Do not mutate",QUESTIONS,2L)).andExpect(status().isConflict());
        assertThatThrownBy(()->execute("update school_staff_survey set title='Tampered',revision=revision+1,state='CLOSED' where school_id='"+
            CEDAR+"' and id='"+survey+"'")).isInstanceOf(SQLException.class);
        act(get(staff+"/results"),RESULTS,null).andExpect(status().isNotFound());
        act(get(MINE),actor(0),null).andExpect(status().isOk()).andExpect(jsonPath("$[0].id").value(survey));
        act(get(mine),actor(0),null).andExpect(status().isOk()).andExpect(jsonPath("$.privacyNotice").value(SchoolStaffSurveyService.NOTICE))
            .andExpect(jsonPath("$.submitted").value(false)).andExpect(jsonPath("$.questions.length()").value(3));
        UUID op=UUID.randomUUID();
        for(String weak:List.of(picks(op,"[0,0]"),picks(op,"[0,0,2]"),picks(op,"[0,0,0.0]"),picks(op,"[0,0,\"0\"]"),
            picks(op,"[0,0,null]"),picks(op,"[0,0,0]").replace("}",",\"comment\":\"No personal text\"}"))){
            act(post(mine+"/responses"),actor(0),weak).andExpect(status().isBadRequest());
        }
        act(post(mine+"/responses"),MANAGE,picks(op,"[0,0,0]")).andExpect(status().isForbidden());
        var twice=concurrent(post(mine+"/responses"),actor(0),picks(op,"[0,0,0]"),post(mine+"/responses"),actor(0),picks(op,"[0,0,0]"));
        assertThat(twice).containsExactlyInAnyOrder(201,200);
        act(post(mine+"/responses"),actor(0),picks(op,"[1,0,0]")).andExpect(status().isConflict());
        act(post(mine+"/responses"),actor(0),picks(UUID.randomUUID(),"[0,0,0]")).andExpect(status().isConflict());
        act(get(mine),actor(0),null).andExpect(status().isOk()).andExpect(jsonPath("$.submitted").value(true))
            .andExpect(jsonPath("$.picks").doesNotExist()).andExpect(jsonPath("$.respondentSubject").doesNotExist());
        for(int i=1;i<11;i++) {
            String picks="["+(i<5?0:1)+","+(i==10?1:0)+",0]";
            act(post(mine+"/responses"),actor(i),picks(UUID.randomUUID(),picks)).andExpect(status().isCreated())
                .andExpect(jsonPath("$.submitted").value(true)).andExpect(jsonPath("$.length()").value(1));
        }
        act(get(staff+"/results"),RESULTS,null).andExpect(status().isNotFound()); // No live sample counts.
        act(put(staff+"/state"),MANAGE,state("CLOSED",2)).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(3));
        act(put(staff+"/state"),MANAGE,state("OPEN",3)).andExpect(status().isConflict());
        assertThat(storedDefinition(survey)).isEqualTo(immutable);
        act(get(MINE),actor(0),null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        act(get(mine),actor(0),null).andExpect(status().isOk()).andExpect(jsonPath("$.questions.length()").value(0)).andExpect(jsonPath("$.submitted").value(true));
        act(post(mine+"/responses"),actor(0),picks(op,"[0,0,0]")).andExpect(status().isOk());
        act(post(mine+"/responses"),actor(11),picks(UUID.randomUUID(),"[0,0,0]")).andExpect(status().isConflict());
        act(get(staff+"/results"),MANAGE,null).andExpect(status().isForbidden());
        act(get(staff+"/results"),actor(0),null).andExpect(status().isForbidden());
        var output=parse(act(get(staff+"/results"),RESULTS,null).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.questions[0].status").value("AVAILABLE")).andExpect(jsonPath("$.questions[0].counts[0].count").value(5))
            .andExpect(jsonPath("$.questions[0].counts[0].label").value("Asynchronous")).andExpect(jsonPath("$.questions[0].counts[1].count").value(6))
            .andExpect(jsonPath("$.questions[0].counts[2].count").value(0))
            .andExpect(jsonPath("$.questions[1].status").value("SUPPRESSED")).andExpect(jsonPath("$.questions[1].counts").value(nullValue()))
            .andExpect(jsonPath("$.questions[2].status").value("SUPPRESSED")).andExpect(jsonPath("$.questions[2].counts").value(nullValue())));
        assertThat(output.toString()).doesNotContain(actor(0),op.toString(),"respondent","total","picks","submittedAt");
        assertThat(count("select count(*) from school_staff_survey_ballot where school_id='"+CEDAR+"' and survey_id='"+survey+"'")).isEqualTo(11);
        assertThat(count("select count(*) from audit_event where school_id='"+CEDAR+"' and resource_id='"+survey+"'")).isEqualTo(4);
        assertThat(count("select count(*) from audit_event where school_id='"+CEDAR+"' and actor_subject like 'survey-synthetic-voter%'")).isZero();
        execute("update school_membership set active=false where school_id='"+CEDAR+"' and subject='"+actor(0)+"'");
        act(post(mine+"/responses"),actor(0),picks(op,"[0,0,0]")).andExpect(status().isForbidden());

        String raceSurvey=idOf(act(post(STAFF),MANAGE,definition("Small feedback",QUESTIONS,null)).andExpect(status().isCreated()));
        String raceStaff=STAFF+"/"+raceSurvey,raceBallot=MINE+"/"+raceSurvey+"/responses";
        act(put(raceStaff+"/state"),MANAGE,state("OPEN",0)).andExpect(status().isOk());
        var submitClose=concurrent(post(raceBallot),actor(1),picks(UUID.randomUUID(),"[0,1,0]"),put(raceStaff+"/state"),MANAGE,state("CLOSED",1));
        assertThat(submitClose.get(0)).isIn(201,409);
        assertThat(submitClose.get(1)).isEqualTo(200);
        act(get(raceStaff+"/results"),RESULTS,null).andExpect(status().isOk()).andExpect(jsonPath("$.questions[0].counts").value(nullValue()))
            .andExpect(jsonPath("$.questions[1].counts").value(nullValue()));
    }

    private List<Integer> concurrent(MockHttpServletRequestBuilder a,String x,String abody,MockHttpServletRequestBuilder b,String y,String bbody)throws Exception {
        var ready=new CountDownLatch(2);var go=new CountDownLatch(1);
        try(var threads=Executors.newFixedThreadPool(2)){
            var one=threads.submit(()->raced(a,x,abody,ready,go));var two=threads.submit(()->raced(b,y,bbody,ready,go));
            assertThat(ready.await(10,TimeUnit.SECONDS)).isTrue();go.countDown();
            return List.of(one.get(10,TimeUnit.SECONDS),two.get(10,TimeUnit.SECONDS));
        }
    }
    private int raced(MockHttpServletRequestBuilder request,String actor,String body,CountDownLatch ready,CountDownLatch go)throws Exception{
        ready.countDown();if(!go.await(10,TimeUnit.SECONDS))throw new AssertionError("Start timeout");
        return act(request,actor,body).andReturn().getResponse().getStatus();
    }
    private static String definition(String title,String question,Long expected){
        return "{\"title\":\""+title+"\",\"questions\":"+question+(expected==null?"":",\"expectedRevision\":"+expected)+"}";
    }
    private static String state(String state,long revision){return "{\"state\":\""+state+"\",\"expectedRevision\":"+revision+"}";}
    private static String picks(UUID operation,String picks){return "{\"operationId\":\""+operation+"\",\"picks\":"+picks+"}";}
    private static String actor(int n){return "survey-synthetic-voter-"+n;}
    private ResultActions act(MockHttpServletRequestBuilder req,String actor,String body)throws Exception{
        if(body!=null)req.contentType(MediaType.APPLICATION_JSON).content(body);
        return mvc.perform(req.with(jwt().jwt(j->j.subject(actor))));
    }
    private JsonNode parse(ResultActions r)throws Exception{return json.readTree(r.andReturn().getResponse().getContentAsString());}
    private String idOf(ResultActions result)throws Exception{return parse(result).get("id").asText();}
    private static UUID id(long n){return new UUID(0xa700000000004000L,0x8000000000000000L+n);}
    private static java.sql.Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static void execute(String sql)throws Exception{try(var c=db();var statement=c.createStatement()){statement.executeUpdate(sql);}}
    private static long count(String sql)throws Exception {
        try(var c=db();var statement=c.createStatement();var result=statement.executeQuery(sql)){
            if(!result.next())throw new AssertionError("Synthetic count absent");return result.getLong(1);
        }
    }
    private static String storedDefinition(String survey)throws Exception{
        try(var c=db();var s=c.createStatement();var r=s.executeQuery("select definition::text from school_staff_survey where school_id='"+CEDAR+
            "' and id='"+survey+"'")){if(!r.next())throw new AssertionError("Definition absent");return r.getString(1);}
    }
    private static void grant(java.sql.Statement s,UUID school,String actor,String permission)throws Exception{
        UUID role=UUID.randomUUID();
        s.execute("insert into school_membership(school_id,subject) values ('"+school+"','"+actor+"')");
        s.execute("insert into school_role(school_id,id,label) values ('"+school+"','"+role+"','"+actor+"')");
        s.execute("insert into membership_role values ('"+school+"','"+actor+"','"+role+"')");
        s.execute("insert into role_permission values ('"+school+"','"+role+"','"+permission+"')");
    }
}
