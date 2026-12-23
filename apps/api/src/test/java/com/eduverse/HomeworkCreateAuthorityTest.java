package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.util.List;
import java.util.Map;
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
@Import(HomeworkCreateAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class HomeworkCreateAuthorityTest {
    static final UUID YEAR=id(1),TERM=id(2),CLASS=id(3),SIBLING=id(4),SUBJECT=id(5),DRAFT=id(6),FIRST=id(7),DRAFT_LATER=id(8),SECOND=id(9),UNKNOWN=id(10);
    static final String MANAGER="synthetic-homework-create-manager",PEER="synthetic-homework-create-peer",
        TEACHER="synthetic-homework-create-teacher",READER="synthetic-homework-create-reader",UNASSIGNED="synthetic-homework-create-unassigned";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic homework create identities");};}}
    record Fixture(UUID school,UUID managerRole,UUID teacherRole,String manager){
        String root(){return "/api/v1/schools/"+school+"/academic-years/"+YEAR+"/classes/"+CLASS;}
    }

    @Test void exactExistingManagerAndAssignedCreateOnlyUnpublishedDraftAndPreserveValidation()throws Exception{
        var f=fixture(MANAGER);var peer=fixture(PEER);var peerBefore=stored(peer);
        for(String actor:List.of(MANAGER,TEACHER)){
            var reply=create(f,CLASS,actor,TERM,SUBJECT,"2032-06-01").andExpect(status().isCreated())
                .andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.termId").value(TERM.toString())).andExpect(jsonPath("$.subjectId").value(SUBJECT.toString()))
                .andExpect(jsonPath("$.title").value("Synthetic private draft")).andExpect(jsonPath("$.instructions").value("Synthetic private instructions"))
                .andExpect(jsonPath("$.published").value(false)).andExpect(jsonPath("$.revision").value(0))
                .andExpect(jsonPath("$.dueOn").value("2032-06-01")).andReturn().getResponse();
            UUID id=UUID.fromString(json.readTree(reply.getContentAsString()).path("id").asText());
            try(var c=db()){
                assertThat(count(c,"select count(*) from class_homework where school_id=? and year_id=? and class_id=? and term_id=? and subject_id=? and id=? and not published and revision=0",f.school(),YEAR,CLASS,TERM,SUBJECT,id)).isEqualTo(1);
                assertThat(count(c,"select count(*) from audit_event where school_id=? and actor_subject=? and action='academic.homework.created' and resource_id=? and target_resource_id=?",f.school(),actor,id,CLASS)).isEqualTo(1);
            }
        }
        var before=stored(f);
        create(f,CLASS,READER,TERM,SUBJECT,"2032-06-01").andExpect(status().isForbidden());
        create(f,CLASS,UNASSIGNED,TERM,SUBJECT,"2032-06-01").andExpect(status().isForbidden());
        create(f,SIBLING,TEACHER,TERM,SUBJECT,"2032-06-01").andExpect(status().isForbidden());
        create(peer,CLASS,MANAGER,TERM,SUBJECT,"2032-06-01").andExpect(status().isForbidden());
        create(f,CLASS,MANAGER,UNKNOWN,SUBJECT,"2032-06-01").andExpect(status().isNotFound());
        create(f,CLASS,MANAGER,TERM,UNKNOWN,"2032-06-01").andExpect(status().isNotFound());
        create(f,CLASS,MANAGER,TERM,SUBJECT,"2033-01-01").andExpect(status().isBadRequest());
        assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    @Test void actualTermSubjectAndClassKeyWaitReproveCurrentAuthorityBeforeValidationOrWrites()throws Exception{
        for(String gate:List.of("term","subject","class")){
            var f=fixture(MANAGER);var before=stored(f);
            String actor=gate.equals("class")?TEACHER:MANAGER;
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                String marker;
                if(gate.equals("class")){
                    marker="%pg_advisory_xact_lock_shared%";
                    exec(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:class-staff:"+f.school()+":"+YEAR+":"+CLASS+":"+actor);
                }else{
                    String relation=gate.equals("term")?"academic_term":"academic_subject";
                    marker="%from "+relation+"%";exec(blocker,"lock table "+relation+" in access exclusive mode");
                }
                var pending=pool.submit(()->create(f,CLASS,actor,TERM,gate.equals("subject")?UNKNOWN:SUBJECT,
                    gate.equals("term")?"2033-01-01":"2032-06-01").andReturn().getResponse());
                try{
                    await(observer,pid,marker,pending);
                    try(var c=db()){
                        switch(gate){
                            case "term" -> exec(c,"delete from role_permission where school_id=? and role_id=? and permission='academics.assignments.manage'",f.school(),f.managerRole());
                            case "subject" -> exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),actor);
                            case "class" -> exec(c,"delete from class_staff where school_id=? and year_id=? and class_id=? and subject=?",f.school(),YEAR,CLASS,actor);
                            default -> throw new AssertionError(gate);
                        }
                    }
                }finally{blocker.rollback();}
                denied(pending.get(30,TimeUnit.SECONDS),f.root()+"/homework",403);
            }
            assertThat(stored(f)).isEqualTo(before);
        }
    }

    @Test void actualAuditInsertWaitLateAuthorityLossOrPreviouslyValidTermConflictRollsBackDraft()throws Exception{
        for(String failure:List.of("manage","wide","member","assignment","term")){
            var f=fixture(MANAGER);var peer=fixture(PEER);var before=stored(f);var peerBefore=stored(peer);
            String actor=failure.equals("assignment")?TEACHER:MANAGER;
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                exec(blocker,"lock table audit_event in access exclusive mode");
                var pending=pool.submit(()->create(f,CLASS,actor,TERM,SUBJECT,"2032-06-01").andReturn().getResponse());
                try{
                    await(observer,pid,"%insert into audit_event%",pending);
                    try(var c=db()){
                        switch(failure){
                            case "manage" -> exec(c,"delete from role_permission where school_id=? and role_id=? and permission='academics.assignments.manage'",f.school(),f.managerRole());
                            case "wide" -> exec(c,"delete from role_permission where school_id=? and role_id=? and permission='academics.manage'",f.school(),f.managerRole());
                            case "member" -> exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),actor);
                            case "assignment" -> exec(c,"delete from class_staff where school_id=? and year_id=? and class_id=? and subject=?",f.school(),YEAR,CLASS,actor);
                            case "term" -> exec(c,"update academic_term set ends_on=date '2032-05-31' where school_id=? and year_id=? and id=?",f.school(),YEAR,TERM);
                            default -> throw new AssertionError(failure);
                        }
                    }
                }finally{blocker.rollback();}
                denied(pending.get(30,TimeUnit.SECONDS),f.root()+"/homework",failure.equals("term")?409:403);
            }
            assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        }
    }

    @Test void noInitialManageUpgradeAndSurvivingAssignedAuthorityAfterAuditNeverRelocks()throws Exception{
        var f=fixture(MANAGER);var before=stored(f);
        try(var c=db()){
            exec(c,"delete from role_permission where school_id=? and role_id=? and permission='academics.assignments.manage'",f.school(),f.teacherRole());
            exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'academics.assignments.read')",f.school(),f.teacherRole());
        }
        try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            exec(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:class-staff:"+f.school()+":"+YEAR+":"+CLASS+":"+TEACHER);
            try{
                var pending=pool.submit(()->create(f,CLASS,TEACHER,TERM,SUBJECT,"2032-06-01").andReturn().getResponse());
                denied(pending.get(10,TimeUnit.SECONDS),f.root()+"/homework",403);
                try(var c=db()){exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'academics.assignments.manage')",f.school(),f.teacherRole());}
            }finally{blocker.rollback();}
        }
        assertThat(stored(f)).isEqualTo(before);
        create(f,CLASS,TEACHER,TERM,SUBJECT,"2032-06-01").andExpect(status().isCreated());
        try(var c=db()){
            exec(c,"insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values (?,?,?,?,false)",f.school(),YEAR,CLASS,MANAGER);
        }
        try(var blocker=db();var observer=db();var classBlocker=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);classBlocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
            exec(blocker,"lock table audit_event in access exclusive mode");
            var pending=pool.submit(()->create(f,CLASS,MANAGER,TERM,SUBJECT,"2032-06-01").andReturn().getResponse());
            try{
                await(observer,pid,"%insert into audit_event%",pending);
                exec(classBlocker,"set local lock_timeout='5s'");
                exec(classBlocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:class-staff:"+f.school()+":"+YEAR+":"+CLASS+":"+MANAGER);
                try(var c=db()){exec(c,"delete from role_permission where school_id=? and role_id=? and permission='academics.manage'",f.school(),f.managerRole());}
                blocker.rollback();
                assertThat(pending.get(10,TimeUnit.SECONDS).getStatus()).isEqualTo(201);
            }finally{blocker.rollback();classBlocker.rollback();}
        }
        try(var c=db()){assertThat(count(c,"select count(*) from audit_event where school_id=? and action='academic.homework.created'",f.school())).isEqualTo(2);}
    }

    private ResultActions create(Fixture f,UUID cls,String actor,UUID term,UUID subject,String due)throws Exception{
        String path="/api/v1/schools/"+f.school()+"/academic-years/"+YEAR+"/classes/"+cls+"/homework";
        return mvc.perform(post(path).with(jwt().jwt(j->j.subject(actor))).contentType("application/json")
            .content(json.writeValueAsString(Map.of("termId",term.toString(),"subjectId",subject.toString(),
                "title","  Synthetic private draft  ","instructions","  Synthetic private instructions  ","dueOn",due))));
    }
    private void denied(org.springframework.mock.web.MockHttpServletResponse response,String path,int status)throws Exception{
        assertThat(response.getStatus()).isEqualTo(status);
        var raw=response.getContentAsString();if(!raw.isBlank()){
            var error=json.readTree(raw);assertThat(error.isObject()).isTrue();
            if(error.has("instance")){
                assertThat(error.path("instance").asText()).isEqualTo(path);
                ((com.fasterxml.jackson.databind.node.ObjectNode)error).remove("instance");
            }
            assertThat(error.toString()).doesNotContain("Synthetic private draft","Synthetic private instructions",TERM.toString(),SUBJECT.toString());
        }
    }
    private static void await(Connection observer,long blocker,String marker,java.util.concurrent.Future<?> pending)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(observer,"select count(*) from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and query ilike ?",blocker,marker)==0){
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected homework create wait: "+marker);
            Thread.sleep(50);exec(observer,"select pg_stat_clear_snapshot()");
        }
    }
    private static Fixture fixture(String manager)throws Exception{
        UUID school=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic homework create','#164E63','UTC','en-IN',false)",school,"synth-homework-create-"+school);
            UUID mr=grant(c,school,manager,"academics.manage","academics.assignments.manage","academics.assignments.read");
            UUID tr=grant(c,school,TEACHER,"academics.assignments.manage");
            grant(c,school,READER,"academics.read","academics.assignments.read");
            grant(c,school,UNASSIGNED,"academics.assignments.manage");
            exec(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',date '2032-01-01',date '2032-12-31')",school,YEAR);
            exec(c,"insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values (?,?,?,'Synthetic term',date '2032-01-01',date '2032-12-31')",school,YEAR,TERM);
            exec(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A'),(?,?,?,'Synthetic class','B')",school,YEAR,CLASS,school,YEAR,SIBLING);
            exec(c,"insert into academic_subject(school_id,year_id,id,code,label) values (?,?,?,'SCI','Synthetic science')",school,YEAR,SUBJECT);
            exec(c,"insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values (?,?,?,?,false)",school,YEAR,CLASS,TEACHER);
            for(UUID item:List.of(DRAFT,FIRST,DRAFT_LATER,SECOND)){
                boolean published=!item.equals(DRAFT)&&!item.equals(DRAFT_LATER);
                exec(c,"insert into class_homework(school_id,year_id,class_id,term_id,subject_id,id,title,instructions,due_on,published,revision) values (?,?,?,?,?,?,?,?,date '2032-01-15',?,?)",
                    school,YEAR,CLASS,TERM,SUBJECT,item,published?"Synthetic published":"Synthetic unpublished private text","Synthetic instructions",published,published?1:0);
            }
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
    private static List<String> stored(Fixture f)throws Exception{
        try(var c=db()){
            var out=new java.util.ArrayList<String>();
            for(String table:List.of("class_homework","audit_event")){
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
    private static UUID id(int n){return UUID.fromString("a1690000-0000-4000-8000-%012d".formatted(n));}
}
