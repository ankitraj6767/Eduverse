package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.DriverManager;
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
@Import(LearnerCancelledExamScheduleJourneyTest.SyntheticJwt.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class LearnerCancelledExamScheduleJourneyTest {
    private static final UUID SCHOOL=id(1), YEAR=id(2), TERM=id(3), CLASS=id(4),
        SUBJECT=id(5), STUDENT=id(6), SCHEDULE_ROLE=id(7), MARK_ROLE=id(8);
    private static final String SCHEDULER="synthetic-cancelled-exam-scheduler", MARKER="synthetic-cancelled-exam-marker",
        LEARNER="synthetic-cancelled-exam-learner", ROOT="/api/v1/schools/"+SCHOOL, MINE=ROOT+"/my-exams";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic injected principal only");};}
    }

    @Test
    void ownCancelledScheduleAndReleasedScoreDoNotCarryIntoSameSlotReplacement()throws Exception{
        seed();
        String schedule="""
            {"yearId":"%s","termId":"%s","classId":"%s","subjectId":"%s","title":"Synthetic term exam",
             "examOn":"2035-03-04","startsAt":"09:00","endsAt":"10:30","room":"Synthetic Hall"}
            """.formatted(YEAR,TERM,CLASS,SUBJECT);
        UUID original=schedule(schedule);
        call(get(MINE),LEARNER,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        publish(original);
        assertOwnSlot(original);
        String result=MINE+"/"+original+"/result", staff=ROOT+"/exam-sessions/"+original;
        call(get(result),LEARNER,null).andExpect(status().isNotFound());
        call(post(staff+"/mark-policy"),SCHEDULER,"{\"maximumPoints\":100}").andExpect(status().isCreated());
        String mark=staff+"/students/"+STUDENT+"/mark";
        call(put(mark),MARKER,"{\"status\":\"SCORED\",\"points\":71.25,\"expectedRevision\":0}")
            .andExpect(status().isOk()).andExpect(jsonPath("$.version").value(1));
        call(put(mark+"/state"),MARKER,"{\"action\":\"APPROVE\",\"expectedRevision\":1,\"version\":1}")
            .andExpect(status().isOk()).andExpect(jsonPath("$.approvedVersion").value(1));
        call(put(mark+"/state"),MARKER,"{\"action\":\"RELEASE\",\"expectedRevision\":2,\"version\":1}")
            .andExpect(status().isOk()).andExpect(jsonPath("$.releasedVersion").value(1));
        call(get(result),LEARNER,null).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.version").value(1)).andExpect(jsonPath("$.status").value("SCORED"))
            .andExpect(jsonPath("$.points").value(71.25)).andExpect(jsonPath("$.studentId").doesNotExist());

        call(put(staff+"/state"),SCHEDULER,"{\"state\":\"CANCELLED\",\"expectedRevision\":1}")
            .andExpect(status().isOk()).andExpect(jsonPath("$.state").value("CANCELLED"))
            .andExpect(jsonPath("$.revision").value(2));
        call(get(MINE),LEARNER,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        call(get(result),LEARNER,null).andExpect(status().isNotFound());

        UUID replacement=schedule(schedule);
        assertThat(replacement).isNotEqualTo(original);
        call(get(MINE),LEARNER,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        publish(replacement);
        assertOwnSlot(replacement);
        call(get(MINE+"/"+replacement+"/result"),LEARNER,null).andExpect(status().isNotFound());
        call(get(result),LEARNER,null).andExpect(status().isNotFound());
        assertThat(retainedFacts(original,replacement)).containsExactly(1L,1L,0L,1L);
    }

    private UUID schedule(String input)throws Exception{
        var created=call(post(ROOT+"/exam-sessions"),SCHEDULER,input).andExpect(status().isCreated())
            .andExpect(jsonPath("$.state").value("DRAFT")).andReturn().getResponse().getContentAsString();
        return UUID.fromString(json.readTree(created).get("id").asText());
    }

    private void publish(UUID exam)throws Exception{
        call(put(ROOT+"/exam-sessions/"+exam+"/state"),SCHEDULER,"{\"state\":\"PUBLISHED\",\"expectedRevision\":0}")
            .andExpect(status().isOk()).andExpect(jsonPath("$.state").value("PUBLISHED"))
            .andExpect(jsonPath("$.revision").value(1));
    }

    private void assertOwnSlot(UUID exam)throws Exception{
        call(get(MINE),LEARNER,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1))
            .andExpect(jsonPath("$[0].id").value(exam.toString())).andExpect(jsonPath("$[0].examOn").value("2035-03-04"))
            .andExpect(jsonPath("$[0].startsAt").value("09:00")).andExpect(jsonPath("$[0].endsAt").value("10:30"))
            .andExpect(jsonPath("$[0].room").value("Synthetic Hall")).andExpect(jsonPath("$[0].studentId").doesNotExist());
    }

    private static List<Long> retainedFacts(UUID original,UUID replacement)throws Exception{
        try(var c=db();var query=c.prepareStatement("""
            with fixture as (select ?::uuid as school, ?::uuid as original, ?::uuid as replacement, ?::uuid as student)
            select
                (select count(*) from exam_mark m join exam_mark_version v on v.school_id=m.school_id
                    and v.exam_id=m.exam_id and v.student_id=m.student_id and v.version=m.released_version
                 where m.school_id=f.school and m.exam_id=f.original and m.student_id=f.student and v.points=71.25),
                (select count(*) from exam_mark_delivery where school_id=f.school and exam_id=f.original
                    and student_id=f.student and mark_version=1 and withdrawn_at is null),
                (select count(*) from exam_mark where school_id=f.school and exam_id=f.replacement),
                (select count(*) from audit_event where school_id=f.school and resource_id=f.original
                    and action='exams.session.cancelled')
            from fixture f
            """)){
            query.setObject(1,SCHOOL);query.setObject(2,original);query.setObject(3,replacement);query.setObject(4,STUDENT);
            try(var rows=query.executeQuery()){
                assertThat(rows.next()).isTrue();
                return List.of(rows.getLong(1),rows.getLong(2),rows.getLong(3),rows.getLong(4));
            }
        }
    }

    private static void seed()throws Exception{
        try(var c=db();var sql=c.createStatement()){
            sql.execute("""
                insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                    values('%1$s','synthetic-exam-cancelled-slot','Synthetic exam schedule','#164E63','UTC','en-IN',false);
                insert into school_module_setting(school_id,module_key,enabled,revision) values('%1$s','exams',true,1);
                insert into academic_year(school_id,id,label,starts_on,ends_on)
                    values('%1$s','%2$s','Synthetic year','2035-01-01','2035-12-31');
                insert into academic_term(school_id,year_id,id,label,starts_on,ends_on)
                    values('%1$s','%2$s','%3$s','Synthetic term','2035-01-01','2035-06-30');
                insert into academic_class(school_id,year_id,id,label,section)
                    values('%1$s','%2$s','%4$s','Synthetic cohort','A');
                insert into academic_subject(school_id,year_id,id,code,label)
                    values('%1$s','%2$s','%5$s','MATH','Synthetic mathematics');
                insert into school_membership(school_id,subject) values('%1$s','%9$s'),('%1$s','%10$s'),('%1$s','%11$s');
                insert into school_role(school_id,id,label)
                    values('%1$s','%7$s','Synthetic schedule manager'),('%1$s','%8$s','Synthetic scoped mark reviewer');
                insert into membership_role(school_id,subject,role_id)
                    values('%1$s','%9$s','%7$s'),('%1$s','%10$s','%8$s');
                insert into role_permission(school_id,role_id,permission)
                    values('%1$s','%7$s','exams.manage'),('%1$s','%8$s','exams.marks.enter'),
                          ('%1$s','%8$s','exams.marks.approve'),('%1$s','%8$s','exams.marks.publish');
                insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance)
                    values('%1$s','%2$s','%4$s','%10$s',false);
                insert into student(school_id,id,student_number,display_name)
                    values('%1$s','%6$s','SYN-EXAM-CANCEL','Synthetic learner');
                insert into student_placement(school_id,year_id,student_id,class_id)
                    values('%1$s','%2$s','%6$s','%4$s');
                insert into student_account(school_id,student_id,subject)
                    values('%1$s','%6$s','%11$s');
                """.formatted(SCHOOL,YEAR,TERM,CLASS,SUBJECT,STUDENT,SCHEDULE_ROLE,MARK_ROLE,SCHEDULER,MARKER,LEARNER));
        }
    }

    private ResultActions call(MockHttpServletRequestBuilder req,String actor,String payload)throws Exception{
        if(payload!=null)req.contentType(MediaType.APPLICATION_JSON).content(payload);
        return mvc.perform(req.with(jwt().jwt(j->j.subject(actor))));
    }

    private static UUID id(long n){return new UUID(0xa847000000004000L,0x8000000000000000L+n);}
    private static java.sql.Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
}
