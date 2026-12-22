package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.time.LocalDate;
import java.time.ZoneOffset;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.AfterAll;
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
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

/**
 * Combined V129 + staged placement guard regression. No runtime V127 grant:
 * a local test setting must not bypass the missing ACL or take the shared
 * cutover gate after any outer reviewed-rollover domain lock.
 */
@SpringBootTest(properties={"eduverse.withdrawal.placement-guard-enabled=true",
    "eduverse.withdrawal.cross-domain-gates-approved=true"})
@AutoConfigureMockMvc
@Import(ReviewedRolloverWithdrawalGateTest.ClaimsOnly.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class ReviewedRolloverWithdrawalGateTest {
    private static final UUID SCHOOL=id(1),SOURCE=id(2),TARGET=id(3),SOURCE_CLASS=id(4),TARGET_CLASS=id(5),
        STUDENT=id(6),PRIOR=id(7),ROLE=id(8);
    private static final String ACTOR="synthetic-combined-rollover-withdrawal-manager";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic claims only");};}
    }
    @BeforeAll void seed()throws Exception{
        try(var owner=owner()){
            owner.setAutoCommit(false);
            LocalDate today=LocalDate.now(ZoneOffset.UTC);
            execute(owner,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,'synthetic-combined-rollover-withdrawal','Synthetic school','#164E63','UTC','en-IN',false)",SCHOOL);
            execute(owner,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic source',?,?),(?,?,'Synthetic target',?,?)",
                SCHOOL,SOURCE,today.minusDays(60),today.minusDays(2),SCHOOL,TARGET,today.plusDays(10),today.plusDays(90));
            execute(owner,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Source','A'),(?,?,?,'Target','A')",
                SCHOOL,SOURCE,SOURCE_CLASS,SCHOOL,TARGET,TARGET_CLASS);
            for(UUID student:List.of(STUDENT,PRIOR)){
                execute(owner,"insert into student(school_id,id,student_number,display_name) values (?,?,?,'Synthetic learner')",SCHOOL,student,"SYNTH-"+student.toString().substring(34));
                execute(owner,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",SCHOOL,SOURCE,student,SOURCE_CLASS);
            }
            execute(owner,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",SCHOOL,TARGET,PRIOR,TARGET_CLASS);
            execute(owner,"insert into student_promotion(school_id,student_id,source_year_id,target_year_id,target_class_id) values (?,?,?,?,?)",SCHOOL,PRIOR,SOURCE,TARGET,TARGET_CLASS);
            execute(owner,"insert into school_membership(school_id,subject) values (?,?)",SCHOOL,ACTOR);
            execute(owner,"insert into school_role(school_id,id,label) values (?,?,'Synthetic rollover manager')",SCHOOL,ROLE);
            execute(owner,"insert into membership_role values (?,?,?)",SCHOOL,ACTOR,ROLE);
            for(String grant:List.of("academic_rollover.apply","academic_rollover.preview","academics.manage","students.read"))
                execute(owner,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",SCHOOL,ROLE,grant);
            execute(owner,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'academic_rollover',true,1)",SCHOOL);
            owner.commit();
        }
    }
    @AfterAll void cleanup()throws Exception{
        try(var owner=owner()){
            owner.setAutoCommit(false);
            for(String table:List.of("audit_event","student_promotion","student_placement","membership_role","role_permission","school_role","school_membership",
                    "student","academic_class","academic_year","school_module_setting"))
                execute(owner,"delete from "+table+" where school_id=?",SCHOOL);
            execute(owner,"delete from school where id=?",SCHOOL);owner.commit();
        }
    }

    @Test void reviewedCallerWaitsOnCutoverBeforeEveryDomainLockAndNestedGuardCannotBypassAcl()throws Exception{
        List<String> before;
        try(var owner=owner()){
            for(String table:List.of("school_withdrawal_intent","school_withdrawal_intent_revision","school_withdrawal_approval_evidence"))
                assertThat(count(owner,"select count(*) where has_table_privilege('edu_app',?,'SELECT')",table)).isZero();
            before=snapshot(owner);
        }
        String exact="/api/v1/schools/"+SCHOOL+"/academic-years/"+SOURCE+"/classes/"+SOURCE_CLASS+"/rollover-review/students/"+STUDENT;
        String proof=json.readTree(mvc.perform(get(exact).with(jwt().jwt(j->j.subject(ACTOR)))
            .param("targetYearId",TARGET.toString()).param("targetClassId",TARGET_CLASS.toString()))
            .andExpect(status().isOk()).andExpect(jsonPath("$.applyAvailable").value(true))
            .andReturn().getResponse().getContentAsString()).get("fingerprint").asText();
        String body="{\"targetYearId\":\""+TARGET+"\",\"targetClassId\":\""+TARGET_CLASS+"\",\"fingerprint\":\""+proof+"\",\"confirmed\":true}";
        try(var blocker=owner();var worker=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            execute(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:enrollment-cutover:"+SCHOOL);
            var pending=worker.submit(()->mvc.perform(post(exact+"/apply").with(jwt().jwt(j->j.subject(ACTOR)))
                .contentType(MediaType.APPLICATION_JSON).content(body)).andReturn().getResponse().getStatus());
            try{
                await(blocker,"enrollment_cutover_lock");
                for(String key:List.of("roles:"+SCHOOL,"eduverse:school-module:"+SCHOOL+":academic_rollover",
                        "eduverse:academic-catalogue:"+SCHOOL,"eduverse:placement-writer:"+SCHOOL+":"+STUDENT,
                        "eduverse:promotion:"+SCHOOL+":"+SOURCE+":"+STUDENT))
                    assertThat(count(blocker,"select case when pg_try_advisory_xact_lock(hashtextextended(?,0)) then 1 else 0 end",key))
                        .as("outer lock not yet taken: "+key).isEqualTo(1);
            }finally{blocker.rollback();}
            // The fresh review is valid but the existing nested prospective
            // promotion guard still lacks V127 SELECT; no new write allowed.
            assertThat(pending.get(15,TimeUnit.SECONDS)).isEqualTo(503);
        }
        String prior="/api/v1/schools/"+SCHOOL+"/academic-years/"+SOURCE+"/students/"+PRIOR+"/promotion";
        String legacyBody="{\"targetYearId\":\""+TARGET+"\",\"targetClassId\":\""+TARGET_CLASS+"\"}";
        mvc.perform(put(prior).with(jwt().jwt(j->j.subject(ACTOR))).contentType(MediaType.APPLICATION_JSON).content(legacyBody))
            .andExpect(status().isOk()).andExpect(jsonPath("$.studentId").value(PRIOR.toString()));
        try(var owner=owner()){assertThat(snapshot(owner)).isEqualTo(before);}
    }
    private static List<String> snapshot(Connection db)throws Exception{
        var result=new ArrayList<String>();
        for(String table:List.of("student_placement","student_promotion","audit_event"))
            try(var p=db.prepareStatement("select coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                p.setObject(1,SCHOOL);try(var rows=p.executeQuery()){rows.next();result.add(rows.getString(1));}
            }
        return List.copyOf(result);
    }
    private static void await(Connection blocker,String part)throws Exception{
        long pid=count(blocker,"select pg_backend_pid()"),deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(blocker,"select count(*) from pg_stat_activity where ?=any(pg_blocking_pids(pid)) and query ilike ?",pid,"%"+part+"%")==0){
            if(System.nanoTime()>=deadline)throw new AssertionError("No expected reviewed rollover gate wait");
            Thread.sleep(25);execute(blocker,"select pg_stat_clear_snapshot()");
        }
    }
    private static Connection owner()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static long count(Connection db,String sql,Object...args)throws Exception{
        try(var p=db.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var rows=p.executeQuery()){rows.next();return rows.getLong(1);}}
    }
    private static void execute(Connection db,String sql,Object...args)throws Exception{
        try(var p=db.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static UUID id(int n){return UUID.fromString("a129f001-8f27-4018-8000-%012d".formatted(n));}
}
