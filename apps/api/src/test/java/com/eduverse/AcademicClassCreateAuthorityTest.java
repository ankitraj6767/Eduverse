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
@Import(AcademicClassCreateAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class AcademicClassCreateAuthorityTest {
    static final UUID YEAR=id(1),KNOWN=id(2),UNKNOWN=id(3);
    static final String MANAGER="synthetic-class-create-manager",READER="synthetic-class-create-reader",PEER="synthetic-class-create-peer";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic class create identities");};}}
    record Fixture(UUID school,UUID role,String manager){
        String path(UUID year){return "/api/v1/schools/"+school+"/academic-years/"+year+"/classes";}
    }

    @Test void existingManageOnlyRandomClassCreationAndExactUniqueYearPairStayUnchanged()throws Exception{
        var f=fixture(MANAGER);var peer=fixture(PEER);var peerBefore=stored(peer);
        var response=create(f,YEAR,MANAGER,"  Synthetic Grade Two  ","  B  ").andExpect(status().isCreated())
            .andExpect(jsonPath("$.yearId").value(YEAR.toString())).andExpect(jsonPath("$.label").value("Synthetic Grade Two"))
            .andExpect(jsonPath("$.section").value("B")).andReturn().getResponse();
        UUID item=UUID.fromString(json.readTree(response.getContentAsString()).path("id").asText());
        assertThat(item.version()).isEqualTo(4);
        try(var c=db()){
            assertThat(count(c,"select count(*) from academic_class where school_id=? and year_id=? and id=? and label='Synthetic Grade Two' and section='B'",f.school(),YEAR,item)).isEqualTo(1);
            assertThat(count(c,"select count(*) from audit_event where school_id=? and action='academic.class.created' and actor_subject=? and resource_id=?",f.school(),MANAGER,item)).isEqualTo(1);
        }
        var before=stored(f);
        create(f,YEAR,MANAGER,"Synthetic Grade Two","B").andExpect(status().isConflict());
        create(f,UNKNOWN,MANAGER,"Synthetic Grade Three","C").andExpect(status().isNotFound());
        create(f,YEAR,READER,"Synthetic Grade Three","C").andExpect(status().isForbidden());
        create(peer,YEAR,MANAGER,"Synthetic Grade Three","C").andExpect(status().isForbidden());
        assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        create(peer,YEAR,PEER,"Synthetic Grade Two","B").andExpect(status().isCreated());
    }

    @Test void actualCatalogueYearAndClassInsertWaitLateManageLossDeniesWithoutWrites()throws Exception{
        for(String gate:List.of("catalogue","year","insert")){
            var f=fixture(MANAGER);var peer=fixture(PEER);var before=stored(f);var peerBefore=stored(peer);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                String marker;
                if(gate.equals("catalogue")){
                    marker="%academic_catalogue_lock%";
                    exec(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:academic-catalogue:"+f.school());
                }else{
                    marker=gate.equals("year")?"%from academic_year%":"%insert into academic_class%";
                    exec(blocker,"lock table "+(gate.equals("year")?"academic_year":"academic_class")+" in access exclusive mode");
                }
                var pending=pool.submit(()->create(f,gate.equals("year")?UNKNOWN:YEAR,MANAGER,"Synthetic Grade Two","B").andReturn().getResponse().getStatus());
                try{
                    await(observer,pid,marker,pending);
                    try(var c=db()){exec(c,"delete from role_permission where school_id=? and role_id=? and permission='academics.manage'",f.school(),f.role());}
                }finally{blocker.rollback();}
                assertThat(pending.get(30,TimeUnit.SECONDS)).isEqualTo(403);
            }
            assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        }
    }

    @Test void actualAuditInsertWaitLateManageMemberOrActiveSchoolLossRollsBackClassAndAudit()throws Exception{
        for(String loss:List.of("manage","member","school")){
            var f=fixture(MANAGER);var peer=fixture(PEER);var before=stored(f);var peerBefore=stored(peer);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                exec(blocker,"lock table audit_event in access exclusive mode");
                var pending=pool.submit(()->create(f,YEAR,MANAGER,"Synthetic Grade Two","B").andReturn().getResponse().getStatus());
                try{
                    await(observer,pid,"%insert into audit_event%",pending);
                    try(var c=db()){
                        switch(loss){
                            case "manage" -> exec(c,"delete from role_permission where school_id=? and role_id=? and permission='academics.manage'",f.school(),f.role());
                            case "member" -> exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),MANAGER);
                            case "school" -> exec(c,"update school set active=false where id=?",f.school());
                            default -> throw new AssertionError(loss);
                        }
                    }
                }finally{blocker.rollback();}
                assertThat(pending.get(30,TimeUnit.SECONDS)).isEqualTo(403);
            }
            assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        }
    }

    private ResultActions create(Fixture f,UUID year,String actor,String label,String section)throws Exception{
        return mvc.perform(post(f.path(year)).with(auth(actor)).contentType("application/json")
            .content(json.writeValueAsString(Map.of("label",label,"section",section))));
    }
    private static org.springframework.test.web.servlet.request.RequestPostProcessor auth(String actor){return jwt().jwt(j->j.subject(actor));}
    private static void await(Connection observer,long blocker,String marker,java.util.concurrent.Future<?> pending)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(observer,"select count(*) from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and query ilike ?",blocker,marker)==0){
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected class creation wait: "+marker);
            Thread.sleep(50);exec(observer,"select pg_stat_clear_snapshot()");
        }
    }
    private static Fixture fixture(String manager)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID(),readerRole=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic class create','#164E63','UTC','en-IN',false)",school,"synth-class-create-"+school);
            exec(c,"insert into school_membership(school_id,subject) values (?,?),(?,?)",school,manager,school,READER);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic manager'),(?,?,'Synthetic reader')",school,role,school,readerRole);
            exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'academics.manage'),(?,?,'academics.read')",school,role,school,readerRole);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?),(?,?,?)",school,manager,role,school,READER,readerRole);
            exec(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic academic year',date '2032-01-01',date '2032-12-31')",school,YEAR);
            exec(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic existing class','A')",school,YEAR,KNOWN);
            c.commit();return new Fixture(school,role,manager);
        }
    }
    private static List<String> stored(Fixture f)throws Exception{
        try(var c=db()){
            var out=new java.util.ArrayList<String>();
            for(String table:List.of("academic_year","academic_class","student_placement","class_staff","audit_event")){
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
    private static UUID id(int n){return UUID.fromString("a1770000-0000-4000-8000-%012d".formatted(n));}
}
