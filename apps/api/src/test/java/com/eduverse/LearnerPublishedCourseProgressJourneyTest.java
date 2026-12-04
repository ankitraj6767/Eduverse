package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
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
@Import(LearnerPublishedCourseProgressJourneyTest.SyntheticJwt.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class LearnerPublishedCourseProgressJourneyTest {
    private static final UUID SCHOOL=id(1),YEAR=id(2),CLASS=id(3),SUBJECT=id(4),STUDENT=id(5),PEER=id(6),ROLE=id(7);
    private static final String TEACHER="synthetic-journey-course-teacher", LEARNER="synthetic-journey-course-learner",
        NEIGHBOR="synthetic-journey-course-peer";
    private static final String ROOT="/api/v1/schools/"+SCHOOL,OWN=ROOT+"/my-learning/courses",
        STAFF=ROOT+"/academic-years/"+YEAR+"/classes/"+CLASS+"/learning-courses";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic injected principal only");};}
    }

    @Test
    void publishedCourseKeepsOwnLessonCompletionAndQuizScoreSeparateEvenWhenArchived()throws Exception{
        seed();
        var course=identifier(call(post(STAFF),TEACHER,"""
            {"subjectId":"%s","title":"Synthetic rain observations","summary":"Compare observed weather."}
            """.formatted(SUBJECT)).andExpect(status().isCreated()).andExpect(jsonPath("$.revision").value(0)));
        String lessonRoot=STAFF+"/"+course+"/lessons", own=OWN+"/"+course;
        var first=identifier(call(post(lessonRoot),TEACHER,"""
            {"title":"Observe rainfall","body":"Measure rain in the marked container.","expectedRevision":0}
            """).andExpect(status().isCreated()).andExpect(jsonPath("$.position").value(1)));
        var second=identifier(call(post(lessonRoot),TEACHER,"""
            {"title":"Review the record","body":"Compare today's two measurements.","expectedRevision":1}
            """).andExpect(status().isCreated()).andExpect(jsonPath("$.position").value(2)));
        assertThat(first).isNotEqualTo(second);
        String continuation=own+"/first-unmarked-lesson";
        call(get(own),LEARNER,null).andExpect(status().isNotFound());
        call(get(continuation),LEARNER,null).andExpect(status().isNotFound());
        call(put(STAFF+"/"+course+"/publication"),TEACHER,"{\"state\":\"PUBLISHED\",\"expectedRevision\":2}")
            .andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(3));
        call(get(own),LEARNER,null).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.course.id").value(course.toString())).andExpect(jsonPath("$.course.state").value("PUBLISHED"))
            .andExpect(jsonPath("$.lessons.length()").value(2)).andExpect(jsonPath("$.lessons[0].id").value(first.toString()))
            .andExpect(jsonPath("$.lessons[0].body").value("Measure rain in the marked container."))
            .andExpect(jsonPath("$.lessons[1].id").value(second.toString()));
        assertFirstUnmarked(continuation,LEARNER,first,1);
        assertFirstUnmarked(continuation,NEIGHBOR,first,1);
        call(get(continuation),TEACHER,null).andExpect(status().isNotFound());
        assertZeroProgress(own,LEARNER);

        String quizRoot=STAFF+"/"+course+"/quizzes";
        var quiz=identifier(call(post(quizRoot),TEACHER,"{\"title\":\"Synthetic rain check\"}").andExpect(status().isCreated()));
        var paper=body(call(post(quizRoot+"/"+quiz+"/questions"),TEACHER,"""
            {"prompt":"What should be compared?","choices":["The two observations","An unrelated label"],"correctIndex":0,"expectedRevision":0}
            """).andExpect(status().isCreated()).andExpect(jsonPath("$.quiz.revision").value(1)));
        String question=paper.get("questions").get(0).get("id").asText();
        call(put(quizRoot+"/"+quiz+"/publication"),TEACHER,"{\"expectedRevision\":1}")
            .andExpect(status().isOk()).andExpect(jsonPath("$.state").value("PUBLISHED"));
        String ownQuiz=own+"/quizzes/"+quiz, attempt=ownQuiz+"/attempt";
        call(get(ownQuiz),LEARNER,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.questions[0].id").value(question)).andExpect(jsonPath("$.questions[0].correctIndex").doesNotExist());
        call(get(attempt),LEARNER,null).andExpect(status().isNotFound());
        var score=body(call(post(attempt),LEARNER,"""
            {"operationId":"%s","answers":[{"questionId":"%s","choiceIndex":0}]}
            """.formatted(UUID.randomUUID(),question)).andExpect(status().isCreated())
            .andExpect(jsonPath("$.score").value(1)).andExpect(jsonPath("$.total").value(1)));
        assertThat(score.size()).isEqualTo(2);
        assertThat(ownScore(attempt)).isEqualTo(score);
        call(get(attempt),NEIGHBOR,null).andExpect(status().isNotFound());
        assertZeroProgress(own,LEARNER); // A score is not a recorded lesson completion.
        assertFirstUnmarked(continuation,LEARNER,first,1);
        assertThat(counts(course,quiz,first)).containsExactly(1L,0L,1L,0L);

        var completion=body(call(put(own+"/lessons/"+first+"/completion"),LEARNER,null)
            .andExpect(status().isOk()).andExpect(jsonPath("$.lessonId").value(first.toString()))
            .andExpect(jsonPath("$.completedOn").isString()));
        var progress=body(call(get(own+"/progress"),LEARNER,null).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.lessonCount").value(2))
            .andExpect(jsonPath("$.completed.length()").value(1)));
        assertThat(progress.get("completed").get(0)).isEqualTo(completion);
        assertThat(ownScore(attempt)).isEqualTo(score);
        assertZeroProgress(own,NEIGHBOR);
        assertFirstUnmarked(continuation,LEARNER,second,2);
        assertFirstUnmarked(continuation,NEIGHBOR,first,1);
        call(put(own+"/lessons/"+second+"/completion"),NEIGHBOR,null).andExpect(status().isOk());
        assertFirstUnmarked(continuation,NEIGHBOR,first,1); // Position two does not imply position one was completed.
        assertFirstUnmarked(continuation,LEARNER,second,2); // A peer's mark cannot remove this learner's next lesson.
        call(put(own+"/lessons/"+second+"/completion"),LEARNER,null).andExpect(status().isOk());
        var all=body(call(get(continuation),LEARNER,null).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.state").value("ALL_MARKED_COMPLETE")));
        assertThat(all.path("lessonId").isNull()).isTrue();
        assertThat(all.path("position").isNull()).isTrue();
        assertThat(all.size()).isEqualTo(3);
        assertFirstUnmarked(continuation,NEIGHBOR,first,1);

        call(put(STAFF+"/"+course+"/publication"),TEACHER,"{\"state\":\"ARCHIVED\",\"expectedRevision\":3}")
            .andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(4));
        for(String path:List.of(own,own+"/progress",ownQuiz,attempt,continuation))
            call(get(path),LEARNER,null).andExpect(status().isNotFound());
        assertThat(counts(course,quiz,first)).containsExactly(1L,1L,1L,1L);
    }

    private void assertFirstUnmarked(String path,String actor,UUID lesson,int position)throws Exception{
        var selected=body(call(get(path),actor,null).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.state").value("FIRST_NOT_MARKED"))
            .andExpect(jsonPath("$.lessonId").value(lesson.toString()))
            .andExpect(jsonPath("$.position").value(position)));
        assertThat(selected.size()).isEqualTo(3);
    }

    private void assertZeroProgress(String own,String actor)throws Exception{
        call(get(own+"/progress"),actor,null).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.lessonCount").value(2)).andExpect(jsonPath("$.completed.length()").value(0));
    }
    private JsonNode ownScore(String attempt)throws Exception{
        return body(call(get(attempt),LEARNER,null).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store")));
    }
    private static List<Long> counts(UUID course,UUID quiz,UUID lesson)throws Exception{
        try(var c=db();var query=c.prepareStatement("""
            with fixture as (select ?::uuid as school, ?::uuid as course, ?::uuid as quiz, ?::uuid as lesson,
                ?::uuid as student, ?::text as actor)
            select
                (select count(*) from learning_quiz_attempt where school_id=f.school and course_id=f.course
                    and quiz_id=f.quiz and student_id=f.student and score=1 and total=1),
                (select count(*) from learning_completion where school_id=f.school and course_id=f.course
                    and student_id=f.student and lesson_id=f.lesson),
                (select count(*) from audit_event where school_id=f.school and actor_subject=f.actor
                    and target_resource_id=f.quiz and action='learning.quiz.attempt.submitted'),
                (select count(*) from audit_event where school_id=f.school and actor_subject=f.actor
                    and resource_id=f.lesson and target_resource_id=f.course and action='learning.lesson.completed')
            from fixture f
            """)){
            query.setObject(1,SCHOOL);query.setObject(2,course);query.setObject(3,quiz);
            query.setObject(4,lesson);query.setObject(5,STUDENT);query.setString(6,LEARNER);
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
                    values('%1$s','synthetic-course-score-progress','Synthetic learning journey','#164E63','UTC','en-IN',false);
                insert into school_module_setting(school_id,module_key,enabled,revision) values('%1$s','learning',true,1);
                insert into academic_year(school_id,id,label,starts_on,ends_on)
                    values('%1$s','%2$s','Synthetic current year',current_date-7,current_date+7);
                insert into academic_class(school_id,year_id,id,label,section)
                    values('%1$s','%2$s','%3$s','Synthetic class','A');
                insert into academic_subject(school_id,year_id,id,code,label)
                    values('%1$s','%2$s','%4$s','SCI','Synthetic science');
                insert into school_membership(school_id,subject) values('%1$s','%8$s'),('%1$s','%9$s'),('%1$s','%10$s');
                insert into school_role(school_id,id,label) values('%1$s','%7$s','Synthetic class learning author');
                insert into membership_role(school_id,subject,role_id) values('%1$s','%8$s','%7$s');
                insert into role_permission(school_id,role_id,permission)
                    values('%1$s','%7$s','learning.courses.manage'),('%1$s','%7$s','learning.quizzes.manage');
                insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance)
                    values('%1$s','%2$s','%3$s','%8$s',false);
                insert into student(school_id,id,student_number,display_name)
                    values('%1$s','%5$s','SYN-STUDENT','Synthetic learner'),('%1$s','%6$s','SYN-PEER','Synthetic peer');
                insert into student_placement(school_id,year_id,student_id,class_id)
                    values('%1$s','%2$s','%5$s','%3$s'),('%1$s','%2$s','%6$s','%3$s');
                insert into student_account(school_id,student_id,subject)
                    values('%1$s','%5$s','%9$s'),('%1$s','%6$s','%10$s');
                """.formatted(SCHOOL,YEAR,CLASS,SUBJECT,STUDENT,PEER,ROLE,TEACHER,LEARNER,NEIGHBOR));
        }
    }

    private ResultActions call(MockHttpServletRequestBuilder req,String actor,String payload)throws Exception{
        if(payload!=null)req.contentType(MediaType.APPLICATION_JSON).content(payload);
        return mvc.perform(req.with(jwt().jwt(j->j.subject(actor))));
    }
    private JsonNode body(ResultActions r)throws Exception{return json.readTree(r.andReturn().getResponse().getContentAsString());}
    private UUID identifier(ResultActions r)throws Exception{return UUID.fromString(body(r).get("id").asText());}
    private static UUID id(long n){return new UUID(0xa846000000004000L,0x8000000000000000L+n);}
    private static java.sql.Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
}
