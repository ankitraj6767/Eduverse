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
@Import(SubjectGroupSaveCurrentAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class SubjectGroupSaveCurrentAuthorityTest {
    static final UUID YEAR=id(1),NEXT=id(2),A=id(3),B=id(4),OTHER=id(5);
    static final String MANAGER="synthetic-group-save-manager",PEER="synthetic-group-save-peer",READER="synthetic-group-save-reader";
    static final String CODE="SCIENCE";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic subject group save identities");};}}
    record Fixture(UUID school,UUID readRole,UUID manageRole,String manager){
        String path(){return "/api/v1/schools/"+school+"/academic-years/"+YEAR+"/subject-groups/"+CODE;}
    }

    @Test void existingOrderedCreateEditNoopAndTerminalRevisionSemanticsRemain()throws Exception{
        var f=fixture(MANAGER);var peer=fixture(PEER);
        save(peer,PEER,0,"Synthetic peer group",List.of(B)).andExpect(status().isCreated());
        var peerBefore=stored(peer);
        save(f,MANAGER,0,"Synthetic initial group",List.of(A,B)).andExpect(status().isCreated())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.revision").value(1))
            .andExpect(jsonPath("$.state").value("ACTIVE")).andExpect(jsonPath("$.label").value("Synthetic initial group"));
        read(f,MANAGER).andExpect(status().isOk()).andExpect(jsonPath("$.subjects[0].id").value(A.toString()))
            .andExpect(jsonPath("$.subjects[1].id").value(B.toString()));
        var before=stored(f);
        save(f,MANAGER,0,"Synthetic other group",List.of(A)).andExpect(status().isConflict());
        save(f,MANAGER,1,"Synthetic other group",List.of(OTHER)).andExpect(status().isNotFound());
        save(f,READER,1,"Synthetic other group",List.of(A)).andExpect(status().isForbidden());
        save(peer,MANAGER,1,"Synthetic other group",List.of(A)).andExpect(status().isForbidden());
        assertThat(stored(f)).isEqualTo(before);
        save(f,MANAGER,1,"Synthetic revised group",List.of(B,A)).andExpect(status().isOk())
            .andExpect(jsonPath("$.revision").value(2)).andExpect(jsonPath("$.label").value("Synthetic revised group"));
        read(f,MANAGER).andExpect(status().isOk()).andExpect(jsonPath("$.subjects[0].id").value(B.toString()))
            .andExpect(jsonPath("$.subjects[1].id").value(A.toString()));
        try(var c=db()){
            assertThat(count(c,"select count(*) from school_subject_group_version where school_id=? and year_id=? and code=? and version=1 and label='Synthetic initial group'",f.school(),YEAR,CODE)).isEqualTo(1);
            assertThat(count(c,"select count(*) from school_subject_group_member where school_id=? and year_id=? and code=? and version=1 and ordinal=1 and subject_id=?",f.school(),YEAR,CODE,A)).isEqualTo(1);
            assertThat(count(c,"select count(*) from audit_event where school_id=? and action in ('academic.subject-group.created','academic.subject-group.updated')",f.school())).isEqualTo(2);
        }
        var revised=stored(f);
        save(f,MANAGER,2,"Synthetic revised group",List.of(B,A)).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(2));
        assertThat(stored(f)).isEqualTo(revised);
        mvc.perform(post(f.path()+"/retire").with(auth(MANAGER)).contentType("application/json").content("{\"expectedRevision\":2}"))
            .andExpect(status().isOk()).andExpect(jsonPath("$.state").value("RETIRED")).andExpect(jsonPath("$.revision").value(3));
        var retired=stored(f);
        save(f,MANAGER,0,"Synthetic new group",List.of(A)).andExpect(status().isConflict());
        save(f,MANAGER,3,"Synthetic new group",List.of(A)).andExpect(status().isConflict());
        assertThat(stored(f)).isEqualTo(retired);assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    @Test void actualAuditWaitAllExistingGrantMemberAndModuleLossRollsBackNewOrEditedGroup()throws Exception{
        for(boolean edit:List.of(false,true)){
            for(String loss:List.of("academics.read","subject_groups.read","academics.manage","subject_groups.manage","member","module")){
                var f=fixture(MANAGER);var peer=fixture(PEER);
                if(edit)save(f,MANAGER,0,"Synthetic original",List.of(A,B)).andExpect(status().isCreated());
                save(peer,PEER,0,"Synthetic peer",List.of(A)).andExpect(status().isCreated());
                var before=stored(f);var peerBefore=stored(peer);
                try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                    blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                    exec(blocker,"lock table audit_event in access exclusive mode");
                    var pending=pool.submit(()->save(f,MANAGER,edit?1:0,"Synthetic changed",List.of(B,A)).andReturn().getResponse().getStatus());
                    try{
                        await(observer,pid,"%insert into audit_event%",pending);
                        try(var c=db()){
                            switch(loss){
                                case "academics.read","subject_groups.read" -> exec(c,"delete from role_permission where school_id=? and role_id=? and permission=?",f.school(),f.readRole(),loss);
                                case "academics.manage","subject_groups.manage" -> exec(c,"delete from role_permission where school_id=? and role_id=? and permission=?",f.school(),f.manageRole(),loss);
                                case "member" -> exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),MANAGER);
                                case "module" -> exec(c,"update school_module_setting set enabled=false,revision=revision+1 where school_id=? and module_key='subject_groups'",f.school());
                                default -> throw new AssertionError(loss);
                            }
                        }
                    }finally{blocker.rollback();}
                    assertThat(pending.get(30,TimeUnit.SECONDS)).isEqualTo(403);
                }
                assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
            }
        }
    }

    @Test void codeKeySubjectAndNoopMemberRelationWaitMustReproveBeforeMissingOrReturningNoop()throws Exception{
        for(String gate:List.of("code","subject","noop")){
            var f=fixture(MANAGER);
            if(gate.equals("noop"))save(f,MANAGER,0,"Synthetic original",List.of(A,B)).andExpect(status().isCreated());
            var before=stored(f);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                String marker;
                if(gate.equals("code")){
                    marker="%subject_group_code_lock%";
                    exec(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:subject-group:"+f.school()+":"+YEAR+":"+CODE);
                }else{
                    String table=gate.equals("subject")?"academic_subject":"school_subject_group_member";
                    marker="%from "+table+"%";exec(blocker,"lock table "+table+" in access exclusive mode");
                }
                var pending=pool.submit(()->save(f,MANAGER,gate.equals("noop")?1:0,"Synthetic original",
                    gate.equals("subject")?List.of(OTHER):List.of(A,B)).andReturn().getResponse().getStatus());
                try{
                    await(observer,pid,marker,pending);
                    try(var c=db()){exec(c,"delete from role_permission where school_id=? and role_id=? and permission='subject_groups.manage'",f.school(),f.manageRole());}
                }finally{blocker.rollback();}
                assertThat(pending.get(30,TimeUnit.SECONDS)).isEqualTo(403);
            }
            assertThat(stored(f)).isEqualTo(before);
        }
    }

    @Test void initiallyMissingOneGrantCannotWaitOnCodeAndUpgradeSameRequest()throws Exception{
        var f=fixture(MANAGER);var before=stored(f);
        try(var c=db()){exec(c,"delete from role_permission where school_id=? and role_id=? and permission='subject_groups.manage'",f.school(),f.manageRole());}
        try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            exec(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:subject-group:"+f.school()+":"+YEAR+":"+CODE);
            try{
                var pending=pool.submit(()->save(f,MANAGER,0,"Synthetic original",List.of(A)).andReturn().getResponse().getStatus());
                assertThat(pending.get(10,TimeUnit.SECONDS)).isEqualTo(403);
                try(var c=db()){exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'subject_groups.manage')",f.school(),f.manageRole());}
            }finally{blocker.rollback();}
        }
        assertThat(stored(f)).isEqualTo(before);
        save(f,MANAGER,0,"Synthetic original",List.of(A)).andExpect(status().isCreated());
    }

    private ResultActions save(Fixture f,String actor,long expected,String label,List<UUID> ids)throws Exception{
        return mvc.perform(put(f.path()).with(auth(actor)).contentType("application/json")
            .content(json.writeValueAsString(Map.of("expectedRevision",expected,"label",label,"subjectIds",ids))));
    }
    private ResultActions read(Fixture f,String actor)throws Exception{return mvc.perform(get(f.path()).with(auth(actor)));}
    private static org.springframework.test.web.servlet.request.RequestPostProcessor auth(String actor){return jwt().jwt(j->j.subject(actor));}
    private static void await(Connection observer,long blocker,String marker,java.util.concurrent.Future<?> pending)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(observer,"select count(*) from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and query ilike ?",blocker,marker)==0){
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected subject group save wait: "+marker);
            Thread.sleep(50);exec(observer,"select pg_stat_clear_snapshot()");
        }
    }
    private static Fixture fixture(String manager)throws Exception{
        UUID school=UUID.randomUUID(),read=UUID.randomUUID(),manage=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic group save','#164E63','UTC','en-IN',false)",school,"synth-group-save-"+school);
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
    private static UUID id(int n){return UUID.fromString("a1750000-0000-4000-8000-%012d".formatted(n));}
}
