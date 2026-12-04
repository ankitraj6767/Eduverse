package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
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
@Import(SchoolCalendarClosureVerifyTest.SyntheticJwt.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class SchoolCalendarClosureVerifyTest {
    private static final UUID A=id(1),B=id(2),YEAR=id(3),NEXT_YEAR=id(4),FIRST=id(5),SIBLING=id(6),
        FIRST_CLASS=id(7),SECOND_CLASS=id(8),CALENDAR_STAFF_ROLE=id(9),CLASS_CLOSURE=id(20),WIDE=id(21),OTHER_CLASS=id(22),
        DRAFT=id(23),CANCELLED=id(24),EVENT=id(25),EXPIRED=id(26),FUTURE_YEAR=id(27),FOREIGN=id(28);
    private static final String LEARNER="synthetic-calendar-point-own",GUARDIAN="synthetic-calendar-point-family",
        STAFF_ONLY="synthetic-calendar-point-staff";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic injected principal only");};}
    }

    @Test
    void checksOnlyCurrentPublishedClosureForTheExactLearnerOrChosenLinkedChild()throws Exception {
        seed();
        long auditCount=audits();
        var own=verified(A,null,CLASS_CLOSURE,LEARNER,"RECORDED_CLASS");
        assertThat(verified(A,FIRST,CLASS_CLOSURE,GUARDIAN,"RECORDED_CLASS")).isEqualTo(own);
        missing(A,SIBLING,CLASS_CLOSURE,GUARDIAN);
        missing(A,FIRST,OTHER_CLASS,GUARDIAN);
        verified(A,SIBLING,OTHER_CLASS,GUARDIAN,"RECORDED_CLASS");
        verified(A,SIBLING,WIDE,GUARDIAN,"SCHOOL_WIDE");
        verified(A,null,WIDE,LEARNER,"SCHOOL_WIDE");
        missing(A,null,WIDE,GUARDIAN);
        missing(A,null,WIDE,STAFF_ONLY);
        missing(A,FIRST,WIDE,LEARNER);
        missing(B,FIRST,WIDE,GUARDIAN);
        var otherSchool=verified(B,null,CLASS_CLOSURE,LEARNER,"SCHOOL_WIDE");
        assertThat(otherSchool.path("startsOn").asText()).isNotEqualTo(own.path("startsOn").asText());
        for(var hidden: new UUID[]{DRAFT,CANCELLED,EVENT,EXPIRED,FUTURE_YEAR,FOREIGN}) {
            missing(A,null,hidden,LEARNER);
            missing(A,FIRST,hidden,GUARDIAN);
        }
        assertThat(audits()).isEqualTo(auditCount);

        // Existing committed native state changed; verify does not return a stale cached response or write an audit.
        change("update school_calendar_event set state='CANCELLED',revision=revision+1 where school_id=? and id=?",A,CLASS_CLOSURE);
        missing(A,null,CLASS_CLOSURE,LEARNER);
        missing(A,FIRST,CLASS_CLOSURE,GUARDIAN);
        assertThat(verified(B,null,CLASS_CLOSURE,LEARNER,"SCHOOL_WIDE")).isEqualTo(otherSchool);
        change("update guardian_relationship set revoked_at=now() where school_id=? and student_id=? and subject=?",A,FIRST,GUARDIAN);
        missing(A,FIRST,WIDE,GUARDIAN);
        verified(A,SIBLING,WIDE,GUARDIAN,"SCHOOL_WIDE");
        change("update school_membership set active=false where school_id=? and subject=?",A,LEARNER);
        missing(A,null,WIDE,LEARNER);
        change("update school_module_setting set enabled=false,revision=revision+1 where school_id=? and module_key='calendar'",A);
        missing(A,SIBLING,WIDE,GUARDIAN);
        assertThat(verified(B,null,CLASS_CLOSURE,LEARNER,"SCHOOL_WIDE")).isEqualTo(otherSchool);
        assertThat(audits()).isEqualTo(auditCount);
    }

    private JsonNode verified(UUID school,UUID child,UUID closure,String actor,String scope)throws Exception {
        var response=call(school,child,closure,actor).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.id").value(closure.toString()))
            .andExpect(jsonPath("$.scope").value(scope))
            .andExpect(jsonPath("$.startsOn").isString())
            .andExpect(jsonPath("$.endsOn").isString())
            .andReturn().getResponse();
        var row=json.readTree(response.getContentAsString());
        assertThat(row.size()).isEqualTo(4);
        return row;
    }

    private void missing(UUID school,UUID child,UUID closure,String actor)throws Exception {
        call(school,child,closure,actor).andExpect(status().isNotFound())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(content().string(""));
    }

    private ResultActions call(UUID school,UUID child,UUID closure,String actor)throws Exception {
        var path="/api/v1/schools/"+school+"/my-calendar"+(child==null?"":"/children/"+child)+"/closures/"+closure;
        return mvc.perform(get(path).with(jwt().jwt(j->j.subject(actor))));
    }

    private static void seed()throws Exception {
        try(var c=db();var s=c.createStatement()){
            s.execute("""
                insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                  values('%1$s','synthetic-closure-point-a','Synthetic Closure A','#164E63','UTC','en-IN',false),
                        ('%2$s','synthetic-closure-point-b','Synthetic Closure B','#164E63','UTC','en-IN',false);
                insert into school_module_setting(school_id,module_key,enabled,revision)
                  values('%1$s','calendar',true,1),('%2$s','calendar',true,1);
                insert into academic_year(school_id,id,label,starts_on,ends_on)
                  values('%1$s','%3$s','Synthetic current',current_date-30,current_date+30),
                        ('%2$s','%3$s','Synthetic current',current_date-30,current_date+30),
                        ('%1$s','%4$s','Synthetic next',current_date+31,current_date+90);
                insert into academic_class(school_id,year_id,id,label,section)
                  values('%1$s','%3$s','%7$s','Synthetic Class','A'),('%1$s','%3$s','%8$s','Synthetic Class','B');
                insert into student(school_id,id,student_number,display_name)
                  values('%1$s','%5$s','CLS-1','Synthetic selected child'),('%1$s','%6$s','CLS-2','Synthetic sibling'),
                        ('%2$s','%5$s','CLS-1','Synthetic other school');
                insert into school_membership(school_id,subject)
                  values('%1$s','%9$s'),('%1$s','%10$s'),('%1$s','%11$s'),('%2$s','%9$s');
                insert into school_role(school_id,id,label) values('%1$s','%21$s','Synthetic calendar staff reader');
                insert into role_permission(school_id,role_id,permission) values('%1$s','%21$s','calendar.read');
                insert into membership_role(school_id,subject,role_id) values('%1$s','%11$s','%21$s');
                insert into student_account(school_id,student_id,subject)
                  values('%1$s','%5$s','%9$s'),('%2$s','%5$s','%9$s');
                insert into guardian_relationship(school_id,student_id,subject)
                  values('%1$s','%5$s','%10$s'),('%1$s','%6$s','%10$s');
                insert into student_placement(school_id,year_id,student_id,class_id)
                  values('%1$s','%3$s','%5$s','%7$s'),('%1$s','%3$s','%6$s','%8$s');
                insert into school_calendar_event(school_id,id,year_id,class_id,title,event_kind,starts_on,ends_on,state)
                  values('%1$s','%12$s','%3$s','%7$s','Synthetic private label','CLOSURE',current_date+1,current_date+2,'PUBLISHED'),
                        ('%1$s','%13$s','%3$s',null,'Synthetic private label','CLOSURE',current_date+1,current_date+2,'PUBLISHED'),
                        ('%1$s','%14$s','%3$s','%8$s','Synthetic private label','CLOSURE',current_date+1,current_date+2,'PUBLISHED'),
                        ('%1$s','%15$s','%3$s',null,'Synthetic private label','CLOSURE',current_date+1,current_date+2,'DRAFT'),
                        ('%1$s','%16$s','%3$s',null,'Synthetic private label','CLOSURE',current_date+1,current_date+2,'CANCELLED'),
                        ('%1$s','%17$s','%3$s',null,'Synthetic private label','EVENT',current_date+1,current_date+2,'PUBLISHED'),
                        ('%1$s','%18$s','%3$s',null,'Synthetic private label','CLOSURE',current_date-3,current_date-2,'PUBLISHED'),
                        ('%1$s','%19$s','%4$s',null,'Synthetic private label','CLOSURE',current_date+32,current_date+33,'PUBLISHED'),
                        ('%2$s','%12$s','%3$s',null,'Synthetic private label','CLOSURE',current_date+4,current_date+5,'PUBLISHED'),
                        ('%2$s','%20$s','%3$s',null,'Synthetic private label','CLOSURE',current_date+1,current_date+2,'PUBLISHED');
                """.formatted(A,B,YEAR,NEXT_YEAR,FIRST,SIBLING,FIRST_CLASS,SECOND_CLASS,LEARNER,GUARDIAN,STAFF_ONLY,
                    CLASS_CLOSURE,WIDE,OTHER_CLASS,DRAFT,CANCELLED,EVENT,EXPIRED,FUTURE_YEAR,FOREIGN,CALENDAR_STAFF_ROLE));
        }
    }

    private static void change(String sql,Object... values)throws Exception {
        try(var c=db();var s=c.prepareStatement(sql)){
            for(int i=0;i<values.length;i++)s.setObject(i+1,values[i]);
            assertThat(s.executeUpdate()).isEqualTo(1);
        }
    }

    private static long audits()throws Exception {
        try(var c=db();var s=c.prepareStatement("select count(*) from audit_event where school_id in (?,?)")){
            s.setObject(1,A);s.setObject(2,B);
            try(var r=s.executeQuery()){assertThat(r.next()).isTrue();return r.getLong(1);}
        }
    }

    private static UUID id(long n){return new UUID(0xca46000000004000L,0x8000000000000000L+n);}
    private static Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
}
