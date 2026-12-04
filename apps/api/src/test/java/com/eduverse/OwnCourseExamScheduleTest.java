package com.eduverse;

import java.sql.Connection;
import java.sql.DriverManager;
import java.time.LocalDate;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Import;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(OwnCourseExamScheduleTest.SyntheticJwt.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class OwnCourseExamScheduleTest {
    private static final String LEARNER="synthetic-course-exam-learner", PEER="synthetic-course-exam-peer",
        GUARDIAN="synthetic-course-exam-guardian", FOREIGN="synthetic-course-exam-foreign";
    private static final UUID SCHOOL=id(1), OTHER=id(2), YEAR=id(3), TERM=id(4), CLASS=id(5), PEER_CLASS=id(6),
        SCIENCE=id(7), OTHER_SUBJECT=id(8), STUDENT=id(9), PEER_STUDENT=id(10), SELECTED=id(11), EMPTY=id(12),
        DRAFT_COURSE=id(13), PEER_COURSE=id(14), FIRST=id(15), LATER=id(16);

    @Autowired MockMvc mvc;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder injectedPrincipalOnly() {
            return token->{throw new JwtException("Only injected synthetic principals are accepted");};
        }
    }

    @Test
    void selectedCourseProvesOnlyCurrentOwnClassAndExactSubjectWithoutChangingExistingSchedule() throws Exception {
        LocalDate schoolDay;
        try(var connection=fixture();var sql=connection.createStatement();
                var rows=sql.executeQuery("select (clock_timestamp() at time zone 'UTC')::date")) {
            assertThat(rows.next()).isTrue();
            schoolDay=rows.getObject(1,LocalDate.class);
            rows.close();
            seedSchool(connection,SCHOOL,"exact-course-exam-main",LEARNER,schoolDay);
            seedSchool(connection,OTHER,"exact-course-exam-other",FOREIGN,schoolDay);
            add(connection,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Same class label','B')",SCHOOL,YEAR,PEER_CLASS);
            add(connection,"insert into academic_subject(school_id,year_id,id,code,label) values (?,?,?,'OTHER','Same subject label')",
                SCHOOL,YEAR,OTHER_SUBJECT);
            add(connection,"insert into school_membership(school_id,subject) values (?,?),(?,?)",SCHOOL,PEER,SCHOOL,GUARDIAN);
            add(connection,"insert into student(school_id,id,student_number,display_name) values (?,?,'CEP-2','Synthetic peer')",SCHOOL,PEER_STUDENT);
            add(connection,"insert into student_account(school_id,student_id,subject) values (?,?,?)",SCHOOL,PEER_STUDENT,PEER);
            add(connection,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",SCHOOL,YEAR,PEER_STUDENT,PEER_CLASS);
            add(connection,"insert into guardian_relationship(school_id,student_id,subject) values (?,?,?),(?,?,?)",
                SCHOOL,STUDENT,GUARDIAN,SCHOOL,PEER_STUDENT,LEARNER);
            addCourse(connection,SCHOOL,CLASS,OTHER_SUBJECT,EMPTY,"PUBLISHED");
            addCourse(connection,SCHOOL,CLASS,SCIENCE,DRAFT_COURSE,"DRAFT");
            addCourse(connection,SCHOOL,PEER_CLASS,SCIENCE,PEER_COURSE,"PUBLISHED");
            addExam(connection,SCHOOL,CLASS,SCIENCE,LATER,"Own later",schoolDay.plusDays(3),570,"PUBLISHED");
            addExam(connection,SCHOOL,CLASS,SCIENCE,FIRST,"Own first",schoolDay.plusDays(2),545,"PUBLISHED");
            addExam(connection,SCHOOL,CLASS,SCIENCE,id(17),"Past",schoolDay.minusDays(1),800,"PUBLISHED");
            addExam(connection,SCHOOL,CLASS,SCIENCE,id(18),"Not published",schoolDay.plusDays(2),600,"DRAFT");
            addExam(connection,SCHOOL,CLASS,SCIENCE,id(19),"Cancelled",schoolDay.plusDays(2),700,"CANCELLED");
            addExam(connection,SCHOOL,PEER_CLASS,SCIENCE,id(20),"Linked peer not mine",schoolDay.plusDays(2),740,"PUBLISHED");
            addExam(connection,OTHER,CLASS,SCIENCE,FIRST,"Different tenant",schoolDay.plusDays(2),580,"PUBLISHED");
            add(connection,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Former year',?,?)",
                SCHOOL,id(22),schoolDay.minusDays(20),schoolDay.minusDays(8));
            add(connection,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Same class label','A')",
                SCHOOL,id(22),id(23));
            add(connection,"insert into academic_subject(school_id,year_id,id,code,label) values (?,?,?,'SCI','Same subject label')",
                SCHOOL,id(22),SCIENCE);
            add(connection,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",
                SCHOOL,id(22),STUDENT,id(23));
            add(connection,"""
                insert into learning_course(school_id,year_id,class_id,subject_id,id,title,summary,state,published_at)
                values (?,?,?,?,?,'Former course','Summary','PUBLISHED',clock_timestamp())
                """,SCHOOL,id(22),id(23),SCIENCE,id(24));
        }

        String path=path(SCHOOL,SELECTED);
        mvc.perform(get(path)).andExpect(status().isUnauthorized());
        request(path,LEARNER).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.courseId").value(SELECTED.toString()))
            .andExpect(jsonPath("$.fromSchoolDay").isString())
            .andExpect(jsonPath("$.truncated").value(false))
            .andExpect(jsonPath("$.exams.length()").value(2))
            .andExpect(jsonPath("$.exams[0].id").value(FIRST.toString()))
            .andExpect(jsonPath("$.exams[0].title").value("Own first"))
            .andExpect(jsonPath("$.exams[0].subjectLabel").value("Same subject label"))
            .andExpect(jsonPath("$.exams[0].examOn").value(schoolDay.plusDays(2).toString()))
            .andExpect(jsonPath("$.exams[0].startsAt").value("09:05"))
            .andExpect(jsonPath("$.exams[0].endsAt").value("09:10"))
            .andExpect(jsonPath("$.exams[0].room").doesNotExist())
            .andExpect(jsonPath("$.exams[1].id").value(LATER.toString()))
            .andExpect(jsonPath("$.studentId").doesNotExist())
            .andExpect(jsonPath("$.classId").doesNotExist());
        request(path(SCHOOL,EMPTY),LEARNER).andExpect(status().isOk())
            .andExpect(jsonPath("$.courseId").value(EMPTY.toString()))
            .andExpect(jsonPath("$.exams").isArray()).andExpect(jsonPath("$.exams.length()").value(0))
            .andExpect(jsonPath("$.truncated").value(false));
        request(path(SCHOOL,PEER_COURSE),PEER).andExpect(status().isOk())
            .andExpect(jsonPath("$.exams[0].title").value("Linked peer not mine"));
        request(path(OTHER,SELECTED),FOREIGN).andExpect(status().isOk())
            .andExpect(jsonPath("$.exams[0].title").value("Different tenant"));
        unavailable(path,PEER);
        unavailable(path,GUARDIAN);
        unavailable(path(OTHER,SELECTED),LEARNER);
        unavailable(path(SCHOOL,PEER_COURSE),LEARNER);
        unavailable(path(SCHOOL,DRAFT_COURSE),LEARNER);
        unavailable(path(SCHOOL,id(24)),LEARNER);
        unavailable(path(SCHOOL,id(10_000)),LEARNER);

        mvc.perform(get(path).queryParam("child",PEER_STUDENT.toString()).with(jwt().jwt(j->j.subject(LEARNER))))
            .andExpect(status().isBadRequest()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(content().string(""));
        request(path.replace(SELECTED.toString(),"not-an-id"),LEARNER).andExpect(status().isBadRequest());
        // Confirm existing family-union endpoint and its ability to include a linked peer were not changed.
        request("/api/v1/schools/"+SCHOOL+"/my-exams",LEARNER).andExpect(status().isOk())
            .andExpect(jsonPath("$[?(@.title == 'Linked peer not mine')]").isNotEmpty());

        try(var connection=fixture()) {
            addExam(connection,SCHOOL,CLASS,OTHER_SUBJECT,id(21),"Same label different subject",schoolDay.plusDays(2),900,"PUBLISHED");
            for(int i=0;i<30;i++)
                addExam(connection,SCHOOL,CLASS,OTHER_SUBJECT,id(100+i),"Bounded identical subject "+i,
                    schoolDay.plusDays(4),i*15,"PUBLISHED");
        }
        request(path,LEARNER).andExpect(status().isOk()).andExpect(jsonPath("$.exams.length()").value(2));
        request(path(SCHOOL,EMPTY),LEARNER).andExpect(status().isOk())
            .andExpect(jsonPath("$.truncated").value(true)).andExpect(jsonPath("$.exams.length()").value(30))
            .andExpect(jsonPath("$.exams[0].title").value("Same label different subject"))
            .andExpect(jsonPath("$.exams[29].title").value("Bounded identical subject 28"));

        execute("update school_module_setting set enabled=false where school_id=? and module_key='exams'",SCHOOL);
        unavailable(path,LEARNER);
        execute("update school_module_setting set enabled=true where school_id=? and module_key='exams'",SCHOOL);
        execute("update school_module_setting set enabled=false where school_id=? and module_key='learning'",SCHOOL);
        unavailable(path,LEARNER);
        execute("update school_module_setting set enabled=true where school_id=? and module_key='learning'",SCHOOL);
        execute("update exam_session set state='CANCELLED' where school_id=? and id=?",SCHOOL,FIRST);
        request(path,LEARNER).andExpect(status().isOk()).andExpect(jsonPath("$.exams.length()").value(1))
            .andExpect(jsonPath("$.exams[0].id").value(LATER.toString()));
        execute("update school_membership set active=false where school_id=? and subject=?",SCHOOL,LEARNER);
        unavailable(path,LEARNER);
        execute("update school_membership set active=true where school_id=? and subject=?",SCHOOL,LEARNER);
        execute("update learning_course set state='ARCHIVED',revision=revision+1 where school_id=? and id=?",SCHOOL,SELECTED);
        unavailable(path,LEARNER);
        execute("update student_account set revoked_at=clock_timestamp() where school_id=? and subject=?",SCHOOL,LEARNER);
        unavailable(path,LEARNER);
        unavailable(path(SCHOOL,EMPTY),LEARNER);
        request(path(SCHOOL,PEER_COURSE),PEER).andExpect(status().isOk());
        try(var connection=fixture();var audit=connection.prepareStatement("select count(*) from audit_event where school_id in (?,?)")) {
            audit.setObject(1,SCHOOL);
            audit.setObject(2,OTHER);
            try(var rows=audit.executeQuery()) {
                assertThat(rows.next()).isTrue();
                assertThat(rows.getLong(1)).isZero();
            }
        }
    }

    private ResultActions request(String path,String actor) throws Exception {
        return mvc.perform(get(path).with(jwt().jwt(j->j.subject(actor))));
    }

    private void unavailable(String path,String actor) throws Exception {
        request(path,actor).andExpect(status().isNotFound()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(content().string(""));
    }

    private static void seedSchool(Connection c,UUID school,String slug,String actor,LocalDate day) throws Exception {
        add(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic school','#164E63','UTC','en-IN',false)",
            school,slug);
        add(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',?,?)",
            school,YEAR,day.minusDays(7),day.plusDays(7));
        add(c,"insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values (?,?,?,'Synthetic term',?,?)",
            school,YEAR,TERM,day.minusDays(7),day.plusDays(7));
        add(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Same class label','A')",school,YEAR,CLASS);
        add(c,"insert into academic_subject(school_id,year_id,id,code,label) values (?,?,?,'SCI','Same subject label')",school,YEAR,SCIENCE);
        add(c,"insert into student(school_id,id,student_number,display_name) values (?,?,'CEP-1','Synthetic learner')",school,STUDENT);
        add(c,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
        add(c,"insert into student_account(school_id,student_id,subject) values (?,?,?)",school,STUDENT,actor);
        add(c,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,YEAR,STUDENT,CLASS);
        add(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'learning',true,1),(?,'exams',true,1)",school,school);
        addCourse(c,school,CLASS,SCIENCE,SELECTED,"PUBLISHED");
    }

    private static void addCourse(Connection c,UUID school,UUID cls,UUID subject,UUID course,String state) throws Exception {
        add(c,"""
            insert into learning_course(school_id,year_id,class_id,subject_id,id,title,summary,state,published_at)
            values (?,?,?,?,?,'Synthetic course','Summary',?,case when ?='PUBLISHED' then clock_timestamp() else null end)
            """,school,YEAR,cls,subject,course,state,state);
    }

    private static void addExam(Connection c,UUID school,UUID cls,UUID subject,UUID exam,String title,LocalDate day,int minute,String state)
            throws Exception {
        add(c,"""
            insert into exam_session(school_id,year_id,term_id,class_id,subject_id,id,title,exam_on,starts_minute,ends_minute,state)
            values (?,?,?,?,?,?,?,?,?,?,?)
            """,school,YEAR,TERM,cls,subject,exam,title,day,minute,minute+5,state);
    }

    private static void execute(String statement,Object... values) throws Exception {
        try(var c=fixture()) { add(c,statement,values); }
    }

    private static void add(Connection c,String statement,Object... values) throws Exception {
        try(var p=c.prepareStatement(statement)) {
            for(int i=0;i<values.length;i++) p.setObject(i+1,values[i]);
            assertThat(p.executeUpdate()).isPositive();
        }
    }

    private static Connection fixture() throws Exception {
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),
            System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }

    private static String path(UUID school,UUID course) {
        return "/api/v1/schools/"+school+"/my-learning/courses/"+course+"/published-exams";
    }
    private static UUID id(int suffix) { return new UUID(0x20fa510000004000L,0x8000000000000000L+suffix); }
}
