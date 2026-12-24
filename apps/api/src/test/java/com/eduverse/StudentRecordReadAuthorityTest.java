package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.util.UUID;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;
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
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(StudentRecordReadAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class StudentRecordReadAuthorityTest {
    private static final UUID STUDENT=UUID.fromString("a1740000-0000-4000-8000-000000000001"),
        ABSENT=UUID.fromString("a1740000-0000-4000-8000-000000000002");
    private static final String ACTOR="synthetic-student-exact-reader",PEER="synthetic-student-exact-peer";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture only");};}}
    record Fixture(UUID school,UUID role,String actor,String name){
        String path(UUID id){return "/api/v1/schools/"+school+"/students/"+id;}
    }
    @Test void literalReadOnlyGrantKeepsExistingPrivatePointAndAbsence()throws Exception{
        var f=fixture(ACTOR,"Synthetic primary");var peer=fixture(PEER,"Synthetic peer");
        var response=read(f,ACTOR,STUDENT).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.id").value(STUDENT.toString()))
            .andExpect(jsonPath("$.studentNumber").value("SYN-001"))
            .andExpect(jsonPath("$.displayName").value(f.name()))
            .andExpect(jsonPath("$.revision").value(0)).andReturn().getResponse();
        var fields=new java.util.HashSet<String>();json.readTree(response.getContentAsByteArray()).fieldNames().forEachRemaining(fields::add);
        assertThat(fields).containsExactlyInAnyOrder("id","studentNumber","displayName","revision");
        read(f,ACTOR,ABSENT).andExpect(status().isNotFound());
        read(peer,ACTOR,STUDENT).andExpect(status().isForbidden());
        read(peer,PEER,STUDENT).andExpect(status().isOk()).andExpect(jsonPath("$.displayName").value(peer.name()));
        untouched(f);untouched(peer);
    }
    @Test void lateReadGrantLossAfterActualStudentRelationWaitDeniesExistingAndAbsent()throws Exception{
        deniedAfterWait("grant");
    }
    @Test void lateMemberDeactivationAfterActualStudentRelationWaitDeniesExistingAndAbsent()throws Exception{
        deniedAfterWait("member");
    }
    @Test void lateSchoolDeactivationAfterActualStudentRelationWaitDeniesExistingAndAbsent()throws Exception{
        deniedAfterWait("school");
    }
    private void deniedAfterWait(String loss)throws Exception{
        for(UUID selected:new UUID[]{STUDENT,ABSENT}){
            var f=fixture(ACTOR,"Synthetic primary");var peer=fixture(PEER,"Synthetic peer");
            try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);
                exec(blocker,"lock table student in access exclusive mode");
                var pending=pool.submit(()->read(f,ACTOR,selected).andReturn().getResponse());
                try{
                    await(blocker,pending);
                    try(var other=db()){
                        switch(loss){
                            case "grant" -> exec(other,"delete from role_permission where school_id=? and role_id=? and permission='students.read'",f.school(),f.role());
                            case "member" -> exec(other,"update school_membership set active=false where school_id=? and subject=?",f.school(),ACTOR);
                            case "school" -> exec(other,"update school set active=false where id=?",f.school());
                            default -> throw new AssertionError("Unexpected synthetic loss");
                        }
                    }
                }finally{blocker.rollback();}
                var denied=pending.get(15,TimeUnit.SECONDS);
                assertThat(denied.getStatus()).isEqualTo(403);
                String raw=denied.getContentAsString();
                if(!raw.isBlank()){
                    var problem=json.readTree(raw);assertThat(problem.isObject()).isTrue();
                    if(problem.has("instance")){
                        assertThat(problem.path("instance").asText()).isEqualTo(f.path(selected));
                        ((com.fasterxml.jackson.databind.node.ObjectNode)problem).remove("instance");
                    }
                    assertThat(problem.toString()).doesNotContain("studentNumber","displayName","revision","SYN-001",f.name(),peer.name(),STUDENT.toString(),ABSENT.toString());
                }
            }
            read(f,ACTOR,selected).andExpect(status().isForbidden());
            read(peer,PEER,STUDENT).andExpect(status().isOk()).andExpect(jsonPath("$.displayName").value(peer.name()));
            untouched(f);untouched(peer);
        }
    }
    private ResultActions read(Fixture f,String actor,UUID id)throws Exception{
        return mvc.perform(get(f.path(id)).with(jwt().jwt(j->j.subject(actor))));
    }
    private static Fixture fixture(String actor,String name)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale) values (?,?,'Synthetic exact reader school','#123456','UTC','en-IN')",school,"synth-exact-reader-"+school);
            exec(c,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,?)",school,role,"Synthetic reader");
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,actor,role);
            exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'students.read')",school,role);
            exec(c,"insert into student(school_id,id,student_number,display_name) values (?,?,'SYN-001',?)",school,STUDENT,name);
            c.commit();
        }
        return new Fixture(school,role,actor,name);
    }
    private static void untouched(Fixture f)throws Exception{
        try(var c=db()){
            assertThat(count(c,"select count(*) from student where school_id=?",f.school())).isOne();
            assertThat(count(c,"select count(*) from student where school_id=? and id=? and student_number='SYN-001' and display_name=? and revision=0",f.school(),STUDENT,f.name())).isOne();
            assertThat(count(c,"select count(*) from audit_event where school_id=?",f.school())).isZero();
        }
    }
    private static void await(Connection blocker,Future<?> pending)throws Exception{
        long pid=count(blocker,"select pg_backend_pid()"),deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(blocker,"""
            select count(*) from pg_stat_activity a join pg_locks l on l.pid=a.pid
            where cast(? as integer)=any(pg_blocking_pids(a.pid)) and a.datname=current_database()
            and a.query ilike 'select id,student_number,display_name,revision from student%'
            and l.locktype='relation' and l.relation='public.student'::regclass and l.mode='AccessShareLock' and not l.granted
            """,pid)==0){
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected student relation read wait");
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
