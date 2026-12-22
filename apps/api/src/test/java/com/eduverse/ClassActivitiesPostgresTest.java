package com.eduverse;

import java.sql.DriverManager;
import java.time.LocalDate;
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
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.test.web.servlet.MockMvc;
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(ClassActivitiesPostgresTest.SyntheticJwt.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class ClassActivitiesPostgresTest {
    private static final UUID SCHOOL=id(1),PEER=id(2),OFF=id(3),YEAR=id(4),CLASS=id(5),OTHER_CLASS=id(6);
    private static final String WRITER="activity-synthetic-writer",READER="activity-synthetic-reader",
        UNASSIGNED="activity-synthetic-unassigned", OTHER_GRANT="activity-synthetic-other-grant";
    private static final String DAY="2025-01-04";
    @Autowired MockMvc mvc;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt { @Bean JwtDecoder decoder(){return ignored->{throw new JwtException("Synthetic test");};} }

    @Test
    void recordsOnlyExactStaffClassCategoriesAndAuditsAnAcceptedCategoryOnce() throws Exception {
        for (var school:List.of(SCHOOL,PEER,OFF)) {
            execute("""
                insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                values('%s','activity-%s','Synthetic school','#123456','Pacific/Kiritimati','en-IN',false);
                insert into academic_year(school_id,id,label,starts_on,ends_on)
                values('%s','%s','Synthetic year','2025-01-01','2099-12-31');
                insert into academic_class(school_id,year_id,id,label,section) values
                ('%s','%s','%s','Synthetic class','A'),('%s','%s','%s','Synthetic other class','B');
                """.formatted(school,school.toString().substring(32),school,YEAR,school,YEAR,CLASS,school,YEAR,OTHER_CLASS));
            if (!school.equals(OFF)) execute("""
                insert into school_module_setting(school_id,module_key,enabled,revision)
                values('%s','class_activities',true,1)
                """.formatted(school));
            grant(school,WRITER,21,true,"class_activities.read","class_activities.record");
        }
        grant(SCHOOL,READER,22,true,"class_activities.read");
        grant(SCHOOL,UNASSIGNED,23,false,"class_activities.read","class_activities.record");
        grant(SCHOOL,OTHER_GRANT,24,true,"academics.read","attendance.manage","class_activities.record");

        var day=path(SCHOOL,CLASS,DAY);
        mvc.perform(get(day)).andExpect(status().isUnauthorized());
        mvc.perform(get(day).with(jwt().jwt(j->j.subject(READER)))).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(content().json(
                "{\"day\":\"2025-01-04\",\"timezone\":\"Pacific/Kiritimati\",\"categories\":[]}",true));
        mvc.perform(put(day+"/STORY_TIME").contentType("application/json").content("{}").with(jwt().jwt(j->j.subject(READER))))
            .andExpect(status().isForbidden());
        for (var denial:List.of(
            new Denial(path(OFF,CLASS,DAY),WRITER,403), new Denial(path(PEER,CLASS,DAY),READER,403),
            new Denial(path(SCHOOL,OTHER_CLASS,DAY),WRITER,404),new Denial(day,UNASSIGNED,404),
            new Denial(day,OTHER_GRANT,403))) {
            mvc.perform(get(denial.path()).with(jwt().jwt(j->j.subject(denial.actor())))).andExpect(status().is(denial.code()));
            mvc.perform(put(denial.path()+"/STORY_TIME").contentType("application/json").content("{}")
                .with(jwt().jwt(j->j.subject(denial.actor())))).andExpect(status().is(denial.code()));
        }

        for (var invalid:List.of(day+"/NOT_AN_ACTIVITY",path(SCHOOL,CLASS,"2024-12-31")+"/ART",
            path(SCHOOL,CLASS,LocalDate.now().plusDays(3).toString())+"/ART")) {
            mvc.perform(put(invalid).contentType("application/json").content("{}").with(jwt().jwt(j->j.subject(WRITER))))
                .andExpect(status().isBadRequest());
        }
        mvc.perform(put(day+"/ART").contentType("application/json").content("{\"note\":\"synthetic forbidden text\"}")
            .with(jwt().jwt(j->j.subject(WRITER)))).andExpect(status().isBadRequest());
        assertThat(activityRows()).isZero();
        assertThat(activityAudits()).isZero();

        for (String category:List.of("STORY_TIME","ART","STORY_TIME"))
            mvc.perform(put(day+"/"+category).contentType("application/json").content("{}")
                .with(jwt().jwt(j->j.subject(WRITER)))).andExpect(status().isNoContent())
                .andExpect(header().string("Cache-Control","no-store"));
        mvc.perform(get(day).with(jwt().jwt(j->j.subject(READER)))).andExpect(status().isOk())
            .andExpect(content().json("{\"day\":\"2025-01-04\",\"timezone\":\"Pacific/Kiritimati\",\"categories\":[\"ART\",\"STORY_TIME\"]}",true));
        for (var empty:List.of(path(PEER,CLASS,DAY),path(SCHOOL,CLASS,"2025-01-05")))
            mvc.perform(get(empty).with(jwt().jwt(j->j.subject(WRITER)))).andExpect(status().isOk())
                .andExpect(jsonPath("$.categories").isEmpty());
        assertThat(activityRows()).isEqualTo(2);
        assertThat(activityAudits()).isEqualTo(2);
        assertThat(scalar("""
            select count(*) from school_class_activity a join audit_event e on e.school_id=a.school_id and e.resource_id=a.id
            where a.school_id='%s' and a.year_id='%s' and a.class_id='%s' and a.activity_on='%s'
            and e.actor_subject='%s' and e.action='class.activity.recorded'
            """.formatted(SCHOOL,YEAR,CLASS,DAY,WRITER))).isEqualTo(2);
    }

    private record Denial(String path,String actor,int code) {}
    private static UUID id(int n){return UUID.fromString("e9720000-0000-0000-0000-%012x".formatted(n));}
    private static String path(UUID school,UUID cls,String day) {
        return "/api/v1/schools/"+school+"/academic-years/"+YEAR+"/classes/"+cls+"/activity-log/"+day;
    }
    private static void grant(UUID school,String actor,int role,boolean assigned,String... permissions) throws Exception {
        execute("""
            insert into school_membership(school_id,subject) values('%s','%s');
            insert into school_role(school_id,id,label) values('%s','%s','Synthetic activity role %s');
            insert into membership_role values('%s','%s','%s');
            """.formatted(school,actor,school,id(role),role,school,actor,id(role)));
        for (String permission:permissions)
            execute("insert into role_permission values('%s','%s','%s')".formatted(school,id(role),permission));
        if (assigned) execute("insert into class_staff values('%s','%s','%s','%s',false)".formatted(school,YEAR,CLASS,actor));
    }
    private static java.sql.Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static void execute(String sql)throws Exception {try(var c=db();var s=c.createStatement()){s.execute(sql);}}
    // Include all fixture schools/classes so a denied operation sent to the wrong
    // scope cannot leave an unobserved row. Other suites share this database.
    private static long activityRows()throws Exception{
        return scalar("""
            select count(*) from school_class_activity
            where school_id in ('%s','%s','%s') and year_id='%s' and class_id in ('%s','%s')
            """.formatted(SCHOOL,PEER,OFF,YEAR,CLASS,OTHER_CLASS));
    }

    private static long activityAudits()throws Exception{
        return scalar("""
            select count(*) from audit_event
            where school_id in ('%s','%s','%s') and action='class.activity.recorded'
            """.formatted(SCHOOL,PEER,OFF));
    }

    private static long scalar(String sql)throws Exception{
        try(var c=db();var s=c.createStatement();var r=s.executeQuery(sql)){r.next();return r.getLong(1);}
    }
}
