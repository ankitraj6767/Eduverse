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

@SpringBootTest(properties="eduverse.academic-rollover.subject-catalogue-copy-enabled=true")
@AutoConfigureMockMvc
@Import(ReviewedAcademicSubjectCatalogueCopyTest.SyntheticJwt.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class ReviewedAcademicSubjectCatalogueCopyTest {
    static final String MANAGER="synthetic-subjectcopy-manager",OTHER="synthetic-subjectcopy-other",
        NO_PREVIEW="synthetic-subjectcopy-no-preview",NO_MANAGE="synthetic-subjectcopy-no-manage";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt { @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic only");};} }
    record Fixture(UUID school,UUID source,UUID target,UUID later) {
        String root(){return "/api/v1/schools/"+school+"/academic-years/"+source+"/subject-catalogue-copy/"+target;}
    }

    @Test void exactReviewCopyAndHistoricalReceiptWithoutOtherChanges()throws Exception{
        // Assert the real application principal is redacted; confirm/receipt below run
        // through that same runtime datasource, never the owner fixture connection.
        try(var app=DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_DB_USER"),System.getenv("EDU_DB_PASSWORD"))){
            assertThat(count(app,"select case when has_column_privilege(current_user,'audit_event','action','SELECT') then 1 else 0 end")).isEqualTo(1);
            for(String column:List.of("actor_subject","resource_id","target_resource_id")){
                assertThat(count(app,"select case when has_column_privilege(current_user,'audit_event',?,'SELECT') then 1 else 0 end",column)).isZero();
            }
        }
        var a=fixture();var b=fixture();
        var peer=state(b);
        act(get(a.root()+"/review"),NO_PREVIEW).andExpect(status().isForbidden()).andExpect(header().string("Cache-Control",org.hamcrest.Matchers.containsString("no-store")));
        act(get(a.root()+"/review"),NO_MANAGE).andExpect(status().isForbidden());
        act(get(a.root()+"/review"),MANAGER).andExpect(status().isOk());
        act(get(a.root()+"/review").param("unknown","x"),MANAGER).andExpect(status().isBadRequest());
        act(get(a.root().replace(a.target().toString(),b.target().toString())+"/review"),MANAGER).andExpect(status().isNotFound());
        act(get(a.root().replace(a.target().toString(),a.later().toString())+"/review"),MANAGER).andExpect(status().isConflict());
        var before=state(a);
        var stale=review(a);
        try(var c=db()){subject(c,a.school(),a.source(),"NEW","Added before confirmation");}
        var changed=state(a);
        confirm(a,stale,MANAGER).andExpect(status().isConflict()).andExpect(header().string("Cache-Control",org.hamcrest.Matchers.containsString("no-store")));
        assertThat(state(a)).isEqualTo(changed);
        var proof=review(a);
        confirm(a,proof,OTHER).andExpect(status().isConflict());
        assertThat(state(a)).isEqualTo(changed);
        String duplicate=input(proof).replaceFirst("\\{","{\"operationId\":\""+proof.path("operationId").asText()+"\",");
        act(post(a.root()+"/confirm").contentType(MediaType.APPLICATION_JSON).content(duplicate),MANAGER).andExpect(status().isBadRequest());
        var result=confirm(a,proof,MANAGER).andExpect(status().isCreated()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.recordedSubjects.length()").value(3)).andReturn().getResponse().getContentAsString();
        var saved=json.readTree(result);
        assertThat(saved.path("schoolId").asText()).isEqualTo(a.school().toString());
        try(var c=db()){
            assertThat(count(c,"select count(*) from academic_subject where school_id=? and year_id=?",a.school(),a.target())).isEqualTo(3);
            assertThat(count(c,"select count(*) from audit_event where school_id=? and action='academic.subject.created' and actor_subject=? and target_resource_id=?",a.school(),MANAGER,a.target())).isEqualTo(3);
            for(var item:saved.path("recordedSubjects")){
                assertThat(count(c,"select count(*) from audit_event where school_id=? and action='academic.subject.created' and actor_subject=? and resource_id=? and target_resource_id=?",
                    a.school(),MANAGER,UUID.fromString(item.path("generatedSubjectId").asText()),a.target())).isEqualTo(1);
            }
            assertThat(count(c,"select count(*) from audit_event where school_id=? and action='academic.subject.catalogue-copied' and actor_subject=? and resource_id=? and target_resource_id=?",
                a.school(),MANAGER,a.target(),a.source())).isEqualTo(1);
            assertThat(count(c,"select count(*) from student_placement where school_id=?",a.school())).isZero();
            assertThat(count(c,"select count(*) from academic_class where school_id=?",a.school())).isZero();
            assertThat(count(c,"select count(*) from academic_term where school_id=?",a.school())).isZero();
        }
        var committed=state(a);
        assertThat(json.readTree(confirm(a,proof,MANAGER).andExpect(status().isOk()).andReturn().getResponse().getContentAsString())).isEqualTo(saved);
        assertThat(json.readTree(receipt(a,proof,MANAGER).andExpect(status().isOk()).andReturn().getResponse().getContentAsString())).isEqualTo(saved);
        receipt(a,proof,OTHER).andExpect(status().isNotFound());
        assertThat(state(a)).isEqualTo(committed);
        // Later normal catalogue additions neither disprove the original save nor become part of it.
        try(var c=db()){
            subject(c,a.school(),a.source(),"LATER_FROM","Later source");
            subject(c,a.school(),a.target(),"LATER_TO","Later target");
        }
        assertThat(json.readTree(receipt(a,proof,MANAGER).andExpect(status().isOk()).andReturn().getResponse().getContentAsString())).isEqualTo(saved);
        act(get(a.root()+"/review"),MANAGER).andExpect(status().isConflict());
        assertThat(state(b)).isEqualTo(peer);
        // An owner-only mutation is not a supported runtime path. Never certify the renamed subject.
        try(var c=db()){exec(c,"update academic_subject set label='Owner-only changed' where school_id=? and year_id=? and id=?",
            a.school(),a.target(),UUID.fromString(saved.path("recordedSubjects").get(0).path("generatedSubjectId").asText()));}
        receipt(a,proof,MANAGER).andExpect(status().isNotFound());
        assertThat(before).isNotEqualTo(state(a));
    }

    @Test void twoConfirmedRequestsActuallyWaitAndCreateOnlyOneSet()throws Exception{
        var a=fixture();var proof=review(a);
        try(var blocker=db();var pool=Executors.newFixedThreadPool(2)){
            blocker.setAutoCommit(false);
            int pid=pid(blocker);
            lockCatalogue(blocker,a.school());
            var one=pool.submit(()->confirm(a,proof,MANAGER).andReturn().getResponse().getStatus());
            var two=pool.submit(()->confirm(a,proof,MANAGER).andReturn().getResponse().getStatus());
            try{await(pid,"academic_catalogue_lock",2);}finally{blocker.rollback();}
            assertThat(List.of(one.get(30,TimeUnit.SECONDS),two.get(30,TimeUnit.SECONDS))).containsExactlyInAnyOrder(201,200);
        }
        try(var c=db()){
            assertThat(count(c,"select count(*) from academic_subject where school_id=? and year_id=?",a.school(),a.target())).isEqualTo(2);
            assertThat(count(c,"select count(*) from audit_event where school_id=?",a.school())).isEqualTo(3);
        }
    }

    @Test void lateForeignKeyWaitAndMembershipRevocationRollsBackEntireCopy()throws Exception{
        var a=fixture();var proof=review(a);
        try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            int pid=pid(blocker);
            exec(blocker,"select id from academic_year where school_id=? and id=? for update",a.school(),a.target());
            var future=pool.submit(()->confirm(a,proof,MANAGER).andReturn().getResponse().getStatus());
            try{
                await(pid,"insert into academic_subject",1);
                try(var independent=db()){exec(independent,"update school_membership set active=false where school_id=? and subject=?",a.school(),MANAGER);}
            }finally{blocker.rollback();}
            assertThat(future.get(30,TimeUnit.SECONDS)).isEqualTo(403);
        }
        try(var c=db()){
            assertThat(count(c,"select count(*) from academic_subject where school_id=? and year_id=?",a.school(),a.target())).isZero();
            assertThat(count(c,"select count(*) from audit_event where school_id=?",a.school())).isZero();
        }
        receipt(a,proof,MANAGER).andExpect(status().isForbidden());
    }

    @Test void rejectsBoundedOverflowAndDisabledModuleWithoutPartialRows()throws Exception{
        var a=fixture();
        try(var c=db()){
            exec(c,"insert into academic_subject(school_id,year_id,id,code,label) select ?,?,md5('subject-copy-'||n)::uuid,'EXTRA_'||n,'Extra '||n from generate_series(1,399) n",a.school(),a.source());
        }
        var before=state(a);
        act(get(a.root()+"/review"),MANAGER).andExpect(status().isUnprocessableEntity());
        assertThat(state(a)).isEqualTo(before);
        try(var c=db()){exec(c,"update school_module_setting set enabled=false where school_id=? and module_key='academic_rollover'",a.school());}
        act(get(a.root()+"/review"),MANAGER).andExpect(status().isForbidden());
        assertThat(state(a)).isEqualTo(before);
    }

    @Test void ordinarySubjectWriterSerializesWithReviewedEmptyTargetAndLateAuthorityLoss()throws Exception{
        var a=fixture();var proof=review(a);
        try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            int pid=pid(blocker);lockCatalogue(blocker,a.school());
            var future=pool.submit(()->act(post("/api/v1/schools/"+a.school()+"/academic-years/"+a.target()+"/subjects")
                .contentType(MediaType.APPLICATION_JSON).content("{\"code\":\"bio\",\"label\":\" Biology \"}"),MANAGER).andReturn());
            try{await(pid,"academic_catalogue_lock",1);}finally{blocker.rollback();}
            var response=future.get(30,TimeUnit.SECONDS).getResponse();
            assertThat(response.getStatus()).isEqualTo(201);
            var row=json.readTree(response.getContentAsString());
            assertThat(row.path("code").asText()).isEqualTo("BIO");
            assertThat(row.path("label").asText()).isEqualTo("Biology");
        }
        var after=state(a);
        confirm(a,proof,MANAGER).andExpect(status().isConflict());
        assertThat(state(a)).isEqualTo(after);
        var b=fixture();
        try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            int pid=pid(blocker);lockCatalogue(blocker,b.school());
            var future=pool.submit(()->act(post("/api/v1/schools/"+b.school()+"/academic-years/"+b.target()+"/subjects")
                .contentType(MediaType.APPLICATION_JSON).content("{\"code\":\"BIO\",\"label\":\"Biology\"}"),MANAGER)
                .andReturn().getResponse().getStatus());
            try{
                await(pid,"academic_catalogue_lock",1);
                try(var independent=db()){exec(independent,"update school_membership set active=false where school_id=? and subject=?",b.school(),MANAGER);}
            }finally{blocker.rollback();}
            assertThat(future.get(30,TimeUnit.SECONDS)).isEqualTo(403);
        }
        try(var c=db()){
            assertThat(count(c,"select count(*) from academic_subject where school_id=? and year_id=?",b.school(),b.target())).isZero();
            assertThat(count(c,"select count(*) from audit_event where school_id=?",b.school())).isZero();
        }
    }

    private JsonNode review(Fixture f)throws Exception{
        return json.readTree(act(get(f.root()+"/review"),MANAGER).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andReturn().getResponse().getContentAsString());
    }
    private String input(JsonNode review)throws Exception{
        var node=json.createObjectNode();
        for(String key:List.of("reviewedSchoolDay","expectedFingerprint","operationId"))node.put(key,review.path(key).asText());
        return json.writeValueAsString(node);
    }
    private ResultActions confirm(Fixture f,JsonNode proof,String actor)throws Exception{
        return act(post(f.root()+"/confirm").contentType(MediaType.APPLICATION_JSON).content(input(proof)),actor);
    }
    private ResultActions receipt(Fixture f,JsonNode proof,String actor)throws Exception{
        return act(get(f.root()+"/receipts/"+proof.path("operationId").asText())
            .param("reviewedSchoolDay",proof.path("reviewedSchoolDay").asText())
            .param("expectedFingerprint",proof.path("expectedFingerprint").asText()),actor);
    }
    private ResultActions act(MockHttpServletRequestBuilder req,String actor)throws Exception{
        return mvc.perform(req.with(jwt().jwt(j->j.subject(actor))));
    }
    private static Fixture fixture()throws Exception{
        var f=new Fixture(UUID.randomUUID(),UUID.randomUUID(),UUID.randomUUID(),UUID.randomUUID());
        try(var c=db()){
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic school','#123456','UTC','en-IN',false)",
                f.school(),"synthetic-sc-"+f.school());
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
            subject(c,f.school(),f.source(),"MATH","Mathematics");subject(c,f.school(),f.source(),"ENG","English");
        }
        return f;
    }
    private static void subject(Connection c,UUID school,UUID year,String code,String label)throws Exception{
        exec(c,"insert into academic_subject(school_id,year_id,id,code,label) values (?,?,?,?,?)",school,year,UUID.randomUUID(),code,label);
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
