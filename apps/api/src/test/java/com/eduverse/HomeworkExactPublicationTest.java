package com.eduverse;

import java.sql.Connection;
import java.sql.DriverManager;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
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
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(HomeworkExactPublicationTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class HomeworkExactPublicationTest {
    private static final UUID YEAR=id(1),TERM=id(2),CLASS=id(3),SIBLING=id(4),SUBJECT=id(5),HOMEWORK=id(6);
    private static final String MANAGER="synthetic-homework-exact-manager",PEER="synthetic-homework-exact-peer",
        TEACHER="synthetic-homework-exact-teacher",READER="synthetic-homework-exact-reader",
        ASSIGNED_READER="synthetic-homework-exact-assigned-reader",UNASSIGNED="synthetic-homework-exact-unassigned";
    @Autowired MockMvc mvc;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic exact homework fixture");};}}
    record Fixture(UUID school,UUID managerRole,UUID teacherRole,String manager){
        String root(){return "/api/v1/schools/"+school+"/academic-years/"+YEAR+"/classes/"+CLASS;}
        String path(){return root()+"/homework/"+HOMEWORK;}
    }

    @Test void exactKnownItemRetainsPublishedOnlyAndAssignedScopeAndNativeRevisionCas()throws Exception{
        var f=fixture(MANAGER);var peer=fixture(PEER);
        read(f,MANAGER).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.id").value(HOMEWORK.toString())).andExpect(jsonPath("$.termId").value(TERM.toString()))
            .andExpect(jsonPath("$.subjectId").value(SUBJECT.toString())).andExpect(jsonPath("$.title").value("Synthetic homework"))
            .andExpect(jsonPath("$.instructions").value("Exact synthetic instructions")).andExpect(jsonPath("$.dueOn").value("2032-06-01"))
            .andExpect(jsonPath("$.published").value(false)).andExpect(jsonPath("$.revision").value(0));
        read(f,TEACHER).andExpect(status().isOk());
        read(f,READER).andExpect(status().isNotFound());read(f,ASSIGNED_READER).andExpect(status().isNotFound());
        read(f,UNASSIGNED).andExpect(status().isForbidden());read(peer,MANAGER).andExpect(status().isForbidden());
        mvc.perform(get(f.path().replace(CLASS.toString(),SIBLING.toString())).with(jwt().jwt(j->j.subject(MANAGER)))).andExpect(status().isNotFound());
        mvc.perform(get(f.path().replace(CLASS.toString(),SIBLING.toString())).with(jwt().jwt(j->j.subject(TEACHER)))).andExpect(status().isForbidden());
        mvc.perform(get(f.path()+"?unknown=1").with(jwt().jwt(j->j.subject(MANAGER)))).andExpect(status().isBadRequest());
        mvc.perform(get(f.path()).param("unknown","1").with(jwt().jwt(j->j.subject(MANAGER)))).andExpect(status().isBadRequest());
        change(f,READER,true,0).andExpect(status().isForbidden());
        change(peer,MANAGER,true,0).andExpect(status().isForbidden());
        mvc.perform(put(f.path()+"/publication?unknown=1").with(jwt().jwt(j->j.subject(MANAGER))).contentType(MediaType.APPLICATION_JSON)
            .content("{\"published\":true,\"expectedRevision\":0}")).andExpect(status().isBadRequest());
        change(f,TEACHER,true,0).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.published").value(true)).andExpect(jsonPath("$.revision").value(1));
        read(f,READER).andExpect(status().isOk());read(f,ASSIGNED_READER).andExpect(status().isOk());
        change(f,MANAGER,true,0).andExpect(status().isConflict()); // stale retry must not create another event
        change(f,MANAGER,true,1).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(2)); // legacy no-op still advances
        change(f,TEACHER,false,2).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(3));
        read(f,READER).andExpect(status().isNotFound());read(f,ASSIGNED_READER).andExpect(status().isNotFound());
        assertState(f,false,3,3);assertState(peer,false,0,0);
    }
    @Test void actualLateAuditWaitThenGrantOrMembershipLossRollsBackExactPublication()throws Exception{
        for(boolean membershipLoss:List.of(false,true)){
            var f=fixture(MANAGER);
            String actor=membershipLoss?TEACHER:MANAGER;
            try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);
                exec(blocker,"lock table audit_event in access exclusive mode");
                var pending=pool.submit(()->change(f,actor,true,0).andReturn().getResponse().getStatus());
                try{
                    await(blocker,"insert into audit_event");
                    try(var owner=db()){
                        if(membershipLoss)exec(owner,"update school_membership set active=false where school_id=? and subject=?",f.school(),actor);
                        else exec(owner,"delete from role_permission where school_id=? and role_id=? and permission='academics.assignments.manage'",f.school(),f.managerRole());
                    }
                }finally{blocker.rollback();}
                assertThat(pending.get(30,TimeUnit.SECONDS)).isEqualTo(403);
            }
            assertState(f,false,0,0);
            change(f,actor,true,0).andExpect(status().isForbidden());
            read(f,READER).andExpect(status().isNotFound());
        }
    }
    @Test void actualScopedClassStaffWaitRefreshesGrantBeforeExistingOptionsResponse()throws Exception{
        var f=fixture(MANAGER);
        try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            exec(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:class-staff:"+f.school()+":"+YEAR+":"+CLASS+":"+TEACHER);
            var pending=pool.submit(()->mvc.perform(get(f.root()+"/homework-options").with(jwt().jwt(j->j.subject(TEACHER)))).andReturn().getResponse().getStatus());
            try{
                await(blocker,"classroom_lock");
                try(var owner=db()){
                    owner.setAutoCommit(false);
                    exec(owner,"delete from role_permission where school_id=? and role_id=? and permission='academics.assignments.manage'",f.school(),f.teacherRole());
                    exec(owner,"insert into role_permission(school_id,role_id,permission) values (?,?,'academics.manage')",f.school(),f.teacherRole());
                    owner.commit();
                }
            }finally{blocker.rollback();}
            assertThat(pending.get(30,TimeUnit.SECONDS)).isEqualTo(403);
        }
        assertState(f,false,0,0);read(f,TEACHER).andExpect(status().isForbidden());
        read(f,MANAGER).andExpect(status().isOk());
    }
    @Test void broadToCurrentAssignedManagerAfterAuditWaitDoesNotAcquireNewClassLock()throws Exception{
        var f=fixture(MANAGER);
        try(var owner=db()){
            exec(owner,"insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values (?,?,?,?,false)",f.school(),YEAR,CLASS,MANAGER);
        }
        try(var auditBlocker=db();var classBlocker=db();var pool=Executors.newSingleThreadExecutor()){
            auditBlocker.setAutoCommit(false);classBlocker.setAutoCommit(false);
            exec(auditBlocker,"lock table audit_event in access exclusive mode");
            var pending=pool.submit(()->change(f,MANAGER,true,0).andReturn().getResponse().getStatus());
            try{
                await(auditBlocker,"insert into audit_event");
                // The initial wide manager needed no classroom advisory lock.
                // Hold that independent gate after the row/audit waits, then
                // remove only broad authority. Exact assigned management is
                // still current; final observation must not invert lock order.
                exec(classBlocker,"set local lock_timeout='5s'");
                exec(classBlocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:class-staff:"+f.school()+":"+YEAR+":"+CLASS+":"+MANAGER);
                try(var owner=db()){exec(owner,"delete from role_permission where school_id=? and role_id=? and permission='academics.manage'",f.school(),f.managerRole());}
                auditBlocker.rollback();
                assertThat(pending.get(10,TimeUnit.SECONDS)).isEqualTo(200);
            }finally{auditBlocker.rollback();classBlocker.rollback();}
        }
        assertState(f,true,1,1);
        read(f,READER).andExpect(status().isOk());
    }
    private ResultActions read(Fixture f,String actor)throws Exception{return mvc.perform(get(f.path()).with(jwt().jwt(j->j.subject(actor))));}
    private ResultActions change(Fixture f,String actor,boolean published,long revision)throws Exception{
        return mvc.perform(put(f.path()+"/publication").with(jwt().jwt(j->j.subject(actor))).contentType(MediaType.APPLICATION_JSON)
            .content("{\"published\":"+published+",\"expectedRevision\":"+revision+"}"));
    }
    private static Fixture fixture(String manager)throws Exception{
        UUID school=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic homework school','#164E63','UTC','en-IN',false)",school,"synthetic-hw-exact-"+school);
            UUID mr=grant(c,school,manager,"academics.manage","academics.assignments.manage","academics.assignments.read");
            UUID tr=grant(c,school,TEACHER,"academics.assignments.manage");
            grant(c,school,READER,"academics.read","academics.assignments.read");
            grant(c,school,ASSIGNED_READER,"academics.assignments.read");
            grant(c,school,UNASSIGNED,"academics.assignments.manage");
            exec(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',date '2032-01-01',date '2032-12-31')",school,YEAR);
            exec(c,"insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values (?,?,?,'Synthetic term',date '2032-01-01',date '2032-12-31')",school,YEAR,TERM);
            exec(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A'),(?,?,?,'Synthetic class','B')",school,YEAR,CLASS,school,YEAR,SIBLING);
            exec(c,"insert into academic_subject(school_id,year_id,id,code,label) values (?,?,?,'SCI','Science')",school,YEAR,SUBJECT);
            exec(c,"insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values (?,?,?,?,false),(?,?,?,?,false)",
                school,YEAR,CLASS,TEACHER,school,YEAR,CLASS,ASSIGNED_READER);
            exec(c,"insert into class_homework(school_id,year_id,class_id,term_id,subject_id,id,title,instructions,due_on) values (?,?,?,?,?,?,'Synthetic homework','Exact synthetic instructions',date '2032-06-01')",
                school,YEAR,CLASS,TERM,SUBJECT,HOMEWORK);
            c.commit();return new Fixture(school,mr,tr,manager);
        }
    }
    private static UUID grant(Connection c,UUID school,String actor,String...permissions)throws Exception{
        UUID role=UUID.randomUUID();
        exec(c,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
        exec(c,"insert into school_role(school_id,id,label) values (?,?,?)",school,role,actor);
        exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,actor,role);
        for(String permission:permissions)exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,permission);
        return role;
    }
    private static void assertState(Fixture f,boolean published,long revision,long events)throws Exception{
        try(var c=db()){
            assertThat(count(c,"select count(*) from class_homework where school_id=? and id=? and year_id=? and class_id=? and term_id=? and subject_id=? and title='Synthetic homework' and instructions='Exact synthetic instructions' and due_on=date '2032-06-01' and published=? and revision=?",f.school(),HOMEWORK,YEAR,CLASS,TERM,SUBJECT,published,revision)).isEqualTo(1);
            assertThat(count(c,"select count(*) from audit_event where school_id=? and resource_id=? and target_resource_id=? and action in ('academic.homework.published','academic.homework.unpublished')",f.school(),HOMEWORK,CLASS)).isEqualTo(events);
        }
    }
    private static void await(Connection blocker,String marker)throws Exception{
        long pid=count(blocker,"select pg_backend_pid()"),deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(blocker,"select count(*) from pg_stat_activity where ?=any(pg_blocking_pids(pid)) and wait_event_type='Lock' and query ilike ?",pid,"%"+marker+"%")==0){
            if(System.nanoTime()>=deadline)throw new AssertionError("No exact blocked statement: "+marker);
            Thread.sleep(25);exec(blocker,"select pg_stat_clear_snapshot()");
        }
    }
    private static Connection db()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static long count(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var r=p.executeQuery()){r.next();return r.getLong(1);}}
    }
    private static void exec(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static UUID id(int n){return UUID.fromString("a1380000-0000-4000-8000-%012d".formatted(n));}
}
