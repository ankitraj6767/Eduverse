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
@Import(HomeworkListOptionsAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class HomeworkListOptionsAuthorityTest {
    static final UUID YEAR=id(1),TERM=id(2),CLASS=id(3),SIBLING=id(4),SUBJECT=id(5),DRAFT=id(6),FIRST=id(7),DRAFT_LATER=id(8),SECOND=id(9);
    static final String MANAGER="synthetic-homework-list-manager",PEER="synthetic-homework-list-peer",
        TEACHER="synthetic-homework-list-teacher",READER="synthetic-homework-list-reader",UNASSIGNED="synthetic-homework-list-unassigned";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic homework list identities");};}}
    record Fixture(UUID school,UUID managerRole,UUID teacherRole,String manager){
        String root(){return "/api/v1/schools/"+school+"/academic-years/"+YEAR+"/classes/"+CLASS;}
    }

    @Test void exactListAndOptionsRetainPrivateManagerPublishedOnlyReaderAndOriginalCursor()throws Exception{
        var f=fixture(MANAGER);var peer=fixture(PEER);
        var before=stored(f);var peerBefore=stored(peer);
        for(String actor:List.of(MANAGER,TEACHER)){
            page(f,actor,1,null).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$[0].id").value(DRAFT.toString())).andExpect(jsonPath("$[0].published").value(false));
            options(f,actor).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.canManage").value(true));
        }
        page(f,READER,1,null).andExpect(status().isOk()).andExpect(jsonPath("$[0].id").value(FIRST.toString()));
        page(f,READER,1,FIRST).andExpect(status().isOk()).andExpect(jsonPath("$[0].id").value(SECOND.toString()));
        options(f,READER).andExpect(status().isOk()).andExpect(jsonPath("$.canManage").value(false))
            .andExpect(jsonPath("$.terms[0].id").value(TERM.toString())).andExpect(jsonPath("$.subjects[0].id").value(SUBJECT.toString()));
        page(f,UNASSIGNED,1,null).andExpect(status().isForbidden());options(f,UNASSIGNED).andExpect(status().isForbidden());
        page(peer,MANAGER,1,null).andExpect(status().isForbidden());options(peer,MANAGER).andExpect(status().isForbidden());
        mvc.perform(get(f.root().replace(CLASS.toString(),SIBLING.toString())+"/homework").with(auth(TEACHER))).andExpect(status().isForbidden());
        assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    @Test void actualManagerDowngradeWhilePrivateListWaitsRepagesPublishedRowsBeforeLimitAndOptionsReproof()throws Exception{
        for(boolean options:List.of(false,true)){
            var f=fixture(MANAGER);var before=stored(f);
            var response=blocked(f,options?"academic_subject":"class_homework",MANAGER,options,
                c->exec(c,"delete from role_permission where school_id=? and role_id=? and permission='academics.assignments.manage'",f.school(),f.managerRole()));
            assertThat(response.getStatus()).isEqualTo(200);
            assertThat(response.getHeader("Cache-Control")).isEqualTo("no-store");
            var body=json.readTree(response.getContentAsString());
            if(options){
                assertThat(body.path("canManage").booleanValue()).isFalse();
                assertThat(body.path("terms").size()).isEqualTo(1);
            }else{
                // Initial manager page would have been only the first draft.
                // Downgrade must produce the real published first row, not
                // a filtered empty page after a private-row LIMIT.
                assertThat(body.size()).isEqualTo(1);
                assertThat(body.get(0).path("id").asText()).isEqualTo(FIRST.toString());
                assertThat(body.get(0).path("published").booleanValue()).isTrue();
                assertThat(body.toString()).doesNotContain(DRAFT.toString(),"Synthetic unpublished private text");
                page(f,MANAGER,1,FIRST).andExpect(status().isOk()).andExpect(jsonPath("$[0].id").value(SECOND.toString()));
            }
            assertThat(stored(f)).isEqualTo(before);
        }
    }

    @Test void downgradeWithNonNullCursorReappliesPublishedVisibilityBeforeLimit()throws Exception{
        var f=fixture(MANAGER);var before=stored(f);
        page(f,MANAGER,1,FIRST).andExpect(status().isOk()).andExpect(jsonPath("$[0].id").value(DRAFT_LATER.toString()));
        var response=blocked(f,"class_homework",MANAGER,false,FIRST,
            c->exec(c,"delete from role_permission where school_id=? and role_id=? and permission='academics.assignments.manage'",f.school(),f.managerRole()));
        assertThat(response.getStatus()).isEqualTo(200);
        var rows=json.readTree(response.getContentAsString());
        assertThat(rows.size()).isEqualTo(1);
        assertThat(rows.get(0).path("id").asText()).isEqualTo(SECOND.toString());
        assertThat(rows.toString()).doesNotContain(DRAFT_LATER.toString(),"Synthetic unpublished private text");
        assertThat(stored(f)).isEqualTo(before);
    }

    @Test void actualReaderToManagerGrantWhileWaitingNeverUpgradesInFlightListOrOptions()throws Exception{
        for(boolean options:List.of(false,true)){
            var f=fixture(MANAGER);var before=stored(f);
            try(var c=db()){
                exec(c,"delete from role_permission where school_id=? and role_id=? and permission='academics.assignments.manage'",f.school(),f.managerRole());
            }
            var response=blocked(f,options?"academic_subject":"class_homework",MANAGER,options,
                c->exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'academics.assignments.manage')",f.school(),f.managerRole()));
            assertThat(response.getStatus()).isEqualTo(200);
            var body=json.readTree(response.getContentAsString());
            if(options){
                assertThat(body.path("canManage").booleanValue()).isFalse();
                options(f,MANAGER).andExpect(status().isOk()).andExpect(jsonPath("$.canManage").value(true));
            }else{
                assertThat(body.size()).isEqualTo(1);
                assertThat(body.get(0).path("id").asText()).isEqualTo(FIRST.toString());
                assertThat(body.toString()).doesNotContain(DRAFT.toString(),DRAFT_LATER.toString(),"Synthetic unpublished private text");
                page(f,MANAGER,1,null).andExpect(status().isOk()).andExpect(jsonPath("$[0].id").value(DRAFT.toString()));
            }
            assertThat(stored(f)).isEqualTo(before);
        }
    }

    @Test void actualListAndOptionsRelationWaitWithCurrentCompleteRoleOrMemberLossDisclosesNothing()throws Exception{
        for(boolean options:List.of(false,true)){
            var f=fixture(MANAGER);var before=stored(f);
            var response=blocked(f,options?"academic_term":"class_homework",options?TEACHER:MANAGER,options,c->{
                if(options)exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),TEACHER);
                else exec(c,"delete from role_permission where school_id=? and role_id=? and permission in ('academics.assignments.read','academics.assignments.manage')",f.school(),f.managerRole());
            });
            assertThat(response.getStatus()).isEqualTo(403);assertThat(response.getHeader("Cache-Control")).contains("no-store");
            assertThat(response.getContentAsString()).doesNotContain("Synthetic unpublished private text","Synthetic published",
                DRAFT.toString(),FIRST.toString(),SECOND.toString(),SUBJECT.toString(),TERM.toString(),"canManage","terms","subjects","instructions");
            assertThat(stored(f)).isEqualTo(before);
        }
    }

    @FunctionalInterface interface Change {void run(Connection c)throws Exception;}
    private org.springframework.mock.web.MockHttpServletResponse blocked(Fixture f,String relation,String actor,boolean options,Change change)throws Exception{
        return blocked(f,relation,actor,options,null,change);
    }
    private org.springframework.mock.web.MockHttpServletResponse blocked(Fixture f,String relation,String actor,boolean options,UUID after,Change change)throws Exception{
        try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
            exec(blocker,"lock table "+relation+" in access exclusive mode");
            var task=pool.submit(()->(options?options(f,actor):page(f,actor,1,after)).andReturn().getResponse());
            try{
                long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
                while(count(observer,"select count(*) from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and query ilike ?",pid,"%from "+relation+"%")==0){
                    if(task.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected homework relation wait: "+relation);
                    Thread.sleep(50);exec(observer,"select pg_stat_clear_snapshot()");
                }
                try(var c=db()){change.run(c);}
            }finally{blocker.rollback();}
            return task.get(30,TimeUnit.SECONDS);
        }
    }
    private ResultActions page(Fixture f,String actor,int limit,UUID after)throws Exception{
        var req=get(f.root()+"/homework").queryParam("limit",Integer.toString(limit)).with(auth(actor));
        if(after!=null)req.queryParam("after",after.toString());
        return mvc.perform(req);
    }
    private ResultActions options(Fixture f,String actor)throws Exception{
        return mvc.perform(get(f.root()+"/homework-options").with(auth(actor)));
    }
    private static org.springframework.test.web.servlet.request.RequestPostProcessor auth(String actor){return jwt().jwt(j->j.subject(actor));}
    private static Fixture fixture(String manager)throws Exception{
        UUID school=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic homework list','#164E63','UTC','en-IN',false)",school,"synth-homework-list-"+school);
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
                exec(c,"insert into class_homework(school_id,year_id,class_id,term_id,subject_id,id,title,instructions,due_on,published,revision) values (?,?,?,?,?,?,?,?,date '2032-06-01',?,?)",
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
            for(String table:List.of("class_homework","academic_term","academic_subject","class_staff","audit_event")){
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
    private static UUID id(int n){return UUID.fromString("a1600000-0000-4000-8000-%012d".formatted(n));}
}
