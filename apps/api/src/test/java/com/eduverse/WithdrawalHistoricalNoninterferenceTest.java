package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.autoconfigure.web.servlet.MockMvcPrint;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Import;
import org.springframework.core.env.Environment;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.test.web.servlet.MockMvc;
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

/**
 * Default-off historical noninterference only. The committed owner fixture
 * exercises inert evidence storage, not an application lifecycle operation,
 * approval authority, a guard-on cutover, or an enrollment assertion.
 */
@SpringBootTest
@AutoConfigureMockMvc(print=MockMvcPrint.NONE,printOnlyOnFailure=false)
@Import(WithdrawalHistoricalNoninterferenceTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class WithdrawalHistoricalNoninterferenceTest {
    private static final UUID LEARNER=id(1),SIBLING=id(2),UNLINKED=id(3),YEAR=id(4),CLASS=id(5),
        OTHER_YEAR=id(6),OTHER_CLASS=id(7),INTENT=id(8),EVIDENCE=id(9);
    private static final String STAFF_A="synthetic-inert-history-staff-a",GUARDIAN_A="synthetic-inert-history-guardian-a",
        STAFF_B="synthetic-inert-history-staff-b",GUARDIAN_B="synthetic-inert-history-guardian-b";
    private static final List<String> EVIDENCE_TABLES=List.of("school_withdrawal_intent",
        "school_withdrawal_intent_revision","school_withdrawal_approval_evidence");
    private static final List<String> RETAINED=List.of("student","academic_year","academic_class","student_placement",
        "class_attendance","guardian_relationship","school_membership","membership_role","role_permission",
        "school_module_setting","audit_event");
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @Autowired Environment environment;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic inert history identities only");};}
    }
    record Fixture(UUID school,String staff,String guardian,String label){}

    @Test void inertExactPlacementAndSchoolEvidenceDoesNotRewriteOrHideAuthorizedHistoricalRecords()throws Exception{
        assertDormant();
        var a=fixture(STAFF_A,GUARDIAN_A,"Cedar");
        var b=fixture(STAFF_B,GUARDIAN_B,"Willow");
        var aBefore=snapshot(a);var bBefore=snapshot(b);
        var aReads=historical(a);var bReads=historical(b);
        verifyExact(a,aReads);verifyExact(b,bReads);
        denied(a,b);

        try(var c=owner()){
            c.setAutoCommit(false);
            // These are structural, synthetic owner-only inert rows, not an
            // assertion that a current author or reviewer may approve exit.
            insertEvidence(c,a,"PLACEMENT",YEAR,YEAR,CLASS);
            insertEvidence(c,b,"SCHOOL",LEARNER,null,null);
            c.commit();
        }

        assertDormant();
        assertThat(historical(a)).isEqualTo(aReads);
        assertThat(historical(b)).isEqualTo(bReads);
        denied(a,b);
        assertThat(snapshot(a)).isEqualTo(aBefore);assertThat(snapshot(b)).isEqualTo(bBefore);
        try(var c=owner()){
            for(var f:List.of(a,b)){
                for(String table:EVIDENCE_TABLES)
                    assertThat(count(c,"select count(*) from "+table+" where school_id=? and student_id=?",f.school(),LEARNER)).isEqualTo(1);
                assertThat(count(c,"select count(*) from guardian_relationship where school_id=? and subject=? and revoked_at is null",
                    f.school(),f.guardian())).isEqualTo(2);
                assertThat(count(c,"select count(*) from school_membership where school_id=? and active",f.school())).isEqualTo(2);
            }
            assertThat(count(c,"select count(*) from school_withdrawal_intent where school_id=? and student_id=? and scope='PLACEMENT' and scope_key=? and year_id=? and class_id=?",a.school(),LEARNER,YEAR,YEAR,CLASS)).isEqualTo(1);
            assertThat(count(c,"select count(*) from school_withdrawal_intent where school_id=? and student_id=? and scope='SCHOOL' and scope_key=? and year_id is null and class_id is null",b.school(),LEARNER,LEARNER)).isEqualTo(1);
        }
    }

    private void assertDormant()throws Exception{
        for(String key:List.of("eduverse.withdrawal.lifecycle-enabled","eduverse.withdrawal.lifecycle-routes-enabled",
            "eduverse.withdrawal.cross-domain-gates-approved","eduverse.withdrawal.placement-guard-enabled",
            "eduverse.withdrawal.attendance-guard-enabled"))
            assertThat(environment.getProperty(key,Boolean.class,false)).as(key).isFalse();
        try(var c=owner()){
            assertThat(count(c,"select count(*) from school_module_catalog where module_key in ('withdrawal','enrollment_withdrawal')")).isZero();
            assertThat(count(c,"select count(*) from permission_catalog where permission like 'withdrawal.%' or permission like 'enrollment_withdrawal.%'")).isZero();
            for(String table:EVIDENCE_TABLES){
                for(String privilege:List.of("SELECT","INSERT","UPDATE","DELETE","TRUNCATE"))
                    assertThat(count(c,"select count(*) where has_table_privilege('edu_app',?,?)",table,privilege)).isZero();
                for(String privilege:List.of("SELECT","INSERT","UPDATE"))
                    assertThat(count(c,"select count(*) where has_any_column_privilege('edu_app',?,?)",table,privilege)).isZero();
            }
        }
    }

    private List<JsonNode> historical(Fixture f)throws Exception{
        return List.of(placements(f,LEARNER),placements(f,SIBLING),attendance(f,LEARNER),attendance(f,SIBLING));
    }
    private JsonNode placements(Fixture f,UUID student)throws Exception{
        String raw=mvc.perform(get("/api/v1/schools/"+f.school()+"/students/"+student+"/placements")
            .with(jwt().jwt(j->j.subject(f.staff()))))
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andReturn().getResponse().getContentAsString();
        return json.readTree(raw);
    }
    private JsonNode attendance(Fixture f,UUID student)throws Exception{
        String raw=mvc.perform(get("/api/v1/schools/"+f.school()+"/my-attendance/children/"+student)
            .param("from","2020-03-01").param("to","2020-03-31").with(jwt().jwt(j->j.subject(f.guardian()))))
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andReturn().getResponse().getContentAsString();
        return json.readTree(raw);
    }
    private void verifyExact(Fixture f,List<JsonNode> reads){
        var learner=reads.get(0);var sibling=reads.get(1);var learnerMark=reads.get(2);var siblingMark=reads.get(3);
        assertThat(learner.size()).isEqualTo(2);assertThat(sibling.size()).isEqualTo(1);
        assertThat(learner.get(0).size()).isEqualTo(7);
        assertThat(learner.get(0).get("yearId").asText()).isEqualTo(YEAR.toString());
        assertThat(learner.get(0).get("classId").asText()).isEqualTo(CLASS.toString());
        assertThat(learner.get(0).get("classLabel").asText()).isEqualTo(f.label()+" historical class");
        assertThat(learner.get(1).get("yearId").asText()).isEqualTo(OTHER_YEAR.toString());
        assertThat(learner.get(1).get("classId").asText()).isEqualTo(OTHER_CLASS.toString());
        assertThat(sibling.get(0).get("classId").asText()).isEqualTo(CLASS.toString());
        assertThat(learnerMark.size()).isEqualTo(1);assertThat(siblingMark.size()).isEqualTo(1);
        assertThat(learnerMark.get(0).size()).isEqualTo(6);
        assertThat(learnerMark.get(0).get("cursor").asText()).isEqualTo("2020-03-09~"+YEAR);
        assertThat(learnerMark.get(0).get("date").asText()).isEqualTo("2020-03-09");
        assertThat(learnerMark.get(0).get("status").asText()).isEqualTo(f.label().equals("Cedar")?"PRESENT":"LATE");
        assertThat(learnerMark.get(0).get("classLabel").asText()).isEqualTo(f.label()+" historical class");
        assertThat(siblingMark.get(0).get("status").asText()).isEqualTo("EXCUSED");
    }
    private void denied(Fixture a,Fixture b)throws Exception{
        for(var f:List.of(a,b)){
            var foreign=f==a?b:a;
            mvc.perform(get("/api/v1/schools/"+f.school()+"/students/"+LEARNER+"/placements")
                .with(jwt().jwt(j->j.subject(foreign.staff())))).andExpect(status().isForbidden());
            mvc.perform(get("/api/v1/schools/"+f.school()+"/my-attendance/children/"+LEARNER)
                .param("from","2020-03-01").param("to","2020-03-31")
                .with(jwt().jwt(j->j.subject(foreign.guardian())))).andExpect(status().isNotFound());
            mvc.perform(get("/api/v1/schools/"+f.school()+"/my-attendance/children/"+UNLINKED)
                .param("from","2020-03-01").param("to","2020-03-31")
                .with(jwt().jwt(j->j.subject(f.guardian())))).andExpect(status().isNotFound());
        }
    }

    private static Fixture fixture(String staff,String guardian,String label)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID();
        try(var c=owner()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic inert history','#164E63','UTC','en-IN',false)",school,"synth-withdraw-history-"+school);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'attendance',true,1)",school);
            exec(c,"insert into school_membership(school_id,subject) values (?,?),(?,?)",school,staff,school,guardian);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic historical reader')",school,role);
            exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'academics.read'),(?,?,'students.read')",school,role,school,role);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,staff,role);
            exec(c,"insert into student(school_id,id,student_number,display_name) values (?,?,'SYN-ONE','Synthetic learner'),(?,?,'SYN-TWO','Synthetic sibling'),(?,?,'SYN-THREE','Synthetic unlinked learner')",school,LEARNER,school,SIBLING,school,UNLINKED);
            exec(c,"insert into guardian_relationship(school_id,student_id,subject,verified_at) values (?,?,?,timestamptz '2019-01-01 00:00:00+00'),(?,?,?,timestamptz '2019-01-01 00:00:00+00')",school,LEARNER,guardian,school,SIBLING,guardian);
            exec(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic 2020',date '2020-01-01',date '2020-12-31'),(?,?,'Synthetic 2019',date '2019-01-01',date '2019-12-31')",school,YEAR,school,OTHER_YEAR);
            exec(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,?,'A'),(?,?,?,?,'B')",
                school,YEAR,CLASS,label+" historical class",school,OTHER_YEAR,OTHER_CLASS,label+" other year class");
            exec(c,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?),(?,?,?,?),(?,?,?,?)",
                school,YEAR,LEARNER,CLASS,school,YEAR,SIBLING,CLASS,school,OTHER_YEAR,LEARNER,OTHER_CLASS);
            exec(c,"insert into class_attendance(school_id,year_id,class_id,student_id,session_date,status,revision) values (?,?,?,?,date '2020-03-09',?,1),(?,?,?,?,date '2020-03-09','EXCUSED',1)",
                school,YEAR,CLASS,LEARNER,label.equals("Cedar")?"PRESENT":"LATE",school,YEAR,CLASS,SIBLING);
            c.commit();
        }
        return new Fixture(school,staff,guardian,label);
    }
    private static void insertEvidence(Connection c,Fixture f,String scope,UUID key,UUID year,UUID clazz)throws Exception{
        exec(c,"insert into school_withdrawal_intent(school_id,student_id,id,scope,scope_key,year_id,class_id) values (?,?,?,?,?,?,?)",
            f.school(),LEARNER,INTENT,scope,key,year,clazz);
        exec(c,"""
            insert into school_withdrawal_intent_revision(school_id,student_id,intent_id,revision,prior_revision,
                author_subject,reviewed_on,reviewed_timezone,recorded_at,effective_on,effective_onset)
            values (?,?,?,1,null,'synthetic-owner-fixture-author',date '2020-03-08','UTC',
                timestamptz '2020-03-08 10:00:00+00',date '2020-03-10',timestamptz '2020-03-10 00:00:00+00')
            """,f.school(),LEARNER,INTENT);
        exec(c,"""
            insert into school_withdrawal_approval_evidence(school_id,student_id,intent_id,id,scope,scope_key,intent_revision,
                author_subject,reviewed_on,reviewed_timezone,intent_recorded_at,reviewer_subject,approved_at)
            values (?,?,?,?,?,?,1,'synthetic-owner-fixture-author',date '2020-03-08','UTC',
                timestamptz '2020-03-08 10:00:00+00','synthetic-owner-fixture-reviewer',timestamptz '2020-03-08 11:00:00+00')
            """,f.school(),LEARNER,INTENT,EVIDENCE,scope,key);
    }
    private static List<String> snapshot(Fixture f)throws Exception{
        var result=new ArrayList<String>();
        try(var c=owner()){
            for(String table:RETAINED){
                try(var p=c.prepareStatement("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                    p.setObject(1,f.school());try(var r=p.executeQuery()){r.next();result.add(r.getString(1));}
                }
            }
        }
        return List.copyOf(result);
    }
    private static Connection owner()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static void exec(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static long count(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var r=p.executeQuery()){r.next();return r.getLong(1);}}
    }
    private static UUID id(int n){return UUID.fromString("a17c0000-8f27-4018-8000-%012d".formatted(n));}
}
