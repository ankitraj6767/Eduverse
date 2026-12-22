package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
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
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest(properties="eduverse.academic-rollover.term-catalogue-plan-enabled=true")
@AutoConfigureMockMvc
@Import(ReviewedAcademicTermCatalogueCopyTest.SyntheticJwt.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class ReviewedAcademicTermCatalogueCopyTest {
    static final String MANAGER="synthetic-termcopy-manager",OTHER="synthetic-termcopy-other",
        NO_PREVIEW="synthetic-termcopy-no-preview",NO_MANAGE="synthetic-termcopy-no-manage";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt { @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic only");};} }
    record Fixture(UUID school,UUID source,UUID target,UUID later,UUID first,UUID second) {
        String root(){return "/api/v1/schools/"+school+"/academic-years/"+source+"/term-catalogue-plan/"+target;}
    }

    @Test void exactExplicitDatesAndHistoricalReceiptNoOtherChanges()throws Exception{
        var a=fixture();var b=fixture();var peer=state(b);var before=state(a);
        act(get(a.root()+"/options"),NO_PREVIEW).andExpect(status().isForbidden());
        act(get(a.root()+"/options"),NO_MANAGE).andExpect(status().isForbidden());
        var options=json.readTree(act(get(a.root()+"/options"),MANAGER).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andReturn().getResponse().getContentAsString());
        assertThat(options.path("terms").size()).isEqualTo(2);
        for(var row:options.path("terms"))assertThat(row.path("id").asText()).isIn(a.first().toString(),a.second().toString());
        assertThat(options.path("schoolId").asText()).isEqualTo(a.school().toString());
        assertThat(options.path("reviewedTimezone").asText()).isEqualTo("UTC");
        assertThat(state(a)).isEqualTo(before);
        review(a,plan(a),NO_PREVIEW).andExpect(status().isForbidden());
        review(a,plan(a),NO_MANAGE).andExpect(status().isForbidden());
        var foreign=new Fixture(a.school(),a.source(),b.target(),a.later(),a.first(),a.second());
        review(foreign,plan(a),MANAGER).andExpect(status().isNotFound());
        var later=new Fixture(a.school(),a.source(),a.later(),a.target(),a.first(),a.second());
        review(later,plan(a),MANAGER).andExpect(status().isConflict());
        var bad=plan(a);
        ((com.fasterxml.jackson.databind.node.ObjectNode)bad.path("terms").get(1)).put("startsOn","2098-03-31");
        review(a,bad,MANAGER).andExpect(status().isBadRequest());
        bad=plan(a);((com.fasterxml.jackson.databind.node.ObjectNode)bad.path("terms").get(0)).put("startsOn","2097-12-31");
        review(a,bad,MANAGER).andExpect(status().isBadRequest());
        bad=plan(a);((com.fasterxml.jackson.databind.node.ObjectNode)bad.path("terms").get(1)).put("sourceTermId",a.first().toString());
        review(a,bad,MANAGER).andExpect(status().isBadRequest());
        bad=plan(a);((com.fasterxml.jackson.databind.node.ArrayNode)bad.path("terms")).remove(1);
        review(a,bad,MANAGER).andExpect(status().isBadRequest());
        assertThat(state(a)).isEqualTo(before);
        var proof=proof(a);
        confirm(a,proof,OTHER).andExpect(status().isConflict());
        var result=json.readTree(confirm(a,proof,MANAGER).andExpect(status().isCreated())
            .andExpect(header().string("Cache-Control","no-store")).andReturn().getResponse().getContentAsString());
        assertThat(result.path("recordedTerms").size()).isEqualTo(2);
        for(var row:result.path("recordedTerms")){
            var first=row.path("sourceTermId").asText().equals(a.first().toString());
            assertThat(row.path("startsOn").asText()).isEqualTo(first?"2098-01-01":"2098-04-01");
            assertThat(row.path("endsOn").asText()).isEqualTo(first?"2098-03-31":"2098-09-01");
        }
        try(var c=db()){
            assertThat(count(c,"select count(*) from academic_term where school_id=? and year_id=?",a.school(),a.target())).isEqualTo(2);
            for(var row:result.path("recordedTerms"))
                assertThat(count(c,"select count(*) from audit_event where school_id=? and action='academic.term.created' and actor_subject=? and resource_id=? and target_resource_id=?",
                    a.school(),MANAGER,UUID.fromString(row.path("generatedTermId").asText()),a.target())).isEqualTo(1);
            assertThat(count(c,"select count(*) from audit_event where school_id=? and action='academic.term.catalogue-planned' and actor_subject=? and resource_id=? and target_resource_id=?",
                a.school(),MANAGER,a.target(),a.source())).isEqualTo(1);
            assertThat(count(c,"select count(*) from academic_subject where school_id=?",a.school())).isZero();
            assertThat(count(c,"select count(*) from academic_class where school_id=?",a.school())).isZero();
            assertThat(count(c,"select count(*) from student_placement where school_id=?",a.school())).isZero();
        }
        try(var app=DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_DB_USER"),System.getenv("EDU_DB_PASSWORD"))){
            assertThat(count(app,"select case when has_column_privilege(current_user,'audit_event','action','SELECT') then 1 else 0 end")).isEqualTo(1);
            assertThat(count(app,"select case when has_column_privilege(current_user,'audit_event','actor_subject','SELECT') then 1 else 0 end")).isZero();
        }
        var committed=state(a);
        act(get(a.root()+"/options"),MANAGER).andExpect(status().isConflict());
        assertThat(json.readTree(confirm(a,proof,MANAGER).andExpect(status().isOk()).andReturn().getResponse().getContentAsString())).isEqualTo(result);
        assertThat(json.readTree(receipt(a,proof,MANAGER).andExpect(status().isOk()).andReturn().getResponse().getContentAsString())).isEqualTo(result);
        receipt(a,proof,OTHER).andExpect(status().isNotFound());assertThat(state(a)).isEqualTo(committed);
        try(var c=db()){term(c,a.school(),a.target(),UUID.randomUUID(),"Later term","2098-10-01","2098-11-01");}
        assertThat(json.readTree(receipt(a,proof,MANAGER).andExpect(status().isOk()).andReturn().getResponse().getContentAsString())).isEqualTo(result);
        assertThat(state(b)).isEqualTo(peer);
    }
    @Test void twoConfirmedWaitersOneSetAndLateFkRevocationRollsBack()throws Exception{
        var a=fixture();var proof=proof(a);
        try(var blocker=db();var pool=Executors.newFixedThreadPool(2)){
            blocker.setAutoCommit(false);int pid=pid(blocker);lockCatalogue(blocker,a.school());
            var one=pool.submit(()->confirm(a,proof,MANAGER).andReturn().getResponse().getStatus());
            var two=pool.submit(()->confirm(a,proof,MANAGER).andReturn().getResponse().getStatus());
            try{await(pid,"academic_catalogue_lock",2);}finally{blocker.rollback();}
            assertThat(List.of(one.get(30,TimeUnit.SECONDS),two.get(30,TimeUnit.SECONDS))).containsExactlyInAnyOrder(201,200);
        }
        var b=fixture();var bProof=proof(b);var before=state(b);
        try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);int pid=pid(blocker);
            exec(blocker,"select id from academic_year where school_id=? and id=? for update",b.school(),b.target());
            var pending=pool.submit(()->confirm(b,bProof,MANAGER).andReturn().getResponse().getStatus());
            try{await(pid,"insert into academic_term",1);
                try(var independent=db()){exec(independent,"update school_membership set active=false where school_id=? and subject=?",b.school(),MANAGER);}
            }finally{blocker.rollback();}
            assertThat(pending.get(30,TimeUnit.SECONDS)).isEqualTo(403);
        }
        assertThat(state(b)).isEqualTo(before);
        receipt(b,bProof,MANAGER).andExpect(status().isForbidden());
    }
    @Test void ordinaryTermWriterWaitsAndStalesPlanWithoutChangingOverlapPolicy()throws Exception{
        var a=fixture();var p=proof(a);
        try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);int pid=pid(blocker);lockCatalogue(blocker,a.school());
            var pending=pool.submit(()->act(post("/api/v1/schools/"+a.school()+"/academic-years/"+a.target()+"/terms")
                .contentType(MediaType.APPLICATION_JSON).content("{\"label\":\"Manual\",\"startsOn\":\"2098-01-01\",\"endsOn\":\"2098-04-01\"}"),MANAGER).andReturn().getResponse().getStatus());
            try{await(pid,"academic_catalogue_lock",1);}finally{blocker.rollback();}
            assertThat(pending.get(30,TimeUnit.SECONDS)).isEqualTo(201);
        }
        var before=state(a);confirm(a,p,MANAGER).andExpect(status().isConflict());assertThat(state(a)).isEqualTo(before);
        act(post("/api/v1/schools/"+a.school()+"/academic-years/"+a.target()+"/terms")
            .contentType(MediaType.APPLICATION_JSON).content("{\"label\":\"Overlap\",\"startsOn\":\"2098-02-01\",\"endsOn\":\"2098-05-01\"}"),MANAGER).andExpect(status().isCreated());
    }
    @Test void staleSchoolZoneOrSourceCatalogueCannotSave()throws Exception{
        var a=fixture();var proof=proof(a);
        try(var c=db()){exec(c,"update school set timezone='Asia/Kolkata' where id=?",a.school());}
        var before=state(a);confirm(a,proof,MANAGER).andExpect(status().isConflict());assertThat(state(a)).isEqualTo(before);
        var second=proof(a);
        try(var c=db()){term(c,a.school(),a.source(),UUID.randomUUID(),"Extra","2097-10-01","2097-10-31");}
        before=state(a);
        confirm(a,second,MANAGER).andExpect(status().isConflict());assertThat(state(a)).isEqualTo(before);
    }
    private com.fasterxml.jackson.databind.node.ObjectNode plan(Fixture f){
        var root=json.createObjectNode();var dates=root.putArray("terms");
        dates.addObject().put("sourceTermId",f.first().toString()).put("startsOn","2098-01-01").put("endsOn","2098-03-31");
        dates.addObject().put("sourceTermId",f.second().toString()).put("startsOn","2098-04-01").put("endsOn","2098-09-01");
        return root;
    }
    private ResultActions review(Fixture f,JsonNode input,String actor)throws Exception{
        return act(post(f.root()+"/review").contentType(MediaType.APPLICATION_JSON).content(json.writeValueAsString(input)),actor);
    }
    private JsonNode proof(Fixture f)throws Exception{
        return json.readTree(review(f,plan(f),MANAGER).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andReturn().getResponse().getContentAsString());
    }
    private ResultActions confirm(Fixture f,JsonNode proof,String actor)throws Exception{
        var node=plan(f);
        for(String key:List.of("reviewedSchoolDay","reviewedTimezone","expectedFingerprint","operationId"))node.put(key,proof.path(key).asText());
        return act(post(f.root()+"/confirm").contentType(MediaType.APPLICATION_JSON).content(json.writeValueAsString(node)),actor);
    }
    private ResultActions receipt(Fixture f,JsonNode proof,String actor)throws Exception{
        return act(get(f.root()+"/receipts/"+proof.path("operationId").asText())
            .param("reviewedSchoolDay",proof.path("reviewedSchoolDay").asText())
            .param("reviewedTimezone",proof.path("reviewedTimezone").asText())
            .param("expectedFingerprint",proof.path("expectedFingerprint").asText()),actor);
    }
    private ResultActions act(MockHttpServletRequestBuilder req,String actor)throws Exception{
        return mvc.perform(req.with(jwt().jwt(j->j.subject(actor))));
    }
    private static Fixture fixture()throws Exception{
        var f=new Fixture(UUID.randomUUID(),UUID.randomUUID(),UUID.randomUUID(),UUID.randomUUID(),UUID.randomUUID(),UUID.randomUUID());
        try(var c=db()){
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic school','#123456','UTC','en-IN',false)",
                f.school(),"synthetic-tp-"+f.school());
            for(String actor:List.of(MANAGER,OTHER,NO_PREVIEW,NO_MANAGE)){
                UUID role=UUID.randomUUID();
                exec(c,"insert into school_membership(school_id,subject) values (?,?)",f.school(),actor);
                exec(c,"insert into school_role(school_id,id,label) values (?,?,?)",f.school(),role,actor);
                exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",f.school(),actor,role);
                for(String grant:List.of("academics.read","academics.manage","academic_rollover.preview")){
                    if((actor.equals(NO_PREVIEW)&&grant.equals("academic_rollover.preview"))||
                        (actor.equals(NO_MANAGE)&&grant.equals("academics.manage")))continue;
                    exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",f.school(),role,grant);
                }
            }
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'academic_rollover',true,1)",f.school());
            exec(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Source',date '2097-01-01',date '2097-12-31'),"
                +"(?,?,'Target',date '2098-01-01',date '2098-12-31'),(?,?,'Later',date '2099-01-01',date '2099-12-31')",
                f.school(),f.source(),f.school(),f.target(),f.school(),f.later());
            term(c,f.school(),f.source(),f.first(),"First","2097-02-01","2097-04-01");term(c,f.school(),f.source(),f.second(),"Second","2097-08-01","2097-09-01");
        }
        return f;
    }
    private static void term(Connection c,UUID school,UUID year,UUID id,String label,String start,String end)throws Exception{
        exec(c,"insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values (?,?,?,?,?::date,?::date)",school,year,id,label,start,end);
    }
    private static List<Long> state(Fixture f)throws Exception{
        try(var c=db()){
            return List.of(count(c,"select count(*) from academic_subject where school_id=?",f.school()),
                count(c,"select count(*) from audit_event where school_id=?",f.school()),
                count(c,"select count(*) from student_placement where school_id=?",f.school()),
                count(c,"select count(*) from academic_class where school_id=?",f.school()),
                count(c,"select count(*) from academic_term where school_id=?",f.school()));
        }
    }
    private static void lockCatalogue(Connection c,UUID school)throws Exception{
        exec(c,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:academic-catalogue:"+school);
    }
    private static int pid(Connection c)throws Exception{return (int)count(c,"select pg_backend_pid()");}
    private static void await(int blocker,String marker,int expected)throws Exception{
        long end=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        try(var c=db()){
            while(System.nanoTime()<end){
                if(count(c,"select count(*) from pg_stat_activity where wait_event_type='Lock' and ?=any(pg_blocking_pids(pid)) and query ilike ?",blocker,"%"+marker+"%")>=expected)return;
                Thread.sleep(25);
            }
        }
        throw new AssertionError("No expected PostgreSQL wait: "+marker);
    }
    private static long count(Connection c,String sql,Object... args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);
            try(var r=p.executeQuery()){if(!r.next())throw new AssertionError("Missing count");return r.getLong(1);}}
    }
    private static void exec(Connection c,String sql,Object... args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
}
