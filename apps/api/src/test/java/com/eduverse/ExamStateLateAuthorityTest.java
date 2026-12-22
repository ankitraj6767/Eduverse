package com.eduverse;

import java.sql.Connection;
import java.sql.DriverManager;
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
@Import(ExamStateLateAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class ExamStateLateAuthorityTest {
    private static final UUID YEAR=id(1),TERM=id(2),CLASS=id(3),SUBJECT=id(4),EXAM=id(5),CLOSURE=id(6);
    private static final String MANAGER="synthetic-exam-state-manager",PEER="synthetic-exam-state-peer",READER="synthetic-exam-state-reader";
    @Autowired MockMvc mvc;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture only");};}}
    record Fixture(UUID school,UUID role,String actor){
        String path(){return "/api/v1/schools/"+school+"/exam-sessions/"+EXAM;}
    }
    @Test void actualExactExamRowWaitThenManageGrantLossRollsBackPublication()throws Exception{
        var f=fixture(MANAGER,"DRAFT",0);var peer=fixture(PEER,"DRAFT",0);
        try(var blocker=owner();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            execute(blocker,"select id from exam_session where school_id=? and id=? for update",f.school(),EXAM);
            var pending=pool.submit(()->change(f,MANAGER,"PUBLISHED",0).andReturn().getResponse().getStatus());
            try{
                await(blocker,"update exam_session set state");
                try(var other=owner()){execute(other,"delete from role_permission where school_id=? and role_id=? and permission='exams.manage'",f.school(),f.role());}
            }finally{blocker.rollback();}
            assertThat(pending.get(30,TimeUnit.SECONDS)).isEqualTo(403);
        }
        assertState(f,"DRAFT",0,0);assertState(peer,"DRAFT",0,0);
        read(f,MANAGER).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(0)); // read retained
    }
    @Test void actualLateAuditWaitThenMembershipRevocationRollsBackCancellation()throws Exception{
        var f=fixture(MANAGER,"PUBLISHED",1);
        try(var blocker=owner();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            execute(blocker,"lock table audit_event in access exclusive mode");
            var pending=pool.submit(()->change(f,MANAGER,"CANCELLED",1).andReturn().getResponse().getStatus());
            try{
                await(blocker,"insert into audit_event");
                try(var other=owner()){execute(other,"update school_membership set active=false where school_id=? and subject=?",f.school(),MANAGER);}
            }finally{blocker.rollback();}
            assertThat(pending.get(30,TimeUnit.SECONDS)).isEqualTo(403);
        }
        assertState(f,"PUBLISHED",1,0);
        read(f,MANAGER).andExpect(status().isForbidden());
    }
    @Test void syntheticOwnerLateClosureDuringAuditWaitNeverCommitsPublication()throws Exception{
        var f=fixture(MANAGER,"DRAFT",0);
        try(var blocker=owner();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            execute(blocker,"lock table audit_event in access exclusive mode");
            var pending=pool.submit(()->change(f,MANAGER,"PUBLISHED",0).andReturn().getResponse().getStatus());
            try{
                await(blocker,"insert into audit_event");
                // Models unsupported out-of-band closure write. Ordinary
                // calendar writers instead serialize on the shared year lock.
                try(var other=owner()){closure(other,f);}
            }finally{blocker.rollback();}
            assertThat(pending.get(30,TimeUnit.SECONDS)).isEqualTo(423);
        }
        assertState(f,"DRAFT",0,0);
        change(f,MANAGER,"PUBLISHED",0).andExpect(status().isLocked());
        change(f,MANAGER,"CANCELLED",0).andExpect(status().isOk()); // closure is publish-only, not a new cancellation rule
        assertState(f,"CANCELLED",1,1);
    }
    @Test void lateClosureAndGrantLossReturnsForbiddenRatherThanDisclosingClosure()throws Exception{
        var f=fixture(MANAGER,"DRAFT",0);
        try(var blocker=owner();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            execute(blocker,"lock table audit_event in access exclusive mode");
            var pending=pool.submit(()->change(f,MANAGER,"PUBLISHED",0).andReturn().getResponse().getStatus());
            try{
                await(blocker,"insert into audit_event");
                try(var other=owner()){
                    other.setAutoCommit(false);
                    closure(other,f);
                    execute(other,"delete from role_permission where school_id=? and role_id=? and permission='exams.manage'",f.school(),f.role());
                    other.commit();
                }
            }finally{blocker.rollback();}
            assertThat(pending.get(30,TimeUnit.SECONDS)).isEqualTo(403);
        }
        assertState(f,"DRAFT",0,0);
        read(f,MANAGER).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(0));
    }
    @Test void exactKnownReadAndNativeStateCasAndClosurePolicyRemainUnchanged()throws Exception{
        var f=fixture(MANAGER,"DRAFT",0);var peer=fixture(PEER,"DRAFT",0);
        read(f,MANAGER).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.id").value(EXAM.toString())).andExpect(jsonPath("$.yearId").value(YEAR.toString()))
            .andExpect(jsonPath("$.classId").value(CLASS.toString())).andExpect(jsonPath("$.subjectId").value(SUBJECT.toString()))
            .andExpect(jsonPath("$.title").value("Synthetic exam")).andExpect(jsonPath("$.examOn").value("2032-06-01"))
            .andExpect(jsonPath("$.startsAt").value("09:00")).andExpect(jsonPath("$.endsAt").value("10:00"))
            .andExpect(jsonPath("$.room").value("Room A")).andExpect(jsonPath("$.revision").value(0));
        read(f,READER).andExpect(status().isOk());read(peer,MANAGER).andExpect(status().isForbidden());
        try(var io=owner()){execute(io,"delete from role_permission where school_id=? and role_id=? and permission='exams.read'",f.school(),f.role());}
        read(f,MANAGER).andExpect(status().isOk()); // manage-only retains existing list-equivalent read scope
        mvc.perform(get(f.path().replace(EXAM.toString(),id(99).toString())).with(jwt().jwt(j->j.subject(READER)))).andExpect(status().isNotFound());
        mvc.perform(get(f.path()).param("unknown","1").with(jwt().jwt(j->j.subject(READER)))).andExpect(status().isBadRequest());
        change(f,READER,"PUBLISHED",0).andExpect(status().isForbidden());change(peer,MANAGER,"PUBLISHED",0).andExpect(status().isForbidden());
        change(f,MANAGER,"PUBLISHED",0).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.state").value("PUBLISHED")).andExpect(jsonPath("$.revision").value(1));
        change(f,MANAGER,"PUBLISHED",1).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(2)); // legacy no-op
        change(f,MANAGER,"DRAFT",0).andExpect(status().isConflict());
        change(f,MANAGER,"DRAFT",2).andExpect(status().isOk()).andExpect(jsonPath("$.state").value("DRAFT")).andExpect(jsonPath("$.revision").value(3));
        try(var io=owner()){closure(io,f);}
        change(f,MANAGER,"PUBLISHED",3).andExpect(status().isLocked()); // existing closure
        change(f,MANAGER,"DRAFT",3).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(4));
        change(f,MANAGER,"CANCELLED",4).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(5));
        change(f,MANAGER,"DRAFT",5).andExpect(status().isConflict()); // terminal
        assertState(f,"CANCELLED",5,5);assertState(peer,"DRAFT",0,0);
    }
    private ResultActions read(Fixture f,String actor)throws Exception{return mvc.perform(get(f.path()).with(jwt().jwt(j->j.subject(actor))));}
    private ResultActions change(Fixture f,String actor,String state,long revision)throws Exception{
        return mvc.perform(put(f.path()+"/state").with(jwt().jwt(j->j.subject(actor))).contentType(MediaType.APPLICATION_JSON)
            .content("{\"state\":\""+state+"\",\"expectedRevision\":"+revision+"}"));
    }
    private static Fixture fixture(String actor,String state,long revision)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID(),readerRole=UUID.randomUUID();
        try(var io=owner()){
            io.setAutoCommit(false);
            execute(io,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic exam state','#164E63','UTC','en-IN',false)",school,"synthetic-exam-state-"+school);
            execute(io,"insert into school_membership(school_id,subject) values (?,?),(?,?)",school,actor,school,READER);
            execute(io,"insert into school_role(school_id,id,label) values (?,?,'Synthetic manager'),(?,?,'Synthetic reader')",school,role,school,readerRole);
            execute(io,"insert into membership_role(school_id,subject,role_id) values (?,?,?),(?,?,?)",school,actor,role,school,READER,readerRole);
            execute(io,"insert into role_permission(school_id,role_id,permission) values (?,?,'exams.manage'),(?,?,'exams.read'),(?,?,'exams.read')",school,role,school,role,school,readerRole);
            execute(io,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',date '2032-01-01',date '2032-12-31')",school,YEAR);
            execute(io,"insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values (?,?,?,'Synthetic term',date '2032-01-01',date '2032-12-31')",school,YEAR,TERM);
            execute(io,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A')",school,YEAR,CLASS);
            execute(io,"insert into academic_subject(school_id,year_id,id,code,label) values (?,?,?,'SCI','Science')",school,YEAR,SUBJECT);
            execute(io,"insert into exam_session(school_id,year_id,term_id,class_id,subject_id,id,title,exam_on,starts_minute,ends_minute,room,room_key,state,revision) values (?,?,?,?,?,?,'Synthetic exam',date '2032-06-01',540,600,'Room A','room a',?,?)",school,YEAR,TERM,CLASS,SUBJECT,EXAM,state,revision);
            io.commit();
        }
        return new Fixture(school,role,actor);
    }
    private static void closure(Connection io,Fixture f)throws Exception{
        execute(io,"insert into school_calendar_event(school_id,id,year_id,class_id,title,event_kind,starts_on,ends_on,state,revision) values (?,?,?,?,'Synthetic closure','CLOSURE',date '2032-06-01',date '2032-06-01','PUBLISHED',1)",f.school(),CLOSURE,YEAR,CLASS);
    }
    private static void assertState(Fixture f,String state,long revision,long events)throws Exception{
        try(var io=owner()){
            assertThat(count(io,"select count(*) from exam_session where school_id=? and id=? and year_id=? and term_id=? and class_id=? and subject_id=? and title='Synthetic exam' and exam_on=date '2032-06-01' and starts_minute=540 and ends_minute=600 and room='Room A' and state=? and revision=?",f.school(),EXAM,YEAR,TERM,CLASS,SUBJECT,state,revision)).isEqualTo(1);
            assertThat(count(io,"select count(*) from audit_event where school_id=? and resource_id=? and action like 'exams.session.%'",f.school(),EXAM)).isEqualTo(events);
            assertThat(count(io,"select count(*) from exam_mark where school_id=?",f.school())).isZero();
            assertThat(count(io,"select count(*) from exam_mark_policy where school_id=?",f.school())).isZero();
        }
    }
    private static void await(Connection blocker,String marker)throws Exception{
        long pid=count(blocker,"select pg_backend_pid()"),deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(blocker,"select count(*) from pg_stat_activity where ?=any(pg_blocking_pids(pid)) and wait_event_type='Lock' and query ilike ?",pid,"%"+marker+"%")==0){
            if(System.nanoTime()>=deadline)throw new AssertionError("No exact blocked statement: "+marker);
            Thread.sleep(25);execute(blocker,"select pg_stat_clear_snapshot()");
        }
    }
    private static Connection owner()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static long count(Connection io,String sql,Object...args)throws Exception{
        try(var p=io.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var r=p.executeQuery()){r.next();return r.getLong(1);}}
    }
    private static void execute(Connection io,String sql,Object...args)throws Exception{
        try(var p=io.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static UUID id(int n){return UUID.fromString("a1370000-0000-4000-8000-%012d".formatted(n));}
}
