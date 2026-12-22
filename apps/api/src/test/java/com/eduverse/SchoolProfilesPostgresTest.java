package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.nio.file.Files;
import java.nio.file.Path;
import java.sql.Connection;
import java.sql.DriverManager;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.autoconfigure.web.servlet.MockMvcPrint;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.request.RequestPostProcessor;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.header;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

@SpringBootTest
@AutoConfigureMockMvc(print=MockMvcPrint.NONE)
@Import(SchoolProfilesPostgresTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class SchoolProfilesPostgresTest {
    private record Profile(int n,String key,String color,String timezone,String locale,Map<String,Boolean> modules) {
        UUID school(){return new UUID(0xd15c201000004000L,0x8000000000000000L+n);}
        UUID year(){return new UUID(0xd15c201000004000L,0x8000000000000020L+n);}
        UUID learner(){return new UUID(0xd15c201000004000L,0x8000000000000010L+n);}
        String slug(){return "qa-profiles-"+key;}
        String actor(){return "synthetic-qa-profile-"+key;}
        String name(){return "Synthetic "+key+" school";}
        String learnerName(){return "Synthetic "+key+" learner";}
        UUID term(){return resource(0x100+n);}
        UUID classroom(){return resource(0x110+n);}
        UUID course(){return resource(0x120+n);}
        String objectiveRoute(){return route()+"/academic-years/"+year()+"/terms/"+term()+"/classes/"+classroom()+"/subjects/"+course()+"/curriculum-objectives";}
        String route(){return "/api/v1/schools/"+school();}
    }
    private static final String REVIEWER="curriculum-reviewer";
    private static UUID resource(long low){return new UUID(0xd15c201000004000L,0x8000000000000000L+low);}
    private static final String SHARED_LOCAL_NUMBER="QA-PROFILE-1";
    private static final List<Profile> PROFILES=List.of(
        new Profile(1,"river","#245EA8","Asia/Kolkata","hi-IN",Map.of("transport",true,"hostel",false,"exams",true)),
        new Profile(2,"sky","#613879","Europe/London","en-GB",Map.of("transport",false,"hostel",true,"exams",true)),
        new Profile(3,"grove","#2B674A","Asia/Kolkata","en-IN",Map.of("transport",false,"hostel",false,"exams",false)));
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @Value("${eduverse.qa.profile.signed:false}") boolean signed;
    @Value("${eduverse.qa.profile.token.file:}") String tokenFile;
    private JsonNode bearerFixture;


    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly {
        @Bean
        @ConditionalOnProperty(name="eduverse.qa.profile.signed",havingValue="false",matchIfMissing=true)
        JwtDecoder decoder(){return token->{throw new JwtException("Use dedicated synthetic request claims");};}
    }

    @Test
    void threeProfilesIsolateMembershipModulesAndLearnersInOneApplication()throws Exception{
        loadSignedFixture();
        mvc.perform(get("/api/v1/me/schools")).andExpect(status().isUnauthorized());
        if(signed)
            mvc.perform(get("/api/v1/me/schools").header("Authorization","Bearer synthetic-invalid"))
                .andExpect(status().isUnauthorized());
        try(var db=owner()){
            db.setAutoCommit(false);
            for(var p:PROFILES) seed(db,p);
            db.commit();
        }

        for(var p:PROFILES){
            var actor=identity(p);
            mvc.perform(get("/api/v1/public/schools/"+p.slug())).andExpect(status().isOk())
                .andExpect(jsonPath("$.slug").value(p.slug())).andExpect(jsonPath("$.brandColor").value(p.color()))
                .andExpect(jsonPath("$.timezone").value(p.timezone())).andExpect(jsonPath("$.locale").value(p.locale()));
            mvc.perform(get("/api/v1/me/schools").with(actor)).andExpect(status().isOk())
                .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].id").value(p.school().toString()));
            mvc.perform(get(p.route()+"/students").with(actor)).andExpect(status().isOk())
                .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].id").value(p.learner().toString()))
                .andExpect(jsonPath("$[0].studentNumber").value(SHARED_LOCAL_NUMBER))
                .andExpect(jsonPath("$[0].displayName").value(p.learnerName()));
            assertModules(p,p.modules(),1);
            for(var peer:PROFILES){
                if(peer==p)continue;
                mvc.perform(get(peer.route()+"/modules").with(actor)).andExpect(status().isForbidden());
                mvc.perform(get(peer.route()+"/students").with(actor)).andExpect(status().isForbidden());
                mvc.perform(put(peer.route()+"/modules/exams").with(actor).contentType(MediaType.APPLICATION_JSON)
                    .content("{\"enabled\":true,\"expectedRevision\":1}")).andExpect(status().isForbidden());
            }
        }
        verifyFeeSchedules();
        verifyInternationalCampuses();
        verifyConfiguredCurriculumObjectives();
        var river=PROFILES.getFirst();
        var actor=identity(river);
        mvc.perform(put(river.route()+"/modules/exams").with(actor).contentType(MediaType.APPLICATION_JSON)
            .content("{\"enabled\":false,\"expectedRevision\":1}")).andExpect(status().isOk())
            .andExpect(jsonPath("$.key").value("exams")).andExpect(jsonPath("$.revision").value(2))
            .andExpect(jsonPath("$.enabled").value(false));
        assertModules(river,Map.of("transport",true,"hostel",false,"exams",false),2);
        for(var peer:PROFILES.subList(1,3)) assertModules(peer,peer.modules(),1);
        verifyAssignedGroupActivities();
        verifyReviewedProgramsPublication();
        try(var db=owner();var audit=db.prepareStatement("""
            select school_id,actor_subject,action from audit_event
            where school_id in (?,?,?) and action like 'school.module.%'
            """)){
            for(int i=0;i<PROFILES.size();i++)audit.setObject(i+1,PROFILES.get(i).school());
            try(var rows=audit.executeQuery()){
                assertThat(rows.next()).isTrue();
                assertThat(rows.getObject("school_id",UUID.class)).isEqualTo(river.school());
                assertThat(rows.getString("actor_subject")).isEqualTo(subject(river));
                assertThat(rows.getString("action")).isEqualTo("school.module.exams.disabled");
                assertThat(rows.next()).isFalse();
            }
        }
    }

    private void verifyInternationalCampuses()throws Exception {
        var sky=PROFILES.get(1);
        var admin=identity(sky);
        String catalogue=sky.route()+"/campuses";
        var campuses=new LinkedHashMap<String,String>();
        for(var code:List.of("SKY_NORTH","SKY_SOUTH")){
            var created=mvc.perform(post(catalogue).with(admin).contentType(MediaType.APPLICATION_JSON)
                .content(json.writeValueAsString(Map.of("code",code,"label","Synthetic "+code))))
                .andExpect(status().isCreated()).andExpect(jsonPath("$.revision").value(0)).andReturn();
            campuses.put(code,json.readTree(created.getResponse().getContentAsByteArray()).path("id").asText());
        }
        assertThat(campuses.values()).doesNotHaveDuplicates();
        mvc.perform(get(catalogue).with(admin)).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(2));
        for(var row:campuses.entrySet()){
            mvc.perform(get(catalogue+"/"+row.getValue()).with(admin)).andExpect(status().isOk())
                .andExpect(jsonPath("$.code").value(row.getKey())).andExpect(jsonPath("$.state").value("ACTIVE"));
        }
        for(var peer:PROFILES){
            if(peer==sky)continue;
            var foreign=identity(peer);
            mvc.perform(get(peer.route()+"/campuses").with(foreign)).andExpect(status().isForbidden());
            mvc.perform(post(peer.route()+"/campuses").with(foreign).contentType(MediaType.APPLICATION_JSON)
                .content("{\"code\":\"NOPE\",\"label\":\"Synthetic blocked campus\"}")).andExpect(status().isForbidden());
            mvc.perform(get(catalogue).with(foreign)).andExpect(status().isForbidden());
            mvc.perform(get(catalogue+"/"+campuses.get("SKY_NORTH")).with(foreign)).andExpect(status().isForbidden());
            mvc.perform(get(peer.route()+"/campuses/"+campuses.get("SKY_NORTH")).with(admin)).andExpect(status().isForbidden());
        }
        try(var db=owner();var audit=db.prepareStatement("""
            select school_id,actor_subject,resource_id from audit_event
            where school_id in (?,?,?) and action='campus.created'
            """)){
            for(int i=0;i<PROFILES.size();i++)audit.setObject(i+1,PROFILES.get(i).school());
            var created=new ArrayList<String>();
            try(var rows=audit.executeQuery()){
                while(rows.next()){
                    assertThat(rows.getObject("school_id",UUID.class)).isEqualTo(sky.school());
                    assertThat(rows.getString("actor_subject")).isEqualTo(subject(sky));
                    created.add(rows.getObject("resource_id",UUID.class).toString());
                }
            }
            assertThat(created).containsExactlyInAnyOrderElementsOf(campuses.values());
            try(var persisted=db.prepareStatement("select school_id,id from school_campus where school_id in (?,?,?)")){
                for(int i=0;i<PROFILES.size();i++)persisted.setObject(i+1,PROFILES.get(i).school());
                var saved=new ArrayList<String>();
                try(var rows=persisted.executeQuery()){
                    while(rows.next()){
                        assertThat(rows.getObject("school_id",UUID.class)).isEqualTo(sky.school());
                        saved.add(rows.getObject("id",UUID.class).toString());
                    }
                }
                assertThat(saved).containsExactlyInAnyOrderElementsOf(campuses.values());
            }
        }
    }

    private void verifyReviewedProgramsPublication()throws Exception{
        var river=PROFILES.getFirst();
        var sky=PROFILES.get(1);
        var grove=PROFILES.get(2);
        String riverPublisher=subject(REVIEWER,4),skyPublisher=subject(grove);
        var riverPrincipal=identity(REVIEWER,riverPublisher);
        var skyPrincipal=identity(grove);
        try(var db=owner()){
            db.setAutoCommit(false);
            for(var p:List.of(river,sky)){
                String publisher=p==river?riverPublisher:skyPublisher;
                UUID publishingRole=resource(0x370+p.n()), authorRole=resource(0x50+p.n());
                execute(db,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'website',true,1)",p.school());
                execute(db,"insert into role_permission(school_id,role_id,permission) values (?,?,'website.pages.draft')",p.school(),authorRole);
                if(p==river)
                    execute(db,"insert into role_permission(school_id,role_id,permission) values (?,?,'website.pages.publish')",p.school(),authorRole);
                execute(db,"insert into school_membership(school_id,subject) values (?,?) on conflict do nothing",p.school(),publisher);
                execute(db,"insert into school_role(school_id,id,label) values (?,?,'Synthetic programs publisher')",p.school(),publishingRole);
                execute(db,"insert into role_permission(school_id,role_id,permission) values (?,?,'website.pages.publish')",p.school(),publishingRole);
                execute(db,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",p.school(),publisher,publishingRole);
            }
            db.commit();
        }
        for(var p:List.of(river,sky)){
            var publication=p.route()+"/website/pages/academic-programs/publication";
            var draft=p.route()+"/website/pages/academic-programs/draft";
            var page="/api/v1/public/schools/"+p.slug()+"/academic-programs";
            var publisher=p==river?riverPrincipal:skyPrincipal;
            var foreign=p==river?skyPrincipal:riverPrincipal;
            var title="Synthetic "+p.key()+" programs";
            mvc.perform(get(publication)).andExpect(status().isUnauthorized());
            mvc.perform(get(page)).andExpect(status().isNotFound());
            mvc.perform(put(draft).with(identity(p)).contentType(MediaType.APPLICATION_JSON).content("""
                {"expectedRevision":0,"title":"%s","blocks":[{"kind":"PROGRAMS","heading":"Program summaries",
                    "items":[{"title":"Synthetic course","summary":"Neutral educational overview"}]}]}
                """.formatted(title))).andExpect(status().isOk());
            mvc.perform(get(page)).andExpect(status().isNotFound());
            // Reviewer also has the unrelated Sky curriculum grant, not Sky Programs publication.
            mvc.perform(get(publication).with(foreign)).andExpect(status().isForbidden());
            mvc.perform(get(publication).with(publisher)).andExpect(status().isOk())
                .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.draft.title").value(title))
                .andExpect(jsonPath("$.draftRevision").value(1)).andExpect(jsonPath("$.publicationRevision").value(0));
            String publish="{\"expectedPublicationRevision\":0,\"expectedDraftRevision\":1}";
            mvc.perform(put(publication+"/publish").with(foreign).contentType(MediaType.APPLICATION_JSON).content(publish))
                .andExpect(status().isForbidden());
            mvc.perform(put(publication+"/publish").with(identity(p)).contentType(MediaType.APPLICATION_JSON).content(publish))
                .andExpect(status().is(p==river?409:403));
            mvc.perform(put(publication+"/publish").with(publisher).contentType(MediaType.APPLICATION_JSON)
                .content("{\"expectedPublicationRevision\":0,\"expectedDraftRevision\":2}")).andExpect(status().isConflict());
            mvc.perform(put(publication+"/publish").with(publisher).contentType(MediaType.APPLICATION_JSON).content(publish))
                .andExpect(status().isOk()).andExpect(jsonPath("$.publicationRevision").value(1));
            mvc.perform(put(publication+"/publish").with(publisher).contentType(MediaType.APPLICATION_JSON).content(publish))
                .andExpect(status().isConflict());
            mvc.perform(get(page)).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.length()").value(3)).andExpect(jsonPath("$.slug").value(p.slug()))
                .andExpect(jsonPath("$.title").value(title)).andExpect(jsonPath("$.blocks[0].kind").value("PROGRAMS"));
        }
        String riverPage="/api/v1/public/schools/"+river.slug()+"/academic-programs";
        String skyPage="/api/v1/public/schools/"+sky.slug()+"/academic-programs";
        String withdraw=river.route()+"/website/pages/academic-programs/publication/withdraw";
        String reviewedWithdrawal="{\"expectedPublicationRevision\":1,\"expectedDraftRevision\":1}";
        mvc.perform(put(withdraw).with(skyPrincipal).contentType(MediaType.APPLICATION_JSON).content(reviewedWithdrawal))
            .andExpect(status().isForbidden());
        mvc.perform(put(withdraw).with(riverPrincipal).contentType(MediaType.APPLICATION_JSON).content(reviewedWithdrawal))
            .andExpect(status().isOk()).andExpect(jsonPath("$.publicationRevision").value(2));
        mvc.perform(get(riverPage)).andExpect(status().isNotFound());
        mvc.perform(get(skyPage)).andExpect(status().isOk()).andExpect(jsonPath("$.slug").value(sky.slug()))
            .andExpect(jsonPath("$.title").value("Synthetic sky programs"));
        try(var db=owner();var audit=db.prepareStatement("""
            select a.school_id,a.actor_subject,a.action from audit_event a join school_academic_programs_draft d
              on d.school_id=a.school_id and d.id=a.resource_id and d.revision=1
            where a.school_id in (?,?) and a.action in ('website.academic-programs.published','website.academic-programs.withdrawn')
            """)){
            audit.setObject(1,river.school());audit.setObject(2,sky.school());
            var rows=new java.util.ArrayList<List<String>>();
            try(var r=audit.executeQuery()){
                while(r.next())rows.add(List.of(r.getString(1),r.getString(2),r.getString(3)));
            }
            assertThat(rows).containsExactlyInAnyOrder(
                List.of(river.school().toString(),riverPublisher,"website.academic-programs.published"),
                List.of(sky.school().toString(),skyPublisher,"website.academic-programs.published"),
                List.of(river.school().toString(),riverPublisher,"website.academic-programs.withdrawn"));
        }
    }

    private void verifyAssignedGroupActivities()throws Exception{
        var grove=PROFILES.get(2);
        var river=PROFILES.getFirst();
        UUID year=resource(0x280),room=resource(0x281),unassigned=resource(0x282),role=resource(0x283);
        try(var db=owner()){
            db.setAutoCommit(false);
            execute(db,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'class_activities',true,1)",grove.school());
            execute(db,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic activity year',date '2025-01-01',date '2025-12-31')",
                grove.school(),year);
            for(var classroom:List.of(room,unassigned))
                execute(db,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic activity class',?)",
                    grove.school(),year,classroom,classroom.equals(room)?"A":"B");
            execute(db,"insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values (?,?,?,?,false)",
                grove.school(),year,room,subject(grove));
            execute(db,"insert into school_role(school_id,id,label) values (?,?,'Synthetic activity recorder')",grove.school(),role);
            execute(db,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",grove.school(),subject(grove),role);
            for(var permission:List.of("class_activities.read","class_activities.record"))
                execute(db,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",grove.school(),role,permission);
            db.commit();
        }
        var base=grove.route()+"/academic-years/"+year+"/classes/";
        var day=base+room+"/activity-log/2025-06-12";
        var item=day+"/GROUP_PLAY";
        mvc.perform(get(day).with(identity(grove))).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.categories").isEmpty());
        mvc.perform(get(day).with(identity(river))).andExpect(status().isForbidden());
        mvc.perform(put(item).with(identity(river)).contentType(MediaType.APPLICATION_JSON).content("{}"))
            .andExpect(status().isForbidden());
        mvc.perform(put(base+unassigned+"/activity-log/2025-06-12/ART").with(identity(grove))
            .contentType(MediaType.APPLICATION_JSON).content("{}")).andExpect(status().isNotFound());
        for(int retry=0;retry<2;retry++)
            mvc.perform(put(item).with(identity(grove)).contentType(MediaType.APPLICATION_JSON).content("{}"))
                .andExpect(status().isNoContent()).andExpect(header().string("Cache-Control","no-store"));
        mvc.perform(get(day).with(identity(grove))).andExpect(status().isOk())
            .andExpect(jsonPath("$.day").value("2025-06-12")).andExpect(jsonPath("$.timezone").value(grove.timezone()))
            .andExpect(jsonPath("$.categories.length()").value(1)).andExpect(jsonPath("$.categories[0]").value("GROUP_PLAY"));
        try(var db=owner();var query=db.prepareStatement("""
            select a.class_id,a.activity_on,a.category,e.actor_subject
            from school_class_activity a left join audit_event e
                on e.school_id=a.school_id and e.resource_id=a.id and e.action='class.activity.recorded'
            where a.school_id=? and a.year_id=?
            """)){
            query.setObject(1,grove.school());query.setObject(2,year);
            try(var rows=query.executeQuery()){
                assertThat(rows.next()).isTrue();
                assertThat(rows.getObject("class_id",UUID.class)).isEqualTo(room);
                assertThat(rows.getString("activity_on")).isEqualTo("2025-06-12");
                assertThat(rows.getString("category")).isEqualTo("GROUP_PLAY");
                assertThat(rows.getString("actor_subject")).isEqualTo(subject(grove));
                assertThat(rows.next()).isFalse();
            }
        }
    }

    private void verifyConfiguredCurriculumObjectives()throws Exception{
        var objectiveSets=List.of(
            List.of("Compare equivalent fractions","Explain a calculation in two ways"),
            List.of("Use evidence to explain a hypothesis","Discuss two interpretations of a result"),
            List.of("Sort textured shapes","Describe a pattern during play"));
        var expectedAudit=new ArrayList<List<String>>();
        var snapshots=new LinkedHashMap<Profile,String>();
        var publicBefore=new LinkedHashMap<Profile,String>();
        for(var p:PROFILES){
            var authored=objectiveSets.get(p.n()-1);
            var author=identity(p);
            String route=p.objectiveRoute();
            publicBefore.put(p,mvc.perform(get("/api/v1/public/schools/"+p.slug()))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString());
            mvc.perform(get(route+"/context").with(author)).andExpect(status().isOk())
                .andExpect(jsonPath("$.subjectLabel").value("Synthetic "+p.key()+" course"));
            var command=json.writeValueAsString(Map.of("expectedRevision",0,"objectives",authored));
            var saved=mvc.perform(put(route+"/draft").with(author).contentType(MediaType.APPLICATION_JSON).content(command))
                .andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1)).andReturn();
            String snapshot=json.readTree(saved.getResponse().getContentAsByteArray()).path("snapshotId").asText();
            assertThat(UUID.fromString(snapshot)).isNotNull();
            snapshots.put(p,snapshot);
            var draft=mvc.perform(get(route+"/draft").with(author)).andExpect(status().isOk())
                .andExpect(jsonPath("$.snapshotId").value(snapshot)).andExpect(jsonPath("$.canPublish").value(false)).andReturn();
            assertThat(json.readTree(draft.getResponse().getContentAsByteArray()).get("objectives"))
                .isEqualTo(json.valueToTree(authored));
            mvc.perform(get(route+"/published").with(author)).andExpect(status().isNotFound());
            mvc.perform(get(route+"/draft")).andExpect(status().isUnauthorized());
            mvc.perform(get(route+"/published")).andExpect(status().isUnauthorized());
            for(var peer:PROFILES){
                if(peer==p)continue;
                mvc.perform(get(peer.objectiveRoute()+"/draft").with(author)).andExpect(status().isForbidden());
            }
            expectedAudit.add(List.of(p.school().toString(),subject(p),"curriculum.objectives.drafted",snapshot));
        }
        var sky=PROFILES.get(1);
        var author=identity(sky);
        var reviewer=identity(REVIEWER,subject(REVIEWER,4));
        String route=sky.objectiveRoute();
        String publish=json.writeValueAsString(Map.of("expectedRevision",1,"snapshotId",snapshots.get(sky)));
        mvc.perform(post(route+"/publish").with(author).contentType(MediaType.APPLICATION_JSON).content(publish))
            .andExpect(status().isConflict());
        mvc.perform(put(route+"/draft").with(reviewer).contentType(MediaType.APPLICATION_JSON)
            .content(json.writeValueAsString(Map.of("expectedRevision",1,"objectives",objectiveSets.get(1)))))
            .andExpect(status().isForbidden());
        mvc.perform(get(route+"/draft").with(reviewer)).andExpect(status().isOk())
            .andExpect(jsonPath("$.canPublish").value(true));
        for(var other:List.of(PROFILES.getFirst(),PROFILES.getLast())){
            mvc.perform(post(other.objectiveRoute()+"/publish").with(reviewer).contentType(MediaType.APPLICATION_JSON).content(publish))
                .andExpect(status().isForbidden());
        }
        mvc.perform(post(route+"/publish").with(reviewer).contentType(MediaType.APPLICATION_JSON).content(publish))
            .andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(2));
        var published=mvc.perform(get(route+"/published").with(author)).andExpect(status().isOk())
            .andExpect(jsonPath("$.snapshotId").value(snapshots.get(sky))).andReturn();
        assertThat(json.readTree(published.getResponse().getContentAsByteArray()).get("objectives"))
            .isEqualTo(json.valueToTree(objectiveSets.get(1)));
        mvc.perform(get(route+"/published").with(reviewer)).andExpect(status().isForbidden());
        mvc.perform(get(route+"/published")).andExpect(status().isUnauthorized());
        expectedAudit.add(List.of(sky.school().toString(),subject(REVIEWER,4),"curriculum.objectives.published",snapshots.get(sky)));
        for(var p:PROFILES){
            if(p!=sky){
                mvc.perform(get(p.objectiveRoute()+"/published").with(identity(p))).andExpect(status().isNotFound());
                mvc.perform(get(route+"/published").with(identity(p))).andExpect(status().isForbidden());
            }
            var publicAfter=mvc.perform(get("/api/v1/public/schools/"+p.slug()))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
            assertThat(publicAfter).isEqualTo(publicBefore.get(p));
        }
        try(var db=owner();var audit=db.prepareStatement("""
            select school_id,actor_subject,action,resource_id from audit_event
            where school_id in (?,?,?) and action like 'curriculum.objectives.%'
            """)){
            for(int i=0;i<PROFILES.size();i++)audit.setObject(i+1,PROFILES.get(i).school());
            var recorded=new ArrayList<List<String>>();
            try(var rows=audit.executeQuery()){
                while(rows.next())recorded.add(List.of(rows.getString("school_id"),rows.getString("actor_subject"),
                    rows.getString("action"),rows.getString("resource_id")));
            }
            assertThat(recorded).containsExactlyInAnyOrderElementsOf(expectedAudit);
        }
    }

    private record FeeSchedule(String currency,List<String> dueDates,long installmentMinor) {}

    private void verifyFeeSchedules()throws Exception{
        var schedules=List.of(
            new FeeSchedule("INR",List.of("2031-01-05","2031-02-05","2031-03-05"),120000),
            new FeeSchedule("GBP",List.of("2031-01-05","2031-04-05","2031-07-05"),37000),
            new FeeSchedule("INR",List.of("2031-01-05"),25000));
        var planIds=new LinkedHashMap<Profile,String>();
        for(int i=0;i<PROFILES.size();i++){
            var profile=PROFILES.get(i);
            var schedule=schedules.get(i);
            var actor=identity(profile);
            var lines=new ArrayList<Map<String,Object>>();
            for(var due:schedule.dueDates())
                lines.add(Map.of("label","Synthetic installment","amountMinor",schedule.installmentMinor(),"dueOn",due));
            var plans=profile.route()+"/fee-plans";
            var result=mvc.perform(post(plans).with(actor).contentType(MediaType.APPLICATION_JSON)
                .content(json.writeValueAsString(Map.of("yearId",profile.year(),"label","Synthetic fee schedule",
                    "currency",schedule.currency(),"lines",lines))))
                .andExpect(status().isCreated()).andReturn();
            planIds.put(profile,json.readTree(result.getResponse().getContentAsByteArray()).path("plan").path("id").asText());
            assertThat(UUID.fromString(planIds.get(profile))).isNotNull();
        }
        for(int i=0;i<PROFILES.size();i++){
            var profile=PROFILES.get(i);
            var schedule=schedules.get(i);
            var actor=identity(profile);
            var plans=profile.route()+"/fee-plans";
            mvc.perform(get(plans).with(actor)).andExpect(status().isOk())
                .andExpect(jsonPath("$.length()").value(1))
                .andExpect(jsonPath("$[0].id").value(planIds.get(profile)));
            var detail=mvc.perform(get(plans+"/"+planIds.get(profile)).with(actor)).andExpect(status().isOk())
                .andExpect(jsonPath("$.plan.yearId").value(profile.year().toString()))
                .andExpect(jsonPath("$.plan.currency").value(schedule.currency()))
                .andExpect(jsonPath("$.plan.currencyMinorDigits").value(2))
                .andExpect(jsonPath("$.lines.length()").value(schedule.dueDates().size()))
                .andExpect(jsonPath("$.totalMinor").value(schedule.installmentMinor()*schedule.dueDates().size()));
            for(int n=0;n<schedule.dueDates().size();n++){
                detail.andExpect(jsonPath("$.lines["+n+"].dueOn").value(schedule.dueDates().get(n)))
                    .andExpect(jsonPath("$.lines["+n+"].amountMinor").value(schedule.installmentMinor()));
            }
            for(var peer:PROFILES){
                if(peer==profile)continue;
                mvc.perform(get(plans+"/"+planIds.get(peer)).with(actor)).andExpect(status().isNotFound());
                mvc.perform(get(peer.route()+"/fee-plans/"+planIds.get(peer)).with(actor)).andExpect(status().isForbidden());
            }
        }
    }

    private void assertModules(Profile p,Map<String,Boolean> expected,int examRevision)throws Exception{
        var result=mvc.perform(get(p.route()+"/modules").with(identity(p)))
            .andExpect(status().isOk()).andReturn();
        JsonNode entries=json.readTree(result.getResponse().getContentAsByteArray());
        for(var entry:expected.entrySet()){
            var matching=entries.findValuesAsText("key");
            assertThat(matching.stream().filter(entry.getKey()::equals).count()).isOne();
            for(var module:entries) if(entry.getKey().equals(module.path("key").asText())){
                assertThat(module.path("enabled").isBoolean()).isTrue();
                assertThat(module.path("enabled").asBoolean()).isEqualTo(entry.getValue());
                assertThat(module.path("revision").asInt()).isEqualTo("exams".equals(entry.getKey())?examRevision:1);
            }
        }
    }

    private void loadSignedFixture()throws Exception{
        String requested=System.getenv("EDUVERSE_QA_PROFILE_SIGNED");
        if(requested!=null&&(!List.of("true","false").contains(requested)||Boolean.parseBoolean(requested)!=signed))
            throw new IllegalStateException("Signed profile request and Spring mode do not match");
        if(!signed){
            if(!tokenFile.isEmpty())throw new IllegalStateException("Bearer profile fixture requires signed mode");
            return;
        }
        if(tokenFile.isBlank())throw new IllegalStateException("Signed profile fixture is absent");
        try(var input=Files.newInputStream(Path.of(tokenFile))){
            bearerFixture=json.readTree(input);
            if(!bearerFixture.isObject()||bearerFixture.size()!=PROFILES.size()+1
                ||java.util.stream.Stream.concat(PROFILES.stream().map(Profile::key),java.util.stream.Stream.of(REVIEWER))
                    .anyMatch(key->!bearerFixture.path(key).isTextual()
                    ||!bearerFixture.path(key).asText().matches("[A-Za-z0-9_-]+\\.[A-Za-z0-9_-]+\\.[A-Za-z0-9_-]+")))
                throw new IllegalStateException("Invalid fixture shape");
        }catch(Exception rejected){
            throw new IllegalStateException("Signed profile fixture is missing or invalid");
        }
    }

    private String subject(Profile profile){
        return signed?subject(profile.key(),profile.n()):profile.actor();
    }

    private String subject(String key,int index){
        return signed?resource(0x80+index).toString():"synthetic-qa-profile-"+key;
    }

    private RequestPostProcessor identity(Profile profile){return identity(profile.key(),subject(profile));}

    private RequestPostProcessor identity(String key,String actor){
        if(!signed)return jwt().jwt(t->t.subject(actor));
        return request->{
            request.addHeader("Authorization","Bearer "+bearerFixture.path(key).asText());
            return request;
        };
    }

    private static Connection owner()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),
            System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private void seed(Connection db,Profile p)throws Exception{
        execute(db,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,?,?,?,?,true)",
            p.school(),p.slug(),p.name(),p.color(),p.timezone(),p.locale());
        execute(db,"insert into school_membership(school_id,subject) values (?,?)",p.school(),subject(p));
        var role=new UUID(0xd15c201000004000L,0x8000000000000050L+p.n());
        execute(db,"insert into school_role(school_id,id,label) values (?,?,'Synthetic profile recorder')",p.school(),role);
        for(var perm:List.of("schools.modules.manage","students.read","fees.manage","fees.read","academics.read","curriculum_objectives.read","curriculum_objectives.draft"))
            execute(db,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",p.school(),role,perm);
        if(p.n()==2)
            for(var perm:List.of("campuses.directory.read","campuses.directory.manage"))
                execute(db,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",p.school(),role,perm);
        execute(db,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",p.school(),subject(p),role);
        execute(db,"insert into student(school_id,id,student_number,display_name) values (?,?,?,?)",
            p.school(),p.learner(),SHARED_LOCAL_NUMBER,p.learnerName());
        execute(db,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,?,date '2031-01-01',date '2031-12-31')",
            p.school(),p.year(),"Synthetic 2031");
        execute(db,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'campuses',?,1)",
            p.school(),p.n()==2);
        execute(db,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'curriculum_objectives',true,1)",
            p.school());
        execute(db,"insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values (?,?,?,'Synthetic term',date '2031-01-01',date '2031-04-30')",
            p.school(),p.year(),p.term());
        execute(db,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','SYNTH')",
            p.school(),p.year(),p.classroom());
        execute(db,"insert into academic_subject(school_id,year_id,id,code,label) values (?,?,?,'OBJECTIVE',?)",
            p.school(),p.year(),p.course(),"Synthetic "+p.key()+" course");
        if(p.n()==2){
            execute(db,"insert into role_permission(school_id,role_id,permission) values (?,?,'curriculum_objectives.publish')",p.school(),role);
            var reviewerRole=resource(0x130);
            execute(db,"insert into school_membership(school_id,subject) values (?,?)",p.school(),subject(REVIEWER,4));
            execute(db,"insert into school_role(school_id,id,label) values (?,?,'Synthetic separate reviewer')",p.school(),reviewerRole);
            for(var perm:List.of("academics.read","curriculum_objectives.publish"))
                execute(db,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",p.school(),reviewerRole,perm);
            execute(db,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",p.school(),subject(REVIEWER,4),reviewerRole);
        }
        for(var module:p.modules().entrySet())
            execute(db,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,?,?,1)",
                p.school(),module.getKey(),module.getValue());
    }
    private static void execute(Connection db,String sql,Object... args)throws Exception{
        try(var statement=db.prepareStatement(sql)){
            for(int i=0;i<args.length;i++)statement.setObject(i+1,args[i]);
            statement.executeUpdate();
        }
    }
}
