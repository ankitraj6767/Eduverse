package com.eduverse;

import java.sql.Connection;
import java.sql.DriverManager;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.TestInstance;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.beans.factory.annotation.Autowired;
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
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc(print=MockMvcPrint.NONE,printOnlyOnFailure=false)
@Import(LearningDraftEditLateAuthorityTest.ClaimsOnly.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class LearningDraftEditLateAuthorityTest {
    private static final UUID MANAGE_LOSS=id(1),MEMBER_LOSS=id(2),ASSIGNMENT_LOSS=id(3),BROAD_LOSS=id(4),
        NORMAL_ASSIGNED=id(5),NORMAL_BROAD=id(6),YEAR=id(7),CLASS=id(8),PEER_CLASS=id(9),SUBJECT=id(10),
        COURSE=id(11),PEER_COURSE=id(12),LESSON=id(13),ROLE=id(14),FALLBACK_COURSE=id(15),FALLBACK_LESSON=id(16),ROW_LOSS=id(17);
    private static final String ACTOR="synthetic-learning-private-edit";
    @Autowired MockMvc mvc;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture only");};}
    }
    @BeforeAll void seed()throws Exception{
        try(var db=owner()){
            db.setAutoCommit(false);
            for(var school:List.of(MANAGE_LOSS,MEMBER_LOSS,ASSIGNMENT_LOSS,BROAD_LOSS,NORMAL_ASSIGNED,NORMAL_BROAD,FALLBACK_COURSE,FALLBACK_LESSON,ROW_LOSS)){
                boolean fallback=school.equals(FALLBACK_COURSE)||school.equals(FALLBACK_LESSON);
                boolean assigned=fallback||school.equals(MANAGE_LOSS)||school.equals(ASSIGNMENT_LOSS)||school.equals(NORMAL_ASSIGNED);
                execute(db,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic learning school','#164E63','UTC','en-IN',false)",
                    school,"synthetic-learning-edit-"+school.toString().substring(34));
                execute(db,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'learning',true,1)",school);
                execute(db,"insert into school_membership(school_id,subject) values (?,?)",school,ACTOR);
                execute(db,"insert into school_role(school_id,id,label) values (?,?,'Synthetic draft editor')",school,ROLE);
                execute(db,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,ACTOR,ROLE);
                execute(db,"insert into role_permission(school_id,role_id,permission) values (?,?,'learning.courses.manage')",school,ROLE);
                execute(db,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',date '2031-01-01',date '2031-12-31')",school,YEAR);
                execute(db,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A'),(?,?,?,'Synthetic peer class','B')",
                    school,YEAR,CLASS,school,YEAR,PEER_CLASS);
                execute(db,"insert into academic_subject(school_id,year_id,id,code,label) values (?,?,?,'TEST','Synthetic subject')",school,YEAR,SUBJECT);
                if(assigned)execute(db,"insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values (?,?,?,?,false)",school,YEAR,CLASS,ACTOR);
                if(!assigned||fallback)execute(db,"insert into role_permission(school_id,role_id,permission) values (?,?,'academics.manage')",school,ROLE);
                execute(db,"""
                    insert into learning_course(school_id,year_id,class_id,subject_id,id,title,summary)
                    values (?,?,?,?,?,'Synthetic original course','Synthetic original summary'),
                           (?,?,?,?,?,'Synthetic peer course','Synthetic peer summary')
                    """,school,YEAR,CLASS,SUBJECT,COURSE,school,YEAR,PEER_CLASS,SUBJECT,PEER_COURSE);
                execute(db,"insert into learning_lesson(school_id,course_id,id,position,title,body) values (?,?,?,1,'Synthetic original lesson','Synthetic original body'),(?,?,?,1,'Synthetic peer lesson','Synthetic peer body')",
                    school,COURSE,LESSON,school,PEER_COURSE,LESSON);
            }
            db.commit();
        }
    }
    @Test void assignedCourseEditLateManageLossRollsBack(){
        deniedAfterAuditWait(MANAGE_LOSS,false,"delete from role_permission where school_id=? and role_id=? and permission='learning.courses.manage'",MANAGE_LOSS,ROLE);
    }
    @Test void broadLessonEditLateMemberLossRollsBack(){
        deniedAfterAuditWait(MEMBER_LOSS,true,"update school_membership set active=false where school_id=? and subject=?",MEMBER_LOSS,ACTOR);
    }
    @Test void assignedLessonEditLateAssignmentLossRollsBack(){
        // Owner-only synthetic direct deletion exercises the final observation even
        // if an out-of-band assignment change does not participate in the advisory lock.
        deniedAfterAuditWait(ASSIGNMENT_LOSS,true,"delete from class_staff where school_id=? and year_id=? and class_id=? and subject=?",
            ASSIGNMENT_LOSS,YEAR,CLASS,ACTOR);
    }
    @Test void broadCourseEditLateAcademicManageLossRollsBack(){
        deniedAfterAuditWait(BROAD_LOSS,false,"delete from role_permission where school_id=? and role_id=? and permission='academics.manage'",BROAD_LOSS,ROLE);
    }
    private void deniedAfterAuditWait(UUID school,boolean lesson,String change,Object...args){
        try(var blocker=owner();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            execute(blocker,"lock table audit_event in access exclusive mode");
            var pending=pool.submit(()->edit(school,CLASS,COURSE,lesson,0).andReturn().getResponse().getStatus());
            try{
                await(blocker,"insert into audit_event");
                try(var other=owner()){
                    execute(other,change,args);
                }
            }finally{blocker.rollback();}
            assertThat(pending.get(15,TimeUnit.SECONDS)).isEqualTo(403);
            try(var db=owner()){
                assertThat(count(db,"select count(*) from learning_course where school_id=? and id=? and class_id=? and subject_id=? and state='DRAFT' and revision=0 and published_at is null and title='Synthetic original course' and summary='Synthetic original summary'",
                    school,COURSE,CLASS,SUBJECT)).isEqualTo(1);
                assertThat(count(db,"select count(*) from learning_lesson where school_id=? and course_id=? and id=? and position=1 and title='Synthetic original lesson' and body='Synthetic original body'",
                    school,COURSE,LESSON)).isEqualTo(1);
                assertUnchangedPeer(db,school);
                assertThat(count(db,"select count(*) from audit_event where school_id=? and action in ('learning.course.updated','learning.lesson.updated')",school)).isZero();
            }
        }catch(Exception failure){throw new IllegalStateException(failure);}
    }
    @Test void assignedAndBroadAuthorizedDraftEditsKeepExactSemantics()throws Exception{
        for(var school:List.of(NORMAL_ASSIGNED,NORMAL_BROAD)){
            edit(school,CLASS,COURSE,false,0).andExpect(status().isOk())
                .andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.state").value("DRAFT")).andExpect(jsonPath("$.revision").value(1))
                .andExpect(jsonPath("$.title").value("Synthetic changed course"))
                .andExpect(jsonPath("$.summary").value("Synthetic changed summary"));
            edit(school,CLASS,COURSE,true,0).andExpect(status().isConflict());
            edit(school,CLASS,COURSE,true,1).andExpect(status().isOk())
                .andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.position").value(1)).andExpect(jsonPath("$.title").value("Synthetic changed lesson"))
                .andExpect(jsonPath("$.body").value("Synthetic changed body"));
            edit(school,PEER_CLASS,COURSE,false,2).andExpect(school.equals(NORMAL_ASSIGNED)?status().isForbidden():status().isNotFound());
            try(var db=owner()){
                assertThat(count(db,"select count(*) from learning_course where school_id=? and id=? and class_id=? and subject_id=? and state='DRAFT' and revision=2 and published_at is null and title='Synthetic changed course' and summary='Synthetic changed summary'",
                    school,COURSE,CLASS,SUBJECT)).isEqualTo(1);
                assertThat(count(db,"select count(*) from learning_lesson where school_id=? and course_id=? and id=? and position=1 and title='Synthetic changed lesson' and body='Synthetic changed body'",
                    school,COURSE,LESSON)).isEqualTo(1);
                assertThat(count(db,"select count(*) from audit_event where school_id=? and actor_subject=? and resource_id=? and target_resource_id=? and action='learning.course.updated'",school,ACTOR,COURSE,CLASS)).isEqualTo(1);
                assertThat(count(db,"select count(*) from audit_event where school_id=? and actor_subject=? and resource_id=? and target_resource_id=? and action='learning.lesson.updated'",school,ACTOR,LESSON,COURSE)).isEqualTo(1);
                assertUnchangedPeer(db,school);
            }
        }
    }
    @Test void broadToSurvivingAssignedAuthorityAfterRowWaitNeverAcquiresNewClassLock()throws Exception{
        for(boolean lesson:List.of(false,true)){
            UUID school=lesson?FALLBACK_LESSON:FALLBACK_COURSE;
            try(var blocker=owner();var classBlocker=owner();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);classBlocker.setAutoCommit(false);
                execute(blocker,"select id from learning_course where school_id=? and id=? for update",school,COURSE);
                var pending=pool.submit(()->edit(school,CLASS,COURSE,lesson,0).andReturn().getResponse().getStatus());
                try{
                    await(blocker,"for update of c");
                    execute(classBlocker,"set local lock_timeout='5s'");
                    execute(classBlocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:class-staff:"+school+":"+YEAR+":"+CLASS+":"+ACTOR);
                    try(var other=owner()){
                        execute(other,"delete from role_permission where school_id=? and role_id=? and permission='academics.manage'",school,ROLE);
                    }
                    blocker.rollback();
                    // Current exact assigned manager still has authority. A
                    // second class advisory acquisition after the row would block.
                    assertThat(pending.get(10,TimeUnit.SECONDS)).isEqualTo(200);
                }finally{blocker.rollback();classBlocker.rollback();}
            }
            try(var db=owner()){
                assertThat(count(db,"select revision from learning_course where school_id=? and id=?",school,COURSE)).isEqualTo(1);
                assertThat(count(db,"select count(*) from audit_event where school_id=? and actor_subject=? and action=?",school,ACTOR,lesson?"learning.lesson.updated":"learning.course.updated")).isEqualTo(1);
                assertUnchangedPeer(db,school);
            }
        }
    }
    @Test void actualCourseRowWaitLateManageLossDeniesBeforeStaleRevisionAndLeavesHistory()throws Exception{
        try(var blocker=owner();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            execute(blocker,"select id from learning_course where school_id=? and id=? for update",ROW_LOSS,COURSE);
            var pending=pool.submit(()->edit(ROW_LOSS,CLASS,COURSE,false,99).andReturn().getResponse().getStatus());
            try{
                await(blocker,"for update of c");
                try(var other=owner()){
                    execute(other,"delete from role_permission where school_id=? and role_id=? and permission='learning.courses.manage'",ROW_LOSS,ROLE);
                }
            }finally{blocker.rollback();}
            assertThat(pending.get(15,TimeUnit.SECONDS)).isEqualTo(403);
        }
        try(var db=owner()){
            assertThat(count(db,"select count(*) from learning_course where school_id=? and id=? and state='DRAFT' and revision=0 and published_at is null and title='Synthetic original course' and summary='Synthetic original summary'",ROW_LOSS,COURSE)).isEqualTo(1);
            assertThat(count(db,"select count(*) from learning_lesson where school_id=? and course_id=? and id=? and position=1 and title='Synthetic original lesson' and body='Synthetic original body'",ROW_LOSS,COURSE,LESSON)).isEqualTo(1);
            assertThat(count(db,"select count(*) from audit_event where school_id=? and action in ('learning.course.updated','learning.lesson.updated')",ROW_LOSS)).isZero();
            assertUnchangedPeer(db,ROW_LOSS);
        }
    }
    private static void assertUnchangedPeer(Connection db,UUID school)throws Exception{
        assertThat(count(db,"select count(*) from learning_course where school_id=? and id=? and class_id=? and state='DRAFT' and revision=0 and published_at is null and title='Synthetic peer course' and summary='Synthetic peer summary'",school,PEER_COURSE,PEER_CLASS)).isEqualTo(1);
        assertThat(count(db,"select count(*) from learning_lesson where school_id=? and course_id=? and id=? and position=1 and title='Synthetic peer lesson' and body='Synthetic peer body'",school,PEER_COURSE,LESSON)).isEqualTo(1);
    }
    private ResultActions edit(UUID school,UUID cls,UUID course,boolean lesson,long revision)throws Exception{
        String path="/api/v1/schools/"+school+"/academic-years/"+YEAR+"/classes/"+cls+"/learning-courses/"+course
           +(lesson?"/lessons/"+LESSON:"/draft");
        return mvc.perform(put(path).with(jwt().jwt(j->j.subject(ACTOR))).contentType(MediaType.APPLICATION_JSON)
            .content((lesson?"""
                {"title":"  Synthetic changed lesson  ","body":"Synthetic changed body","expectedRevision":%d}
                """:"""
                {"title":"  Synthetic changed course  ","summary":"Synthetic changed summary","expectedRevision":%d}
                """).formatted(revision)));
    }
    private static void await(Connection blocker,String marker)throws Exception{
        long pid=count(blocker,"select pg_backend_pid()"),deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(blocker,"select count(*) from pg_stat_activity where usename='edu_app' and wait_event_type='Lock' and ?=any(pg_blocking_pids(pid)) and query ilike ?",pid,"%"+marker+"%")==0){
            if(System.nanoTime()>=deadline)throw new AssertionError("No expected blocked learning edit: "+marker);
            Thread.sleep(25);execute(blocker,"select pg_stat_clear_snapshot()");
        }
    }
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
        try(var p=db.prepareStatement(sql)){
            for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();
        }
    }
    private static UUID id(int n){return UUID.fromString("b583cd9b-bc1d-45b1-8c2a-%012d".formatted(n));}
}
