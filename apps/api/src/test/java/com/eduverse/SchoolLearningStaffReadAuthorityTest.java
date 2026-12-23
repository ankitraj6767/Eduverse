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
@Import(SchoolLearningStaffReadAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class SchoolLearningStaffReadAuthorityTest {
    static final UUID YEAR=id(1),CLASS=id(2),SIBLING=id(3),SUBJECT=id(4),DRAFT=id(5),FIRST=id(6),LATER_DRAFT=id(7),
        SECOND=id(8),ARCHIVED=id(9),LESSON=id(10),UNKNOWN=id(11);
    static final String MANAGER="synthetic-learning-read-manager",PEER="synthetic-learning-read-peer",
        TEACHER="synthetic-learning-read-teacher",READER="synthetic-learning-read-reader",UNASSIGNED="synthetic-learning-read-unassigned";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic learning read identities");};}}
    record Fixture(UUID school,UUID managerRole,UUID teacherRole,String manager){
        String root(){return "/api/v1/schools/"+school+"/academic-years/"+YEAR+"/classes/"+CLASS;}
        String list(){return root()+"/learning-courses";}
        String detail(UUID course){return list()+"/"+course;}
        String options(){return root()+"/learning-options";}
    }

    @Test void exactStaffListOptionsDetailRetainPrivateManagerPublishedReaderAndAssignment()throws Exception{
        var f=fixture(MANAGER);var peer=fixture(PEER);
        var before=stored(f);var peerBefore=stored(peer);
        for(String actor:List.of(MANAGER,TEACHER)){
            page(f,actor,1,null).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$[0].id").value(DRAFT.toString())).andExpect(jsonPath("$[0].state").value("DRAFT"));
            read(f.options(),actor).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.canManage").value(true));
            read(f.detail(DRAFT),actor).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.course.id").value(DRAFT.toString()))
                .andExpect(jsonPath("$.lessons[0].body").value("Synthetic private draft lesson"));
            read(f.detail(ARCHIVED),actor).andExpect(status().isOk()).andExpect(jsonPath("$.course.state").value("ARCHIVED"));
        }
        page(f,READER,1,null).andExpect(status().isOk()).andExpect(jsonPath("$[0].id").value(FIRST.toString()));
        page(f,READER,1,FIRST).andExpect(status().isOk()).andExpect(jsonPath("$[0].id").value(SECOND.toString()));
        read(f.options(),READER).andExpect(status().isOk()).andExpect(jsonPath("$.canManage").value(false))
            .andExpect(jsonPath("$.subjects[0].id").value(SUBJECT.toString()));
        read(f.detail(FIRST),READER).andExpect(status().isOk()).andExpect(jsonPath("$.lessons[0].body").value("Synthetic published lesson"));
        read(f.detail(DRAFT),READER).andExpect(status().isNotFound());read(f.detail(ARCHIVED),READER).andExpect(status().isNotFound());
        read(f.detail(UNKNOWN),MANAGER).andExpect(status().isNotFound());
        page(f,UNASSIGNED,1,null).andExpect(status().isForbidden());read(f.options(),UNASSIGNED).andExpect(status().isForbidden());
        read(f.detail(FIRST),UNASSIGNED).andExpect(status().isForbidden());read(peer.detail(FIRST),MANAGER).andExpect(status().isForbidden());
        read(f.list().replace(CLASS.toString(),SIBLING.toString()),TEACHER).andExpect(status().isForbidden());
        assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    @Test void actualDowngradeBeforePaginationAndReaderUpgradeNeverBroadensInFlightOptionsOrList()throws Exception{
        for(boolean upgrade:List.of(false,true)){
            for(boolean options:List.of(false,true)){
                var f=fixture(MANAGER);var before=stored(f);
                if(upgrade)try(var c=db()){revokeManage(c,f);}
                String relation=options?"academic_subject":"learning_course";
                var result=blocked(relation,options?"from academic_subject":"from learning_course",
                    ()->(options?read(f.options(),MANAGER):page(f,MANAGER,1,FIRST)).andReturn().getResponse(),c->{
                        if(upgrade)exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'learning.courses.manage')",f.school(),f.managerRole());
                        else revokeManage(c,f);
                    });
                assertThat(result.getStatus()).isEqualTo(200);assertThat(result.getHeader("Cache-Control")).isEqualTo("no-store");
                var body=json.readTree(result.getContentAsString());
                if(options){
                    assertThat(body.path("canManage").booleanValue()).isFalse();
                    if(upgrade)read(f.options(),MANAGER).andExpect(status().isOk()).andExpect(jsonPath("$.canManage").value(true));
                }else{
                    // The initial wide manager would see the intervening
                    // private draft. Repage before LIMIT, preserving cursor.
                    assertThat(body.size()).isEqualTo(1);
                    assertThat(body.get(0).path("id").asText()).isEqualTo(SECOND.toString());
                    assertThat(body.toString()).doesNotContain(LATER_DRAFT.toString(),"Synthetic private");
                    if(upgrade)page(f,MANAGER,1,FIRST).andExpect(status().isOk()).andExpect(jsonPath("$[0].id").value(LATER_DRAFT.toString()));
                }
                assertThat(stored(f)).isEqualTo(before);
            }
        }
    }

    @Test void assignedReaderGainingManageWhileWaitingForClassKeyCannotBroadenOriginalRead()throws Exception{
        for(String operation:List.of("list","options","draft")){
            var f=fixture(MANAGER);var before=stored(f);
            try(var c=db()){
                exec(c,"delete from role_permission where school_id=? and role_id=? and permission='learning.courses.manage'",f.school(),f.teacherRole());
                exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'learning.courses.read')",f.school(),f.teacherRole());
            }
            String path=switch(operation){case "list"->f.list();case "options"->f.options();default->f.detail(DRAFT);};
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                exec(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:class-staff:"+f.school()+":"+YEAR+":"+CLASS+":"+TEACHER);
                var pending=pool.submit(()->(operation.equals("list")?page(f,TEACHER,1,null):read(path,TEACHER)).andReturn().getResponse());
                try{
                    await(observer,pid,"%pg_advisory_xact_lock_shared%",pending);
                    try(var c=db()){
                        exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'learning.courses.manage')",f.school(),f.teacherRole());
                    }
                }finally{blocker.rollback();}
                var result=pending.get(30,TimeUnit.SECONDS);
                switch(operation){
                    case "list" -> {
                        assertThat(result.getStatus()).isEqualTo(200);
                        var body=json.readTree(result.getContentAsString());
                        assertThat(body.size()).isEqualTo(1);
                        assertThat(body.get(0).path("id").asText()).isEqualTo(FIRST.toString());
                        page(f,TEACHER,1,null).andExpect(status().isOk()).andExpect(jsonPath("$[0].id").value(DRAFT.toString()));
                    }
                    case "options" -> {
                        assertThat(result.getStatus()).isEqualTo(200);
                        assertThat(json.readTree(result.getContentAsString()).path("canManage").booleanValue()).isFalse();
                        read(path,TEACHER).andExpect(status().isOk()).andExpect(jsonPath("$.canManage").value(true));
                    }
                    case "draft" -> {
                        assertDenied(result,path,404);
                        read(path,TEACHER).andExpect(status().isOk()).andExpect(jsonPath("$.course.id").value(DRAFT.toString()));
                    }
                    default -> throw new AssertionError(operation);
                }
            }
            assertThat(stored(f)).isEqualTo(before);
        }
    }

    @Test void assignedStaffWithoutOriginalReadDeniedBeforeClassWaitAndMustStartNewRequestAfterGrant()throws Exception{
        var f=fixture(MANAGER);var before=stored(f);
        try(var c=db()){exec(c,"delete from role_permission where school_id=? and role_id=? and permission='learning.courses.manage'",f.school(),f.teacherRole());}
        try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            exec(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:class-staff:"+f.school()+":"+YEAR+":"+CLASS+":"+TEACHER);
            try{
                var pending=pool.submit(()->read(f.options(),TEACHER).andReturn().getResponse());
                // No original learning grant: deny without waiting for class
                // assignment, irrespective of any newly available grant.
                assertDenied(pending.get(10,TimeUnit.SECONDS),f.options(),403);
                try(var c=db()){exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'learning.courses.read')",f.school(),f.teacherRole());}
            }finally{blocker.rollback();}
        }
        read(f.options(),TEACHER).andExpect(status().isOk()).andExpect(jsonPath("$.canManage").value(false));
        assertThat(stored(f)).isEqualTo(before);
    }

    @Test void actualLessonWaitReprovesCurrentDraftVisibilityAndAllowsPublishedReaderOnly()throws Exception{
        for(UUID course:List.of(DRAFT,FIRST,ARCHIVED)){
            var f=fixture(MANAGER);var before=stored(f);
            var response=blocked("learning_lesson","from learning_lesson",
                ()->read(f.detail(course),MANAGER).andReturn().getResponse(),c->revokeManage(c,f));
            if(course.equals(FIRST)){
                assertThat(response.getStatus()).isEqualTo(200);
                assertThat(json.readTree(response.getContentAsString()).path("lessons").get(0).path("body").asText()).isEqualTo("Synthetic published lesson");
            }else assertDenied(response,f.detail(course),404);
            assertThat(stored(f)).isEqualTo(before);
        }
    }

    @Test void actualListOptionsAndAbsentDetailWaitDenyCurrentRoleMemberOrModuleLossWithoutContent()throws Exception{
        for(String operation:List.of("list","options","absent")){
            var f=fixture(MANAGER);var before=stored(f);
            String actor=operation.equals("options")?TEACHER:MANAGER;
            String relation=operation.equals("options")?"academic_subject":"learning_course";
            String path=switch(operation){case "list"->f.list();case "options"->f.options();default->f.detail(UNKNOWN);};
            var response=blocked(relation,"from "+relation,()->read(path,actor).andReturn().getResponse(),c->{
                switch(operation){
                    case "list" -> exec(c,"delete from role_permission where school_id=? and role_id=? and permission in ('learning.courses.read','learning.courses.manage')",f.school(),f.managerRole());
                    case "options" -> exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),TEACHER);
                    case "absent" -> exec(c,"update school_module_setting set enabled=false,revision=revision+1 where school_id=? and module_key='learning'",f.school());
                    default -> throw new AssertionError(operation);
                }
            });
            assertDenied(response,path,403);assertThat(stored(f)).isEqualTo(before);
        }
    }

    @Test void broadToExactAssignedManagerAfterCourseReadDoesNotAcquireNewClassKey()throws Exception{
        var f=fixture(MANAGER);var before=stored(f);
        try(var blocker=db();var observer=db();var classBlocker=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);classBlocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
            exec(blocker,"lock table learning_lesson in access exclusive mode");
            var pending=pool.submit(()->read(f.detail(DRAFT),MANAGER).andReturn().getResponse());
            try{
                await(observer,pid,"%from learning_lesson%",pending);
                exec(classBlocker,"set local lock_timeout='5s'");
                exec(classBlocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:class-staff:"+f.school()+":"+YEAR+":"+CLASS+":"+MANAGER);
                try(var c=db()){exec(c,"delete from role_permission where school_id=? and role_id=? and permission='academics.manage'",f.school(),f.managerRole());}
                blocker.rollback();
                // Existing assigned manager remains current; final proof must
                // not try to acquire a new key while holding the course row.
                var result=pending.get(10,TimeUnit.SECONDS);
                assertThat(result.getStatus()).isEqualTo(200);
                assertThat(json.readTree(result.getContentAsString()).path("course").path("id").asText()).isEqualTo(DRAFT.toString());
            }finally{blocker.rollback();classBlocker.rollback();}
        }
        assertThat(stored(f)).isEqualTo(before);
    }

    @FunctionalInterface interface Request {org.springframework.mock.web.MockHttpServletResponse run()throws Exception;}
    @FunctionalInterface interface Change {void run(Connection c)throws Exception;}
    private org.springframework.mock.web.MockHttpServletResponse blocked(String relation,String query,Request request,Change change)throws Exception{
        try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
            exec(blocker,"lock table "+relation+" in access exclusive mode");
            var pending=pool.submit(request::run);
            try{
                await(observer,pid,"%"+query+"%",pending);
                try(var c=db()){change.run(c);}
            }finally{blocker.rollback();}
            return pending.get(30,TimeUnit.SECONDS);
        }
    }
    private static void await(Connection observer,long blocker,String query,java.util.concurrent.Future<?> pending)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(observer,"select count(*) from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and query ilike ?",blocker,query)==0){
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected learning read wait: "+query);
            Thread.sleep(50);exec(observer,"select pg_stat_clear_snapshot()");
        }
    }
    private void assertDenied(org.springframework.mock.web.MockHttpServletResponse response,String path,int status)throws Exception{
        assertThat(response.getStatus()).isEqualTo(status);assertThat(response.getHeader("Cache-Control")).contains("no-store");
        String raw=response.getContentAsString();
        if(!raw.isBlank()){
            var denied=json.readTree(raw);assertThat(denied.isObject()).isTrue();
            if(denied.has("instance")){
                assertThat(denied.path("instance").asText()).isEqualTo(path);
                ((com.fasterxml.jackson.databind.node.ObjectNode)denied).remove("instance");
            }
            assertThat(denied.toString()).doesNotContain("Synthetic private","Synthetic published","lessons","canManage","subjects",
                DRAFT.toString(),FIRST.toString(),LATER_DRAFT.toString(),ARCHIVED.toString(),SUBJECT.toString());
        }
    }
    private static void revokeManage(Connection c,Fixture f)throws Exception{
        exec(c,"delete from role_permission where school_id=? and role_id=? and permission='learning.courses.manage'",f.school(),f.managerRole());
    }
    private ResultActions read(String path,String actor)throws Exception{return mvc.perform(get(path).with(auth(actor)));}
    private ResultActions page(Fixture f,String actor,int limit,UUID after)throws Exception{
        var req=get(f.list()).queryParam("limit",Integer.toString(limit)).with(auth(actor));if(after!=null)req.queryParam("after",after.toString());
        return mvc.perform(req);
    }
    private static org.springframework.test.web.servlet.request.RequestPostProcessor auth(String actor){return jwt().jwt(j->j.subject(actor));}

    private static Fixture fixture(String manager)throws Exception{
        UUID school=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic learning read','#164E63','UTC','en-IN',false)",school,"synth-learning-read-"+school);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'learning',true,1)",school);
            UUID mr=grant(c,school,manager,"academics.manage","learning.courses.manage","learning.courses.read");
            UUID tr=grant(c,school,TEACHER,"learning.courses.manage");
            grant(c,school,READER,"academics.read","learning.courses.read");
            grant(c,school,UNASSIGNED,"learning.courses.manage");
            exec(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',date '2032-01-01',date '2032-12-31')",school,YEAR);
            exec(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A'),(?,?,?,'Synthetic class','B')",school,YEAR,CLASS,school,YEAR,SIBLING);
            exec(c,"insert into academic_subject(school_id,year_id,id,code,label) values (?,?,?,'SCI','Synthetic science')",school,YEAR,SUBJECT);
            exec(c,"insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values (?,?,?,?,false),(?,?,?,?,false)",school,YEAR,CLASS,TEACHER,school,YEAR,CLASS,manager);
            for(UUID course:List.of(DRAFT,FIRST,LATER_DRAFT,SECOND,ARCHIVED)){
                String state=course.equals(ARCHIVED)?"ARCHIVED":course.equals(FIRST)||course.equals(SECOND)?"PUBLISHED":"DRAFT";
                String title=state.equals("PUBLISHED")?"Synthetic published course":"Synthetic private course";
                String lesson=state.equals("PUBLISHED")?"Synthetic published lesson":state.equals("ARCHIVED")?"Synthetic private archived lesson":"Synthetic private draft lesson";
                exec(c,"insert into learning_course(school_id,year_id,class_id,subject_id,id,title,summary,state,revision,published_at) values (?,?,?,?,?,?,'Synthetic summary',?,?,case when ?='DRAFT' then null else clock_timestamp() end)",school,YEAR,CLASS,SUBJECT,course,title,state,state.equals("DRAFT")?0:state.equals("PUBLISHED")?1:2,state);
                exec(c,"insert into learning_lesson(school_id,course_id,id,position,title,body) values (?,?,?,1,'Synthetic lesson',?)",school,course,LESSON,lesson);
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
            for(String table:List.of("learning_course","learning_lesson","academic_subject","class_staff","audit_event")){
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
    private static UUID id(int n){return UUID.fromString("a1640000-0000-4000-8000-%012d".formatted(n));}
}
