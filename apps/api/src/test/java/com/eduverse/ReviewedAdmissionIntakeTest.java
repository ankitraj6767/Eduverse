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

@SpringBootTest(properties="eduverse.admissions.reviewed-intake-enabled=true")
@AutoConfigureMockMvc
@Import(ReviewedAdmissionIntakeTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class ReviewedAdmissionIntakeTest {
    static final String MANAGER="synthetic-reviewed-intake-manager",OTHER="synthetic-reviewed-intake-other",
        READER="synthetic-reviewed-intake-reader",PEER="synthetic-reviewed-intake-peer";
    static final UUID PIPELINE=UUID.fromString("a1340000-0000-4000-8000-000000000001");
    static final String REFERENCE="synthetic-intake-01",NAME="Synthetic Applicant \uD83D\uDE80";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly { @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic claims only");};} }
    record Fixture(UUID school,UUID managerRole,String manager){
        String root(){return "/api/v1/schools/"+school+"/admission-pipelines/"+PIPELINE+"/staff-intake";}
    }

    @Test void exactReviewConfirmHistoricalReceiptAndPeerScopeNoApplicantValuesInReceipt()throws Exception{
        var a=fixture(MANAGER);var b=fixture(PEER);
        var available=body(act(get(a.root()+"/availability"),MANAGER,null).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")));
        assertThat(available.size()).isEqualTo(4);
        assertThat(available.path("schoolId").asText()).isEqualTo(a.school().toString());
        assertThat(available.path("pipelineId").asText()).isEqualTo(PIPELINE.toString());
        assertThat(available.path("entryStage").asText()).isEqualTo("entry");
        assertThat(available.path("entryStageLabel").asText()).isEqualTo("Entry");
        act(get(a.root()+"/availability"),READER,null).andExpect(status().isForbidden());
        act(get(b.root()+"/availability"),MANAGER,null).andExpect(status().isForbidden());
        act(get(a.root().replace(PIPELINE.toString(),UUID.randomUUID().toString())+"/availability"),MANAGER,null).andExpect(status().isNotFound());
        act(get(a.root()+"/availability").param("unexpected","x"),MANAGER,null).andExpect(status().isBadRequest());
        assertState(a,0,0,0);assertState(b,0,0,0);
        act(post(a.root()+"/review"),READER,proposal()).andExpect(status().isForbidden());
        act(post(b.root()+"/review"),MANAGER,proposal()).andExpect(status().isForbidden());
        act(post(a.root().replace(PIPELINE.toString(),UUID.randomUUID().toString())+"/review"),MANAGER,proposal()).andExpect(status().isNotFound());
        String malformed="{\"reference\":\""+REFERENCE+"\",\"applicantName\":\"bad\\ud800\"}";
        act(post(a.root()+"/review"),MANAGER,malformed).andExpect(status().isBadRequest());
        act(post(a.root()+"/review").param("reference",REFERENCE),MANAGER,proposal()).andExpect(status().isBadRequest());
        var review=review(a);
        var independentProof=review(a);
        UUID nonce=UUID.fromString(review.path("operationId").asText()),otherNonce=UUID.fromString(independentProof.path("operationId").asText());
        assertThat(nonce.version()).isEqualTo(4);assertThat(nonce.variant()).isEqualTo(2);
        assertThat(otherNonce).isNotEqualTo(nonce);
        assertThat(independentProof.path("expectedFingerprint").asText()).isNotEqualTo(review.path("expectedFingerprint").asText());
        assertThat(ReviewedAdmissionIntakeService.marker(MANAGER,a.school(),PIPELINE,nonce))
            .isNotEqualTo(ReviewedAdmissionIntakeService.marker(MANAGER,a.school(),PIPELINE,otherNonce));
        assertThat(review.path("schoolId").asText()).isEqualTo(a.school().toString());
        assertThat(review.path("pipelineId").asText()).isEqualTo(PIPELINE.toString());
        assertThat(review.path("reference").asText()).isEqualTo(REFERENCE);
        assertThat(review.path("applicantName").asText()).isEqualTo(NAME);
        assertThat(review.path("entryStage").asText()).isEqualTo("entry");
        receipt(a,review,MANAGER).andExpect(status().isNotFound());
        confirm(a,review,OTHER).andExpect(status().isConflict());
        receipt(b,review,PEER).andExpect(status().isNotFound());
        String changed=input(review).replace("Synthetic Applicant","Changed applicant");
        act(post(a.root()+"/confirm"),MANAGER,changed).andExpect(status().isConflict());
        assertState(a,0,0,0);assertState(b,0,0,0);
        String wire=confirm(a,review,MANAGER).andExpect(status().isCreated())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.recordedRevision").value(0))
            .andExpect(jsonPath("$.recordedEntryStage").value("entry")).andReturn().getResponse().getContentAsString();
        assertThat(wire).doesNotContain(REFERENCE,"Synthetic Applicant","expectedFingerprint");
        var saved=json.readTree(wire);
        UUID id=UUID.fromString(saved.path("caseId").asText());
        assertThat(saved.path("schoolId").asText()).isEqualTo(a.school().toString());
        assertThat(saved.path("pipelineId").asText()).isEqualTo(PIPELINE.toString());
        assertThat(saved.path("operationId").asText()).isEqualTo(review.path("operationId").asText());
        assertState(a,1,1,1);assertState(b,0,0,0);
        try(var c=db()){
            assertThat(count(c,"select count(*) from admission_case where school_id=? and id=? and pipeline_id=? and reference=? and applicant_name=? and stage_key='entry' and revision=0",a.school(),id,PIPELINE,REFERENCE,NAME)).isEqualTo(1);
            assertThat(count(c,"select count(*) from admission_case_history where school_id=? and case_id=? and revision=0 and previous_stage is null and next_stage='entry' and actor_subject=?",a.school(),id,MANAGER)).isEqualTo(1);
            assertThat(count(c,"select count(*) from audit_event where school_id=? and resource_id=? and action='admissions.case.created'",a.school(),id)).isEqualTo(1);
        }
        assertThat(body(confirm(a,review,MANAGER).andExpect(status().isOk()))).isEqualTo(saved);
        assertThat(body(receipt(a,review,MANAGER).andExpect(status().isOk()))).isEqualTo(saved);
        receipt(a,review,OTHER).andExpect(status().isNotFound());
        confirm(a,independentProof,MANAGER).andExpect(status().isConflict());
        receipt(a,independentProof,MANAGER).andExpect(status().isNotFound());
        act(get(a.root()+"/receipts/00000000-0000-8000-8000-000000000001"),MANAGER,null).andExpect(status().isBadRequest());
        assertState(a,1,1,1);
        act(post("/api/v1/schools/"+a.school()+"/admission-cases/"+id+"/moves"),MANAGER,
            "{\"targetStage\":\"review\",\"expectedRevision\":0}").andExpect(status().isOk());
        assertThat(body(receipt(a,review,MANAGER).andExpect(status().isOk()))).isEqualTo(saved);
        assertThat(body(confirm(a,review,MANAGER).andExpect(status().isOk()))).isEqualTo(saved);
        assertState(a,1,2,2);
        try(var c=db()){exec(c,"delete from role_permission where school_id=? and role_id=? and permission='admissions.intake'",a.school(),a.managerRole());}
        receipt(a,review,MANAGER).andExpect(status().isForbidden());
        assertState(a,1,2,2);assertState(b,0,0,0);
    }

    @Test void staleEntryAndLegacyReferenceCollisionRemainNonMutating()throws Exception{
        var a=fixture(MANAGER);var review=review(a);
        // Owner-only metadata change models unsupported out-of-band edits.
        try(var c=db()){exec(c,"update admission_stage set label='Changed entry' where school_id=? and pipeline_id=? and stage_key='entry'",a.school(),PIPELINE);}
        confirm(a,review,MANAGER).andExpect(status().isConflict());
        assertState(a,0,0,0);
        var newer=review(a);
        String legacy=json.writeValueAsString(json.createObjectNode().put("pipelineId",PIPELINE.toString()).put("reference",REFERENCE).put("applicantName","Synthetic legacy applicant"));
        act(post("/api/v1/schools/"+a.school()+"/admission-cases"),MANAGER,legacy).andExpect(status().isCreated());
        confirm(a,newer,MANAGER).andExpect(status().isConflict());
        receipt(a,newer,MANAGER).andExpect(status().isNotFound());
        assertState(a,1,1,1);
    }

    @Test void partialOpaqueMarkerNeverAuthorizesOrInventsAReceipt()throws Exception{
        var a=fixture(MANAGER);var proof=review(a);
        UUID nonce=UUID.fromString(proof.path("operationId").asText());
        UUID marker=ReviewedAdmissionIntakeService.marker(MANAGER,a.school(),PIPELINE,nonce),
            destination=ReviewedAdmissionIntakeService.destination(MANAGER,a.school(),PIPELINE,nonce);
        try(var c=db()){
            exec(c,"insert into audit_event(id,school_id,actor_subject,action,resource_id) values (?,?,?,'admissions.case.created',?)",
                marker,a.school(),MANAGER,destination);
        }
        confirm(a,proof,MANAGER).andExpect(status().isConflict());
        receipt(a,proof,MANAGER).andExpect(status().isConflict());
        assertState(a,0,0,1); // Only the explicitly planted owner-only marker exists.
    }

    @Test void exactConcurrentRequestsWaitOnEntryAndReferenceThenOneSaveAndOneReceipt()throws Exception{
        var a=fixture(MANAGER);var proof=review(a);
        try(var blocker=db();var pool=Executors.newFixedThreadPool(2)){
            blocker.setAutoCommit(false);int pid=pid(blocker);
            lockEntry(blocker,a.school());
            var one=pool.submit(()->confirm(a,proof,MANAGER).andReturn().getResponse().getStatus());
            var two=pool.submit(()->confirm(a,proof,MANAGER).andReturn().getResponse().getStatus());
            try{awaitChain(pid,2);}finally{blocker.rollback();}
            assertThat(List.of(one.get(30,TimeUnit.SECONDS),two.get(30,TimeUnit.SECONDS))).containsExactlyInAnyOrder(201,200);
        }
        assertState(a,1,1,1);
        receipt(a,proof,MANAGER).andExpect(status().isOk());
    }
    @Test void actualEntryForeignKeyWaitAndRevocationRollBackWholeIntake()throws Exception{
        var a=fixture(MANAGER);var proof=review(a);
        try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);int pid=pid(blocker);
            lockEntry(blocker,a.school());
            var pending=pool.submit(()->confirm(a,proof,MANAGER).andReturn().getResponse().getStatus());
            try{
                awaitChain(pid,1);
                try(var independent=db()){
                    exec(independent,"delete from role_permission where school_id=? and role_id=? and permission='admissions.intake'",a.school(),a.managerRole());
                }
            }finally{blocker.rollback();}
            assertThat(pending.get(30,TimeUnit.SECONDS)).isEqualTo(403);
        }
        assertState(a,0,0,0);
        receipt(a,proof,MANAGER).andExpect(status().isForbidden());
    }

    private String proposal()throws Exception{return json.writeValueAsString(json.createObjectNode().put("reference",REFERENCE).put("applicantName","  "+NAME+"  "));}
    private String input(JsonNode review)throws Exception{
        var o=json.createObjectNode();for(String key:List.of("reference","applicantName","expectedFingerprint","operationId"))o.put(key,review.path(key).asText());
        return json.writeValueAsString(o);
    }
    private JsonNode review(Fixture f)throws Exception{return body(act(post(f.root()+"/review"),f.manager(),proposal()).andExpect(status().isOk())
        .andExpect(header().string("Cache-Control","no-store")));}
    private ResultActions confirm(Fixture f,JsonNode proof,String actor)throws Exception{return act(post(f.root()+"/confirm"),actor,input(proof));}
    private ResultActions receipt(Fixture f,JsonNode proof,String actor)throws Exception{
        return act(get(f.root()+"/receipts/"+proof.path("operationId").asText()),actor,null);
    }
    private JsonNode body(ResultActions response)throws Exception{return json.readTree(response.andReturn().getResponse().getContentAsString());}
    private ResultActions act(MockHttpServletRequestBuilder req,String actor,String body)throws Exception{
        if(body!=null)req.contentType(MediaType.APPLICATION_JSON).content(body);
        return mvc.perform(req.with(jwt().jwt(j->j.subject(actor))));
    }
    private static Fixture fixture(String manager)throws Exception{
        UUID school=UUID.randomUUID(),managerRole=UUID.randomUUID();
        try(var c=db()){
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale) values (?,?,'Synthetic intake school','#123456','UTC','en-IN')",
                school,"synthetic-intake-"+school);
            for(String actor:List.of(manager,OTHER,READER)){
                UUID role=actor.equals(manager)?managerRole:UUID.randomUUID();
                exec(c,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
                exec(c,"insert into school_role(school_id,id,label) values (?,?,?)",school,role,actor);
                exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,actor,role);
                for(String grant:List.of("admissions.read","admissions.intake","admissions.transition")){
                    if(actor.equals(READER)&&!grant.equals("admissions.read"))continue;
                    exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,grant);
                }
            }
            exec(c,"insert into admission_pipeline(school_id,id,label) values (?,?,'Synthetic intake pipeline')",school,PIPELINE);
            exec(c,"insert into admission_stage(school_id,pipeline_id,stage_key,label,entry_point,outcome,sort_order) values "
                +"(?,?,'entry','Entry',true,'OPEN',0),(?,?,'review','Review',false,'OPEN',1),(?,?,'admitted','Admitted',false,'ADMITTED',2)",
                school,PIPELINE,school,PIPELINE,school,PIPELINE);
            exec(c,"insert into admission_transition(school_id,pipeline_id,from_stage,to_stage) values "
                +"(?,?,'entry','review'),(?,?,'review','admitted')",school,PIPELINE,school,PIPELINE);
        }
        return new Fixture(school,managerRole,manager);
    }
    private static void assertState(Fixture f,long cases,long history,long audit)throws Exception{
        try(var c=db()){
            assertThat(count(c,"select count(*) from admission_case where school_id=?",f.school())).isEqualTo(cases);
            assertThat(count(c,"select count(*) from admission_case_history where school_id=?",f.school())).isEqualTo(history);
            assertThat(count(c,"select count(*) from audit_event where school_id=?",f.school())).isEqualTo(audit);
            assertThat(count(c,"select count(*) from admission_enrollment where school_id=?",f.school())).isZero();
            assertThat(count(c,"select count(*) from public_admission_submission where school_id=?",f.school())).isZero();
            assertThat(count(c,"select count(*) from student where school_id=?",f.school())).isZero();
        }
    }
    private static void lockEntry(Connection c,UUID school)throws Exception{
        exec(c,"select stage_key from admission_stage where school_id=? and pipeline_id=? and stage_key='entry' for update",school,PIPELINE);
    }
    private static int pid(Connection c)throws Exception{return (int)count(c,"select pg_backend_pid()");}
    private static void awaitChain(int blocker,int expected)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        try(var c=db()){
            while(System.nanoTime()<deadline){
                if(count(c,"""
                    with recursive waiting(pid) as (
                        select cast(? as integer)
                        union
                        select a.pid from pg_stat_activity a join waiting w on w.pid=any(pg_blocking_pids(a.pid))
                        where a.wait_event_type='Lock' and (a.query ilike '%insert into admission_case(%' or a.query ilike '%admission_intake_lock%')
                    )
                    select count(*)-1 from waiting
                    """,blocker)>=expected)return;
                Thread.sleep(25);
            }
        }
        throw new AssertionError("No exact staff-intake FK/reference blocker chain");
    }
    private static long count(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){
            for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);
            try(var r=p.executeQuery()){if(!r.next())throw new AssertionError("Missing count");return r.getLong(1);}
        }
    }
    private static void exec(Connection c,String sql,Object... args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
}

@SpringBootTest(properties="eduverse.admissions.reviewed-intake-enabled=false")
@AutoConfigureMockMvc
@Import(ReviewedAdmissionIntakeTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class ReviewedAdmissionIntakeDisabledTest {
    @Autowired MockMvc mvc;
    @Test void disabledRouteDoesNotExposePipelineOrReceiptAvailability()throws Exception{
        String path="/api/v1/schools/"+UUID.randomUUID()+"/admission-pipelines/"+UUID.randomUUID()+"/staff-intake";
        mvc.perform(post(path+"/review").with(jwt().jwt(j->j.subject("synthetic-disabled-intake")))
            .contentType(MediaType.APPLICATION_JSON).content("{\"reference\":\"SYN\",\"applicantName\":\"Synthetic\"}"))
            .andExpect(status().isNotFound());
        mvc.perform(get(path+"/availability").with(jwt().jwt(j->j.subject("synthetic-disabled-intake"))))
            .andExpect(status().isNotFound());
        mvc.perform(get(path+"/receipts/"+UUID.randomUUID()).with(jwt().jwt(j->j.subject("synthetic-disabled-intake"))))
            .andExpect(status().isNotFound());
    }
}
