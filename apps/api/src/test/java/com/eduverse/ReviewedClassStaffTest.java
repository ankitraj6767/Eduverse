package com.eduverse;

import java.sql.Connection;
import java.sql.DriverManager;
import java.util.UUID;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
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

@SpringBootTest(properties="eduverse.class-staff.reviewed-enabled=true")
@AutoConfigureMockMvc
@Import(ReviewedClassStaffTest.ClaimsOnly.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class ReviewedClassStaffTest{
    private static final UUID A=id(1),B=id(2),YEAR=id(3),ABA=id(4),RACE=id(5),ROLE=id(6),ISSUER_WAIT=id(7),TARGET_WAIT=id(8),DISABLED=id(9),LEGACY_WAIT=id(10),UTF8=id(11);
    private static final String ADMIN="reviewed-class-staff-admin",OTHER="reviewed-class-staff-other",TARGET="reviewed-class-staff-target";
    private static final String MANAGE="academics.class-staff.manage";
    @Autowired MockMvc mvc;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic injected principal only");};}
    }
    @BeforeAll void seed()throws Exception{
        try(var db=owner()){
            db.setAutoCommit(false);
            for(UUID school:new UUID[]{A,B}){
                execute(db,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic reviewed staff','#164E63','UTC','en-IN',false)",school,"reviewed-class-staff-"+school.toString().substring(34));
                execute(db,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',date '2031-01-01',date '2031-12-31')",school,YEAR);
                execute(db,"insert into school_role(school_id,id,label) values (?,?,'Synthetic manager')",school,ROLE);
                for(String permission:new String[]{MANAGE,"academics.manage","academics.read","schools.roles.manage","students.read","attendance.read","attendance.manage"})
                    execute(db,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,ROLE,permission);
                for(String actor:new String[]{ADMIN,OTHER,TARGET,ADMIN+"?",TARGET+"?",TARGET+"🙂"}){
                    execute(db,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
                    if(actor.equals(ADMIN)||actor.equals(OTHER)||actor.equals(ADMIN+"?"))execute(db,"insert into membership_role values (?,?,?)",school,actor,ROLE);
                }
                for(UUID clazz:new UUID[]{ABA,RACE,ISSUER_WAIT,TARGET_WAIT,DISABLED,LEGACY_WAIT,UTF8})
                    execute(db,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,?,'SYNTH')",school,YEAR,clazz,"Synthetic class "+clazz.toString().substring(34));
                execute(db,"insert into class_staff values (?,?,?,?,false)",school,YEAR,ABA,TARGET);
                execute(db,"insert into class_staff values (?,?,?,?,true)",school,YEAR,DISABLED,TARGET);
                execute(db,"insert into class_staff values (?,?,?,?,false)",school,YEAR,LEGACY_WAIT,TARGET);
            }
            db.commit();
        }
    }
    @Test void legacyAndReviewedTransitionsPreserveABAAndImmutableHistoricalReceipt()throws Exception{
        inspect(A,ABA,0,"VIEW");
        legacy(put(path(A,ABA)),ADMIN,"{\"subject\":\""+TARGET+"\",\"canMarkAttendance\":false}").andExpect(status().isNoContent());
        counts(A,ABA,0,0,0);
        legacy(delete(path(A,ABA)),ADMIN,"{\"subject\":\""+TARGET+"\"}").andExpect(status().isNoContent());
        inspect(A,ABA,1,"ABSENT");
        legacy(put(path(A,ABA)),ADMIN,"{\"subject\":\""+TARGET+"\",\"canMarkAttendance\":false}").andExpect(status().isNoContent());
        inspect(A,ABA,2,"VIEW");
        UUID op=id(20);
        issue(A,ABA,ADMIN,op,0,"VIEW","MARK").andExpect(status().isConflict());
        issue(A,ABA,ADMIN,op,2,"VIEW","VIEW").andExpect(status().isConflict());
        counts(A,ABA,2,0,2);
        var saved=issue(A,ABA,ADMIN,op,2,"VIEW","MARK").andExpect(status().isCreated())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.resultRevision").value(3))
            .andExpect(jsonPath("$.expectedState").value("VIEW")).andExpect(jsonPath("$.desiredState").value("MARK"))
            .andReturn().getResponse().getContentAsString();
        inspect(A,ABA,3,"MARK");
        assertThat(issue(A,ABA,ADMIN,op,2,"VIEW","MARK").andExpect(status().isOk()).andReturn().getResponse().getContentAsString()).isEqualTo(saved);
        issue(A,ABA,OTHER,op,2,"VIEW","MARK").andExpect(status().isConflict());
        mvc.perform(get(review(A,ABA)+"/"+op).with(auth(OTHER))).andExpect(status().isNotFound());
        mvc.perform(get(review(A,RACE)+"/"+op).with(auth(ADMIN))).andExpect(status().isNotFound());
        mvc.perform(get(review(B,ABA)+"/"+op).with(auth(ADMIN))).andExpect(status().isNotFound());
        legacy(delete(path(A,ABA)),ADMIN,"{\"subject\":\""+TARGET+"\"}").andExpect(status().isNoContent());
        inspect(A,ABA,4,"ABSENT");
        try(var db=owner()){execute(db,"update school_membership set active=false where school_id=? and subject=?",A,TARGET);}
        try{
            assertThat(mvc.perform(get(review(A,ABA)+"/"+op).with(auth(ADMIN))).andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString()).isEqualTo(saved);
            assertThat(issue(A,ABA,ADMIN,op,2,"VIEW","MARK").andExpect(status().isOk()).andReturn()
                .getResponse().getContentAsString()).isEqualTo(saved);
        }finally{try(var db=owner()){execute(db,"update school_membership set active=true where school_id=? and subject=?",A,TARGET);}}
        counts(A,ABA,4,1,4);
        inspect(B,ABA,0,"VIEW");counts(B,ABA,0,0,0);
    }
    @Test void sameOperationConcurrentAndStaleNewOperation()throws Exception{
        UUID op=id(30);
        try(var blocker=owner();var workers=Executors.newFixedThreadPool(2)){
            blocker.setAutoCommit(false);
            execute(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:class-staff-reviewed:"+A+":"+op);
            var one=workers.submit(()->issue(A,RACE,ADMIN,op,0,"ABSENT","VIEW").andReturn().getResponse());
            var two=workers.submit(()->issue(A,RACE,ADMIN,op,0,"ABSENT","VIEW").andReturn().getResponse());
            try{await(blocker,"class_staff_operation_lock");}finally{blocker.rollback();}
            var a=one.get(15,TimeUnit.SECONDS);var b=two.get(15,TimeUnit.SECONDS);
            assertThat(java.util.List.of(a.getStatus(),b.getStatus())).containsExactlyInAnyOrder(201,200);
            assertThat(a.getContentAsString()).isEqualTo(b.getContentAsString());
        }
        issue(A,RACE,ADMIN,id(31),0,"ABSENT","MARK").andExpect(status().isConflict());
        counts(A,RACE,1,1,1);
    }
    @Test void lateTargetAndIssuerFkWaitsRollbackEverything()throws Exception{
        waitAndRevoke(TARGET_WAIT,id(40),TARGET,"insert into class_staff(",403);
        waitAndRevoke(ISSUER_WAIT,id(41),ADMIN,"insert into class_staff_reviewed_operation",403);
    }
    @Test void legacyRevokeRechecksAuthorityAfterNewLedgerForeignKeyWaitAndStillCleansInactiveTarget()throws Exception{
        String body="{\"subject\":\""+TARGET+"\"}";
        try(var blocker=owner();var worker=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            execute(blocker,"select subject from school_membership where school_id=? and subject=? for update",A,TARGET);
            var waiting=worker.submit(()->legacy(delete(path(A,LEGACY_WAIT)),ADMIN,body).andReturn().getResponse());
            boolean removed=false;
            try{
                // DELETE of the old referencing row needs no new target
                // FK check; the append-only history insertion does.
                await(blocker,"insert into class_staff_transition");
                try(var other=owner()){
                    execute(other,"delete from role_permission where school_id=? and role_id=? and permission=?",A,ROLE,MANAGE);
                    removed=true;
                }
                blocker.rollback();
                assertThat(waiting.get(15,TimeUnit.SECONDS).getStatus()).isEqualTo(403);
                counts(A,LEGACY_WAIT,0,0,0);
                try(var db=owner()){
                    assertThat(count(db,"select count(*) from class_staff where school_id=? and class_id=? and subject=?",A,LEGACY_WAIT,TARGET)).isEqualTo(1);
                }
            }finally{
                blocker.rollback();
                if(removed)try(var db=owner()){execute(db,"insert into role_permission values (?,?,?)",A,ROLE,MANAGE);}
            }
        }
        try(var db=owner()){execute(db,"update school_membership set active=false where school_id=? and subject=?",A,TARGET);}
        try{
            legacy(delete(path(A,LEGACY_WAIT)),ADMIN,body).andExpect(status().isNoContent());
            legacy(delete(path(A,LEGACY_WAIT)),ADMIN,body).andExpect(status().isNoContent());
            counts(A,LEGACY_WAIT,1,0,1);
        }finally{try(var db=owner()){execute(db,"update school_membership set active=true where school_id=? and subject=?",A,TARGET);}}
        inspect(A,LEGACY_WAIT,1,"ABSENT");
    }
    @Test void exactInputAndDisabledAttendanceDoesNotPreventReviewedRevoke()throws Exception{
        UUID op=id(50);String path=review(B,DISABLED);
        String valid=input(op,0,"MARK","ABSENT");
        for(String malformedActor:new String[]{ADMIN+(char)0,ADMIN+(char)0xd800})
            mvc.perform(get(path+"/inspection").param("subject",TARGET).with(auth(malformedActor))).andExpect(status().isUnauthorized());
        for(String body:new String[]{valid.replace("\"expectedRevision\":0","\"expectedRevision\":0.0"),
             valid.replace("\"expectedRevision\":0","\"expectedRevision\":0,\"expectedRevision\":0"),
             valid.replace("\"expectedRevision\":0","\"expectedRevision\":0,\"other\":true"),valid+" {}",
             valid.replace(TARGET,TARGET+"\\ud800"),valid.replace(op.toString(),op.toString().toUpperCase())})
            legacy(post(path),ADMIN,body).andExpect(status().isBadRequest());
        legacy(post(path).param("extra","1"),ADMIN,valid).andExpect(status().isBadRequest());
        try(var db=owner()){
            execute(db,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'attendance',false,1)",B);
        }
        issue(B,DISABLED,ADMIN,op,0,"MARK","VIEW").andExpect(status().isForbidden());
        issue(B,DISABLED,ADMIN,op,0,"MARK","ABSENT").andExpect(status().isCreated());
        inspect(B,DISABLED,1,"ABSENT");counts(B,DISABLED,1,1,1);
    }
    @Test void legacyMutationRejectsMalformedUtf16BeforeAliasingValidExactMemberOrActor()throws Exception{
        String alias=TARGET+"?",paired=TARGET+"🙂";
        String exact="{\"subject\":\""+alias+"\",\"canMarkAttendance\":true}";
        String malformed=TARGET+"\\ud800";
        String zero=TARGET+"\\u0000";
        legacy(put(path(A,UTF8)),ADMIN,"{\"subject\":\""+malformed+"\",\"canMarkAttendance\":true}")
            .andExpect(status().isBadRequest());
        legacy(put(path(A,UTF8)),ADMIN,"{\"subject\":\""+zero+"\",\"canMarkAttendance\":true}")
            .andExpect(status().isBadRequest());
        for(String actor:new String[]{ADMIN+(char)0xd800,ADMIN+(char)0})
            legacy(put(path(A,UTF8)),actor,exact).andExpect(status().isUnauthorized());
        counts(A,UTF8,0,0,0);

        // Literal '?' identities are valid, distinct exact members. Neither
        // malformed UTF-16 nor NUL may revoke their actual saved assignment.
        legacy(put(path(A,UTF8)),ADMIN+"?",exact).andExpect(status().isNoContent());
        legacy(delete(path(A,UTF8)),ADMIN,"{\"subject\":\""+malformed+"\"}").andExpect(status().isBadRequest());
        legacy(delete(path(A,UTF8)),ADMIN,"{\"subject\":\""+zero+"\"}").andExpect(status().isBadRequest());
        try(var db=owner()){
            assertThat(count(db,"select count(*) from class_staff where school_id=? and class_id=? and subject=? and can_mark_attendance",
                A,UTF8,alias)).isEqualTo(1);
        }
        counts(A,UTF8,1,0,1);
        // A correctly paired supplementary scalar remains valid end-to-end.
        legacy(put(path(A,UTF8)),ADMIN,"{\"subject\":\""+paired+"\",\"canMarkAttendance\":false}")
            .andExpect(status().isNoContent());
        mvc.perform(get(review(A,UTF8)+"/inspection").param("subject",paired).with(auth(ADMIN)))
            .andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1)).andExpect(jsonPath("$.state").value("VIEW"));
        try(var db=owner()){
            assertThat(count(db,"select count(*) from class_staff_transition where school_id=? and class_id=? and subject=? and before_state='ABSENT' and after_state='VIEW'",
                A,UTF8,paired)).isEqualTo(1);
        }
        counts(A,UTF8,2,0,2);
    }
    @Test void migrationEvidenceIsTenantScopedAppendOnlyAndPredecessorExact()throws Exception{
        try(var db=owner()){
            for(String table:new String[]{"class_staff_transition","class_staff_reviewed_operation"}){
                assertThat(count(db,"select count(*) from pg_class where relname=? and relrowsecurity and relforcerowsecurity",table)).isEqualTo(1);
                assertThat(count(db,"select case when has_table_privilege('edu_app',?,'UPDATE,DELETE,TRUNCATE') or has_any_column_privilege('edu_app',?,'UPDATE') then 1 else 0 end",table,table)).isZero();
            }
            db.setAutoCommit(false);
            execute(db,"insert into class_staff_transition values (?,?,?,?,1,null,'ABSENT','VIEW')",B,YEAR,RACE,TARGET);
            var checkpoint=db.setSavepoint();
            var mismatch=org.junit.jupiter.api.Assertions.assertThrows(java.sql.SQLException.class,()->execute(db,
                "insert into class_staff_transition values (?,?,?,?,2,1,'MARK','ABSENT')",B,YEAR,RACE,TARGET));
            assertThat(mismatch.getSQLState()).isEqualTo("23503");db.rollback(checkpoint);
            var missing=org.junit.jupiter.api.Assertions.assertThrows(java.sql.SQLException.class,()->execute(db,
                "insert into class_staff_transition values (?,?,?,?,3,null,'VIEW','MARK')",B,YEAR,RACE,TARGET));
            assertThat(missing.getSQLState()).isEqualTo("23514");db.rollback();
        }
    }
    private void waitAndRevoke(UUID cls,UUID op,String member,String query,int status)throws Exception{
        try(var blocker=owner();var worker=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            execute(blocker,"select subject from school_membership where school_id=? and subject=? for update",A,member);
            var waiting=worker.submit(()->issue(A,cls,ADMIN,op,0,"ABSENT","MARK").andReturn().getResponse());
            boolean removed=false;
            try{
                await(blocker,query);
                try(var other=owner()){execute(other,"delete from role_permission where school_id=? and role_id=? and permission=?",A,ROLE,MANAGE);removed=true;}
                blocker.rollback();
                assertThat(waiting.get(15,TimeUnit.SECONDS).getStatus()).isEqualTo(status);
                counts(A,cls,0,0,0);
                try(var db=owner()){assertThat(count(db,"select count(*) from class_staff where school_id=? and class_id=?",A,cls)).isZero();}
            }finally{
                blocker.rollback();
                if(removed)try(var other=owner()){execute(other,"insert into role_permission values (?,?,?)",A,ROLE,MANAGE);}
            }
        }
    }
    private void await(Connection blocker,String query)throws Exception{
        long pid=count(blocker,"select pg_backend_pid()");
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(blocker,"select count(*) from pg_stat_activity where ?=any(pg_blocking_pids(pid)) and query ilike ?",pid,"%"+query+"%")==0){
            if(System.nanoTime()>=deadline)throw new AssertionError("Expected exact class staff wait: "+query);
            Thread.sleep(25);execute(blocker,"select pg_stat_clear_snapshot()");
        }
    }
    private void counts(UUID school,UUID cls,int transitions,int operations,int audit)throws Exception{
        try(var db=owner()){
            assertThat(count(db,"select count(*) from class_staff_transition where school_id=? and class_id=?",school,cls)).isEqualTo(transitions);
            assertThat(count(db,"select count(*) from class_staff_reviewed_operation where school_id=? and class_id=?",school,cls)).isEqualTo(operations);
            assertThat(count(db,"select count(*) from audit_event where school_id=? and resource_id=? and action like 'academic.class-staff.%'",school,cls)).isEqualTo(audit);
        }
    }
    private void inspect(UUID school,UUID cls,long revision,String state)throws Exception{
        mvc.perform(get(review(school,cls)+"/inspection").param("subject",TARGET).with(auth(ADMIN)))
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.revision").value(revision)).andExpect(jsonPath("$.state").value(state));
    }
    private ResultActions issue(UUID school,UUID cls,String actor,UUID operation,long revision,String from,String to)throws Exception{
        return legacy(post(review(school,cls)),actor,input(operation,revision,from,to));
    }
    private static String input(UUID operation,long revision,String from,String to){
        return "{\"operationId\":\""+operation+"\",\"subject\":\""+TARGET+"\",\"expectedRevision\":"+revision+
            ",\"expectedState\":\""+from+"\",\"desiredState\":\""+to+"\"}";
    }
    private ResultActions legacy(MockHttpServletRequestBuilder request,String actor,String body)throws Exception{
        return mvc.perform(request.with(auth(actor)).contentType(MediaType.APPLICATION_JSON).content(body));
    }
    private static org.springframework.test.web.servlet.request.RequestPostProcessor auth(String actor){return jwt().jwt(j->j.subject(actor));}
    private static String path(UUID school,UUID cls){return "/api/v1/schools/"+school+"/academic-years/"+YEAR+"/classes/"+cls+"/staff";}
    private static String review(UUID school,UUID cls){return path(school,cls)+"/reviewed";}
    private static UUID id(int n){return UUID.fromString("a130f001-8f27-4018-8000-%012d".formatted(n));}
    private static Connection owner()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static long count(Connection db,String sql,Object...args)throws Exception{
        try(var p=db.prepareStatement(sql)){
            for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);
            try(var rows=p.executeQuery()){rows.next();return rows.getLong(1);}
        }
    }
    private static void execute(Connection db,String sql,Object...args)throws Exception{
        try(var p=db.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
}
