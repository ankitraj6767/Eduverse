package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.TestInstance;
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

@SpringBootTest
@AutoConfigureMockMvc
@Import(ReviewedAdmissionPipelineCopyTest.ClaimsOnly.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class ReviewedAdmissionPipelineCopyTest{
    private static final UUID A=id(1),B=id(2),RACE=id(3),LATE=id(4),LEGACY=id(5),PARTIAL=id(6),STALE=id(7),
        PIPE=id(8),CASE=id(9),FORM=id(10),ROLE=id(11),READ_ROLE=id(12),OTHER_ROLE=id(13);
    private static final String ADMIN="synthetic-pipeline-copy-admin",OTHER="synthetic-pipeline-copy-other",PEER="synthetic-pipeline-copy-peer",
        READER="synthetic-pipeline-copy-reader",TARGET="Next intake शिक्षा 🏫",ACTION="admissions.pipeline.created";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture only");};}
    }
    @BeforeAll void seed()throws Exception{
        try(var db=owner()){
            db.setAutoCommit(false);
            for(UUID school:List.of(A,B,RACE,LATE,LEGACY,PARTIAL,STALE)){
                execute(db,"insert into school(id,slug,display_name,brand_color,timezone,locale) values (?,?,'Synthetic pipeline copy','#164E63','UTC','en-IN')",
                    school,"synthetic-pipeline-copy-"+school.toString().substring(34));
                execute(db,"insert into admission_pipeline(school_id,id,label) values (?,?,'Source intake')",school,PIPE);
                execute(db,"""
                    insert into admission_stage(school_id,pipeline_id,stage_key,label,entry_point,outcome,sort_order)
                    values (?,?,'new','Initial',true,'OPEN',0),(?,?,'review','Review',false,'OPEN',1),
                        (?,?,'admitted','Admitted',false,'ADMITTED',2),(?,?,'rejected','Rejected',false,'REJECTED',3)
                    """,school,PIPE,school,PIPE,school,PIPE,school,PIPE);
                execute(db,"insert into admission_transition values (?,?,'new','review'),(?,?,'review','admitted'),(?,?,'review','rejected')",
                    school,PIPE,school,PIPE,school,PIPE);
                execute(db,"insert into admission_case(school_id,id,pipeline_id,reference,applicant_name,stage_key) values (?,?,?,'SYN-1','Synthetic applicant','review')",school,CASE,PIPE);
                execute(db,"""
                    insert into public_admission_form(school_id,id,pipeline_id,form_key,title,guidance,questions,enabled,revision)
                    values (?,?,?,'synthetic','Synthetic form','Synthetic guidance','[]',true,1)
                    """,school,FORM,PIPE);
                String actor=school.equals(B)?PEER:ADMIN;
                execute(db,"insert into school_membership(school_id,subject) values (?,?),(?,?)",school,actor,school,READER);
                execute(db,"insert into school_role(school_id,id,label) values (?,?,'Synthetic config'),(?,?,'Synthetic read')",school,ROLE,school,READ_ROLE);
                execute(db,"insert into membership_role values (?,?,?),(?,?,?)",school,actor,ROLE,school,READER,READ_ROLE);
                execute(db,"insert into role_permission values (?,?,'admissions.configure'),(?,?,'admissions.read'),(?,?,'admissions.read')",
                    school,ROLE,school,ROLE,school,READ_ROLE);
            }
            execute(db,"insert into school_membership(school_id,subject) values (?,?)",A,OTHER);
            execute(db,"insert into school_role(school_id,id,label) values (?,?,'Synthetic second config')",A,OTHER_ROLE);
            execute(db,"insert into membership_role values (?,?,?)",A,OTHER,OTHER_ROLE);
            execute(db,"insert into role_permission values (?,?,'admissions.configure')",A,OTHER_ROLE);
            db.commit();
        }
    }

    @Test void javaCanonicalPipelineFingerprintMatchesIndependentCrossLanguageGolden(){
        String actor="synthetic-configurer";
        var source=new AdmissionPipelineView(PIPE,"Source intake",java.time.OffsetDateTime.parse("2027-01-01T18:00:00.123456+05:30"),
            List.of(new AdmissionStage("new","Initial",true,"OPEN"),new AdmissionStage("admitted","Approved",false,"ADMITTED"),
                new AdmissionStage("rejected","Rejected",false,"REJECTED")),
            List.of(new AdmissionTransition("new","admitted"),new AdmissionTransition("new","rejected")));
        String fp=ReviewedAdmissionPipelineCopyService.fingerprint(actor,A,source);
        assertThat(fp).isEqualTo("665de11bdc0a711c062b9e0a6acb32e1d450f0bb563743a37d2fc7ef453d5e71");
        UUID op=ReviewedAdmissionPipelineCopyService.operation(actor,A,PIPE,fp,TARGET);
        assertThat(op).isEqualTo(UUID.fromString("f6fdae5f-a5b0-8ed3-9170-575ed4a5a67e"));
        assertThat(ReviewedAdmissionPipelineCopyService.destination(actor,A,PIPE,op)).isEqualTo(UUID.fromString("83e5e96c-5237-85bd-9460-0e1ce0a7c04b"));
    }

    @Test void exactNewImmutableGraphPreservesCaseFormAndOriginalPipelineAndOneAudit()throws Exception{
        var review=review(A,ADMIN,TARGET);
        assertThat(audits(A)).isZero();assertThat(pipelines(A)).isEqualTo(1);
        var source=review.path("source");
        assertThat(source.path("stages").size()).isEqualTo(4);assertThat(source.path("transitions").size()).isEqualTo(3);
        String request=input(review);var result=body(req(post(path(A)+"/reviewed-copy"),ADMIN,request)
            .andExpect(status().isCreated()).andExpect(header().string("Cache-Control","no-store")));
        var copied=result.path("pipeline");UUID destination=UUID.fromString(copied.path("id").asText());
        assertThat(destination).isNotEqualTo(PIPE);assertThat(copied.path("label").asText()).isEqualTo(TARGET);
        assertThat(copied.path("stages")).isEqualTo(source.path("stages"));assertThat(copied.path("transitions")).isEqualTo(source.path("transitions"));
        assertThat(body(req(post(path(A)+"/reviewed-copy"),ADMIN,request).andExpect(status().isOk()))).isEqualTo(result);
        assertThat(body(req(get(path(A)+"/copy-receipt/"+review.path("operationId").asText()),ADMIN,null)
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store")))).isEqualTo(result);
        req(get(path(A)+"/copy-receipt/"+review.path("operationId").asText()),OTHER,null).andExpect(status().isNotFound());
        req(post(path(A)+"/reviewed-copy"),OTHER,request).andExpect(status().isConflict());
        assertThat(audits(A)).isEqualTo(1);assertThat(pipelines(A)).isEqualTo(2);retained(A);
        try(var db=owner()){
            assertThat(count(db,"select count(*) from audit_event where school_id=? and action=? and resource_id=? and target_resource_id=?",A,ACTION,destination,PIPE)).isEqualTo(1);
        }
    }

    @Test void strictKnownSourceConfigurerOnlyAndReviewStalenessCannotMutate()throws Exception{
        var review=review(B,PEER,TARGET);String request=input(review);
        req(post(path(B)+"/copy-review"),ADMIN,label(TARGET)).andExpect(status().isForbidden());
        req(post(path(B)+"/copy-review"),READER,label(TARGET)).andExpect(status().isForbidden());
        req(post(path(B)+"/reviewed-copy"),READER,request).andExpect(status().isForbidden());
        req(post(base(B)+"/"+id(99)+"/copy-review"),PEER,label(TARGET)).andExpect(status().isNotFound());
        req(post(path(B)+"/copy-review"),PEER,label("Source intake")).andExpect(status().isConflict());
        req(post(path(B)+"/copy-review"),PEER,"{\"label\":\"bad\\u0000label\"}").andExpect(status().isBadRequest());
        req(post(path(B)+"/reviewed-copy?unknown=1"),PEER,request).andExpect(status().isBadRequest());
        req(post(path(B)+"/reviewed-copy").param("unknown","1"),PEER,request).andExpect(status().isBadRequest());
        req(post(path(B)+"/reviewed-copy"),PEER,request.substring(0,request.length()-1)+",\"label\":\"extra\"}").andExpect(status().isBadRequest());
        req(post(path(B)+"/reviewed-copy"),PEER,request.replace(TARGET,"Different label")).andExpect(status().isConflict());
        req(post(path(B)+"/reviewed-copy"),PEER,request.replace(review.path("sourceFingerprint").asText(),"a".repeat(64))).andExpect(status().isConflict());
        unchanged(B);
        var stale=review(STALE,ADMIN,TARGET);
        // Synthetic owner simulates out-of-band source drift; no native
        // route can edit these immutable graph records.
        try(var db=owner()){execute(db,"update admission_stage set label='Changed source' where school_id=? and pipeline_id=? and stage_key='review'",STALE,PIPE);}
        req(post(path(STALE)+"/reviewed-copy"),ADMIN,input(stale)).andExpect(status().isConflict());
        assertThat(pipelines(STALE)).isEqualTo(1);assertThat(audits(STALE)).isZero();
    }

    @Test void actualSourceLockWaitConcurrentRequestsProduceOneNewPipelineAndHistoricalReply()throws Exception{
        String request=input(review(RACE,ADMIN,TARGET));
        try(var blocker=owner();var pool=Executors.newFixedThreadPool(2)){
            blocker.setAutoCommit(false);
            execute(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:admission-pipeline-copy:"+RACE+":"+PIPE);
            var one=pool.submit(()->req(post(path(RACE)+"/reviewed-copy"),ADMIN,request).andReturn().getResponse().getStatus());
            var two=pool.submit(()->req(post(path(RACE)+"/reviewed-copy"),ADMIN,request).andReturn().getResponse().getStatus());
            try{await(blocker,"pipeline_copy_lock");}finally{blocker.rollback();}
            assertThat(List.of(one.get(15,TimeUnit.SECONDS),two.get(15,TimeUnit.SECONDS))).containsExactlyInAnyOrder(201,200);
        }
        assertThat(pipelines(RACE)).isEqualTo(2);assertThat(audits(RACE)).isEqualTo(1);retained(RACE);
    }
    @Test void partialMarkerNeverFabricatesCopyReceipt()throws Exception{
        var r=review(PARTIAL,ADMIN,TARGET);UUID op=UUID.fromString(r.path("operationId").asText());
        UUID marker=ReviewedAdmissionPipelineCopyService.marker(ADMIN,PARTIAL,PIPE,op);
        UUID dest=ReviewedAdmissionPipelineCopyService.destination(ADMIN,PARTIAL,PIPE,op);
        try(var db=owner()){addMarker(db,PARTIAL,marker,dest);}
        req(post(path(PARTIAL)+"/reviewed-copy"),ADMIN,input(r)).andExpect(status().isConflict());
        req(get(path(PARTIAL)+"/copy-receipt/"+op),ADMIN,null).andExpect(status().isNotFound());
        assertThat(pipelines(PARTIAL)).isEqualTo(1);assertThat(audits(PARTIAL)).isEqualTo(1);retained(PARTIAL);
    }
    @Test void lateAuditWaitConfigurerLossWithReadStillHeldRollsBackCopyAndLegacyCreation()throws Exception{
        var r=review(LATE,ADMIN,TARGET);UUID op=UUID.fromString(r.path("operationId").asText());
        UUID marker=ReviewedAdmissionPipelineCopyService.marker(ADMIN,LATE,PIPE,op);
        UUID dest=ReviewedAdmissionPipelineCopyService.destination(ADMIN,LATE,PIPE,op);
        String wire=input(r);
        try(var blocker=owner();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);addMarker(blocker,LATE,marker,dest);
            var waiting=pool.submit(()->req(post(path(LATE)+"/reviewed-copy"),ADMIN,wire).andReturn().getResponse().getStatus());
            try{await(blocker,"insert into audit_event");revoke(LATE);}finally{blocker.rollback();}
            assertThat(waiting.get(15,TimeUnit.SECONDS)).isEqualTo(403);
        }
        unchanged(LATE);
        var legacy=json.createObjectNode().put("label","Legacy copy fixture");
        var original=body(req(get(path(LEGACY)),ADMIN,null).andExpect(status().isOk()));
        legacy.set("stages",original.path("stages"));legacy.set("transitions",original.path("transitions"));
        String legacyBody=json.writeValueAsString(legacy);
        try(var blocker=owner();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);execute(blocker,"lock table audit_event in access exclusive mode");
            var waiting=pool.submit(()->req(post(base(LEGACY)),ADMIN,legacyBody).andReturn().getResponse().getStatus());
            try{await(blocker,"insert into audit_event");revoke(LEGACY);}finally{blocker.rollback();}
            assertThat(waiting.get(15,TimeUnit.SECONDS)).isEqualTo(403);
        }
        unchanged(LEGACY);
    }

    private static String base(UUID school){return "/api/v1/schools/"+school+"/admission-pipelines";}
    private static String path(UUID school){return base(school)+"/"+PIPE;}
    private ResultActions req(MockHttpServletRequestBuilder request,String actor,String body)throws Exception{
        if(body!=null)request.contentType(MediaType.APPLICATION_JSON).characterEncoding("UTF-8").content(body);
        return mvc.perform(request.with(jwt().jwt(j->j.subject(actor))));
    }
    private JsonNode body(ResultActions r)throws Exception{return json.readTree(r.andReturn().getResponse().getContentAsString(java.nio.charset.StandardCharsets.UTF_8));}
    private String label(String value)throws Exception{return json.writeValueAsString(json.createObjectNode().put("label",value));}
    private JsonNode review(UUID school,String actor,String label)throws Exception{return body(req(post(path(school)+"/copy-review"),actor,label(label))
        .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store")));}
    private String input(JsonNode review)throws Exception{return json.writeValueAsString(json.createObjectNode().put("label",review.path("newLabel").asText())
        .put("expectedFingerprint",review.path("sourceFingerprint").asText()).put("operationId",review.path("operationId").asText()));}
    private static void addMarker(Connection db,UUID school,UUID marker,UUID destination)throws Exception{
        execute(db,"insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id) values (?,?,?,?,?,?)",marker,school,ADMIN,ACTION,destination,PIPE);
    }
    private static void revoke(UUID school)throws Exception{try(var db=owner()){
        execute(db,"delete from role_permission where school_id=? and role_id=? and permission='admissions.configure'",school,ROLE);}}
    private static void unchanged(UUID school)throws Exception{assertThat(pipelines(school)).isEqualTo(1);assertThat(audits(school)).isZero();retained(school);}
    private static void retained(UUID school)throws Exception{
        try(var db=owner()){
            assertThat(count(db,"select count(*) from admission_pipeline where school_id=? and id=? and label='Source intake'",school,PIPE)).isEqualTo(1);
            assertThat(count(db,"select count(*) from admission_stage where school_id=? and pipeline_id=?",school,PIPE)).isEqualTo(4);
            assertThat(count(db,"select count(*) from admission_transition where school_id=? and pipeline_id=?",school,PIPE)).isEqualTo(3);
            assertThat(count(db,"select count(*) from admission_case where school_id=? and id=? and pipeline_id=? and stage_key='review' and revision=0",school,CASE,PIPE)).isEqualTo(1);
            assertThat(count(db,"select count(*) from public_admission_form where school_id=? and id=? and pipeline_id=? and revision=1 and enabled",school,FORM,PIPE)).isEqualTo(1);
        }
    }
    private static long pipelines(UUID school)throws Exception{try(var db=owner()){return count(db,"select count(*) from admission_pipeline where school_id=?",school);}}
    private static long audits(UUID school)throws Exception{try(var db=owner()){return count(db,"select count(*) from audit_event where school_id=? and action=?",school,ACTION);}}
    private static void await(Connection blocker,String query)throws Exception{
        long pid=count(blocker,"select pg_backend_pid()"),deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(blocker,"select count(*) from pg_stat_activity where ?=any(pg_blocking_pids(pid)) and query ilike ?",pid,"%"+query+"%")==0){
            if(System.nanoTime()>=deadline)throw new AssertionError("No expected wait: "+query);
            Thread.sleep(25);execute(blocker,"select pg_stat_clear_snapshot()");
        }
    }
    private static Connection owner()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static long count(Connection db,String sql,Object...args)throws Exception{try(var p=db.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var rows=p.executeQuery()){rows.next();return rows.getLong(1);}}}
    private static void execute(Connection db,String sql,Object...args)throws Exception{try(var p=db.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}}
    private static UUID id(int n){return UUID.fromString("a132f0ad-8f27-4018-8000-%012d".formatted(n));}
}
