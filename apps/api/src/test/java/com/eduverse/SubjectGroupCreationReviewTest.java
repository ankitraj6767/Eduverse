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
@Import(SubjectGroupCreationReviewTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class SubjectGroupCreationReviewTest {
    static final UUID YEAR=id(1),NEXT=id(2),A=id(3),B=id(4),OTHER=id(5);
    static final String MANAGER="synthetic-group-review-manager",PEER="synthetic-group-review-peer",READER="synthetic-group-review-reader";
    static final String CODE="SCIENCE";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic subject group review identities");};}}
    record Fixture(UUID school,UUID readRole,UUID manageRole,String manager){
        String path(){return path(CODE);}
        String path(String code){return "/api/v1/schools/"+school+"/academic-years/"+YEAR+"/subject-groups/"+code;}
    }

    @Test void canonicalNativeReviewIsReadOnlyExactOrderedAndExistingRevisionZeroPutRemainsSeparate()throws Exception{
        var f=fixture(MANAGER);var peer=fixture(PEER);
        save(peer,PEER,CODE,0,"Synthetic peer",List.of(A)).andExpect(status().isCreated());
        var before=stored(f);var peerBefore=stored(peer);
        var result=review(f,MANAGER,CODE,0,"  Cafe\u0301 Science  ",List.of(B,A)).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.schoolId").value(f.school().toString())).andExpect(jsonPath("$.yearId").value(YEAR.toString()))
            .andExpect(jsonPath("$.code").value(CODE)).andExpect(jsonPath("$.label").value("Café Science"))
            .andExpect(jsonPath("$.expectedRevision").value(0)).andExpect(jsonPath("$.observation").value("UNUSED_AT_REVIEW"))
            .andExpect(jsonPath("$.subjects[0].id").value(B.toString())).andExpect(jsonPath("$.subjects[1].id").value(A.toString()))
            .andReturn().getResponse();
        var keys=new java.util.HashSet<String>();json.readTree(result.getContentAsString()).fieldNames().forEachRemaining(keys::add);
        assertThat(keys).containsExactlyInAnyOrder("schoolId","yearId","code","label","expectedRevision","subjects","observation");
        assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        save(f,MANAGER,CODE,0,"Café Science",List.of(B,A)).andExpect(status().isCreated()).andExpect(jsonPath("$.revision").value(1));
        mvc.perform(get(f.path()).with(auth(MANAGER))).andExpect(status().isOk()).andExpect(jsonPath("$.label").value("Café Science"))
            .andExpect(jsonPath("$.subjects[0].id").value(B.toString())).andExpect(jsonPath("$.subjects[1].id").value(A.toString()));
        var after=stored(f);
        review(f,MANAGER,CODE,0,"Synthetic changed",List.of(A)).andExpect(status().isConflict()).andExpect(content().string(""));
        assertThat(stored(f)).isEqualTo(after);
        mvc.perform(post(f.path()+"/retire").with(auth(MANAGER)).contentType("application/json").content("{\"expectedRevision\":1}"))
            .andExpect(status().isOk()).andExpect(jsonPath("$.state").value("RETIRED"));
        var retired=stored(f);
        review(f,MANAGER,CODE,0,"Synthetic changed",List.of(A)).andExpect(status().isConflict()).andExpect(content().string(""));
        save(f,MANAGER,CODE,0,"Synthetic changed",List.of(A)).andExpect(status().isConflict());
        assertThat(stored(f)).isEqualTo(retired);assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    @Test void wrongYearSubjectGrantStrictWireAndOrphanHistoryDoNotProveUnused()throws Exception{
        var f=fixture(MANAGER);var peer=fixture(PEER);
        try(var c=db()){
            exec(c,"insert into school_subject_group_version(school_id,year_id,code,version,label) values (?,?, 'ORPHAN',1,'Synthetic orphan version')",f.school(),YEAR);
            exec(c,"insert into school_subject_group_member(school_id,year_id,code,version,ordinal,subject_id) values (?,?, 'ORPHAN',1,1,?)",f.school(),YEAR,A);
        }
        var before=stored(f);var peerBefore=stored(peer);
        review(f,MANAGER,"ORPHAN",0,"Synthetic label",List.of(A)).andExpect(status().isConflict()).andExpect(content().string(""))
            .andExpect(header().string("Cache-Control","no-store"));
        review(f,MANAGER,CODE,0,"Synthetic label",List.of(OTHER)).andExpect(status().isNotFound()).andExpect(content().string(""));
        review(f,READER,CODE,0,"Synthetic label",List.of(A)).andExpect(status().isForbidden()).andExpect(content().string(""));
        review(peer,MANAGER,CODE,0,"Synthetic label",List.of(A)).andExpect(status().isForbidden());
        review(f,MANAGER,CODE,1,"Synthetic label",List.of(A)).andExpect(status().isBadRequest()).andExpect(content().string(""));
        review(f,MANAGER,"science",0,"Synthetic label",List.of(A)).andExpect(status().isBadRequest());
        var wrongYear="/api/v1/schools/"+f.school()+"/academic-years/"+id(99)+"/subject-groups/"+CODE+"/creation-review";
        mvc.perform(post(wrongYear).with(auth(MANAGER)).contentType("application/json").content(input(0,"Synthetic label",List.of(A))))
            .andExpect(status().isNotFound()).andExpect(content().string(""));
        String path=f.path()+"/creation-review",valid=input(0,"Synthetic label",List.of(A));
        mvc.perform(post(path+"?unknown=1").with(auth(MANAGER)).contentType("application/json").content(valid)).andExpect(status().isBadRequest());
        mvc.perform(post(path).param("after","x").with(auth(MANAGER)).contentType("application/json").content(valid)).andExpect(status().isBadRequest());
        for(String bad:List.of(valid.substring(0,valid.length()-1)+",\"label\":\"duplicate\"}",
            valid.substring(0,valid.length()-1)+",\"extra\":true}",valid+" {}",input(0,"Synthetic label",List.of(A,A)))){
            mvc.perform(post(path).with(auth(MANAGER)).contentType("application/json").content(bad)).andExpect(status().isBadRequest());
        }
        assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    @Test void actualReviewSharedCodeKeyWaitsForExistingSaveThenConflictWithoutAdditionalRowsOrAudit()throws Exception{
        var f=fixture(MANAGER);
        try(var blocker=db();var observer=db();var pool=Executors.newFixedThreadPool(2)){
            blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
            exec(blocker,"lock table audit_event in access exclusive mode");
            var writer=pool.submit(()->save(f,MANAGER,CODE,0,"Synthetic committed",List.of(A,B)).andReturn().getResponse().getStatus());
            java.util.concurrent.Future<Integer> pending=null;
            try{
                await(observer,pid,"%insert into audit_event%",writer);
                long writerPid=count(observer,"select pid from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and query ilike '%insert into audit_event%'",pid);
                pending=pool.submit(()->review(f,MANAGER,CODE,0,"Synthetic competing review",List.of(B,A)).andReturn().getResponse().getStatus());
                await(observer,writerPid,"%subject_group_code_review_lock%",pending);
            }finally{blocker.rollback();}
            assertThat(writer.get(30,TimeUnit.SECONDS)).isEqualTo(201);
            assertThat(pending.get(30,TimeUnit.SECONDS)).isEqualTo(409);
        }
        try(var c=db()){
            assertThat(count(c,"select count(*) from school_subject_group where school_id=? and year_id=? and code=? and revision=1",f.school(),YEAR,CODE)).isEqualTo(1);
            assertThat(count(c,"select count(*) from school_subject_group_version where school_id=? and year_id=? and code=?",f.school(),YEAR,CODE)).isEqualTo(1);
            assertThat(count(c,"select count(*) from school_subject_group_member where school_id=? and year_id=? and code=?",f.school(),YEAR,CODE)).isEqualTo(2);
            assertThat(count(c,"select count(*) from audit_event where school_id=? and action='academic.subject-group.created'",f.school())).isEqualTo(1);
        }
    }

    @Test void actualCodeAndSubjectWaitLateAuthorityLossDenyWithoutReviewWrites()throws Exception{
        for(boolean code:List.of(true,false)){
            var f=fixture(MANAGER);var before=stored(f);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                if(code)exec(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:subject-group:"+f.school()+":"+YEAR+":"+CODE);
                else exec(blocker,"lock table academic_subject in access exclusive mode");
                var pending=pool.submit(()->review(f,MANAGER,CODE,0,"Synthetic review",List.of(A,B)).andReturn().getResponse());
                try{
                    await(observer,pid,code?"%subject_group_code_review_lock%":"%from academic_subject%",pending);
                    try(var c=db()){
                        exec(c,"delete from role_permission where school_id=? and role_id=? and permission='subject_groups.manage'",f.school(),f.manageRole());
                    }
                }finally{blocker.rollback();}
                var denied=pending.get(30,TimeUnit.SECONDS);
                assertThat(denied.getStatus()).isEqualTo(403);assertThat(denied.getHeader("Cache-Control")).isEqualTo("no-store");
                assertThat(denied.getContentAsString()).isEmpty();
            }
            assertThat(stored(f)).isEqualTo(before);
        }
    }

    private ResultActions save(Fixture f,String actor,String code,long expected,String label,List<UUID> ids)throws Exception{
        return mvc.perform(put(f.path(code)).with(auth(actor)).contentType("application/json").content(input(expected,label,ids)));
    }
    private ResultActions review(Fixture f,String actor,String code,long expected,String label,List<UUID> ids)throws Exception{
        return mvc.perform(post(f.path(code)+"/creation-review").with(auth(actor)).contentType("application/json").content(input(expected,label,ids)));
    }
    private String input(long expected,String label,List<UUID> ids)throws Exception{
        return json.writeValueAsString(Map.of("expectedRevision",expected,"label",label,"subjectIds",ids));
    }
    private static org.springframework.test.web.servlet.request.RequestPostProcessor auth(String actor){return jwt().jwt(j->j.subject(actor));}
    private static void await(Connection observer,long blocker,String marker,java.util.concurrent.Future<?> pending)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(observer,"select count(*) from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and query ilike ?",blocker,marker)==0){
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected group review wait: "+marker);
            Thread.sleep(50);exec(observer,"select pg_stat_clear_snapshot()");
        }
    }
    private static Fixture fixture(String manager)throws Exception{
        UUID school=UUID.randomUUID(),read=UUID.randomUUID(),manage=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic group review','#164E63','UTC','en-IN',false)",school,"synth-group-review-"+school);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'subject_groups',true,1)",school);
            for(String actor:List.of(manager,READER))exec(c,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic reader'),(?,?,'Synthetic manager')",school,read,school,manage);
            for(String grant:List.of("academics.read","subject_groups.read"))exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,read,grant);
            for(String grant:List.of("academics.manage","subject_groups.manage"))exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,manage,grant);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?),(?,?,?),(?,?,?)",school,manager,read,school,manager,manage,school,READER,read);
            exec(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',date '2032-01-01',date '2032-12-31'),(?,?,'Synthetic next year',date '2033-01-01',date '2033-12-31')",school,YEAR,school,NEXT);
            exec(c,"insert into academic_subject(school_id,year_id,id,code,label) values (?,?,?,'SCI','Synthetic science'),(?,?,?,'TECH','Synthetic technology'),(?,?,?,'SCI','Synthetic next science')",school,YEAR,A,school,YEAR,B,school,NEXT,OTHER);
            c.commit();return new Fixture(school,read,manage,manager);
        }
    }
    private static List<String> stored(Fixture f)throws Exception{
        try(var c=db()){
            var out=new java.util.ArrayList<String>();
            for(String table:List.of("school_subject_group","school_subject_group_version","school_subject_group_member","academic_subject","audit_event")){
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
    private static UUID id(int n){return UUID.fromString("a1760000-0000-4000-8000-%012d".formatted(n));}
}
