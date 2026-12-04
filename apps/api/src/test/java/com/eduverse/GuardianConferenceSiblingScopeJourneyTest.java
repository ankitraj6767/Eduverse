package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.DriverManager;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.time.ZoneOffset;
import java.util.List;
import java.util.UUID;
import org.junit.jupiter.api.Test;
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
@Import(GuardianConferenceSiblingScopeJourneyTest.SyntheticJwt.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class GuardianConferenceSiblingScopeJourneyTest {
    private static final UUID SCHOOL=id(1), YEAR=id(2), FIRST_CLASS=id(3), SECOND_CLASS=id(4),
        FIRST_CHILD=id(5), SECOND_CHILD=id(6), ROLE=id(7);
    private static final String TEACHER="synthetic-conference-sibling-teacher",
        GUARDIAN="synthetic-conference-sibling-guardian", API="/api/v1/schools/"+SCHOOL;
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic injected principal only");};}
    }

    @Test
    void sameGuardianStillUsesTheExactLinkedChildForEachReservation()throws Exception{
        seed();
        LocalDate tomorrow=LocalDate.now(ZoneOffset.UTC).plusDays(1);
        UUID first=plan(FIRST_CLASS,tomorrow.atTime(9,0).atOffset(ZoneOffset.UTC));
        UUID second=plan(SECOND_CLASS,tomorrow.atTime(11,0).atOffset(ZoneOffset.UTC));
        String one=child(FIRST_CHILD), two=child(SECOND_CHILD);
        slot(one,first,"09:00");
        slot(two,second,"11:00");
        call(post(two+"/slots/"+first+"/reservation"),GUARDIAN,null).andExpect(status().isNotFound());
        call(post(one+"/slots/"+second+"/reservation"),GUARDIAN,null).andExpect(status().isNotFound());

        UUID firstBooking=book(one,first);
        call(get(two+"/reservations"),GUARDIAN,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        UUID secondBooking=book(two,second);
        assertThat(secondBooking).isNotEqualTo(firstBooking);
        call(put(two+"/reservations/"+firstBooking+"/cancel"),GUARDIAN,null).andExpect(status().isNotFound());
        call(put(one+"/reservations/"+secondBooking+"/cancel"),GUARDIAN,null).andExpect(status().isNotFound());
        reservation(one,firstBooking,"09:00");
        reservation(two,secondBooking,"11:00");

        // Explicit relationship removal in an isolated synthetic DB; no new custody/grant is invented.
        try(var c=db();var revoke=c.prepareStatement("""
            update guardian_relationship set revoked_at=clock_timestamp()
            where school_id=? and student_id=? and subject=? and revoked_at is null
            """)){
            revoke.setObject(1,SCHOOL);revoke.setObject(2,FIRST_CHILD);revoke.setString(3,GUARDIAN);
            assertThat(revoke.executeUpdate()).isOne();
        }
        call(get(one+"/slots"),GUARDIAN,null).andExpect(status().isNotFound());
        call(get(one+"/reservations"),GUARDIAN,null).andExpect(status().isNotFound());
        call(put(one+"/reservations/"+firstBooking+"/cancel"),GUARDIAN,null).andExpect(status().isNotFound());
        reservation(two,secondBooking,"11:00");
        assertThat(recordedFacts(first,second,firstBooking,secondBooking)).containsExactly(1L,1L,2L,0L);
    }

    private UUID plan(UUID cls,OffsetDateTime start)throws Exception{
        String input="""
            {"label":"Synthetic term conference","facilitatorLabel":"Synthetic teacher",
             "startsAt":"%s","endsAt":"%s"}
            """.formatted(start,start.plusMinutes(20));
        return identifier(call(post(API+"/academic-years/"+YEAR+"/classes/"+cls+"/conference-slots"),TEACHER,input)
            .andExpect(status().isCreated()));
    }

    private UUID book(String child,UUID slot)throws Exception{
        return identifier(call(post(child+"/slots/"+slot+"/reservation"),GUARDIAN,null)
            .andExpect(status().isCreated()).andExpect(jsonPath("$.active").value(true))
            .andExpect(jsonPath("$.guardianSubject").doesNotExist()));
    }

    private void slot(String child,UUID slot,String start)throws Exception{
        call(get(child+"/slots"),GUARDIAN,null).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.length()").value(1))
            .andExpect(jsonPath("$[0].id").value(slot.toString())).andExpect(jsonPath("$[0].localStart").value(start))
            .andExpect(jsonPath("$[0].facilitatorSubject").doesNotExist());
    }

    private void reservation(String child,UUID booking,String start)throws Exception{
        call(get(child+"/reservations"),GUARDIAN,null).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.length()").value(1))
            .andExpect(jsonPath("$[0].id").value(booking.toString())).andExpect(jsonPath("$[0].active").value(true))
            .andExpect(jsonPath("$[0].localStart").value(start)).andExpect(jsonPath("$[0].studentId").doesNotExist());
    }

    private static List<Long> recordedFacts(UUID first,UUID second,UUID firstBooking,UUID secondBooking)throws Exception{
        try(var c=db();var q=c.prepareStatement("""
            with scoped as (
                select ?::uuid as school,?::text as guardian,?::uuid as child_one,?::uuid as child_two,
                    ?::uuid as slot_one,?::uuid as slot_two,?::uuid as booking_one,?::uuid as booking_two
            )
            select
              (select count(*) from school_conference_booking where school_id=s.school and guardian_subject=s.guardian
                and student_id=s.child_one and slot_id=s.slot_one and id=s.booking_one and cancelled_at is null),
              (select count(*) from school_conference_booking where school_id=s.school and guardian_subject=s.guardian
                and student_id=s.child_two and slot_id=s.slot_two and id=s.booking_two and cancelled_at is null),
              (select count(*) from audit_event where school_id=s.school and actor_subject=s.guardian
                and action='conferences.reservation.created'),
              (select count(*) from audit_event where school_id=s.school and actor_subject=s.guardian
                and action='conferences.reservation.cancelled')
            from scoped s
            """)){
            q.setObject(1,SCHOOL);q.setString(2,GUARDIAN);q.setObject(3,FIRST_CHILD);q.setObject(4,SECOND_CHILD);
            q.setObject(5,first);q.setObject(6,second);q.setObject(7,firstBooking);q.setObject(8,secondBooking);
            try(var rows=q.executeQuery()){
                assertThat(rows.next()).isTrue();
                return List.of(rows.getLong(1),rows.getLong(2),rows.getLong(3),rows.getLong(4));
            }
        }
    }

    private static void seed()throws Exception{
        try(var c=db();var sql=c.createStatement()){
            sql.execute("""
                insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                    values('%1$s','synthetic-conference-sibling-scope','Synthetic school','#164E63','UTC','en-IN',false);
                insert into school_module_setting(school_id,module_key,enabled,revision) values('%1$s','conferences',true,1);
                insert into academic_year(school_id,id,label,starts_on,ends_on)
                    values('%1$s','%2$s','Synthetic year',current_date-4,current_date+14);
                insert into academic_class(school_id,year_id,id,label,section)
                    values('%1$s','%2$s','%3$s','Synthetic cohort','A'),('%1$s','%2$s','%4$s','Synthetic cohort','B');
                insert into school_membership(school_id,subject) values('%1$s','%8$s'),('%1$s','%9$s');
                insert into school_role(school_id,id,label) values('%1$s','%7$s','Synthetic assigned planner');
                insert into membership_role(school_id,subject,role_id) values('%1$s','%8$s','%7$s');
                insert into role_permission(school_id,role_id,permission) values('%1$s','%7$s','conferences.slots.assigned');
                insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance)
                    values('%1$s','%2$s','%3$s','%8$s',false),('%1$s','%2$s','%4$s','%8$s',false);
                insert into student(school_id,id,student_number,display_name)
                    values('%1$s','%5$s','SYN-CONF-A','Synthetic sibling A'),('%1$s','%6$s','SYN-CONF-B','Synthetic sibling B');
                insert into student_placement(school_id,year_id,student_id,class_id)
                    values('%1$s','%2$s','%5$s','%3$s'),('%1$s','%2$s','%6$s','%4$s');
                insert into guardian_relationship(school_id,student_id,subject)
                    values('%1$s','%5$s','%9$s'),('%1$s','%6$s','%9$s');
                """.formatted(SCHOOL,YEAR,FIRST_CLASS,SECOND_CLASS,FIRST_CHILD,SECOND_CHILD,ROLE,TEACHER,GUARDIAN));
        }
    }

    private ResultActions call(MockHttpServletRequestBuilder req,String actor,String body)throws Exception{
        if(body!=null)req.contentType(MediaType.APPLICATION_JSON).content(body);
        return mvc.perform(req.with(jwt().jwt(j->j.subject(actor))));
    }
    private UUID identifier(ResultActions result)throws Exception{
        return UUID.fromString(json.readTree(result.andReturn().getResponse().getContentAsString()).get("id").asText());
    }
    private static String child(UUID id){return API+"/my-conferences/children/"+id;}
    private static UUID id(long n){return new UUID(0xa848000000004000L,0x8000000000000000L+n);}
    private static java.sql.Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
}
