package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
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
import org.springframework.boot.test.autoconfigure.web.servlet.MockMvcPrint;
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
@AutoConfigureMockMvc(print=MockMvcPrint.NONE,printOnlyOnFailure=false)
@Import(StaffExamMarkSessionMetadataTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class StaffExamMarkSessionMetadataTest {
    static final UUID YEAR=id(1),CLASS=id(2),TERM=id(3),SUBJECT=id(4),EXAM=id(5),MARKED=id(6),UNMARKED=id(7),
        NEXT_YEAR=id(8),NEXT_CLASS=id(9),UNKNOWN=id(10),DRAFT=id(11),CANCELLED=id(12);
    static final String MANAGER="synthetic-mark-metadata-manager",TEACHER="synthetic-mark-metadata-enter",
        REVIEWER="synthetic-mark-metadata-approve",PUBLISHER="synthetic-mark-metadata-publish",PEER="synthetic-mark-metadata-peer",
        MANAGE_ONLY="synthetic-mark-metadata-manage-only",UNASSIGNED="synthetic-mark-metadata-unassigned",BYSTANDER="synthetic-mark-metadata-bystander";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic exam mark identities");};}}
    record Fixture(UUID school,UUID managerRole,UUID teacherRole,String manager){
        String root(UUID exam){return "/api/v1/schools/"+school+"/exam-sessions/"+exam;}
        String metadata(UUID exam){return "/api/v1/schools/"+school+"/exam-mark-sessions/"+exam;}
        String list(){return "/api/v1/schools/"+school+"/exam-mark-sessions";}
        String point(UUID exam,UUID student){return root(exam)+"/students/"+student+"/mark";}
        String roster(UUID exam){return root(exam)+"/mark-roster";}
    }

    @Test void exactKnownMetadataMatchesExistingScheduleScopeAndNoLearnerOrMarksPolicyExpansion()throws Exception{
        var f=fixture(MANAGER,71);var peer=fixture(PEER,82);var before=stored(f);var peerBefore=stored(peer);
        mvc.perform(get(f.list()).queryParam("limit","1").with(auth(TEACHER))).andExpect(status().isOk())
            .andExpect(jsonPath("$[0].id").value(EXAM.toString()));
        for(String actor:List.of(MANAGER,MANAGE_ONLY,TEACHER,REVIEWER,PUBLISHER)){
            var response=read(f,EXAM,actor).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.id").value(EXAM.toString())).andExpect(jsonPath("$.title").value("Synthetic examination"))
                .andExpect(jsonPath("$.classLabel").value("Synthetic class")).andExpect(jsonPath("$.section").value("A"))
                .andExpect(jsonPath("$.subjectLabel").value("Synthetic science")).andExpect(jsonPath("$.state").value("PUBLISHED"))
                .andExpect(jsonPath("$.maximumPoints").value(100)).andReturn().getResponse();
            var keys=new java.util.HashSet<String>();json.readTree(response.getContentAsString()).fieldNames().forEachRemaining(keys::add);
            assertThat(keys).containsExactlyInAnyOrder("id","title","examOn","classLabel","section","subjectLabel","state","maximumPoints");
            assertThat(response.getContentAsString()).doesNotContain("Synthetic fictional learner",MARKED.toString(),UNMARKED.toString(),MANAGER,TEACHER);
            var draft=read(f,DRAFT,actor).andExpect(status().isOk()).andExpect(jsonPath("$.state").value("DRAFT"))
                .andExpect(jsonPath("$.id").value(DRAFT.toString())).andReturn().getResponse();
            assertThat(json.readTree(draft.getContentAsString()).path("maximumPoints").isNull()).isTrue();
            read(f,CANCELLED,actor).andExpect(status().isOk()).andExpect(jsonPath("$.state").value("CANCELLED"));
        }
        // A manager-only schedule entitlement is not a learner mark entitlement.
        mvc.perform(get(f.point(EXAM,MARKED)).with(auth(MANAGE_ONLY))).andExpect(status().isForbidden());
        read(f,EXAM,UNASSIGNED).andExpect(status().isNotFound()).andExpect(header().string("Cache-Control","no-store")).andExpect(content().string(""));
        read(f,EXAM,BYSTANDER).andExpect(status().isForbidden()).andExpect(content().string(""));
        read(f,UNKNOWN,MANAGER).andExpect(status().isNotFound()).andExpect(content().string(""));
        read(peer,EXAM,MANAGER).andExpect(status().isForbidden()).andExpect(content().string(""));
        read(peer,EXAM,PEER).andExpect(status().isOk()).andExpect(jsonPath("$.id").value(EXAM.toString()));
        mvc.perform(get(f.metadata(EXAM))).andExpect(status().isUnauthorized());
        mvc.perform(get(f.metadata(EXAM)+"?limit=1").with(auth(TEACHER))).andExpect(status().isBadRequest())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(content().string(""));
        mvc.perform(get(f.metadata(EXAM)).param("after",EXAM.toString()).with(auth(TEACHER))).andExpect(status().isBadRequest());
        mvc.perform(get(f.metadata(EXAM)).contentType("application/json").content("{}").with(auth(TEACHER))).andExpect(status().isBadRequest());
        assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    @Test void actualMetadataRelationWaitCurrentRoleMemberAssignmentModuleLossReturnsNoDataIncludingAbsent()throws Exception{
        for(String loss:List.of("role","member","assignment","module","school","absent")){
            var f=fixture(MANAGER,71);var peer=fixture(PEER,82);var before=stored(f);var peerBefore=stored(peer);
            UUID event=loss.equals("absent")?UNKNOWN:EXAM;
            String relation=loss.equals("absent")?"exam_session":loss.equals("member")?"academic_class":"exam_mark_policy";
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                exec(blocker,"lock table "+relation+" in access exclusive mode");
                var pending=pool.submit(()->read(f,event,TEACHER).andReturn().getResponse());
                try{
                    await(observer,pid,relation,pending);
                    try(var c=db()){
                        switch(loss){
                            case "role","absent" -> exec(c,"delete from role_permission where school_id=? and role_id=? and permission='exams.marks.enter'",f.school(),f.teacherRole());
                            case "member" -> exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),TEACHER);
                            case "assignment" -> exec(c,"delete from class_staff where school_id=? and year_id=? and class_id=? and subject=?",f.school(),YEAR,CLASS,TEACHER);
                            case "module" -> exec(c,"update school_module_setting set enabled=false,revision=revision+1 where school_id=? and module_key='exams'",f.school());
                            case "school" -> exec(c,"update school set active=false where id=?",f.school());
                            default -> throw new AssertionError(loss);
                        }
                    }
                }finally{blocker.rollback();}
                var reply=pending.get(30,TimeUnit.SECONDS);
                assertThat(reply.getStatus()).isEqualTo(loss.equals("assignment")?404:403);
                assertThat(reply.getHeader("Cache-Control")).isEqualTo("no-store");
                assertThat(reply.getContentAsString()).isEmpty();
            }
            assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        }
    }

    @Test void initiallyUnassignedOperatorCannotWaitOnPolicyAndAcquireNewExactScope()throws Exception{
        var f=fixture(MANAGER,71);var before=stored(f);
        try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            exec(blocker,"lock table exam_mark_policy in access exclusive mode");
            try{
                var pending=pool.submit(()->read(f,EXAM,UNASSIGNED).andReturn().getResponse());
                // Exact initial scope is denied before touching policy/labels.
                var reply=pending.get(10,TimeUnit.SECONDS);
                assertThat(reply.getStatus()).isEqualTo(404);
                assertThat(reply.getHeader("Cache-Control")).isEqualTo("no-store");
                assertThat(reply.getContentAsString()).isEmpty();
                try(var c=db()){
                    exec(c,"insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values (?,?,?,?,false)",f.school(),YEAR,CLASS,UNASSIGNED);
                }
            }finally{blocker.rollback();}
        }
        // The newly assigned operator must start a distinct current read.
        read(f,EXAM,UNASSIGNED).andExpect(status().isOk()).andExpect(jsonPath("$.id").value(EXAM.toString()));
        assertThat(stored(f)).isEqualTo(before);
    }

    @Test void survivingExactAssignmentAndMarkGrantAfterBroadLossStillAllowsMetadata()throws Exception{
        var f=fixture(MANAGER,71);var before=stored(f);
        try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
            exec(blocker,"lock table exam_mark_policy in access exclusive mode");
            var pending=pool.submit(()->read(f,EXAM,MANAGER).andReturn().getResponse());
            try{
                await(observer,pid,"exam_mark_policy",pending);
                try(var c=db()){exec(c,"delete from role_permission where school_id=? and role_id=? and permission='exams.manage'",f.school(),f.managerRole());}
            }finally{blocker.rollback();}
            var reply=pending.get(30,TimeUnit.SECONDS);
            assertThat(reply.getStatus()).isEqualTo(200);
            assertThat(json.readTree(reply.getContentAsString()).path("id").asText()).isEqualTo(EXAM.toString());
        }
        assertThat(stored(f)).isEqualTo(before);
    }

    private ResultActions read(Fixture f,UUID exam,String actor)throws Exception{return mvc.perform(get(f.metadata(exam)).with(auth(actor)));}
    private static org.springframework.test.web.servlet.request.RequestPostProcessor auth(String actor){return jwt().jwt(j->j.subject(actor));}
    private static void await(Connection observer,long blocker,String relation,java.util.concurrent.Future<?> pending)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        // The effective-grants CTE can fill pg_stat_activity's bounded query
        // text before the exam JOIN. Require the exact physical relation wait,
        // actual blocker PID and the beginning of this metadata statement.
        while(count(observer,"""
            select count(*) from pg_stat_activity waiter
            join pg_locks waiting on waiting.pid=waiter.pid and waiting.database=waiter.datid
            where waiter.datname=current_database() and waiter.usename='edu_app'
              and waiter.wait_event_type='Lock' and waiter.wait_event='relation'
              and waiting.locktype='relation' and waiting.relation=cast(? as regclass)
              and waiting.mode='AccessShareLock' and not waiting.granted
              and cast(? as integer)=any(pg_blocking_pids(waiter.pid))
              and waiter.query ilike 'with effective as materialized%'
            ""","public."+relation,blocker)==0){
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected mark metadata relation wait: "+relation);
            Thread.sleep(50);exec(observer,"select pg_stat_clear_snapshot()");
        }
    }
    private static Fixture fixture(String manager,int points)throws Exception{
        UUID school=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic mark metadata','#164E63','UTC','en-IN',false)",school,"synth-mark-metadata-"+school);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'exams',true,1)",school);
            UUID managerRole=grant(c,school,manager,"exams.manage","exams.marks.enter");
            UUID teacherRole=grant(c,school,TEACHER,"exams.marks.enter");
            grant(c,school,REVIEWER,"exams.marks.approve");
            grant(c,school,PUBLISHER,"exams.marks.publish");
            grant(c,school,MANAGE_ONLY,"exams.manage");
            grant(c,school,UNASSIGNED,"exams.marks.enter");
            grant(c,school,BYSTANDER,"exams.read");
            exec(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',date '2032-01-01',date '2032-12-31'),(?,?,'Synthetic later year',date '2033-01-01',date '2033-12-31')",school,YEAR,school,NEXT_YEAR);
            exec(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A'),(?,?,?,'Synthetic next class','A')",school,YEAR,CLASS,school,NEXT_YEAR,NEXT_CLASS);
            exec(c,"insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values (?,?,?,'Synthetic term',date '2032-01-01',date '2032-12-31')",school,YEAR,TERM);
            exec(c,"insert into academic_subject(school_id,year_id,id,code,label) values (?,?,?,'SCI','Synthetic science')",school,YEAR,SUBJECT);
            for(String actor:List.of(manager,TEACHER,REVIEWER,PUBLISHER))
                exec(c,"insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values (?,?,?,?,false)",school,YEAR,CLASS,actor);
            exec(c,"insert into student(school_id,id,student_number,display_name) values (?,?,'SYNTH-MARKED','Synthetic fictional learner marked'),(?,?,'SYNTH-UNMARKED','Synthetic fictional learner unmarked')",school,MARKED,school,UNMARKED);
            exec(c,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?),(?,?,?,?),(?,?,?,?)",
                school,YEAR,MARKED,CLASS,school,YEAR,UNMARKED,CLASS,school,NEXT_YEAR,MARKED,NEXT_CLASS);
            exec(c,"insert into exam_session(school_id,year_id,term_id,class_id,subject_id,id,title,exam_on,starts_minute,ends_minute,state,revision) values (?,?,?,?,?,?,'Synthetic examination',date '2032-06-01',540,600,'PUBLISHED',1)",school,YEAR,TERM,CLASS,SUBJECT,EXAM);
            exec(c,"insert into exam_session(school_id,year_id,term_id,class_id,subject_id,id,title,exam_on,starts_minute,ends_minute,state,revision) values (?,?,?,?,?,?,'Synthetic draft examination',date '2032-06-02',540,600,'DRAFT',0),(?,?,?,?,?,?,'Synthetic cancelled examination',date '2032-06-03',540,600,'CANCELLED',2)",school,YEAR,TERM,CLASS,SUBJECT,DRAFT,school,YEAR,TERM,CLASS,SUBJECT,CANCELLED);
            exec(c,"insert into exam_mark_policy(school_id,exam_id,maximum_points) values (?,?,100)",school,EXAM);
            exec(c,"insert into exam_mark(school_id,exam_id,year_id,class_id,student_id) values (?,?,?,?,?)",school,EXAM,YEAR,CLASS,MARKED);
            exec(c,"insert into exam_mark_version(school_id,exam_id,student_id,version,mark_status,points) values (?,?,?,1,'SCORED',?)",school,EXAM,MARKED,points);
            exec(c,"update exam_mark set current_version=1,revision=1 where school_id=? and exam_id=? and student_id=?",school,EXAM,MARKED);
            c.commit();return new Fixture(school,managerRole,teacherRole,manager);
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
    private static List<String> stored(Fixture f)throws Exception{
        try(var c=db()){
            var out=new java.util.ArrayList<String>();
            for(String table:List.of("exam_session","exam_mark_policy","exam_mark","exam_mark_version","exam_mark_delivery","student_placement","audit_event")){
                try(var p=c.prepareStatement("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                    p.setObject(1,f.school());try(var r=p.executeQuery()){r.next();out.add(r.getString(1));}
                }
            }return List.copyOf(out);
        }
    }
    private static Connection db()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static void exec(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static long count(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var r=p.executeQuery()){r.next();return r.getLong(1);}}
    }
    private static UUID id(int n){return UUID.fromString("a1740000-0000-4000-8000-%012d".formatted(n));}
}
