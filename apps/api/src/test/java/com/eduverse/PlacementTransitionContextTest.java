package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.DriverManager;
import java.time.LocalDate;
import java.time.LocalTime;
import java.time.ZoneId;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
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
@Import(PlacementTransitionContextTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class PlacementTransitionContextTest {
    private static final UUID HOME=id(1),OFF=id(2),FOREIGN=id(3),INACTIVE=id(4),UNMEMBERED=id(5),
        CLOSED=id(10),START=id(11),END=id(12),FUTURE=id(13),TIED=id(14),
        CLOSED_CLASS=id(20),START_CLASS=id(21),END_CLASS=id(22),FUTURE_CLASS=id(23),WRONG_CLASS=id(24),TIED_CLASS=id(25),
        DIRECT=id(30),PROMOTED=id(31),BOUNDARY=id(32),SIBLING=id(33),UNPLACED=id(34),
        HISTORY=id(35),TIED_LEARNER=id(36),INVOICE=id(40),PLAN=id(41);
    private static final String REVIEW="synthetic-v115-review", ACADEMIC="synthetic-v115-academic",
        NO_ACADEMIC="synthetic-v115-no-academic", NO_LEARNER="synthetic-v115-no-learner",
        FAMILY="synthetic-v115-family", LEARNER="synthetic-v115-learner", DISABLED="synthetic-v115-disabled";
    private static final String MODULE="placement_lifecycle", PREVIEW=MODULE+".preview";
    private LocalDate schoolToday;
    private String timezone;
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic identities");};}
    }

    @BeforeAll
    void seed()throws Exception{
        // Stay well away from the school date rollover regardless of the runner's UTC clock.
        var atKiritimati=LocalTime.now(ZoneId.of("Pacific/Kiritimati"));
        timezone=atKiritimati.isAfter(LocalTime.of(23,50))||atKiritimati.isBefore(LocalTime.of(0,10))
            ?"Pacific/Pago_Pago":"Pacific/Kiritimati";
        for(var school:List.of(HOME,OFF,FOREIGN,INACTIVE,UNMEMBERED)){
            execute("insert into school(id,slug,display_name,brand_color,timezone,locale,active) values('%s','transition-%s','Synthetic Test School','#123456','%s','en-IN',%s)"
                .formatted(school,school.toString().substring(31),timezone,!school.equals(INACTIVE)));
        }
        schoolToday=LocalDate.parse(scalar("select (clock_timestamp() at time zone timezone)::date::text from school where id='"+HOME+"'"));
        for(var school:List.of(HOME,OFF,FOREIGN,INACTIVE,UNMEMBERED)){
            if(!school.equals(OFF)) setting(school,MODULE);
            year(school,CLOSED,CLOSED_CLASS,"old",schoolToday.minusDays(75),schoolToday.minusDays(1));
            year(school,END,END_CLASS,"ends",schoolToday.minusDays(30),schoolToday);
            year(school,START,START_CLASS,"starts",schoolToday,schoolToday.plusDays(40));
            year(school,FUTURE,FUTURE_CLASS,"future",schoolToday.plusDays(1),schoolToday.plusDays(55));
            for(var learner:List.of(DIRECT,PROMOTED,BOUNDARY,SIBLING,UNPLACED,HISTORY,TIED_LEARNER)){
                execute("insert into student(school_id,id,student_number,display_name) values('%s','%s','V115-%s','Synthetic Test Learner')"
                    .formatted(school,learner,learner.toString().substring(31)));
            }
            // Same globally shaped IDs can independently exist in both tenants.
            place(school,school.equals(FOREIGN)?START:CLOSED,school.equals(FOREIGN)?START_CLASS:CLOSED_CLASS,DIRECT);
            if(!school.equals(UNMEMBERED)){
                grant(school,REVIEW,50,PREVIEW,"students.read");
                addRole(school,REVIEW,57,"academics.manage","students.read");
            }
        }
        execute("insert into academic_class(school_id,year_id,id,label,section) values('%s','%s','%s','Synthetic Alternate Class','B')"
            .formatted(HOME,CLOSED,WRONG_CLASS));
        // Create the tied year after promotion-target candidates. Its start equals START exactly.
        year(HOME,TIED,TIED_CLASS,"same-start",schoolToday,schoolToday.plusDays(10));
        place(HOME,CLOSED,CLOSED_CLASS,PROMOTED);
        place(HOME,CLOSED,CLOSED_CLASS,HISTORY);
        place(HOME,START,START_CLASS,BOUNDARY);
        place(HOME,END,END_CLASS,BOUNDARY);
        place(HOME,CLOSED,CLOSED_CLASS,SIBLING);
        place(HOME,FUTURE,FUTURE_CLASS,SIBLING);
        place(HOME,START,START_CLASS,TIED_LEARNER);
        place(HOME,TIED,TIED_CLASS,TIED_LEARNER);
        setting(HOME,"placement_provenance");
        grant(HOME,ACADEMIC,51,"academics.read","academics.manage","students.read","placement_provenance.read");
        grant(HOME,NO_ACADEMIC,52,PREVIEW,"academics.read","students.read");
        grant(HOME,NO_LEARNER,53,PREVIEW,"academics.manage");
        grant(HOME,FAMILY,54);
        grant(HOME,LEARNER,55);
        grant(HOME,DISABLED,56,PREVIEW,"academics.manage","students.read");
        execute("update school_membership set active=false where school_id='%s' and subject='%s'".formatted(HOME,DISABLED));
        execute("insert into guardian_relationship(school_id,student_id,subject,verified_at) values('%s','%s','%s',now())"
            .formatted(HOME,HISTORY,FAMILY));
        execute("insert into student_account(school_id,student_id,subject) values('%s','%s','%s')".formatted(HOME,HISTORY,LEARNER));
        execute("""
            insert into class_attendance(school_id,year_id,class_id,student_id,session_date,status,revision)
            values('%s','%s','%s','%s','%s','PRESENT',1)
            """.formatted(HOME,CLOSED,CLOSED_CLASS,HISTORY,schoolToday.minusDays(5)));
        execute("insert into fee_plan(school_id,id,year_id,label,currency,published,revision) values('%s','%s','%s','Synthetic fee history','INR',true,1)"
            .formatted(HOME,PLAN,CLOSED));
        execute("""
            insert into fee_invoice(school_id,id,plan_id,student_id,reference,currency,state,revision,created_at,issued_at)
            values('%s','%s','%s','%s','SYNTHETIC-V115-INVOICE','INR','ISSUED',1,now()-interval '3 days',now()-interval '2 days')
            """.formatted(HOME,INVOICE,PLAN,HISTORY));
        execute("insert into fee_invoice_line(school_id,invoice_id,position,label,amount_minor,due_on) values('%s','%s',1,'Synthetic Fee Line',500,'%s')"
            .formatted(HOME,INVOICE,schoolToday.minusDays(7)));
    }

    @Test
    void requiresEnabledExactSchoolAndAllIndependentEffectivePermissionsBeforeDisclosingExistence()throws Exception{
        mvc.perform(get(path(HOME,CLOSED,CLOSED_CLASS,HISTORY))).andExpect(status().isUnauthorized());
        read(HOME,CLOSED,CLOSED_CLASS,HISTORY,REVIEW).andExpect(status().isOk());
        for(var actor:List.of(ACADEMIC,NO_ACADEMIC,NO_LEARNER,FAMILY,LEARNER,DISABLED)){
            denied(read(HOME,CLOSED,CLOSED_CLASS,HISTORY,actor));
            denied(read(HOME,CLOSED,CLOSED_CLASS,UNPLACED,actor));
        }
        denied(read(OFF,CLOSED,CLOSED_CLASS,DIRECT,REVIEW));
        denied(read(OFF,CLOSED,CLOSED_CLASS,UNPLACED,REVIEW));
        denied(read(INACTIVE,CLOSED,CLOSED_CLASS,DIRECT,REVIEW));
        denied(read(UNMEMBERED,CLOSED,CLOSED_CLASS,DIRECT,REVIEW));
        denied(read(id(99),CLOSED,CLOSED_CLASS,DIRECT,REVIEW));
        read(HOME,CLOSED,WRONG_CLASS,DIRECT,REVIEW).andExpect(status().isNotFound());
        read(HOME,START,CLOSED_CLASS,DIRECT,REVIEW).andExpect(status().isNotFound());
        read(HOME,CLOSED,CLOSED_CLASS,UNPLACED,REVIEW).andExpect(status().isNotFound());
        read(FOREIGN,CLOSED,CLOSED_CLASS,DIRECT,REVIEW).andExpect(status().isNotFound());
        exact(read(FOREIGN,START,START_CLASS,DIRECT,REVIEW),true,false,false,false);
        assertThat(auditCount(OFF)).isZero();
        assertThat(auditCount(FOREIGN)).isZero();
    }

    @Test
    void inclusiveSchoolLocalConfiguredWindowsAreFactsAndNeverIncludeSiblingOrTiedLaterAssumptions()throws Exception{
        long before=auditCount(HOME);
        exact(read(HOME,START,START_CLASS,BOUNDARY,REVIEW),true,false,true,false);
        exact(read(HOME,END,END_CLASS,BOUNDARY,REVIEW),true,false,true,true);
        exact(read(HOME,START,START_CLASS,TIED_LEARNER,REVIEW),true,false,true,false);
        exact(read(HOME,FUTURE,FUTURE_CLASS,SIBLING,REVIEW),false,false,false,false);
        exact(read(HOME,CLOSED,CLOSED_CLASS,SIBLING,REVIEW),false,false,false,true);
        exact(read(HOME,CLOSED,CLOSED_CLASS,HISTORY,REVIEW),false,false,false,false);
        assertThat(auditCount(HOME)).isEqualTo(before);
    }

    @Test
    void directLaterAssignmentAndExactActualPromotionRemainDistinct()throws Exception{
        var directPath=base(HOME)+"/academic-years/"+START+"/students/"+DIRECT+"/placement";
        act(put(directPath).contentType(MediaType.APPLICATION_JSON).content("{\"classId\":\""+START_CLASS+"\"}"),ACADEMIC)
            .andExpect(status().isOk());
        var promotePath=base(HOME)+"/academic-years/"+CLOSED+"/students/"+PROMOTED+"/promotion";
        act(put(promotePath).contentType(MediaType.APPLICATION_JSON)
            .content("{\"targetYearId\":\""+START+"\",\"targetClassId\":\""+START_CLASS+"\"}"),ACADEMIC).andExpect(status().isOk());
        long before=auditCount(HOME);
        exact(read(HOME,CLOSED,CLOSED_CLASS,DIRECT,REVIEW),false,false,true,true);
        exact(read(HOME,CLOSED,CLOSED_CLASS,PROMOTED,REVIEW),false,true,true,true);
        exact(read(HOME,START,START_CLASS,PROMOTED,REVIEW),true,false,false,false);
        assertThat(auditCount(HOME)).isEqualTo(before);
    }

    @Test
    void exactObservationCannotChangeStoredHistoryOrExistingFamilyAndOwnHistoricalReads()throws Exception{
        var historical=schoolToday.minusDays(5);
        String own=base(HOME)+"/my-attendance?from="+historical+"&to="+historical;
        String guardian=base(HOME)+"/my-attendance/children/"+HISTORY+"?from="+historical+"&to="+historical;
        String invoice=base(HOME)+"/my-fee-invoices/"+INVOICE;
        String placements=base(HOME)+"/students/"+HISTORY+"/placements";
        String provenance=base(HOME)+"/academic-years/"+CLOSED+"/classes/"+CLOSED_CLASS+"/students/"+HISTORY+"/placement-provenance";
        var ownBefore=ok(own,LEARNER); var guardianBefore=ok(guardian,FAMILY); var invoiceBefore=ok(invoice,FAMILY);
        var placementsBefore=ok(placements,ACADEMIC); var provenanceBefore=ok(provenance,ACADEMIC);
        assertThat(ownBefore.get(0).get("status").asText()).isEqualTo("PRESENT");
        assertThat(guardianBefore).isEqualTo(ownBefore);
        assertThat(invoiceBefore.get("invoice").get("totalMinor").asLong()).isEqualTo(500);
        assertThat(placementsBefore.size()).isEqualTo(1);
        assertThat(provenanceBefore.get("outgoingPromotionRecordedAt").isNull()).isTrue();
        var before=history();
        exact(read(HOME,CLOSED,CLOSED_CLASS,HISTORY,REVIEW),false,false,false,false);
        exact(read(HOME,CLOSED,CLOSED_CLASS,HISTORY,REVIEW),false,false,false,false);
        denied(read(HOME,CLOSED,CLOSED_CLASS,HISTORY,FAMILY));
        assertThat(ok(own,LEARNER)).isEqualTo(ownBefore);
        assertThat(ok(guardian,FAMILY)).isEqualTo(guardianBefore);
        assertThat(ok(invoice,FAMILY)).isEqualTo(invoiceBefore);
        assertThat(ok(placements,ACADEMIC)).isEqualTo(placementsBefore);
        assertThat(ok(provenance,ACADEMIC)).isEqualTo(provenanceBefore);
        assertThat(history()).isEqualTo(before);
    }

    private void denied(ResultActions read)throws Exception{
        assertThat(read.andExpect(status().isForbidden()).andReturn().getResponse().getContentAsString())
            .doesNotContain("schoolToday","hasExactOutgoingPromotion");
    }
    private void exact(ResultActions request,boolean inYear,boolean promotion,boolean overlaps,boolean later)throws Exception{
        var data=body(request.andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store")));
        var keys=new ArrayList<String>();
        data.fieldNames().forEachRemaining(keys::add);
        assertThat(keys).containsExactlyInAnyOrder("schoolToday","timezone","sourceYearContainsSchoolToday","hasExactOutgoingPromotion",
            "otherPlacementYearIncludesSchoolToday","hasLaterDatedPlacementYear");
        assertThat(data.get("schoolToday").asText()).isEqualTo(schoolToday.toString());
        assertThat(data.get("timezone").asText()).isEqualTo(timezone);
        assertThat(data.get("sourceYearContainsSchoolToday")).isEqualTo(json.getNodeFactory().booleanNode(inYear));
        assertThat(data.get("hasExactOutgoingPromotion")).isEqualTo(json.getNodeFactory().booleanNode(promotion));
        assertThat(data.get("otherPlacementYearIncludesSchoolToday")).isEqualTo(json.getNodeFactory().booleanNode(overlaps));
        assertThat(data.get("hasLaterDatedPlacementYear")).isEqualTo(json.getNodeFactory().booleanNode(later));
    }
    private ResultActions read(UUID school,UUID year,UUID cls,UUID student,String actor)throws Exception{
        return act(get(path(school,year,cls,student)),actor);
    }
    private static String path(UUID school,UUID year,UUID cls,UUID student){
        return base(school)+"/academic-years/"+year+"/classes/"+cls+"/students/"+student+"/placement-transition-context";
    }
    private static String base(UUID school){return "/api/v1/schools/"+school;}
    private ResultActions act(MockHttpServletRequestBuilder request,String actor)throws Exception{
        return mvc.perform(request.with(jwt().jwt(j->j.subject(actor))));
    }
    private JsonNode body(ResultActions response)throws Exception{return json.readTree(response.andReturn().getResponse().getContentAsString());}
    private JsonNode ok(String path,String actor)throws Exception{return body(act(get(path),actor).andExpect(status().isOk()));}
    private static UUID id(int tail){return UUID.fromString("aa150000-0000-0000-0000-%012x".formatted(tail));}
    private static long auditCount(UUID school)throws Exception{return Long.parseLong(scalar("select count(*)::text from audit_event where school_id='"+school+"'"));}
    private static String history()throws Exception{
        // Includes immutable source placement and links together with existing authorized history,
        // and the exact school's full audit image (not just an HTTP success).
        return scalar("""
            select jsonb_build_array(
                (select jsonb_agg(to_jsonb(t) order by year_id,student_id) from student_placement t where school_id='%1$s'),
                (select jsonb_agg(to_jsonb(t) order by year_id,session_date,student_id) from class_attendance t where school_id='%1$s'),
                (select jsonb_agg(to_jsonb(t) order by source_year_id,student_id) from student_promotion t where school_id='%1$s'),
                (select jsonb_agg(to_jsonb(t) order by student_id,subject) from guardian_relationship t where school_id='%1$s'),
                (select jsonb_agg(to_jsonb(t) order by student_id,subject) from student_account t where school_id='%1$s'),
                (select jsonb_agg(to_jsonb(t) order by subject) from school_membership t where school_id='%1$s'),
                (select jsonb_agg(to_jsonb(t) order by id) from fee_invoice t where school_id='%1$s'),
                (select jsonb_agg(to_jsonb(t) order by invoice_id,position) from fee_invoice_line t where school_id='%1$s'),
                (select jsonb_agg(to_jsonb(t) order by id) from audit_event t where school_id='%1$s')
            )::text
            """.formatted(HOME));
    }
    private static void setting(UUID school,String module)throws Exception{
        execute("insert into school_module_setting(school_id,module_key,enabled,revision) values('%s','%s',true,1)".formatted(school,module));
    }
    private static void year(UUID school,UUID year,UUID cls,String label,LocalDate from,LocalDate to)throws Exception{
        execute("insert into academic_year(school_id,id,label,starts_on,ends_on) values('%s','%s','Synthetic %s','%s','%s')"
            .formatted(school,year,label,from,to));
        execute("insert into academic_class(school_id,year_id,id,label,section) values('%s','%s','%s','Synthetic Context Class','A')"
            .formatted(school,year,cls));
    }
    private static void place(UUID school,UUID year,UUID cls,UUID learner)throws Exception{
        execute("insert into student_placement(school_id,year_id,class_id,student_id) values('%s','%s','%s','%s')"
            .formatted(school,year,cls,learner));
    }
    private static void grant(UUID school,String actor,int roleNo,String... permissions)throws Exception{
        execute("insert into school_membership(school_id,subject) values('%s','%s')".formatted(school,actor));
        addRole(school,actor,roleNo,permissions);
    }
    private static void addRole(UUID school,String actor,int roleNo,String... permissions)throws Exception{
        var role=id(roleNo);
        execute("insert into school_role(school_id,id,label) values('%s','%s','Synthetic V115 Role %s')".formatted(school,role,roleNo));
        execute("insert into membership_role(school_id,subject,role_id) values('%s','%s','%s')".formatted(school,actor,role));
        for(var permission:permissions)execute("insert into role_permission(school_id,role_id,permission) values('%s','%s','%s')"
            .formatted(school,role,permission));
    }
    private static String scalar(String sql)throws Exception{
        try(var c=db();var s=c.createStatement();var r=s.executeQuery(sql)){r.next();return r.getString(1);}
    }
    private static void execute(String sql)throws Exception{try(var c=db();var s=c.createStatement()){s.execute(sql);}}
    private static java.sql.Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
}
