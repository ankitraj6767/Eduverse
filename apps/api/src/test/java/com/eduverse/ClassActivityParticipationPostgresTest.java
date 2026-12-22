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
@Import(ClassActivityParticipationPostgresTest.SyntheticJwt.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class ClassActivityParticipationPostgresTest {
    private static final UUID SCHOOL=id(1),PEER=id(2),OFF=id(3),YEAR=id(4),CLASS=id(5),OTHER_CLASS=id(6);
    private static final String WRITER="activity-synthetic-writer",READER="activity-synthetic-reader",
        UNASSIGNED="activity-synthetic-unassigned", OTHER_GRANT="activity-synthetic-other-grant";
    private static final String DAY="2025-01-04";
    @Autowired MockMvc mvc;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt { @Bean JwtDecoder decoder(){return ignored->{throw new JwtException("Synthetic test");};} }

    @Test
    void exactTodayOnlyPositiveMarkerIsPrivateAndReplaysWithoutAnotherAudit() throws Exception {
        var today=LocalDate.now(java.time.ZoneId.of("Asia/Kolkata"));
        var learner=id(30);
        var other=id(31);
        var outgoing=id(32);
        var targetYear=id(33);
        var targetClass=id(34);
        execute("""
            insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
            values('%s','participation-synthetic','Synthetic school','#123456','Asia/Kolkata','en-IN',false);
            insert into academic_year(school_id,id,label,starts_on,ends_on) values
            ('%s','%s','Synthetic active','2020-01-01','2090-12-31'),
            ('%s','%s','Synthetic target','2091-01-01','2092-12-31');
            insert into academic_class(school_id,year_id,id,label,section) values
            ('%s','%s','%s','Synthetic class','A'),('%s','%s','%s','Synthetic class','B'),
            ('%s','%s','%s','Synthetic class','C');
            insert into school_module_setting(school_id,module_key,enabled,revision)
            values('%s','class_activities',true,1),('%s','class_activity_participation',true,1);
            """.formatted(SCHOOL,SCHOOL,YEAR,SCHOOL,targetYear,SCHOOL,YEAR,CLASS,SCHOOL,YEAR,OTHER_CLASS,
                SCHOOL,targetYear,targetClass,SCHOOL,SCHOOL));
        for(var student:List.of(learner,other,outgoing)){
            execute("insert into student(school_id,id,student_number,display_name) values('%s','%s','%s','Synthetic learner')"
                .formatted(SCHOOL,student,student));
            execute("insert into student_placement(school_id,year_id,student_id,class_id) values('%s','%s','%s','%s')"
                .formatted(SCHOOL,YEAR,student,student.equals(other)?OTHER_CLASS:CLASS));
        }
        execute("""
            insert into student_placement(school_id,year_id,student_id,class_id) values('%s','%s','%s','%s');
            insert into student_promotion(school_id,student_id,source_year_id,target_year_id,target_class_id)
            values('%s','%s','%s','%s','%s');
            insert into school_class_activity(school_id,year_id,class_id,activity_on,category,id)
            values('%s','%s','%s','%s','ART','%s');
            """.formatted(SCHOOL,targetYear,outgoing,targetClass,SCHOOL,outgoing,YEAR,targetYear,targetClass,
                SCHOOL,YEAR,CLASS,today,id(40)));
        var read="class_activity_participation.read";
        var record="class_activity_participation.record";
        grant(SCHOOL,WRITER,21,true,"students.read","class_activities.read",read,record);
        grant(SCHOOL,READER,22,true,"students.read","class_activities.read",read);
        grant(SCHOOL,UNASSIGNED,23,false,"students.read","class_activities.read",read,record);
        grant(SCHOOL,OTHER_GRANT,24,true,"students.read","class_activities.read",record);
        var exact=route(today,learner,"ART");
        mvc.perform(get(exact)).andExpect(status().isUnauthorized());
        mvc.perform(get(exact).with(jwt().jwt(j->j.subject("foreign-synthetic")))).andExpect(status().isForbidden());
        mvc.perform(get(exact).with(jwt().jwt(j->j.subject(READER)))).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(content().json("{\"recorded\":false}",true));
        for(var actor:List.of(READER,OTHER_GRANT))
            mvc.perform(put(exact).with(jwt().jwt(j->j.subject(actor))).contentType("application/json").content("{}"))
                .andExpect(status().isForbidden());
        mvc.perform(put(exact).with(jwt().jwt(j->j.subject(UNASSIGNED))).contentType("application/json").content("{}"))
            .andExpect(status().isNotFound());
        for(var absent:List.of(route(today,other,"ART"),route(today,outgoing,"ART"),route(today,learner,"MUSIC")))
            mvc.perform(put(absent).with(jwt().jwt(j->j.subject(WRITER))).contentType("application/json").content("{}"))
                .andExpect(status().isNotFound());
        for(var date:List.of(today.minusDays(1),today.plusDays(1)))
            mvc.perform(put(route(date,learner,"ART")).with(jwt().jwt(j->j.subject(WRITER))).contentType("application/json").content("{}"))
                .andExpect(status().isBadRequest());
        assertThat(participationRows()).isZero();
        assertThat(participationAudits()).isZero();
        for(int i=0;i<2;i++)
            mvc.perform(put(exact).with(jwt().jwt(j->j.subject(WRITER))).contentType("application/json").content("{}"))
                .andExpect(status().isNoContent()).andExpect(header().string("Cache-Control","no-store"));
        mvc.perform(get(exact).with(jwt().jwt(j->j.subject(READER)))).andExpect(status().isOk())
            .andExpect(content().json("{\"recorded\":true}",true));
        assertThat(participationRows()).isOne();
        assertThat(participationAudits()).isOne();
        assertThat(scalar("""
            select count(*) from school_class_activity_participation p join audit_event a
            on a.school_id=p.school_id and a.resource_id=p.id
            where p.school_id='%s' and p.year_id='%s' and p.class_id='%s'
              and p.student_id='%s' and p.activity_on='%s' and p.category='ART'
              and a.action='class.activity.participation.recorded' and a.target_resource_id is null and a.actor_subject='%s'
            """.formatted(SCHOOL,YEAR,CLASS,learner,today,WRITER))).isOne();
        execute("update school_module_setting set enabled=false where school_id='%s' and module_key='class_activity_participation'".formatted(SCHOOL));
        mvc.perform(get(exact).with(jwt().jwt(j->j.subject(WRITER)))).andExpect(status().isForbidden());
    }

    private static String route(LocalDate day,UUID student,String category){
        return path(SCHOOL,CLASS,day.toString())+"/"+category+"/students/"+student+"/participation";
    }
    private static UUID id(int n){return UUID.fromString("e9730000-0000-0000-0000-%012x".formatted(n));}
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
    private static long participationRows()throws Exception{
        return scalar("""
            select count(*) from school_class_activity_participation
            where school_id='%s' and year_id='%s' and class_id in ('%s','%s')
            """.formatted(SCHOOL,YEAR,CLASS,OTHER_CLASS));
    }

    private static long participationAudits()throws Exception{
        return scalar("""
            select count(*) from audit_event
            where school_id='%s' and action='class.activity.participation.recorded'
            """.formatted(SCHOOL));
    }

    private static long scalar(String sql)throws Exception{
        try(var c=db();var s=c.createStatement();var r=s.executeQuery(sql)){r.next();return r.getLong(1);}
    }
}
