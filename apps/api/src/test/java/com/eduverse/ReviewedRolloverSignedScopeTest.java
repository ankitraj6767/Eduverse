package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.LinkOption;
import java.nio.file.attribute.PosixFilePermission;
import java.sql.Connection;
import java.sql.DriverManager;
import java.util.List;
import java.util.ArrayList;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.util.Set;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.autoconfigure.web.servlet.MockMvcPrint;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.RequestPostProcessor;
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

/** One exact V129 action with real bearer filter in the opt-in signed lane;
 * ordinary PG suite exercises identical persisted scope using synthetic claims.
 * No independent approval, cohort, withdrawal, device or real-school qualification.
 */
@SpringBootTest
@AutoConfigureMockMvc(print=MockMvcPrint.NONE,printOnlyOnFailure=false)
@Import(ReviewedRolloverSignedScopeTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class ReviewedRolloverSignedScopeTest {
    private static final String APPLY="academic_rollover.apply",ACTOR="river",PREVIEW="sky",OTHER="grove",FOREIGN="curriculum-reviewer";
    private static final UUID A=id(1),B=id(2),SOURCE=id(101),TARGET=id(102),SOURCE_CLASS=id(103),OTHER_SOURCE=id(104),
        TARGET_CLASS=id(105),ALT=id(106),STUDENT=id(107),ROLE=id(108),OTHER_ROLE=id(109),PREVIEW_ROLE=id(110),
        TERM=id(113),SUBJECT=id(114),EXAM=id(115),PLAN=id(116),INVOICE=id(117);
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @Value("${eduverse.qa.profile.signed:false}") boolean signed;
    @Value("${eduverse.qa.profile.token.file:}") String tokenFile;
    private JsonNode tokens;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{
        @Bean
        @ConditionalOnProperty(name="eduverse.qa.profile.signed",havingValue="false",matchIfMissing=true)
        JwtDecoder decoder(){return token->{throw new JwtException("Injected synthetic claims only");};}
    }
    @Test void exactCallerReviewedPromotionPreservesHistoricalRecordsAndPeerSchool()throws Exception{
        loadTokens();
        // Use already-migrated V129 catalogue, never register a permission.
        try(var c=db();var p=c.prepareStatement("select count(*) from permission_catalog where permission=?")){
            p.setString(1,APPLY);try(var rows=p.executeQuery()){rows.next();assertThat(rows.getInt(1)).isEqualTo(1);}
        }
        try(var c=db();var p=c.prepareStatement("select count(*) from school_module_catalog where module_key='academic_rollover' and not default_enabled")){
            try(var rows=p.executeQuery()){rows.next();assertThat(rows.getInt(1)).isEqualTo(1);}
        }
        seed(A,"Asia/Kolkata");seed(B,"Europe/London");
        var before=snapshot(A);var peerBefore=snapshot(B);
        review(A,ACTOR).andExpect(status().isForbidden());
        apply(A,SOURCE_CLASS,ACTOR,body("0".repeat(64))).andExpect(status().isForbidden());
        assertThat(snapshot(A)).isEqualTo(before);
        // Explicit scoped fixture settings only; no deployed flags or roles.
        try(var c=db()){
            for(var school:List.of(A,B))execute(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'academic_rollover',true,1)",school);
        }
        var peerAuthority=authority(B);
        String approved=proof(A,ACTOR),other=proof(A,OTHER),peerProof=proof(B,ACTOR);
        assertThat(approved).matches("[0-9a-f]{64}").isNotEqualTo(other).isNotEqualTo(peerProof);
        proof(B,FOREIGN);
        review(A,PREVIEW).andExpect(status().isOk()).andExpect(jsonPath("$.applyAvailable").value(false))
            .andExpect(header().string("Cache-Control","no-store"));
        review(A,FOREIGN).andExpect(status().isForbidden());
        mvc.perform(get(exact(A,SOURCE_CLASS)).param("targetYearId",TARGET.toString()).param("targetClassId",TARGET_CLASS.toString()))
            .andExpect(status().isUnauthorized());
        apply(A,SOURCE_CLASS,PREVIEW,body(approved)).andExpect(status().isForbidden());
        apply(A,SOURCE_CLASS,FOREIGN,body(approved)).andExpect(status().isForbidden());
        apply(A,SOURCE_CLASS,OTHER,body(approved)).andExpect(status().isConflict());
        apply(B,SOURCE_CLASS,ACTOR,body(approved)).andExpect(status().isConflict());
        apply(A,OTHER_SOURCE,ACTOR,body(approved)).andExpect(status().isNotFound());
        try(var c=db()){execute(c,"delete from role_permission where school_id=? and role_id=? and permission=?",A,OTHER_ROLE,APPLY);}
        apply(A,SOURCE_CLASS,OTHER,body(other)).andExpect(status().isForbidden());
        review(A,OTHER).andExpect(status().isOk()).andExpect(jsonPath("$.applyAvailable").value(false));
        assertThat(snapshot(A)).isEqualTo(before);assertThat(snapshot(B)).isEqualTo(peerBefore);
        var historical=history(A);var activeAuthority=authority(A);
        var accepted=json.readTree(apply(A,SOURCE_CLASS,ACTOR,body(approved)).andExpect(status().isCreated())
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.schoolId").value(A.toString())).andExpect(jsonPath("$.studentId").value(STUDENT.toString()))
            .andExpect(jsonPath("$.sourceYearId").value(SOURCE.toString())).andExpect(jsonPath("$.sourceClassId").value(SOURCE_CLASS.toString()))
            .andExpect(jsonPath("$.targetYearId").value(TARGET.toString())).andExpect(jsonPath("$.targetClassId").value(TARGET_CLASS.toString()))
            .andReturn().getResponse().getContentAsByteArray());
        assertThat(accepted.size()).isEqualTo(7);
        var instant=OffsetDateTime.parse(accepted.path("promotedAt").asText()).toInstant();
        try(var c=db();var p=c.prepareStatement("select promoted_at from student_promotion where school_id=? and student_id=? and source_year_id=? and target_year_id=? and target_class_id=?")){
            p.setObject(1,A);p.setObject(2,STUDENT);p.setObject(3,SOURCE);p.setObject(4,TARGET);p.setObject(5,TARGET_CLASS);
            try(var rows=p.executeQuery()){assertThat(rows.next()).isTrue();assertThat(rows.getObject(1,OffsetDateTime.class).toInstant()).isEqualTo(instant);assertThat(rows.next()).isFalse();}
        }
        assertThat(scalar(A,"select count(*)::text from student_placement where school_id=?")).isEqualTo("2");
        assertThat(scalar(A,"select count(*)::text from student_placement where school_id=? and student_id='"+STUDENT+"' and year_id='"+TARGET+"' and class_id='"+TARGET_CLASS+"'")).isEqualTo("1");
        assertThat(scalar(A,"select count(*)::text from student_promotion where school_id=?")).isEqualTo("1");
        try(var c=db()){
            for(String action:List.of("academic.student.placed","academic.student.promoted")){
                try(var p=c.prepareStatement("select count(*) from audit_event where school_id=? and actor_subject=? and action=? and resource_id=? and target_resource_id=?")){
                    p.setObject(1,A);p.setString(2,subject(ACTOR));p.setString(3,action);p.setObject(4,STUDENT);p.setObject(5,TARGET_CLASS);
                    try(var rows=p.executeQuery()){rows.next();assertThat(rows.getInt(1)).isEqualTo(1);}
                }
            }
        }
        assertThat(scalar(A,"select count(*)::text from audit_event where school_id=?")).isEqualTo("2");
        assertThat(history(A)).isEqualTo(historical);
        var after=snapshot(A);
        apply(A,SOURCE_CLASS,ACTOR,body(approved)).andExpect(status().isConflict()).andExpect(jsonPath("$.promotedAt").doesNotExist());
        review(A,ACTOR).andExpect(status().isConflict());
        assertThat(snapshot(A)).isEqualTo(after);assertThat(snapshot(B)).isEqualTo(peerBefore);
        // The peer reviewed proof is still exact and current; no mutation there.
        assertThat(proof(B,ACTOR)).matches("[0-9a-f]{64}");
        assertThat(authority(A)).isEqualTo(activeAuthority);assertThat(authority(B)).isEqualTo(peerAuthority);
    }

    private void loadTokens()throws Exception{
        String requested=System.getenv("EDUVERSE_QA_PROFILE_SIGNED");
        if(requested!=null&&(!List.of("true","false").contains(requested)||Boolean.parseBoolean(requested)!=signed))
            throw new IllegalStateException("Signed profile mode mismatch");
        if(!signed){
            if(!tokenFile.isEmpty())throw new IllegalStateException("Signed profile fixture requires signed mode");
            return;
        }
        try{
            // The launcher must create its own disposable synthetic realm and
            // mode-0600 fixture in a private real directory, not a live token.
            Path file=Path.of(tokenFile).toAbsolutePath().normalize();
            if(!file.equals(file.toRealPath())||!file.getParent().getFileName().toString().startsWith("eduverse-school-profiles-")||
                !file.getFileName().toString().equals("bearers.json")||!Files.isRegularFile(file,LinkOption.NOFOLLOW_LINKS)||
                Files.size(file)<1||Files.size(file)>65_536||
                !Files.getPosixFilePermissions(file).equals(Set.of(PosixFilePermission.OWNER_READ,PosixFilePermission.OWNER_WRITE))||
                !Files.getPosixFilePermissions(file.getParent()).equals(Set.of(PosixFilePermission.OWNER_READ,PosixFilePermission.OWNER_WRITE,PosixFilePermission.OWNER_EXECUTE)))
                throw new IllegalStateException();
            try(var input=Files.newInputStream(file)){tokens=json.readTree(input);}
            if(tokens==null||!tokens.isObject()||tokens.size()!=4||
                List.of("river","sky","grove","curriculum-reviewer").stream().anyMatch(k->!tokens.path(k).isTextual()||
                    !tokens.path(k).asText().matches("[A-Za-z0-9_-]+\\.[A-Za-z0-9_-]+\\.[A-Za-z0-9_-]+")))
                throw new IllegalStateException();
        }catch(Exception rejected){throw new IllegalStateException("Missing private disposable signed profile fixture");}
    }
    private String subject(String key){
        int n=switch(key){case ACTOR->1;case PREVIEW->2;case OTHER->3;case FOREIGN->4;default->throw new IllegalArgumentException();};
        return signed?new UUID(0xd15c201000004000L,0x8000000000000080L+n).toString():"synthetic-signed-rollover-"+key;
    }
    private RequestPostProcessor actor(String key){
        if(!signed)return jwt().jwt(t->t.subject(subject(key)));
        return request->{request.addHeader("Authorization","Bearer "+tokens.path(key).asText());return request;};
    }
    private ResultActions review(UUID school,String actor)throws Exception{
        return mvc.perform(get(exact(school,SOURCE_CLASS)).with(actor(actor))
            .param("targetYearId",TARGET.toString()).param("targetClassId",TARGET_CLASS.toString()));
    }
    private String proof(UUID school,String actor)throws Exception{
        var body=review(school,actor).andExpect(status().isOk()).andExpect(jsonPath("$.applyAvailable").value(true))
            .andReturn().getResponse().getContentAsString();
        return json.readTree(body).get("fingerprint").asText();
    }
    private ResultActions apply(UUID school,UUID sourceClass,String actor,String body)throws Exception{
        return mvc.perform(post(exact(school,sourceClass)+"/apply").with(actor(actor))
            .contentType(MediaType.APPLICATION_JSON).content(body));
    }
    private static String root(UUID school){return "/api/v1/schools/"+school;}
    private static String exact(UUID school,UUID sourceClass){
        return root(school)+"/academic-years/"+SOURCE+"/classes/"+sourceClass+"/rollover-review/students/"+STUDENT;
    }
    private static String body(String proof){return "{\"targetYearId\":\""+TARGET+"\",\"targetClassId\":\""+TARGET_CLASS+
        "\",\"fingerprint\":\""+proof+"\",\"confirmed\":true}";}

    private void seed(UUID school,String zone)throws Exception{
        LocalDate today;
        try(var c=db();var p=c.prepareStatement("select (clock_timestamp() at time zone ?)::date")){
            p.setString(1,zone);try(var rows=p.executeQuery()){rows.next();today=rows.getObject(1,LocalDate.class);}
        }
        try(var c=db()){
            execute(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic school','#123456',?,'en-IN',false)",
                school,"synthetic-signed-rollover-"+school.toString().substring(34),zone);
            year(c,school,SOURCE,"Source year",today.minusDays(60),today.minusDays(2));
            year(c,school,TARGET,"Target year",today.plusDays(10),today.plusDays(150));
            clazz(c,school,SOURCE,SOURCE_CLASS,"Source class");clazz(c,school,SOURCE,OTHER_SOURCE,"Other source");
            clazz(c,school,TARGET,TARGET_CLASS,"Target class");clazz(c,school,TARGET,ALT,"Alternative target");
            execute(c,"insert into student(school_id,id,student_number,display_name) values (?,?,'SYNTH','Synthetic learner')",school,STUDENT);
            place(c,school,SOURCE,SOURCE_CLASS);
            execute(c,"insert into class_attendance(school_id,year_id,class_id,session_date,student_id,status,revision) values (?,?,?,?,?,'PRESENT',1)",
                school,SOURCE,SOURCE_CLASS,today.minusDays(4),STUDENT);
            execute(c,"insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values (?,?,?,'Synthetic term',?,?)",
                school,SOURCE,TERM,today.minusDays(50),today.minusDays(3));
            execute(c,"insert into academic_subject(school_id,year_id,id,code,label) values (?,?,?,'SYNTH','Synthetic subject')",school,SOURCE,SUBJECT);
            execute(c,"insert into exam_session(school_id,year_id,term_id,class_id,subject_id,id,title,exam_on,starts_minute,ends_minute) values (?,?,?,?,?,?,'Synthetic exam',?,540,600)",
                school,SOURCE,TERM,SOURCE_CLASS,SUBJECT,EXAM,today.minusDays(4));
            execute(c,"insert into exam_mark_policy(school_id,exam_id,maximum_points) values (?,?,100)",school,EXAM);
            execute(c,"insert into exam_mark(school_id,exam_id,year_id,class_id,student_id) values (?,?,?,?,?)",school,EXAM,SOURCE,SOURCE_CLASS,STUDENT);
            execute(c,"insert into exam_mark_version(school_id,exam_id,student_id,version,mark_status,points) values (?,?,?,1,'SCORED',72)",school,EXAM,STUDENT);
            execute(c,"update exam_mark set revision=1,current_version=1 where school_id=? and exam_id=? and student_id=?",school,EXAM,STUDENT);
            execute(c,"insert into fee_plan(school_id,id,year_id,class_id,label,currency) values (?,?,?,?,'Synthetic fees','INR')",school,PLAN,SOURCE,SOURCE_CLASS);
            execute(c,"insert into fee_invoice(school_id,id,plan_id,student_id,reference,currency) values (?,?,?,?,'SYNTH-001','INR')",school,INVOICE,PLAN,STUDENT);
            execute(c,"insert into fee_invoice_line(school_id,invoice_id,position,label,amount_minor,due_on) values (?,?,1,'Synthetic fee',1000,?)",school,INVOICE,today.minusDays(20));
            grant(c,school,ACTOR,ROLE,true);
            if(school.equals(A)){grant(c,school,OTHER,OTHER_ROLE,true);grant(c,school,PREVIEW,PREVIEW_ROLE,false);}
            else grant(c,school,FOREIGN,OTHER_ROLE,true);
        }
    }
    private static void year(Connection c,UUID school,UUID year,String label,LocalDate from,LocalDate to)throws Exception{
        execute(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,?,?,?)",school,year,label,from,to);
    }
    private static void clazz(Connection c,UUID school,UUID year,UUID cls,String label)throws Exception{
        execute(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,?,'A')",school,year,cls,label);
    }
    private static void place(Connection c,UUID school,UUID year,UUID cls)throws Exception{
        execute(c,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,year,STUDENT,cls);
    }
    private void grant(Connection c,UUID school,String key,UUID role,boolean apply)throws Exception{
        String actor=subject(key);
        execute(c,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
        execute(c,"insert into school_role(school_id,id,label) values (?,?,?)",school,role,actor);
        execute(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,actor,role);
        for(String grant:List.of("academic_rollover.preview","academics.manage","students.read"))
            execute(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,grant);
        if(apply)execute(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,APPLY);
    }
    private static List<String> snapshot(UUID school)throws Exception{
        var result=new ArrayList<String>();
        for(String table:List.of("student_placement","student_promotion","audit_event"))
            result.add(fingerprint(school,table,""));
        result.addAll(history(school));
        return List.copyOf(result);
    }
    private static List<String> authority(UUID school)throws Exception{
        var result=new ArrayList<String>();
        for(String table:List.of("school_membership","school_role","membership_role","role_permission","school_module_setting"))
            result.add(fingerprint(school,table,""));
        return List.copyOf(result);
    }
    private static List<String> history(UUID school)throws Exception{
        var result=new ArrayList<String>();
        result.add(fingerprint(school,"student_placement"," and year_id='"+SOURCE+"'"));
        for(String table:List.of("student","academic_year","academic_class","academic_term","academic_subject","class_attendance","exam_session","exam_mark_policy","exam_mark","exam_mark_version","fee_plan","fee_plan_line","fee_invoice","fee_invoice_line"))
            result.add(fingerprint(school,table,""));
        return List.copyOf(result);
    }
    private static String fingerprint(UUID school,String table,String extra)throws Exception{
        return scalar(school,"select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?"+extra);
    }
    private static String scalar(UUID school,String sql)throws Exception{
        try(var c=db();var p=c.prepareStatement(sql)){
            p.setObject(1,school);
            try(var rows=p.executeQuery()){if(!rows.next())throw new AssertionError("Missing snapshot");return rows.getString(1);}
        }
    }
    private static Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static void execute(Connection c,String sql,Object... args)throws Exception{
        try(var p=c.prepareStatement(sql)){
            for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);
            p.execute();
        }
    }
    private static UUID id(int value){return new UUID(0xa145000000004000L,0x8000000000000000L+value);}
}
