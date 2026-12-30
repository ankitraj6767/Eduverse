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
@Import(ReviewedAcademicClassCreationTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class ReviewedAcademicClassCreationTest {
    static final UUID YEAR=id(1),KNOWN=id(2),UNKNOWN=id(3);
    static final String MANAGER="synthetic-class-review-manager",READER="synthetic-class-review-reader",PEER="synthetic-class-review-peer",MANAGE_ONLY="synthetic-class-review-manager-only";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic class review identities");};}}
    record Fixture(UUID school,UUID role,String manager){
        String path(UUID year){return "/api/v1/schools/"+school+"/academic-years/"+year+"/classes";}
    }

    @Test void normalizedUnusedReviewAndExactPairObservationUnderCurrentScopeDoNotWrite()throws Exception{
        var f=fixture(MANAGER);var peer=fixture(PEER);var before=stored(f);
        create(peer,YEAR,PEER,"Synthetic Grade Two","B").andExpect(status().isCreated());
        var peerBefore=stored(peer);
        var reviewed=review(f,YEAR,MANAGER,"  Synthetic Grade Two  ","  B  ").andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.schoolId").value(f.school().toString())).andExpect(jsonPath("$.yearId").value(YEAR.toString()))
            .andExpect(jsonPath("$.label").value("Synthetic Grade Two")).andExpect(jsonPath("$.section").value("B"))
            .andExpect(jsonPath("$.observation").value("UNUSED_AT_REVIEW")).andReturn().getResponse();
        var keys=new java.util.HashSet<String>();json.readTree(reviewed.getContentAsString()).fieldNames().forEachRemaining(keys::add);
        assertThat(keys).containsExactlyInAnyOrder("schoolId","yearId","label","section","observation");
        observe(f,YEAR,MANAGER,"Synthetic Grade Two","B").andExpect(status().isNotFound())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(content().string(""));
        assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        var created=create(f,YEAR,MANAGER,"Synthetic Grade Two","B").andExpect(status().isCreated()).andReturn().getResponse();
        UUID item=UUID.fromString(json.readTree(created.getContentAsString()).path("id").asText());
        var after=stored(f);
        observe(f,YEAR,MANAGER,"  Synthetic Grade Two  ","B").andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.id").value(item.toString()))
            .andExpect(jsonPath("$.yearId").value(YEAR.toString())).andExpect(jsonPath("$.label").value("Synthetic Grade Two"))
            .andExpect(jsonPath("$.section").value("B"));
        review(f,YEAR,MANAGER,"Synthetic Grade Two","B").andExpect(status().isConflict())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(content().string(""));
        // Existing native pair identity is exact/case-sensitive, not a new uniqueness policy.
        review(f,YEAR,MANAGER,"synthetic grade two","B").andExpect(status().isOk());
        observe(f,YEAR,MANAGER,"synthetic grade two","B").andExpect(status().isNotFound());
        observe(peer,YEAR,MANAGER,"Synthetic Grade Two","B").andExpect(status().isForbidden()).andExpect(content().string(""));
        assertThat(stored(f)).isEqualTo(after);assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    @Test void reviewedSectionsRemainDistinctUnderOneOrdinaryClassLabel()throws Exception{
        var f=fixture(MANAGER);
        String label="Synthetic Grade Two";
        var before=stored(f);
        review(f,YEAR,MANAGER,label,"A").andExpect(status().isOk())
            .andExpect(jsonPath("$.observation").value("UNUSED_AT_REVIEW"));
        review(f,YEAR,MANAGER,label,"B").andExpect(status().isOk())
            .andExpect(jsonPath("$.observation").value("UNUSED_AT_REVIEW"));
        assertThat(stored(f)).isEqualTo(before);
        var first=create(f,YEAR,MANAGER,label,"A").andExpect(status().isCreated()).andReturn().getResponse();
        var second=create(f,YEAR,MANAGER,label,"B").andExpect(status().isCreated()).andReturn().getResponse();
        UUID a=UUID.fromString(json.readTree(first.getContentAsString()).path("id").asText());
        UUID b=UUID.fromString(json.readTree(second.getContentAsString()).path("id").asText());
        assertThat(a).isNotEqualTo(b);
        var after=stored(f);
        observe(f,YEAR,MANAGER,label,"A").andExpect(status().isOk())
            .andExpect(jsonPath("$.id").value(a.toString())).andExpect(jsonPath("$.yearId").value(YEAR.toString()))
            .andExpect(jsonPath("$.label").value(label)).andExpect(jsonPath("$.section").value("A"));
        observe(f,YEAR,MANAGER,label,"B").andExpect(status().isOk())
            .andExpect(jsonPath("$.id").value(b.toString())).andExpect(jsonPath("$.yearId").value(YEAR.toString()))
            .andExpect(jsonPath("$.label").value(label)).andExpect(jsonPath("$.section").value("B"));
        assertThat(stored(f)).isEqualTo(after);
        try(var c=db()){
            assertThat(count(c,"select count(*) from academic_class where school_id=? and year_id=? and label=?",f.school(),YEAR,label)).isEqualTo(2);
            assertThat(count(c,"select count(*) from academic_class where school_id=? and year_id=? and id=? and label='Synthetic existing class' and section='A'",f.school(),YEAR,KNOWN)).isOne();
            assertThat(count(c,"select count(*) from audit_event where school_id=? and action='academic.class.created'",f.school())).isEqualTo(2);
            assertThat(count(c,"select count(*) from student_placement where school_id=?",f.school())).isZero();
            assertThat(count(c,"select count(*) from class_staff where school_id=?",f.school())).isZero();
        }
    }

    @Test void bothExistingGrantsAndExactYearRequiredAndStrictNoRawQueryOrBodyExtras()throws Exception{
        var f=fixture(MANAGER);var before=stored(f);
        for(String actor:List.of(READER,MANAGE_ONLY)){
            review(f,YEAR,actor,"Synthetic Grade Two","B").andExpect(status().isForbidden()).andExpect(content().string(""));
            observe(f,YEAR,actor,"Synthetic existing class","A").andExpect(status().isForbidden());
        }
        review(f,UNKNOWN,MANAGER,"Synthetic Grade Two","B").andExpect(status().isNotFound()).andExpect(content().string(""));
        observe(f,UNKNOWN,MANAGER,"Synthetic existing class","A").andExpect(status().isNotFound());
        String path=f.path(YEAR)+"/creation-review",valid=input("Synthetic Grade Two","B");
        mvc.perform(post(path+"?label=ignored").with(auth(MANAGER)).contentType("application/json").content(valid)).andExpect(status().isBadRequest());
        mvc.perform(post(path).param("section","A").with(auth(MANAGER)).contentType("application/json").content(valid)).andExpect(status().isBadRequest());
        for(String bad:List.of(valid.substring(0,valid.length()-1)+",\"label\":\"duplicate\"}",
            valid.substring(0,valid.length()-1)+",\"extra\":true}",valid+" {}",input(" ","B"),input("Synthetic","Z".repeat(81)))){
            mvc.perform(post(path).with(auth(MANAGER)).contentType("application/json").content(bad)).andExpect(status().isBadRequest());
        }
        assertThat(stored(f)).isEqualTo(before);
    }

    @Test void realConcurrentNativeCreateAndReadOnlyReviewShareCatalogueLockWithoutReservation()throws Exception{
        var f=fixture(MANAGER);
        try(var blocker=db();var observer=db();var pool=Executors.newFixedThreadPool(2)){
            blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
            exec(blocker,"lock table audit_event in access exclusive mode");
            var writer=pool.submit(()->create(f,YEAR,MANAGER,"Synthetic Grade Two","B").andReturn().getResponse().getStatus());
            java.util.concurrent.Future<Integer> pending=null;
            try{
                await(observer,pid,"%insert into audit_event%",writer);
                long writerPid=count(observer,"select pid from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and query ilike '%insert into audit_event%'",pid);
                pending=pool.submit(()->review(f,YEAR,MANAGER,"Synthetic Grade Two","B").andReturn().getResponse().getStatus());
                await(observer,writerPid,"%academic_catalogue_lock%",pending);
            }finally{blocker.rollback();}
            assertThat(writer.get(30,TimeUnit.SECONDS)).isEqualTo(201);
            assertThat(pending.get(30,TimeUnit.SECONDS)).isEqualTo(409);
        }
        try(var c=db()){
            assertThat(count(c,"select count(*) from academic_class where school_id=? and year_id=? and label='Synthetic Grade Two' and section='B'",f.school(),YEAR)).isEqualTo(1);
            assertThat(count(c,"select count(*) from audit_event where school_id=? and action='academic.class.created'",f.school())).isEqualTo(1);
        }
    }

    @Test void actualCatalogueAndPairRelationWaitLateCurrentGrantLossDeniesWithoutWrites()throws Exception{
        for(String gate:List.of("catalogue","review","observe","missingYear")){
            var f=fixture(MANAGER);var before=stored(f);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                String marker;
                if(gate.equals("catalogue")){
                    marker="%academic_catalogue_lock%";
                    exec(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:academic-catalogue:"+f.school());
                }else{
                    String relation=gate.equals("missingYear")?"academic_year":"academic_class";
                    marker="%from "+relation+"%";exec(blocker,"lock table "+relation+" in access exclusive mode");
                }
                var pending=pool.submit(()->(gate.equals("observe")?observe(f,YEAR,MANAGER,"Synthetic existing class","A"):
                    review(f,gate.equals("missingYear")?UNKNOWN:YEAR,MANAGER,"Synthetic Grade Two","B")).andReturn().getResponse());
                try{
                    await(observer,pid,marker,pending);
                    try(var c=db()){
                        exec(c,"delete from role_permission where school_id=? and role_id=? and permission=?",f.school(),f.role(),gate.equals("observe")?"academics.read":"academics.manage");
                    }
                }finally{blocker.rollback();}
                var denied=pending.get(30,TimeUnit.SECONDS);
                assertThat(denied.getStatus()).isEqualTo(403);assertThat(denied.getHeader("Cache-Control")).isEqualTo("no-store");
                assertThat(denied.getContentAsString()).isEmpty();
            }
            assertThat(stored(f)).isEqualTo(before);
        }
    }

    private ResultActions review(Fixture f,UUID year,String actor,String label,String section)throws Exception{
        return mvc.perform(post(f.path(year)+"/creation-review").with(auth(actor)).contentType("application/json").content(input(label,section)));
    }
    private ResultActions observe(Fixture f,UUID year,String actor,String label,String section)throws Exception{
        return mvc.perform(post(f.path(year)+"/creation-observation").with(auth(actor)).contentType("application/json").content(input(label,section)));
    }
    private ResultActions create(Fixture f,UUID year,String actor,String label,String section)throws Exception{
        return mvc.perform(post(f.path(year)).with(auth(actor)).contentType("application/json").content(input(label,section)));
    }
    private String input(String label,String section)throws Exception{return json.writeValueAsString(Map.of("label",label,"section",section));}
    private static org.springframework.test.web.servlet.request.RequestPostProcessor auth(String actor){return jwt().jwt(j->j.subject(actor));}
    private static void await(Connection observer,long blocker,String marker,java.util.concurrent.Future<?> pending)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(observer,"select count(*) from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and query ilike ?",blocker,marker)==0){
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected class review wait: "+marker);
            Thread.sleep(50);exec(observer,"select pg_stat_clear_snapshot()");
        }
    }
    private static Fixture fixture(String manager)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID(),readerRole=UUID.randomUUID(),manageOnlyRole=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic class review','#164E63','UTC','en-IN',false)",school,"synth-class-review-"+school);
            exec(c,"insert into school_membership(school_id,subject) values (?,?),(?,?),(?,?)",school,manager,school,READER,school,MANAGE_ONLY);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic manager'),(?,?,'Synthetic reader'),(?,?,'Synthetic manage only')",school,role,school,readerRole,school,manageOnlyRole);
            exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'academics.manage'),(?,?,'academics.read'),(?,?,'academics.read'),(?,?,'academics.manage')",school,role,school,role,school,readerRole,school,manageOnlyRole);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?),(?,?,?),(?,?,?)",school,manager,role,school,READER,readerRole,school,MANAGE_ONLY,manageOnlyRole);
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
    private static UUID id(int n){return UUID.fromString("a1780000-0000-4000-8000-%012d".formatted(n));}
}
