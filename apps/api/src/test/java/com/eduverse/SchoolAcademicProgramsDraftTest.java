package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.nio.charset.StandardCharsets;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.SQLException;
import java.util.List;
import java.util.UUID;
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
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(SchoolAcademicProgramsDraftTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class SchoolAcademicProgramsDraftTest {
    private static final UUID CEDAR=id(1),WILLOW=id(2),PRIVATE=id(3),OFF=id(4),INACTIVE=id(5),WAIT=id(6),
        VALIDATION=id(7),CONCURRENT=id(8),DEGREES=id(9),RELEASE=id(10),PEER_RELEASE=id(11),REVOKE_RELEASE=id(12);
    private static final String AUTHOR="synthetic-v116-cedar-author",PEER="synthetic-v116-willow-author",
        LEGACY="synthetic-v116-homepage-author",MEMBER="synthetic-v116-no-draft",DEACTIVATED="synthetic-v116-deactivated";
    private static final String GRANT="website.pages.draft",SAVED="website.academic-programs.drafted";
    private static final String COMPOSITION="""
        [{"kind":"LEARNING_APPROACH","heading":"How we learn","body":"Shared exploration"},
         {"kind":"PROGRAMS","heading":"Program summaries","items":[
           {"title":"  Café studies  ","summary":"A neutral overview"},
           {"title":"Secondary studies","summary":"Another neutral overview"}]},
         {"kind":"OVERVIEW","heading":"Learning pathways","body":"Explore the school's curriculum."}]
        """.strip();
    private static final String SIMPLE="""
        [{"kind":"PROGRAMS","heading":"Programs","items":[{"title":"Program one","summary":"Neutral description"}]}]
        """.strip();
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic identities");};}
    }

    @BeforeAll void seed()throws Exception{
        for(UUID school:List.of(CEDAR,WILLOW,PRIVATE,OFF,INACTIVE,WAIT,VALIDATION,CONCURRENT,DEGREES,RELEASE,PEER_RELEASE,REVOKE_RELEASE)){
            execute("insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled,active) values ('%s','%s','Synthetic school','#123456','Asia/Kolkata','en-IN',%s,%s)"
                .formatted(school,slug(school),!school.equals(PRIVATE),!school.equals(INACTIVE)));
            if(!school.equals(OFF))execute("insert into school_module_setting(school_id,module_key,enabled,revision) values ('%s','website',true,1)".formatted(school));
            grant(school,school.equals(WILLOW)?PEER:AUTHOR,40,GRANT);
        }
        grant(CEDAR,LEGACY,41,"website.homepage.draft","website.homepage.publish","schools.brand.configure");
        grant(WILLOW,AUTHOR,42,"website.homepage.draft");
        grant(CEDAR,MEMBER,43,"students.read");
        grant(CEDAR,DEACTIVATED,44,GRANT);
        execute("update school_membership set active=false where school_id='%s' and subject='%s'".formatted(CEDAR,DEACTIVATED));
        for(UUID school:List.of(CEDAR,WILLOW)){
            if(school.equals(WILLOW))grant(school,LEGACY,41,"website.homepage.draft");
            execute("""
                insert into school_homepage_snapshot(school_id,id,author_subject,blocks)
                values('%s','%s','%s','[{"kind":"ABOUT","heading":"Existing published homepage","body":"Independent public content"}]')
                """.formatted(school,id(50),LEGACY));
            execute("insert into school_homepage_pointer(school_id,draft_id,published_id,revision) values('%s','%s','%s',1)"
                .formatted(school,id(50),id(50)));
            execute("insert into admission_pipeline(school_id,id,label) values('%s','%s','Synthetic pipeline')".formatted(school,id(51)));
            execute("""
                insert into admission_stage(school_id,pipeline_id,stage_key,label,entry_point,outcome,sort_order)
                values('%s','%s','start','Inquiry',true,'OPEN',0)
                """.formatted(school,id(51)));
            execute("""
                insert into public_admission_form(school_id,id,pipeline_id,form_key,title,guidance,questions,enabled)
                values('%s','%s','%s','education-intake','Existing admission form','Independent synthetic guidance',
                '[{"key":"program","label":"Program","required":true,"options":["One","Two"]}]',true)
                """.formatted(school,id(52),id(51)));
        }
    }

    @Test void reviewedProgramsPublicationIsExactPrivateAndReversible()throws Exception{
        String publisher="synthetic-programs-publisher", publishGrant="website.pages.publish";
        grant(RELEASE,publisher,45,publishGrant);
        grant(PEER_RELEASE,"synthetic-peer-publisher",45,publishGrant);
        String path=path(RELEASE), publication=path.replace("/draft","/publication"), page=publicBase(RELEASE)+"/academic-programs";
        var unchanged=publicState(CEDAR);
        mvc.perform(get(page)).andExpect(status().isNotFound());
        mvc.perform(put(path).with(jwt().jwt(j->j.subject(AUTHOR))).contentType(MediaType.APPLICATION_JSON)
            .content(input(0,"First public caption",SIMPLE))).andExpect(status().isOk());
        mvc.perform(get(page)).andExpect(status().isNotFound());
        mvc.perform(get(publication).with(jwt().jwt(j->j.subject(LEGACY)))).andExpect(status().isForbidden());
        mvc.perform(get(publication).with(jwt().jwt(j->j.subject(AUTHOR)))).andExpect(status().isForbidden());
        mvc.perform(get(publication).with(jwt().jwt(j->j.subject(publisher)))).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.draft.title").value("First public caption"))
            .andExpect(jsonPath("$.draftRevision").value(1)).andExpect(jsonPath("$.publicationRevision").value(0));
        execute("insert into role_permission values('%s','%s','%s')".formatted(RELEASE,id(40),publishGrant));
        action(publication,"publish",AUTHOR,0,1).andExpect(status().isConflict());
        action(publication,"publish",publisher,0,2).andExpect(status().isConflict());
        try(var pool=Executors.newFixedThreadPool(2)){
            var first=pool.submit(()->action(publication,"publish",publisher,0,1).andReturn().getResponse().getStatus());
            var second=pool.submit(()->action(publication,"publish",publisher,0,1).andReturn().getResponse().getStatus());
            assertThat(List.of(first.get(15,TimeUnit.SECONDS),second.get(15,TimeUnit.SECONDS))).containsExactlyInAnyOrder(200,409);
        }
        mvc.perform(get(page)).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.title").value("First public caption")).andExpect(jsonPath("$.length()").value(3));
        mvc.perform(get(publicBase(WILLOW)+"/academic-programs")).andExpect(status().isNotFound());
        mvc.perform(get("/api/v1/public/schools/unknown-programs/academic-programs")).andExpect(status().isNotFound());
        String peerPath=path(PEER_RELEASE);
        mvc.perform(put(peerPath).with(jwt().jwt(j->j.subject(AUTHOR))).contentType(MediaType.APPLICATION_JSON)
            .content(input(0,"Second school caption",SIMPLE))).andExpect(status().isOk());
        action(peerPath.replace("/draft","/publication"),"publish",publisher,0,1).andExpect(status().isForbidden());
        action(peerPath.replace("/draft","/publication"),"publish","synthetic-peer-publisher",0,1).andExpect(status().isOk());
        mvc.perform(get(publicBase(PEER_RELEASE)+"/academic-programs")).andExpect(status().isOk())
            .andExpect(jsonPath("$.slug").value(slug(PEER_RELEASE))).andExpect(jsonPath("$.title").value("Second school caption"));
        mvc.perform(get(page)).andExpect(status().isOk()).andExpect(jsonPath("$.slug").value(slug(RELEASE)))
            .andExpect(jsonPath("$.title").value("First public caption"));
        mvc.perform(put(path).with(jwt().jwt(j->j.subject(AUTHOR))).contentType(MediaType.APPLICATION_JSON)
            .content(input(1,"Second private caption",SIMPLE))).andExpect(status().isOk());
        mvc.perform(get(page)).andExpect(status().isOk()).andExpect(jsonPath("$.title").value("First public caption"));
        action(publication,"publish",publisher,0,2).andExpect(status().isConflict());
        action(publication,"withdraw",publisher,1,2).andExpect(status().isConflict());
        execute("update school set public_enabled=false where id='%s'".formatted(RELEASE));
        mvc.perform(get(page)).andExpect(status().isNotFound());
        action(publication,"publish",publisher,1,2).andExpect(status().isConflict());
        action(publication,"withdraw",publisher,1,1).andExpect(status().isOk());
        execute("update school set public_enabled=true where id='%s'".formatted(RELEASE));
        mvc.perform(get(page)).andExpect(status().isNotFound());
        action(publication,"publish",publisher,2,2).andExpect(status().isOk());
        execute("update school_module_setting set enabled=false where school_id='%s' and module_key='website'".formatted(RELEASE));
        mvc.perform(get(page)).andExpect(status().isNotFound());
        mvc.perform(get(publication).with(jwt().jwt(j->j.subject(publisher)))).andExpect(status().isForbidden());
        assertThat(scopedCount(RELEASE,"school_academic_programs_publication")).isEqualTo(3);
        assertThat(number("""
            select count(*) from audit_event a join school_academic_programs_draft d on a.school_id=d.school_id and a.resource_id=d.id
            where a.school_id='%s' and a.actor_subject='%s'
             and a.action in ('website.academic-programs.published','website.academic-programs.withdrawn')
            """.formatted(RELEASE,publisher))).isEqualTo(3);
        assertThat(publicState(CEDAR)).isEqualTo(unchanged);
        assertPublicationDatabaseBoundary();
    }

    @Test void waitingPublisherLostGrantBeforeWrite()throws Exception{
        var school=REVOKE_RELEASE;
        String publisher="synthetic-revoked-programs-publisher";
        grant(school,publisher,45,"website.pages.publish");
        String draft=path(school);
        mvc.perform(put(draft).with(jwt().jwt(j->j.subject(AUTHOR))).contentType(MediaType.APPLICATION_JSON)
            .content(input(0,"Private review",SIMPLE))).andExpect(status().isOk());
        try(var worker=Executors.newSingleThreadExecutor();var blocker=owner()){
            blocker.setAutoCommit(false);
            try(var lock=blocker.prepareStatement("select pg_advisory_xact_lock(hashtextextended(?,0))")){
                lock.setString(1,"roles:"+school);lock.execute();
            }
            var result=worker.submit(()->action(draft.replace("/draft","/publication"),"publish",publisher,0,1)
                .andReturn().getResponse().getStatus());
            try(var pid=blocker.createStatement().executeQuery("select pg_backend_pid()")){
                pid.next();
                int blockerPid=pid.getInt(1);
                var deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(20);
                long waiters;
                do{
                    waiters=number("""
                        select count(*) from pg_stat_activity where %s=any(pg_blocking_pids(pid))
                          and wait_event_type='Lock' and query like '%%as role_lock%%'
                        """.formatted(blockerPid));
                    if(waiters==0)Thread.sleep(30);
                }while(waiters==0&&System.nanoTime()<deadline);
                assertThat(waiters).isOne();
                try(var revoke=blocker.createStatement()){
                    revoke.executeUpdate("delete from role_permission where school_id='%s' and role_id='%s' and permission='website.pages.publish'"
                        .formatted(school,id(45)));
                }
                blocker.commit();
            }finally{blocker.rollback();}
            assertThat(result.get(15,TimeUnit.SECONDS)).isEqualTo(403);
        }
        assertThat(scopedCount(school,"school_academic_programs_publication")).isZero();
        assertThat(scopedCount(school,"audit_event")).isOne(); // only the pre-existing draft
    }

    private static void assertPublicationDatabaseBoundary()throws Exception{
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_DB_USER"),System.getenv("EDU_DB_PASSWORD"))){
            c.setAutoCommit(false);
            for(String denied:List.of(
                "update school_academic_programs_publication set draft_revision=null",
                "delete from school_academic_programs_publication",
                "insert into school_academic_programs_publication(school_id,revision,draft_revision,id) values('%s',9,1,'%s')"
                    .formatted(PEER_RELEASE,id(90)))){
                try(var scope=c.prepareStatement("select set_config('eduverse.school_id',?,true)")){
                    scope.setString(1,RELEASE.toString());scope.executeQuery().close();
                }
                try(var query=c.createStatement()){
                    assertThat(assertThrows(SQLException.class,()->query.executeUpdate(denied)).getSQLState()).isEqualTo("42501");
                }finally{c.rollback();}
            }
        }
    }

    private ResultActions action(String path,String action,String actor,long publication,long draft)throws Exception{
        return mvc.perform(put(path+"/"+action).with(jwt().jwt(j->j.subject(actor))).contentType(MediaType.APPLICATION_JSON)
            .content("{\"expectedPublicationRevision\":"+publication+",\"expectedDraftRevision\":"+draft+"}"));
    }

    @Test void exactPrivateDraftsAreIndependentOfHomepageBrandingAndOtherTenants()throws Exception{
        mvc.perform(get(path(CEDAR))).andExpect(status().isUnauthorized());
        mvc.perform(put(path(CEDAR)).contentType(MediaType.APPLICATION_JSON).content(input(0,"Private caption",SIMPLE)))
            .andExpect(status().isUnauthorized());
        var cedarPublic=publicState(CEDAR);var willowPublic=publicState(WILLOW);
        assertThat(cedarPublic.get(1).at("/blocks/0/heading").asText()).isEqualTo("Existing published homepage");
        assertThat(willowPublic.get(2).isArray()&&willowPublic.get(2).size()==1).isTrue();
        String ownerBefore=publicOwnerState();
        for(String actor:List.of(LEGACY,MEMBER,DEACTIVATED,PEER)){
            read(CEDAR,actor).andExpect(status().isForbidden());
            save(CEDAR,actor,input(0,"Private caption",SIMPLE)).andExpect(status().isForbidden());
        }
        read(WILLOW,AUTHOR).andExpect(status().isForbidden());
        save(WILLOW,AUTHOR,input(0,"Private caption",SIMPLE)).andExpect(status().isForbidden());
        for(UUID denied:List.of(OFF,INACTIVE,id(99))){
            read(denied,AUTHOR).andExpect(status().isForbidden());
            save(denied,AUTHOR,input(0,"Private caption",SIMPLE)).andExpect(status().isForbidden());
        }
        assertThat(scopedCount(CEDAR,"school_academic_programs_draft")).isZero();
        assertThat(scopedCount(CEDAR,"audit_event")).isZero();
        assertThat(scopedCount(WILLOW,"audit_event")).isZero();
        assertThat(view(CEDAR,AUTHOR)).isEqualTo(json.readTree("{\"revision\":0,\"draft\":null}"));
        assertThat(view(WILLOW,PEER)).isEqualTo(json.readTree("{\"revision\":0,\"draft\":null}"));
        assertThat(view(PRIVATE,AUTHOR)).isEqualTo(json.readTree("{\"revision\":0,\"draft\":null}"));

        assertThat(body(save(CEDAR,AUTHOR,input(0,"  Cedar confidential draft  ",COMPOSITION))
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))))
            .isEqualTo(json.readTree("{\"revision\":1}"));
        var first=view(CEDAR,AUTHOR);
        assertThat(first.get("revision").longValue()).isEqualTo(1);
        assertThat(first.at("/draft/title").asText()).isEqualTo("Cedar confidential draft");
        assertThat(first.at("/draft/blocks/0/kind").asText()).isEqualTo("LEARNING_APPROACH");
        assertThat(first.at("/draft/blocks/1/items/0/title").asText()).isEqualTo("Café studies");
        assertThat(first.at("/draft/blocks/1/items/1/title").asText()).isEqualTo("Secondary studies");
        assertThat(first.at("/draft/blocks/2/kind").asText()).isEqualTo("OVERVIEW");
        assertThat(first.toString()).doesNotContain("authorSubject","published","schoolId",AUTHOR,CEDAR.toString(),"\"id\"");
        String immutableFirst=stored(CEDAR,1);
        save(CEDAR,AUTHOR,input(0,"Stale title",SIMPLE)).andExpect(status().isConflict());
        save(CEDAR,AUTHOR,input(1,"Cedar next private draft",SIMPLE)).andExpect(status().isOk());
        assertThat(stored(CEDAR,1)).isEqualTo(immutableFirst);
        assertThat(view(CEDAR,AUTHOR).at("/draft/title").asText()).isEqualTo("Cedar next private draft");
        assertThat(view(WILLOW,PEER)).isEqualTo(json.readTree("{\"revision\":0,\"draft\":null}"));
        save(WILLOW,PEER,input(0,"Willow private draft",SIMPLE)).andExpect(status().isOk());
        save(PRIVATE,AUTHOR,input(0,"Private branding draft allowed",SIMPLE)).andExpect(status().isOk());
        assertThat(view(WILLOW,PEER).at("/draft/title").asText()).isEqualTo("Willow private draft");
        assertThat(view(PRIVATE,AUTHOR).at("/draft/title").asText()).isEqualTo("Private branding draft allowed");
        act(get(path(CEDAR)+"/history"),AUTHOR).andExpect(status().isNotFound());
        act(put(path(CEDAR).replace("/draft","/publish")).contentType(MediaType.APPLICATION_JSON).content("{}"),AUTHOR)
            .andExpect(status().isNotFound());
        String nonexistentPublic=publicBase(CEDAR)+"/academic-programs";
        mvc.perform(get(nonexistentPublic)).andExpect(status().isNotFound());
        act(get(nonexistentPublic),AUTHOR).andExpect(status().isNotFound());

        assertThat(publicState(CEDAR)).isEqualTo(cedarPublic);
        assertThat(publicState(WILLOW)).isEqualTo(willowPublic);
        assertThat(publicOwnerState()).isEqualTo(ownerBefore);
        assertThat(scopedCount(CEDAR,"school_academic_programs_draft")).isEqualTo(2);
        assertThat(scopedCount(WILLOW,"school_academic_programs_draft")).isOne();
        assertThat(scopedCount(PRIVATE,"school_academic_programs_draft")).isOne();
        ownedAudits(CEDAR,AUTHOR,2);ownedAudits(WILLOW,PEER,1);ownedAudits(PRIVATE,AUTHOR,1);
        assertRuntimeTenantAndImmutability();
    }

    @Test void boundedStrictDocumentRejectsDuplicatesUnknownNullIllegalTextAndNonJsonWithoutAudits()throws Exception{
        String valid=input(0,"Academic Programs",SIMPLE);
        for(String malformed:List.of(
                valid.replace("\"title\":\"Academic Programs\"","\"title\":\"Academic Programs\",\"\\u0074itle\":\"Duplicate\""),
                valid.replace("\"summary\":\"Neutral description\"","\"summary\":\"Neutral description\",\"summary\":\"Duplicate\""),
                valid.replace("\"summary\":\"Neutral description\"","\"summary\":null"),
                valid.replace("\"summary\":\"Neutral description\"","\"summary\":\"Neutral description\",\"url\":\"a\""),
                valid.replace("\"title\":\"Academic Programs\"","\"title\":null"),
                valid.replace("\"expectedRevision\":0","\"expectedRevision\":0.0"),
                valid.replace("\"expectedRevision\":0","\"expectedRevision\":9007199254740991"),
                valid.replace("\"expectedRevision\":0","\"expectedRevision\":-1"),
                valid.replace("\"expectedRevision\":0","\"expectedRevision\":\"0\""),
                valid+" {}", "{\"expectedRevision\":0,\"title\":\"Academic Programs\",\"blocks\":null}",
                input(0,"<bad>",SIMPLE),input(0,"Join example.test",SIMPLE),input(0,"Join //example.test",SIMPLE),
                input(0,"Join https://example.test",SIMPLE),input(0,"Teacher at x@y",SIMPLE),
                input(0,"Line\\u2028break",SIMPLE),input(0,"Hidden\\u202e control",SIMPLE),
                input(0,"Escaped\\uD801 surrogate",SIMPLE),input(0," ".repeat(101),SIMPLE),
                input(0,"A".repeat(101),SIMPLE),input(0,"Title","[]"),
                input(0,"Title",SIMPLE.replace("Neutral description","A".repeat(251))),
                input(0,"Title",SIMPLE.replace("PROGRAMS","VIDEOS")),
                input(0,"Title","[{\"kind\":\"OVERVIEW\",\"heading\":\"About\",\"body\":\"Bounded\"}]"),
                input(0,"Title",SIMPLE.substring(0,SIMPLE.length()-1)+","+SIMPLE.substring(1)),
                input(0,"Title",SIMPLE.replace("{\"title\":\"Program one\",\"summary\":\"Neutral description\"}","")),
                input(0,"Title",SIMPLE.replace("Neutral description\"}","Neutral description\"},{\"title\":\"pROGRAM one\",\"summary\":\"Duplicate\"}")),
                input(0,"Title",SIMPLE.replace("Neutral description\"}","Neutral description\"}"+extraItems(6))))) {
            save(VALIDATION,AUTHOR,malformed).andExpect(status().isBadRequest());
        }
        assertThat(utf8Length(valid)).isLessThan(AcademicProgramsInput.MAX_BYTES);
        save(VALIDATION,AUTHOR,valid+" ".repeat(AcademicProgramsInput.MAX_BYTES)).andExpect(status().isPayloadTooLarge());
        act(put(path(VALIDATION)).contentType(MediaType.APPLICATION_JSON)
            .content(new byte[]{'{','"', (byte)0xc0,(byte)0xaf,'"','}'}),AUTHOR).andExpect(status().isBadRequest());
        act(put(path(VALIDATION)).contentType(MediaType.TEXT_PLAIN).content(valid),AUTHOR).andExpect(status().isUnsupportedMediaType());
        assertThat(view(VALIDATION,AUTHOR)).isEqualTo(json.readTree("{\"revision\":0,\"draft\":null}"));
        assertThat(scopedCount(VALIDATION,"school_academic_programs_draft")).isZero();
        assertThat(scopedCount(VALIDATION,"audit_event")).isZero();
    }

    @Test void plainMultilingualAndCanonicalDegreeTextDoNotAllowDetectedUrlPatterns()throws Exception{
        String programs="""
            [{"kind":"PROGRAMS","heading":"B.Tech and M.Tech programs","items":[
             {"title":"B.Tech Computer Science","summary":"बहुभाषी अध्ययन और विज्ञान"},
             {"title":"B.Sc. (Hons) Physics","summary":"Also see the Ph.D. pathway"},
             {"title":"M.Tech Engineering","summary":"科学と芸術。 次の学び。"},
             {"title":"M.Sc. Mathematics","summary":"Progress after B.Sc"},
             {"title":"M.Com Commerce","summary":"Études multilingues et sciences"},
             {"title":"Ph.D. Research","summary":"دراسة العلوم والرياضيات"}]}]
            """.strip();
        for(String input:List.of("https://B.Tech","//B.Tech","www.B.Tech","sub.B.Tech","B.Tech.example.test",
             "B.Tech/path","B.Tech?program=science","B.Tech#course","B.Tech:443","./B.Tech","B.Tech\\\\path",
             "person@B.Tech","b.tech","Ph.D/path","Ph.D.?query","example.edu","example.test","schools.example.test",
             "B.Tech with example.edu","(M.Tech) and support@example.test","//学校.中国","//  उदाहरण.भारत",
             "学校.中国","学校。中国","विद्यालय．भारत","学び｡日本","учёба.рф","www。学び","http://例子.测试",
             "B.Tech。example.test","Do not show // as plain URL syntax")){
            save(DEGREES,AUTHOR,input(0,input,SIMPLE)).andExpect(status().isBadRequest());
        }
        assertThat(view(DEGREES,AUTHOR)).isEqualTo(json.readTree("{\"revision\":0,\"draft\":null}"));
        assertThat(scopedCount(DEGREES,"audit_event")).isZero();
        save(DEGREES,AUTHOR,input(0,"Academic Programs (B.Tech, B.Sc. and Ph.D.)",programs)).andExpect(status().isOk());
        var draft=view(DEGREES,AUTHOR);
        assertThat(draft.at("/draft/title").asText()).isEqualTo("Academic Programs (B.Tech, B.Sc. and Ph.D.)");
        assertThat(draft.at("/draft/blocks/0/items/1/title").asText()).isEqualTo("B.Sc. (Hons) Physics");
        assertThat(draft.at("/draft/blocks/0/items/0/summary").asText()).isEqualTo("बहुभाषी अध्ययन और विज्ञान");
        assertThat(draft.at("/draft/blocks/0/items/2/summary").asText()).isEqualTo("科学と芸術。 次の学び。");
        assertThat(draft.at("/draft/blocks/0/items/5/summary").asText()).isEqualTo("دراسة العلوم والرياضيات");
        assertThat(draft.at("/draft/blocks/0/items").size()).isEqualTo(6);
        ownedAudits(DEGREES,AUTHOR,1);
    }

    @Test void concurrentExactFirstAppendCommitsOnlyOneDraftAndOneAudit()throws Exception{
        try(var pool=Executors.newFixedThreadPool(2)){
            var first=pool.submit(()->save(CONCURRENT,AUTHOR,input(0,"Concurrent first",SIMPLE)).andReturn().getResponse().getStatus());
            var second=pool.submit(()->save(CONCURRENT,AUTHOR,input(0,"Concurrent second",SIMPLE)).andReturn().getResponse().getStatus());
            assertThat(List.of(first.get(10,TimeUnit.SECONDS),second.get(10,TimeUnit.SECONDS))).containsExactlyInAnyOrder(200,409);
        }
        assertThat(view(CONCURRENT,AUTHOR).get("revision").asLong()).isEqualTo(1);
        assertThat(scopedCount(CONCURRENT,"school_academic_programs_draft")).isOne();
        ownedAudits(CONCURRENT,AUTHOR,1);
    }

    @Test void grantRevokedDuringActualDraftLockWaitCannotCommitOrDiscloseRevision()throws Exception{
        try(var worker=Executors.newSingleThreadExecutor();var blocker=owner()){
            blocker.setAutoCommit(false);
            try(var hold=blocker.prepareStatement("select pg_advisory_xact_lock(hashtextextended(?,0))")){
                hold.setString(1,"eduverse:website-programs-draft:"+WAIT);
                hold.executeQuery().close();
            }
            var job=worker.submit(()->save(WAIT,AUTHOR,input(0,"Waiting payload",SIMPLE)).andReturn().getResponse());
            try{
                boolean observed=false;
                long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(7);
                while(System.nanoTime()<deadline&&!observed){
                    observed=number("""
                       select count(*) from pg_stat_activity where datname=current_database() and usename='edu_app'
                         and wait_event_type='Lock' and wait_event='advisory' and query ilike '%programs_draft_lock%'
                       """)>0;
                    if(!observed)Thread.sleep(15);
                }
                assertThat(observed).isTrue();
                execute("delete from role_permission where school_id='%s' and role_id='%s' and permission='%s'"
                    .formatted(WAIT,id(40),GRANT));
            }finally{blocker.commit();}
            var response=job.get(10,TimeUnit.SECONDS);
            assertThat(response.getStatus()).isEqualTo(403);
            assertThat(response.getContentAsString()).doesNotContain("revision","Waiting payload");
        }
        assertThat(scopedCount(WAIT,"school_academic_programs_draft")).isZero();
        assertThat(scopedCount(WAIT,"audit_event")).isZero();
    }

    private static String extraItems(int count){
        var items=new java.util.ArrayList<String>();
        for(int i=0;i<count;i++)items.add(",{\"title\":\"Extra "+i+"\",\"summary\":\"Neutral description\"}");
        return String.join("",items);
    }
    private static int utf8Length(String text){return text.getBytes(StandardCharsets.UTF_8).length;}
    private static String input(long revision,String title,String blocks){
        return "{\"expectedRevision\":"+revision+",\"title\":\""+title+"\",\"blocks\":"+blocks+"}";
    }
    private static UUID id(int tail){return UUID.fromString("aa160000-0000-0000-0000-%012x".formatted(tail));}
    private static String slug(UUID school){return "program-draft-"+school.toString().substring(32);}
    private static String path(UUID school){return "/api/v1/schools/"+school+"/website/pages/academic-programs/draft";}
    private static String publicBase(UUID school){return "/api/v1/public/schools/"+slug(school);}
    private ResultActions act(MockHttpServletRequestBuilder request,String actor)throws Exception{
        return mvc.perform(request.with(jwt().jwt(j->j.subject(actor))));
    }
    private ResultActions save(UUID school,String actor,String document)throws Exception{
        return act(put(path(school)).contentType(MediaType.APPLICATION_JSON).content(document),actor);
    }
    private ResultActions read(UUID school,String actor)throws Exception{return act(get(path(school)),actor);}
    private JsonNode view(UUID school,String actor)throws Exception{
        return body(read(school,actor).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store")));
    }
    private JsonNode body(ResultActions result)throws Exception{return json.readTree(result.andReturn().getResponse().getContentAsString());}
    private List<JsonNode> publicState(UUID school)throws Exception{
        return List.of(body(mvc.perform(get(publicBase(school))).andExpect(status().isOk())),
            body(mvc.perform(get(publicBase(school)+"/homepage")).andExpect(status().isOk())),
            body(mvc.perform(get(publicBase(school)+"/admission-forms")).andExpect(status().isOk())));
    }
    private static String publicOwnerState()throws Exception{
        return scalar("""
            select jsonb_build_array(
              (select jsonb_agg(to_jsonb(t) order by id) from school t where id in ('%1$s','%2$s')),
              (select jsonb_agg(to_jsonb(t) order by school_id,id) from school_homepage_snapshot t where school_id in ('%1$s','%2$s')),
              (select jsonb_agg(to_jsonb(t) order by school_id) from school_homepage_pointer t where school_id in ('%1$s','%2$s')),
              (select jsonb_agg(to_jsonb(t) order by school_id,id) from public_admission_form t where school_id in ('%1$s','%2$s'))
            )::text
            """.formatted(CEDAR,WILLOW));
    }
    private static void ownedAudits(UUID school,String actor,int wanted)throws Exception{
        assertThat(scopedCount(school,"audit_event")).isEqualTo(wanted);
        assertThat(number("""
            select count(*) from audit_event a join school_academic_programs_draft d on (d.school_id,d.id)=(a.school_id,a.resource_id)
            where a.school_id='%s' and a.action='%s' and a.actor_subject='%s' and d.author_subject=a.actor_subject
              and a.target_resource_id is null and a.target_subject is null
            """.formatted(school,SAVED,actor))).isEqualTo(wanted);
    }
    private static long scopedCount(UUID school,String table)throws Exception{
        return number("select count(*) from "+table+" where school_id='"+school+"'");
    }
    private static String stored(UUID school,int revision)throws Exception{
        return scalar("select document::text from school_academic_programs_draft where school_id='"+school+"' and revision="+revision);
    }
    private static void assertRuntimeTenantAndImmutability()throws Exception{
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_DB_USER"),System.getenv("EDU_DB_PASSWORD"))){
            c.setAutoCommit(false);
            try(var scope=c.prepareStatement("select set_config('eduverse.school_id',?,true)")){
                scope.setString(1,WILLOW.toString());scope.executeQuery().close();
            }
            try(var q=c.createStatement();var result=q.executeQuery("select count(*) from school_academic_programs_draft")){
                assertThat(result.next()).isTrue();assertThat(result.getLong(1)).isOne();
            }
            try(var q=c.createStatement();var result=q.executeQuery("select count(*) from school_academic_programs_draft where school_id='"+CEDAR+"'")){
                assertThat(result.next()).isTrue();assertThat(result.getLong(1)).isZero();
            }
            try(var q=c.createStatement()){
                var denied=assertThrows(SQLException.class,()->q.executeUpdate("update school_academic_programs_draft set revision=10"));
                assertThat(denied.getSQLState()).isEqualTo("42501");
            }finally{c.rollback();}
        }
    }
    private static void grant(UUID school,String actor,int roleNo,String... permissions)throws Exception{
        UUID role=id(roleNo);
        execute("insert into school_membership(school_id,subject) values('%s','%s')".formatted(school,actor));
        execute("insert into school_role(school_id,id,label) values('%s','%s','Synthetic Programs Role %s')".formatted(school,role,roleNo));
        execute("insert into membership_role(school_id,subject,role_id) values('%s','%s','%s')".formatted(school,actor,role));
        for(var permission:permissions)execute("insert into role_permission(school_id,role_id,permission) values('%s','%s','%s')"
            .formatted(school,role,permission));
    }
    private static long number(String sql)throws Exception{return Long.parseLong(scalar(sql));}
    private static String scalar(String sql)throws Exception{
        try(var c=owner();var s=c.createStatement();var r=s.executeQuery(sql)){r.next();return r.getString(1);}
    }
    private static void execute(String sql)throws Exception{try(var c=owner();var s=c.createStatement()){s.execute(sql);}}
    private static Connection owner()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
}
