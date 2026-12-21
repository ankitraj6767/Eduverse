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
        String route(){return "/api/v1/schools/"+school();}
    }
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
        var river=PROFILES.getFirst();
        var actor=identity(river);
        mvc.perform(put(river.route()+"/modules/exams").with(actor).contentType(MediaType.APPLICATION_JSON)
            .content("{\"enabled\":false,\"expectedRevision\":1}")).andExpect(status().isOk())
            .andExpect(jsonPath("$.key").value("exams")).andExpect(jsonPath("$.revision").value(2))
            .andExpect(jsonPath("$.enabled").value(false));
        assertModules(river,Map.of("transport",true,"hostel",false,"exams",false),2);
        for(var peer:PROFILES.subList(1,3)) assertModules(peer,peer.modules(),1);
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
            if(!bearerFixture.isObject()||bearerFixture.size()!=PROFILES.size()
                ||PROFILES.stream().anyMatch(profile->!bearerFixture.path(profile.key()).isTextual()
                    ||!bearerFixture.path(profile.key()).asText().matches("[A-Za-z0-9_-]+\\.[A-Za-z0-9_-]+\\.[A-Za-z0-9_-]+")))
                throw new IllegalStateException("Invalid fixture shape");
        }catch(Exception rejected){
            throw new IllegalStateException("Signed profile fixture is missing or invalid");
        }
    }

    private String subject(Profile profile){
        return signed?new UUID(0xd15c201000004000L,0x8000000000000080L+profile.n()).toString():profile.actor();
    }

    private RequestPostProcessor identity(Profile profile){
        if(!signed)return jwt().jwt(t->t.subject(subject(profile)));
        return request->{
            request.addHeader("Authorization","Bearer "+bearerFixture.path(profile.key()).asText());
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
        for(var perm:List.of("schools.modules.manage","students.read","fees.manage","fees.read"))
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
