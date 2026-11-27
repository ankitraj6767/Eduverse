package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.DriverManager;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.time.ZoneId;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import org.flywaydb.core.Flyway;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.TestInstance;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.autoconfigure.flyway.FlywayMigrationStrategy;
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
@Import(PlacementProvenanceTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class PlacementProvenanceTest {
    private static final UUID CEDAR=id(1),OFF=id(2),WAIT=id(3),FOREIGN=id(4),LEGACY=id(5),SOURCE=id(10),NEXT=id(11),CLASS=id(12),
        OTHER_CLASS=id(13),TARGET=id(14),DIRECT=id(15),PROMOTED=id(16),UNPLACED=id(17);
    private static final String REVIEW="provenance-synthetic-review", MANAGER="provenance-synthetic-manager",
        NO_ACADEMIC="provenance-synthetic-no-academic", NO_STUDENTS="provenance-synthetic-no-students", MEMBER="provenance-synthetic-member";
    private static final OffsetDateTime SOURCE_STAMP=OffsetDateTime.parse("2025-11-26T10:15:30Z");
    private static final boolean PROVE_PRE_V86="true".equals(System.getenv("EDU_PROVE_PRE_V86"));
    private static boolean legacyWrittenBeforeV86;
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic identities");};}
        @Bean FlywayMigrationStrategy migrateWithLegacyControl(){
            return flyway->{
                if(PROVE_PRE_V86){
                    Flyway.configure().configuration(flyway.getConfiguration()).target("83").load().migrate();
                    try{
                        if(scalar("select count(*) from flyway_schema_history where version='86' and success")!=0)
                            throw new AssertionError("Isolated legacy control must predate V86");
                        seedLegacyPlacement();
                        legacyWrittenBeforeV86=true;
                    }catch(Exception failure){throw new IllegalStateException("Could not provision synthetic pre-V86 fixture",failure);}
                }
                flyway.migrate();
            };
        }
    }

    @BeforeAll
    void seed()throws Exception{
        for(var school:List.of(CEDAR,OFF,WAIT,FOREIGN)){
            execute("insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values('%s','provenance-%s','Synthetic school','#123456','%s','en-IN',false)"
                .formatted(school,school.toString().substring(32),school.equals(CEDAR)?"Pacific/Kiritimati":"Asia/Kolkata"));
            LocalDate today=today(school);
            execute("""
                insert into academic_year(school_id,id,label,starts_on,ends_on) values
                ('%s','%s','Synthetic source year','%s','%s'),('%s','%s','Synthetic later year','%s','%s')
                """.formatted(school,SOURCE,today.minusDays(120),today.minusDays(30),school,NEXT,today.minusDays(29),today.plusDays(280)));
            execute("""
                insert into academic_class(school_id,year_id,id,label,section) values
                ('%s','%s','%s','Synthetic source class','A'),('%s','%s','%s','Synthetic other class','B'),
                ('%s','%s','%s','Synthetic target class','A')
                """.formatted(school,SOURCE,CLASS,school,SOURCE,OTHER_CLASS,school,NEXT,TARGET));
            for(var learner:List.of(DIRECT,PROMOTED,UNPLACED)){
                execute("insert into student(school_id,id,student_number,display_name) values('%s','%s','SYN-%s','Synthetic named learner')"
                    .formatted(school,learner,learner.toString().substring(32)));
                if(!school.equals(FOREIGN)&&!learner.equals(UNPLACED))execute("""
                    insert into student_placement(school_id,year_id,class_id,student_id,placed_at)
                    values('%s','%s','%s','%s','%s')
                    """.formatted(school,SOURCE,CLASS,learner,SOURCE_STAMP));
            }
            if(!school.equals(OFF))execute("""
                insert into school_module_setting(school_id,module_key,enabled,revision) values('%s','placement_provenance',true,1)
                """.formatted(school));
            grant(school,REVIEW,31,"placement_provenance.read","academics.manage","students.read");
            grant(school,MANAGER,32,"academics.manage","students.read");
            grant(school,NO_ACADEMIC,33,"placement_provenance.read","academics.read","students.read");
            grant(school,NO_STUDENTS,34,"placement_provenance.read","academics.manage");
            grant(school,MEMBER,35);
        }
        if(!PROVE_PRE_V86)seedLegacyPlacement();
        execute("insert into school_module_setting(school_id,module_key,enabled,revision) values('%s','placement_provenance',true,1)"
            .formatted(LEGACY));
        grant(LEGACY,REVIEW,31,"placement_provenance.read","academics.manage","students.read");
    }

    @Test
    void genuinelyLegacyPlacementKeepsOnlyItsStoredRecordedTimeAfterModuleMigration()throws Exception{
        if(PROVE_PRE_V86)assertThat(legacyWrittenBeforeV86).isTrue();
        var stored=body(read(LEGACY,SOURCE,CLASS,DIRECT,REVIEW).andExpect(status().isOk()));
        assertThat(OffsetDateTime.parse(stored.get("placementRecordedAt").asText()).toInstant()).isEqualTo(SOURCE_STAMP.toInstant());
        assertThat(stored.get("academicYearStartsOn").asText()).isEqualTo("2025-06-01");
        assertThat(stored.get("academicYearEndsOn").asText()).isEqualTo("2025-12-31");
        assertThat(stored.get("outgoingPromotionRecordedAt").isNull()).isTrue();
        assertThat(stored.toString()).doesNotContain("effective","withdraw","origin","status");
        assertThat(audits(LEGACY)).isZero();
    }

    @Test
    void remainsExactReadOnlyStaffEvidenceWithNoNamesTargetsOrStatus()throws Exception{
        var date=today(CEDAR);
        var response=body(read(CEDAR,SOURCE,CLASS,DIRECT,REVIEW).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")));
        assertThat(fields(response)).containsExactlyInAnyOrder("schoolToday","timezone","academicYearStartsOn","academicYearEndsOn",
            "placementRecordedAt","outgoingPromotionRecordedAt");
        assertThat(response.get("schoolToday").asText()).isEqualTo(date.toString());
        assertThat(response.get("timezone").asText()).isEqualTo("Pacific/Kiritimati");
        assertThat(response.get("academicYearStartsOn").asText()).isEqualTo(date.minusDays(120).toString());
        assertThat(response.get("academicYearEndsOn").asText()).isEqualTo(date.minusDays(30).toString());
        assertThat(OffsetDateTime.parse(response.get("placementRecordedAt").asText()).toInstant()).isEqualTo(SOURCE_STAMP.toInstant());
        assertThat(response.get("outgoingPromotionRecordedAt").isNull()).isTrue();
        assertThat(response.toString()).doesNotContain(DIRECT.toString(),TARGET.toString(),"Synthetic named learner","enrollmentStatus","withdrawn");
        for(var actor:List.of(MANAGER,NO_ACADEMIC,NO_STUDENTS,MEMBER))
            read(CEDAR,SOURCE,CLASS,DIRECT,actor).andExpect(status().isForbidden());
        read(OFF,SOURCE,CLASS,DIRECT,REVIEW).andExpect(status().isForbidden());
        read(FOREIGN,SOURCE,CLASS,DIRECT,REVIEW).andExpect(status().isNotFound());
        read(CEDAR,SOURCE,OTHER_CLASS,DIRECT,REVIEW).andExpect(status().isNotFound());
        read(CEDAR,NEXT,CLASS,DIRECT,REVIEW).andExpect(status().isNotFound());
        read(CEDAR,SOURCE,CLASS,UNPLACED,REVIEW).andExpect(status().isNotFound());
        assertThat(audits(FOREIGN)).isZero();
    }

    @Test
    void exactObservedV24PromotionDiffersFromActualManuallyAddedLaterPlacement()throws Exception{
        var manual=base(CEDAR)+"/academic-years/"+NEXT+"/students/"+DIRECT+"/placement";
        act(put(manual).contentType(MediaType.APPLICATION_JSON).content("{\"classId\":\""+TARGET+"\"}"),MANAGER)
            .andExpect(status().isOk());
        read(CEDAR,NEXT,TARGET,DIRECT,REVIEW).andExpect(status().isOk());
        read(CEDAR,SOURCE,CLASS,DIRECT,REVIEW).andExpect(status().isOk())
            .andExpect(jsonPath("$.outgoingPromotionRecordedAt").value(org.hamcrest.Matchers.nullValue()));
        read(CEDAR,SOURCE,CLASS,PROMOTED,REVIEW).andExpect(status().isOk())
            .andExpect(jsonPath("$.outgoingPromotionRecordedAt").value(org.hamcrest.Matchers.nullValue()));
        var recorded=body(act(put(base(CEDAR)+"/academic-years/"+SOURCE+"/students/"+PROMOTED+"/promotion")
            .contentType(MediaType.APPLICATION_JSON).content("{\"targetYearId\":\""+NEXT+"\",\"targetClassId\":\""+TARGET+"\"}"),MANAGER)
            .andExpect(status().isOk()));
        long before=audits(CEDAR);
        var provenance=body(read(CEDAR,SOURCE,CLASS,PROMOTED,REVIEW).andExpect(status().isOk()));
        var promotedAt=OffsetDateTime.parse(provenance.get("outgoingPromotionRecordedAt").asText());
        assertThat(promotedAt.toInstant()).isEqualTo(OffsetDateTime.parse(recorded.get("promotedAt").asText()).toInstant());
        var recordedSchoolDate=promotedAt.atZoneSameInstant(ZoneId.of(provenance.get("timezone").asText())).toLocalDate();
        assertThat(recordedSchoolDate).isEqualTo(today(CEDAR));
        assertThat(recordedSchoolDate).isAfter(LocalDate.parse(provenance.get("academicYearEndsOn").asText()));
        assertThat(provenance.toString()).doesNotContain("effective", "withdraw");
        assertThat(OffsetDateTime.parse(provenance.get("placementRecordedAt").asText()).toInstant()).isEqualTo(SOURCE_STAMP.toInstant());
        assertThat(provenance.toString()).doesNotContain(NEXT.toString(),TARGET.toString());
        read(CEDAR,NEXT,TARGET,PROMOTED,REVIEW).andExpect(status().isOk())
            .andExpect(jsonPath("$.outgoingPromotionRecordedAt").value(org.hamcrest.Matchers.nullValue()));
        assertThat(audits(CEDAR)).isEqualTo(before);
    }

    @Test
    void rechecksGrantAfterActualProvenanceStatementWaitBeforeDisclosingStoredDates()throws Exception{
        try(var worker=Executors.newSingleThreadExecutor();var blocker=db()){
            blocker.setAutoCommit(false);
            try(var stmt=blocker.createStatement()){stmt.execute("lock table student_promotion in access exclusive mode");}
            var pending=worker.submit(()->read(WAIT,SOURCE,CLASS,DIRECT,REVIEW).andReturn().getResponse());
            try{
                var end=System.nanoTime()+TimeUnit.SECONDS.toNanos(7);
                boolean waiting=false;
                while(System.nanoTime()<end&&!waiting){
                    waiting=scalar("""
                        select count(*) from pg_stat_activity where datname=current_database() and usename='edu_app'
                          and wait_event_type='Lock' and wait_event='relation' and query ilike '%tick as materialized%'
                        """)>0;
                    if(!waiting)Thread.sleep(15);
                }
                assertThat(waiting).isTrue();
                execute("delete from role_permission where school_id='%s' and role_id='%s' and permission='placement_provenance.read'"
                    .formatted(WAIT,id(31)));
            }finally{blocker.commit();}
            var response=pending.get(10,TimeUnit.SECONDS);
            assertThat(response.getStatus()).isEqualTo(403);
            assertThat(response.getContentAsString()).doesNotContain("placementRecordedAt",SOURCE_STAMP.toString());
        }
        assertThat(audits(WAIT)).isZero();
    }

    private ResultActions read(UUID school,UUID year,UUID cls,UUID student,String actor)throws Exception{
        return act(get(base(school)+"/academic-years/"+year+"/classes/"+cls+"/students/"+student+"/placement-provenance"),actor);
    }
    private ResultActions act(MockHttpServletRequestBuilder request,String actor)throws Exception{
        return mvc.perform(request.with(jwt().jwt(j->j.subject(actor))));
    }
    private JsonNode body(ResultActions actions)throws Exception{return json.readTree(actions.andReturn().getResponse().getContentAsString());}
    private static List<String> fields(JsonNode node){
        var fields=new java.util.ArrayList<String>();node.fieldNames().forEachRemaining(fields::add);return fields;
    }
    private static String base(UUID school){return "/api/v1/schools/"+school;}
    private static UUID id(int tail){return UUID.fromString("aa860000-0000-0000-0000-%012x".formatted(tail));}
    private static LocalDate today(UUID school)throws Exception{
        try(var c=db();var s=c.createStatement();var r=s.executeQuery("select (clock_timestamp() at time zone timezone)::date from school where id='"+school+"'")){
            if(!r.next())throw new AssertionError("Missing synthetic school");return r.getObject(1,LocalDate.class);
        }
    }
    private static void seedLegacyPlacement()throws Exception{
        execute("insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values('%s','synthetic-v6-old-placement','Synthetic school','#123456','Asia/Kolkata','en-IN',false)"
            .formatted(LEGACY));
        execute("insert into academic_year(school_id,id,label,starts_on,ends_on) values('%s','%s','Synthetic legacy year','2025-06-01','2025-12-31')"
            .formatted(LEGACY,SOURCE));
        execute("insert into academic_class(school_id,year_id,id,label,section) values('%s','%s','%s','Synthetic legacy class','A')"
            .formatted(LEGACY,SOURCE,CLASS));
        execute("insert into student(school_id,id,student_number,display_name) values('%s','%s','SYN-LEGACY','Synthetic named learner')"
            .formatted(LEGACY,DIRECT));
        // Use the same insertion-only runtime privileges available to V6, not a workaround for later RLS.
        try(var runtime=DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_DB_USER"),System.getenv("EDU_DB_PASSWORD"))){
            runtime.setAutoCommit(false);
            try(var scope=runtime.prepareStatement("select set_config('eduverse.school_id',?,true)")){
                scope.setString(1,LEGACY.toString());scope.executeQuery().close();
            }
            try(var stmt=runtime.prepareStatement("""
                insert into student_placement(school_id,year_id,class_id,student_id,placed_at) values(?,?,?,?,?)
                """)){
                stmt.setObject(1,LEGACY);stmt.setObject(2,SOURCE);stmt.setObject(3,CLASS);
                stmt.setObject(4,DIRECT);stmt.setObject(5,SOURCE_STAMP);stmt.executeUpdate();
            }
            runtime.commit();
        }
    }

    private static long audits(UUID school)throws Exception{return scalar("select count(*) from audit_event where school_id='"+school+"'");}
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
        execute("insert into school_role(school_id,id,label) values('%s','%s','Synthetic provenance %s')".formatted(school,role,roleNo));
        execute("insert into membership_role values('%s','%s','%s')".formatted(school,actor,role));
        for(String permission:permissions)execute("insert into role_permission values('%s','%s','%s')".formatted(school,role,permission));
    }
}
