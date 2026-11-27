package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.DriverManager;
import java.util.Collections;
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
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(CurriculumObjectivesTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class CurriculumObjectivesTest {
    private static final UUID CEDAR=id(1),OFF=id(2),LIFE=id(3),RACE=id(4),WAIT=id(5),FOREIGN=id(6),
        YEAR=id(11),TERM=id(12),CLASS=id(13),SUBJECT=id(14),OTHER_TERM=id(15),OTHER_YEAR=id(16),
        OTHER_Y_TERM=id(17),OTHER_Y_CLASS=id(18),OTHER_Y_SUBJECT=id(19);
    private static final String AUTHOR="objective-synthetic-author", PUBLISHER="objective-synthetic-publisher",
        READER="objective-synthetic-reader", NO_ACAD="objective-synthetic-no-academics", NO_MODULE="objective-synthetic-no-grant";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt { @Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic identities");};} }

    @BeforeAll
    void seed()throws Exception{
        for(var school:List.of(CEDAR,OFF,LIFE,RACE,WAIT,FOREIGN)){
            execute("insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values('%s','objectives-%s','Synthetic school','#123456','Asia/Kolkata','en-IN',false)"
                .formatted(school,school.toString().substring(32)));
            execute("""
                insert into academic_year(school_id,id,label,starts_on,ends_on) values
                ('%s','%s','Synthetic year','2024-06-01','2025-05-31'),
                ('%s','%s','Synthetic other year','2025-06-01','2026-05-31')
                """.formatted(school,YEAR,school,OTHER_YEAR));
            execute("""
                insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values
                ('%s','%s','%s','Synthetic term','2024-06-01','2024-12-31'),
                ('%s','%s','%s','Synthetic overlapping term','2024-09-01','2025-02-28'),
                ('%s','%s','%s','Synthetic other year term','2025-06-01','2025-12-31')
                """.formatted(school,YEAR,TERM,school,YEAR,OTHER_TERM,school,OTHER_YEAR,OTHER_Y_TERM));
            execute("""
                insert into academic_class(school_id,year_id,id,label,section) values
                ('%s','%s','%s','Synthetic class','A'),('%s','%s','%s','Synthetic other year class','B')
                """.formatted(school,YEAR,CLASS,school,OTHER_YEAR,OTHER_Y_CLASS));
            execute("""
                insert into academic_subject(school_id,year_id,id,code,label) values
                ('%s','%s','%s','SYNTH','Synthetic subject'),('%s','%s','%s','OTHER','Synthetic other year subject')
                """.formatted(school,YEAR,school.equals(FOREIGN)?id(20):SUBJECT,school,OTHER_YEAR,OTHER_Y_SUBJECT));
            if(!school.equals(OFF))execute("insert into school_module_setting(school_id,module_key,enabled,revision) values('%s','curriculum_objectives',true,1)"
                .formatted(school));
            grant(school,id(50),AUTHOR,"academics.read","curriculum_objectives.draft","curriculum_objectives.publish");
            grant(school,id(51),PUBLISHER,"academics.read","curriculum_objectives.publish");
            grant(school,id(52),READER,"academics.read","curriculum_objectives.read");
            grant(school,id(53),NO_ACAD,"curriculum_objectives.read","curriculum_objectives.draft","curriculum_objectives.publish");
            grant(school,id(54),NO_MODULE,"academics.read");
        }
    }

    @Test
    void optInIndependentGrantsAndExactConfiguredCatalogIgnoreDateOrAllocations()throws Exception{
        String exact=route(CEDAR);
        act(get(base(OFF)+"/curriculum-objectives/capabilities"),AUTHOR).andExpect(status().isForbidden());
        act(get(base(CEDAR)+"/curriculum-objectives/capabilities"),NO_ACAD).andExpect(status().isForbidden());
        act(get(base(CEDAR)+"/curriculum-objectives/capabilities"),NO_MODULE).andExpect(status().isForbidden());
        act(get(base(CEDAR)+"/curriculum-objectives/capabilities"),READER).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.canRead").value(true))
            .andExpect(jsonPath("$.canDraft").value(false)).andExpect(jsonPath("$.canPublish").value(false));
        act(get(exact+"/context"),PUBLISHER).andExpect(status().isOk())
            .andExpect(jsonPath("$.subjectCode").value("SYNTH")).andExpect(jsonPath("$.classLabel").value("Synthetic class"))
            .andExpect(jsonPath("$.teacherSubject").doesNotExist()).andExpect(jsonPath("$.schoolToday").doesNotExist());
        act(get(route(CEDAR,YEAR,OTHER_TERM,CLASS,SUBJECT)+"/context"),AUTHOR).andExpect(status().isOk())
            .andExpect(jsonPath("$.termLabel").value("Synthetic overlapping term"));
        for(var wrong:List.of(route(CEDAR,YEAR,OTHER_Y_TERM,CLASS,SUBJECT),route(CEDAR,YEAR,TERM,OTHER_Y_CLASS,SUBJECT),
                              route(CEDAR,YEAR,TERM,CLASS,OTHER_Y_SUBJECT),route(FOREIGN))){
            act(get(wrong+"/context"),READER).andExpect(status().isNotFound());
            edit(wrong,AUTHOR,0,List.of("Compare two kinds of matter")).andExpect(status().isNotFound());
        }
        edit(exact,PUBLISHER,0,List.of("Compare two kinds of matter")).andExpect(status().isForbidden());
        act(get(exact+"/draft"),READER).andExpect(status().isForbidden());
        act(get(exact+"/published"),PUBLISHER).andExpect(status().isForbidden());
        act(get(exact+"/published"),READER).andExpect(status().isNotFound());
        assertThat(audits(CEDAR)).isZero();
        assertThat(audits(FOREIGN)).isZero();
        assertThat(snapshots(CEDAR)).isZero();
        assertThat(snapshots(FOREIGN)).isZero();
    }

    @Test
    void snapshotsRemainFrozenAndWithdrawalDoesNotSubstituteTheDraftOrExposeOldBody()throws Exception{
        String exact=route(LIFE);
        var original=List.of("Describe the Café setting","Compare 2 < 3 with 4 > 1");
        var first=body(edit(exact,AUTHOR,0,List.of("  Describe the Cafe\u0301 setting  ",original.get(1))).andExpect(status().isOk()));
        String id=first.get("snapshotId").asText();
        assertThat(fields(first)).containsExactlyInAnyOrder("snapshotId","revision");
        var packet=body(act(get(exact+"/draft"),PUBLISHER).andExpect(status().isOk()));
        assertThat(packet.get("publishedId").isNull()).isTrue();
        assertThat(packet.get("canPublish").asBoolean()).isTrue();
        assertThat(json.convertValue(packet.get("objectives"),List.class)).isEqualTo(original);
        assertThat(fields(packet)).containsExactlyInAnyOrder("snapshotId","revision","objectives","publishedId","canPublish","canWithdraw");
        act(get(exact+"/draft"),AUTHOR).andExpect(status().isOk()).andExpect(jsonPath("$.canPublish").value(false));
        visibility(exact,"publish",AUTHOR,1,id).andExpect(status().isConflict());
        visibility(exact,"publish",PUBLISHER,1,id(55).toString()).andExpect(status().isConflict());
        assertThat(audits(LIFE)).isOne();
        visibility(exact,"publish",PUBLISHER,1,id).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(2));
        assertThat(json.convertValue(body(act(get(exact+"/published"),READER).andExpect(status().isOk())).get("objectives"),List.class))
            .isEqualTo(original);
        var next=body(edit(exact,AUTHOR,2,List.of("Explain a fictional model of planets")).andExpect(status().isOk()));
        var nextId=next.get("snapshotId").asText();
        assertThat(nextId).isNotEqualTo(id);
        act(get(exact+"/published"),READER).andExpect(status().isOk()).andExpect(jsonPath("$.snapshotId").value(id));
        act(get(exact+"/draft"),PUBLISHER).andExpect(status().isOk()).andExpect(jsonPath("$.publishedId").value(id))
            .andExpect(jsonPath("$.snapshotId").value(nextId));
        visibility(exact,"withdraw",PUBLISHER,3,nextId).andExpect(status().isConflict());
        visibility(exact,"withdraw",PUBLISHER,2,id).andExpect(status().isConflict());
        assertThat(audits(LIFE)).isEqualTo(3);
        visibility(exact,"withdraw",PUBLISHER,3,id).andExpect(status().isOk()).andExpect(jsonPath("$.snapshotId").value(id))
            .andExpect(jsonPath("$.revision").value(4));
        act(get(exact+"/published"),READER).andExpect(status().isNotFound());
        act(get(exact+"/draft"),PUBLISHER).andExpect(status().isOk()).andExpect(jsonPath("$.publishedId").value(org.hamcrest.Matchers.nullValue()))
            .andExpect(jsonPath("$.snapshotId").value(nextId));
        assertThat(snapshots(LIFE)).isEqualTo(2);
        assertThat(audits(LIFE)).isEqualTo(4);
        assertThat(scalar("select count(*) where has_table_privilege('edu_app','school_objective_snapshot','UPDATE,DELETE')")).isZero();
    }

    @Test
    void forcedPlainTextBoundsAndStrictNoUnexpectedFieldsProduceNoStateOrAudits()throws Exception{
        String exact=route(CEDAR,YEAR,OTHER_TERM,CLASS,SUBJECT);
        for(var invalid:List.of(List.<String>of(),Collections.nCopies(13,"Too many"),
                List.of("Explain gravity"," EXPLAIN GRAVITY "),List.of("a".repeat(241)),List.of("Read\nthis"),
                List.of("Explain <b>fossil</b>"),List.of("Read https://synthetic.invalid"),List.of("Read synthetic.example"),
                List.of("Read local@fiction.invalid"),List.of("Explain \u202eorder")))
            edit(exact,AUTHOR,0,invalid).andExpect(status().isBadRequest());
        act(put(exact+"/draft").contentType(MediaType.APPLICATION_JSON)
            .content("{\"expectedRevision\":0,\"objectives\":[5]}"),AUTHOR).andExpect(status().isBadRequest());
        act(put(exact+"/draft").contentType(MediaType.APPLICATION_JSON)
            .content("{\"expectedRevision\":0,\"objectives\":[\"Compare rocks\"],\"note\":\"Synthetic ignored field\"}"),AUTHOR)
            .andExpect(status().isBadRequest());
        assertThat(scalar("select count(*) from school_objective_pointer where school_id='"+CEDAR+"' and term_id='"+OTHER_TERM+"'")).isZero();
        assertThat(scalar("select count(*) from school_objective_snapshot where school_id='"+CEDAR+"' and term_id='"+OTHER_TERM+"'")).isZero();
        assertThat(audits(CEDAR)).isZero();
    }

    @Test
    void concurrentReviewedPublishAndEditShareOneExactRevisionAndCannotDoubleAudit()throws Exception{
        String exact=route(RACE);
        String original=body(edit(exact,AUTHOR,0,List.of("Explain a fictional math rule")).andExpect(status().isOk()))
            .get("snapshotId").asText();
        try(var workers=Executors.newFixedThreadPool(2)){
            var go=new CountDownLatch(1);
            var publish=workers.submit(()->{gate(go);return visibility(exact,"publish",PUBLISHER,1,original).andReturn().getResponse().getStatus();});
            var edit=workers.submit(()->{gate(go);return edit(exact,AUTHOR,1,List.of("Describe a second fictional rule")).andReturn().getResponse().getStatus();});
            go.countDown();
            int published=publish.get(10,TimeUnit.SECONDS),edited=edit.get(10,TimeUnit.SECONDS);
            assertThat(List.of(published,edited)).containsExactlyInAnyOrder(200,409);
            if(published==200){
                act(get(exact+"/published"),READER).andExpect(status().isOk()).andExpect(jsonPath("$.snapshotId").value(original));
                assertThat(snapshots(RACE)).isOne();
            }else{
                act(get(exact+"/published"),READER).andExpect(status().isNotFound());
                assertThat(snapshots(RACE)).isEqualTo(2);
            }
        }
        assertThat(audits(RACE)).isEqualTo(2);
    }

    @Test
    void revokedPublisherWaitingForExactTupleCannotPublishOrAppendSuccessAudit()throws Exception{
        String exact=route(WAIT);
        String snapshot=body(edit(exact,AUTHOR,0,List.of("Describe fictional artifacts")).andExpect(status().isOk()))
            .get("snapshotId").asText();
        try(var worker=Executors.newSingleThreadExecutor();var blocker=db()){
            blocker.setAutoCommit(false);
            try(var lock=blocker.prepareStatement("select pg_advisory_xact_lock(hashtextextended(?,0))")){
                lock.setString(1,"eduverse:curriculum-objectives:"+WAIT+":"+YEAR+":"+TERM+":"+CLASS+":"+SUBJECT);lock.executeQuery().close();
            }
            var task=worker.submit(()->visibility(exact,"publish",PUBLISHER,1,snapshot).andReturn().getResponse().getStatus());
            try{
                var deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(7);
                boolean waiting=false;
                while(System.nanoTime()<deadline&&!waiting){
                    waiting=scalar("""
                        select count(*) from pg_stat_activity where datname=current_database() and usename='edu_app'
                          and wait_event_type='Lock' and query ilike '%curriculum_objective_lock%'
                        """)>0;
                    if(!waiting)Thread.sleep(15);
                }
                assertThat(waiting).isTrue();
                execute("delete from membership_role where school_id='%s' and subject='%s'".formatted(WAIT,PUBLISHER));
            }finally{blocker.commit();}
            assertThat(task.get(10,TimeUnit.SECONDS)).isEqualTo(403);
        }
        act(get(exact+"/published"),READER).andExpect(status().isNotFound());
        assertThat(audits(WAIT)).isOne();
        assertThat(snapshots(WAIT)).isOne();
    }

    private ResultActions edit(String route,String actor,int revision,List<String> objectives)throws Exception{
        return act(put(route+"/draft").contentType(MediaType.APPLICATION_JSON)
            .content("{\"expectedRevision\":"+revision+",\"objectives\":"+json.writeValueAsString(objectives)+"}"),actor);
    }
    private ResultActions visibility(String route,String verb,String actor,int revision,String snapshot)throws Exception{
        return act(post(route+"/"+verb).contentType(MediaType.APPLICATION_JSON)
            .content("{\"expectedRevision\":"+revision+",\"snapshotId\":\""+snapshot+"\"}"),actor);
    }
    private ResultActions act(MockHttpServletRequestBuilder request,String actor)throws Exception{
        return mvc.perform(request.with(jwt().jwt(j->j.subject(actor))));
    }
    private static List<String> fields(JsonNode node){
        var labels=new java.util.ArrayList<String>();node.fieldNames().forEachRemaining(labels::add);return labels;
    }
    private JsonNode body(ResultActions actions)throws Exception{return json.readTree(actions.andReturn().getResponse().getContentAsString());}
    private static void gate(CountDownLatch go)throws Exception{if(!go.await(5,TimeUnit.SECONDS))throw new AssertionError("Synthetic gate not released");}
    private static String base(UUID school){return "/api/v1/schools/"+school;}
    private static String route(UUID school){return route(school,YEAR,TERM,CLASS,SUBJECT);}
    private static String route(UUID school,UUID year,UUID term,UUID cls,UUID subject){
        return base(school)+"/academic-years/"+year+"/terms/"+term+"/classes/"+cls+"/subjects/"+subject+"/curriculum-objectives";
    }
    private static UUID id(int tail){return UUID.fromString("aa820000-0000-0000-0000-%012x".formatted(tail));}
    private static long audits(UUID school)throws Exception{
        return scalar("select count(*) from audit_event where school_id='%s' and action like 'curriculum.objectives.%%'".formatted(school));
    }
    private static long snapshots(UUID school)throws Exception{return scalar("select count(*) from school_objective_snapshot where school_id='"+school+"'");}
    private static long scalar(String sql)throws Exception{
        try(var c=db();var s=c.createStatement();var r=s.executeQuery(sql)){r.next();return r.getLong(1);}
    }
    private static void execute(String sql)throws Exception{try(var c=db();var s=c.createStatement()){s.execute(sql);}}
    private static java.sql.Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static void grant(UUID school,UUID role,String actor,String... permissions)throws Exception{
        execute("insert into school_membership(school_id,subject) values('%s','%s')".formatted(school,actor));
        execute("insert into school_role(school_id,id,label) values('%s','%s','Synthetic objectives %s')".formatted(school,role,actor));
        execute("insert into membership_role values('%s','%s','%s')".formatted(school,actor,role));
        for(String permission:permissions)execute("insert into role_permission values('%s','%s','%s')".formatted(school,role,permission));
    }
}
