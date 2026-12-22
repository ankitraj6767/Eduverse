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
@Import(StudentRevisionLateAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class StudentRevisionLateAuthorityTest {
    private static final UUID STUDENT=UUID.fromString("a1350000-0000-4000-8000-000000000001");
    private static final String ACTOR="synthetic-student-revision-manager",PEER="synthetic-student-revision-peer";
    @Autowired MockMvc mvc;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture only");};}}
    record Fixture(UUID school,UUID role,String actor){
        String path(){return "/api/v1/schools/"+school+"/students/"+STUDENT;}
    }
    @Test void exactStudentRowWaitThenUpdateGrantLossRollsBackNameAndAudit()throws Exception{
        deniedAfterWait(false,"students.update");
    }
    @Test void exactLateAuditWaitThenReadGrantLossRollsBackNameAndAudit()throws Exception{
        deniedAfterWait(true,"students.read");
    }
    private void deniedAfterWait(boolean audit,String grant)throws Exception{
        var f=fixture(ACTOR);var sibling=fixture(PEER);
        try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            if(audit)exec(blocker,"lock table audit_event in access exclusive mode");
            else exec(blocker,"select id from student where school_id=? and id=? for update",f.school(),STUDENT);
            var pending=pool.submit(()->save(f,ACTOR,0).andReturn().getResponse().getStatus());
            try{
                await(blocker,audit?"insert into audit_event":"update student set display_name");
                try(var other=db()){
                    exec(other,"delete from role_permission where school_id=? and role_id=? and permission=?",f.school(),f.role(),grant);
                }
            }finally{blocker.rollback();}
            assertThat(pending.get(30,TimeUnit.SECONDS)).isEqualTo(403);
        }
        assertState(f,"Synthetic original",0,0);
        assertState(sibling,"Synthetic original",0,0);
    }
    @Test void exactCurrentJointAuthorityPreservesCasNumberAndPeerIsolation()throws Exception{
        var f=fixture(ACTOR);var sibling=fixture(PEER);
        save(sibling,ACTOR,0).andExpect(status().isForbidden());
        save(f,ACTOR,0).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.id").value(STUDENT.toString())).andExpect(jsonPath("$.studentNumber").value("SYN-001"))
            .andExpect(jsonPath("$.displayName").value("Synthetic changed")).andExpect(jsonPath("$.revision").value(1));
        save(f,ACTOR,0).andExpect(status().isConflict());
        assertState(f,"Synthetic changed",1,1);assertState(sibling,"Synthetic original",0,0);
        try(var c=db()){
            assertThat(count(c,"select count(*) from audit_event where school_id=? and resource_id=? and action='student.record.revised' and actor_subject=? and student_record_revision=1",f.school(),STUDENT,ACTOR)).isEqualTo(1);
        }
    }
    private ResultActions save(Fixture f,String actor,int revision)throws Exception{
        return mvc.perform(put(f.path()).with(jwt().jwt(j->j.subject(actor))).contentType(MediaType.APPLICATION_JSON)
            .content("{\"displayName\":\"Synthetic changed\",\"expectedRevision\":"+revision+"}"));
    }
    private static Fixture fixture(String actor)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale) values (?,?,'Synthetic revision school','#123456','UTC','en-IN')",school,"synthetic-revision-"+school);
            exec(c,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,?)",school,role,"Synthetic manager");
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,actor,role);
            for(String permission:List.of("students.read","students.update"))
                exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,permission);
            exec(c,"insert into student(school_id,id,student_number,display_name) values (?,?,'SYN-001','Synthetic original')",school,STUDENT);
            c.commit();
        }
        return new Fixture(school,role,actor);
    }
    private static void assertState(Fixture f,String name,long revision,long audits)throws Exception{
        try(var c=db()){
            assertThat(count(c,"select count(*) from student where school_id=? and id=? and student_number='SYN-001' and display_name=? and revision=?",f.school(),STUDENT,name,revision)).isEqualTo(1);
            assertThat(count(c,"select count(*) from audit_event where school_id=? and action='student.record.revised'",f.school())).isEqualTo(audits);
        }
    }
    private static void await(Connection blocker,String marker)throws Exception{
        long pid=count(blocker,"select pg_backend_pid()"),deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(blocker,"select count(*) from pg_stat_activity where ?=any(pg_blocking_pids(pid)) and wait_event_type='Lock' and query ilike ?",pid,"%"+marker+"%")==0){
            if(System.nanoTime()>=deadline)throw new AssertionError("No expected blocked statement: "+marker);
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
}
