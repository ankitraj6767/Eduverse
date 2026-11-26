package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.DriverManager;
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
@Import(LearningQuizAccessTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class LearningQuizAccessTest {
    private static final UUID SCHOOL=id(1), YEAR=id(2), CLASS=id(3), OTHER_CLASS=id(4), COURSE=id(5), OTHER_COURSE=id(6);
    private static final UUID SUBJECT=id(7), STUDENT=id(8), OTHER_STUDENT=id(9), OTHER_SCHOOL=id(10);
    private static final String ROOT="/api/v1/schools/"+SCHOOL;
    private static final String AUTHOR="quiz-test-author", ADMIN="quiz-test-admin", STUDENT_ACTOR="quiz-test-learner";
    private static final String GUARDIAN="quiz-test-guardian", LIMITED="quiz-test-course-author", PEER="quiz-test-peer";
    private static final String STAFF=ROOT+"/academic-years/"+YEAR+"/classes/"+CLASS+"/learning-courses/"+COURSE+"/quizzes";
    private static final String OWN=ROOT+"/my-learning/courses/"+COURSE+"/quizzes";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder injectedPrincipalOnly() {
            return token->{throw new JwtException("Only injected synthetic principals are accepted");};
        }
    }

    @BeforeAll
    void prepare() throws Exception {
        try(var connection=db();var sql=connection.createStatement()) {
            sql.execute("""
                insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values
                ('%s','synthetic-quiz-cedar','Synthetic quiz school','#164E63','UTC','en-IN',false),
                ('%s','synthetic-quiz-willow','Synthetic other school','#164E63','UTC','en-IN',false);
                insert into academic_year(school_id,id,label,starts_on,ends_on)
                values ('%s','%s','Synthetic year',current_date-7,current_date+7);
                insert into academic_class(school_id,year_id,id,label,section) values
                ('%s','%s','%s','Synthetic class','A'),('%s','%s','%s','Other class','B');
                insert into academic_subject(school_id,year_id,id,code,label)
                values ('%s','%s','%s','SUB','Synthetic subject');
                insert into learning_course(school_id,year_id,class_id,subject_id,id,title,summary,state,published_at) values
                ('%s','%s','%s','%s','%s','Synthetic course','Summary','PUBLISHED',clock_timestamp()),
                ('%s','%s','%s','%s','%s','Other course','Summary','PUBLISHED',clock_timestamp());
                insert into student(school_id,id,student_number,display_name) values
                ('%s','%s','QUIZ-1','Learner A'),('%s','%s','QUIZ-2','Learner B');
                insert into student_placement(school_id,year_id,student_id,class_id) values
                ('%s','%s','%s','%s'),('%s','%s','%s','%s');
                """.formatted(SCHOOL,OTHER_SCHOOL,SCHOOL,YEAR,SCHOOL,YEAR,CLASS,SCHOOL,YEAR,OTHER_CLASS,SCHOOL,YEAR,SUBJECT,
                    SCHOOL,YEAR,CLASS,SUBJECT,COURSE,SCHOOL,YEAR,OTHER_CLASS,SUBJECT,OTHER_COURSE,
                    SCHOOL,STUDENT,SCHOOL,OTHER_STUDENT,SCHOOL,YEAR,STUDENT,CLASS,SCHOOL,YEAR,OTHER_STUDENT,OTHER_CLASS));
            for(String actor:new String[]{AUTHOR,ADMIN,STUDENT_ACTOR,GUARDIAN,LIMITED,PEER})
                sql.execute("insert into school_membership(school_id,subject) values ('"+SCHOOL+"','"+actor+"')");
            for(String actor:new String[]{AUTHOR,ADMIN,LIMITED}) {
                UUID role=UUID.randomUUID();
                sql.execute("insert into school_role(school_id,id,label) values ('"+SCHOOL+"','"+role+"','"+actor+"')");
                sql.execute("insert into membership_role values ('"+SCHOOL+"','"+actor+"','"+role+"')");
                sql.execute("insert into role_permission values ('"+SCHOOL+"','"+role+"','"
                    +(actor.equals(LIMITED)?"learning.courses.manage":"learning.quizzes.manage")+"')");
                if(actor.equals(ADMIN))
                    sql.execute("insert into role_permission values ('"+SCHOOL+"','"+role+"','academics.manage')");
                if(!actor.equals(ADMIN))
                    sql.execute("insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values ('"
                        +SCHOOL+"','"+YEAR+"','"+CLASS+"','"+actor+"',false)");
            }
            sql.execute("""
                insert into student_account(school_id,student_id,subject) values ('%s','%s','%s'),('%s','%s','%s');
                insert into guardian_relationship(school_id,student_id,subject) values ('%s','%s','%s');
                """.formatted(SCHOOL,STUDENT,STUDENT_ACTOR,SCHOOL,OTHER_STUDENT,PEER,SCHOOL,STUDENT,GUARDIAN));
        }
    }

    @Test
    void scopedDraftFrozenPaperAndSinglePrivateScore() throws Exception {
        mvc.perform(get(STAFF)).andExpect(status().isUnauthorized());
        request(get(STAFF),AUTHOR,null).andExpect(status().isForbidden());
        execute("insert into school_module_setting(school_id,module_key,enabled,revision) values ('"+SCHOOL+"','learning',true,1)");
        request(get(STAFF+"/capabilities"),AUTHOR,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.courseTitle").isString()).andExpect(jsonPath("$.classLabel").isString())
            .andExpect(jsonPath("$.questions").doesNotExist());
        request(get(STAFF+"/capabilities"),LIMITED,null).andExpect(status().isForbidden());
        request(get(STAFF),LIMITED,null).andExpect(status().isForbidden());
        request(get(STAFF.replace(CLASS.toString(),OTHER_CLASS.toString())),AUTHOR,null).andExpect(status().isForbidden());
        request(get(STAFF.replace(CLASS.toString(),OTHER_CLASS.toString())),ADMIN,null).andExpect(status().isNotFound());

        request(post(STAFF),AUTHOR,"{\"title\":7}").andExpect(status().isBadRequest());
        String quiz=parse(request(post(STAFF),AUTHOR,"{\"title\":\"  Synthetic Quiz  \"}").andExpect(status().isCreated())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.revision").value(0))
            .andExpect(jsonPath("$.title").value("Synthetic Quiz"))).get("id").asText();
        String member=OWN+"/"+quiz, staff=STAFF+"/"+quiz;
        request(get(member),STUDENT_ACTOR,null).andExpect(status().isNotFound());
        request(put(staff+"/publication"),AUTHOR,revision(0)).andExpect(status().isConflict());
        request(post(staff+"/questions"),AUTHOR,question("Duplicate","[ \"A\", \"a\" ]",0,0)).andExpect(status().isBadRequest());
        request(post(staff+"/questions"),AUTHOR,question("Invalid","[ \"A\", \"B\" ]",2,0)).andExpect(status().isBadRequest());
        request(post(staff+"/questions"),AUTHOR,question("Numeric token","[ 100, 200 ]",0,0)).andExpect(status().isBadRequest());
        request(put(staff+"/publication"),AUTHOR,"{\"expectedRevision\":\"0\"}").andExpect(status().isBadRequest());
        var first=parse(request(post(staff+"/questions"),AUTHOR,question("First?","[ \"A\", \"B\" ]",1,0))
            .andExpect(status().isCreated()).andExpect(jsonPath("$.quiz.revision").value(1))
            .andExpect(jsonPath("$.questions[0].correctIndex").value(1))).get("questions").get(0).get("id").asText();
        request(post(staff+"/questions"),AUTHOR,question("Second?","[ \"C\", \"D\" ]",0,0)).andExpect(status().isConflict());
        var second=parse(request(post(staff+"/questions"),AUTHOR,question("Second?","[ \"C\", \"D\" ]",0,1))
            .andExpect(status().isCreated())).get("questions").get(1).get("id").asText();

        request(put(staff+"/publication"),AUTHOR,revision(2)).andExpect(status().isOk())
            .andExpect(jsonPath("$.state").value("PUBLISHED")).andExpect(jsonPath("$.revision").value(3));
        request(post(staff+"/questions"),AUTHOR,question("Frozen?","[ \"E\", \"F\" ]",0,3)).andExpect(status().isConflict());
        request(get(member),STUDENT_ACTOR,null).andExpect(status().isOk()).andExpect(jsonPath("$.questions.length()").value(2))
            .andExpect(jsonPath("$.questions[0].correctIndex").doesNotExist()).andExpect(jsonPath("$.questions[1].correctIndex").doesNotExist());
        request(get(member),PEER,null).andExpect(status().isNotFound());
        request(get(member.replace(COURSE.toString(),OTHER_COURSE.toString())),STUDENT_ACTOR,null).andExpect(status().isNotFound());
        request(get(member.replace(SCHOOL.toString(),OTHER_SCHOOL.toString())),STUDENT_ACTOR,null).andExpect(status().isForbidden());

        String attempt=member+"/attempt", one=answer(first,1), two=answer(second,1);
        String family=ROOT+"/my-learning/children/"+STUDENT+"/courses/"+COURSE+"/quizzes/"+quiz+"/score";
        String familyList=ROOT+"/my-learning/children/"+STUDENT+"/courses/"+COURSE+"/quiz-scores";
        assertThat(parse(request(get(familyList),GUARDIAN,null).andExpect(status().isOk())).size()).isZero();
        request(get(family),GUARDIAN,null).andExpect(status().isNotFound());
        UUID operation=UUID.randomUUID();
        request(post(attempt),GUARDIAN,submission(operation,one,two)).andExpect(status().isNotFound());
        request(post(attempt),STUDENT_ACTOR,submission(operation,one,one)).andExpect(status().isBadRequest());
        request(post(attempt),STUDENT_ACTOR,submission(operation,one)).andExpect(status().isBadRequest());
        request(post(attempt),STUDENT_ACTOR,submission(operation,one.replace(":1",":\"1\""),two)).andExpect(status().isBadRequest());
        request(post(attempt),STUDENT_ACTOR,submission(operation,one,two)).andExpect(status().isCreated())
            .andExpect(jsonPath("$.score").value(1)).andExpect(jsonPath("$.total").value(2));
        request(post(attempt),STUDENT_ACTOR,submission(operation,two,one)).andExpect(status().isOk());
        request(post(attempt),STUDENT_ACTOR,submission(operation,one,answer(second,0))).andExpect(status().isConflict());
        request(post(attempt),STUDENT_ACTOR,submission(UUID.randomUUID(),one,two)).andExpect(status().isConflict());

        JsonNode listed=parse(request(get(familyList),GUARDIAN,null).andExpect(status().isOk()));
        assertThat(listed.size()).isEqualTo(1);
        assertThat(listed.get(0).get("id").asText()).isEqualTo(quiz.toString());
        assertThat(listed.get(0).has("correctIndex")).isFalse();
        assertThat(listed.get(0).has("questions")).isFalse();
        assertThat(parse(request(get(familyList).param("after",quiz.toString()),GUARDIAN,null).andExpect(status().isOk())).size()).isZero();
        JsonNode score=parse(request(get(family),GUARDIAN,null).andExpect(status().isOk()));
        assertThat(score.size()).isEqualTo(2);
        assertThat(score.get("score").intValue()).isEqualTo(1);
        assertThat(score.get("total").intValue()).isEqualTo(2);
        request(get(family.replace(STUDENT.toString(),OTHER_STUDENT.toString())),GUARDIAN,null).andExpect(status().isNotFound());
        execute("update guardian_relationship set revoked_at=clock_timestamp() where school_id='"+SCHOOL+"' and subject='"+GUARDIAN+"'");
        request(get(familyList),GUARDIAN,null).andExpect(status().isNotFound());
        request(get(family),GUARDIAN,null).andExpect(status().isNotFound());
        execute("delete from class_staff where school_id='"+SCHOOL+"' and subject='"+AUTHOR+"'");
        request(get(staff),AUTHOR,null).andExpect(status().isForbidden());
        try(var c=db();var s=c.createStatement();var rows=s.executeQuery("select count(*) from audit_event where school_id='"+SCHOOL
            +"' and action='learning.quiz.attempt.submitted'")) {
            assertThat(rows.next()).isTrue();
            assertThat(rows.getLong(1)).isEqualTo(1);
        }
    }

    private ResultActions request(MockHttpServletRequestBuilder builder,String actor,String body) throws Exception {
        if(body!=null) builder.contentType(MediaType.APPLICATION_JSON).content(body);
        return mvc.perform(builder.with(jwt().jwt(j->j.subject(actor))));
    }
    private JsonNode parse(ResultActions result) throws Exception { return json.readTree(result.andReturn().getResponse().getContentAsString()); }
    private static String revision(int revision) { return "{\"expectedRevision\":"+revision+"}"; }
    private static String question(String prompt,String choices,int correct,int revision) {
        return "{\"prompt\":\""+prompt+"\",\"choices\":"+choices+",\"correctIndex\":"+correct+",\"expectedRevision\":"+revision+"}";
    }
    private static String answer(String id,int value) { return "{\"questionId\":\""+id+"\",\"choiceIndex\":"+value+"}"; }
    private static String submission(UUID operation,String... answers) {
        return "{\"operationId\":\""+operation+"\",\"answers\":["+String.join(",",answers)+"]}";
    }
    private static UUID id(int suffix) { return new UUID(0xa560000000004000L,0x8000000000000000L+suffix); }
    private static java.sql.Connection db() throws Exception {
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static void execute(String query) throws Exception {
        try(var c=db();var s=c.createStatement()) { s.executeUpdate(query); }
    }
}
