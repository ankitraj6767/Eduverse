package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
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
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(AdmissionCaseCreateAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class AdmissionCaseCreateAuthorityTest {
    private static final UUID PIPELINE=UUID.fromString("a1340000-0000-4000-8000-000000000001"),
        MISSING=UUID.fromString("a1340000-0000-4000-8000-000000000002");
    private static final String ACTOR="synthetic-intake-writer",PEER="synthetic-intake-peer",
        READ_ONLY="synthetic-intake-read-only",INTAKE_ONLY="synthetic-intake-only";
    private static final Set<String> FIELDS=Set.of("id","pipelineId","reference","applicantName",
        "stageKey","stageLabel","outcome","revision");
    @Autowired MockMvc mvc;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture claims only");};}
    }
    record Fixture(UUID school,UUID role,String actor){}

    @Test void exactLegacyPrivateIntakeReceiptPreservesReferenceHistoryAndTenantScope()throws Exception{
        var owner=fixture(ACTOR);var peer=fixture(PEER);
        receipt(create(peer,PIPELINE,PEER,"same-reference","Synthetic peer"));
        var peerBefore=fingerprint(peer);
        denial(create(owner,PIPELINE,READ_ONLY,"denied-read","Synthetic read"),403);
        denial(create(owner,PIPELINE,INTAKE_ONLY,"denied-intake","Synthetic intake"),403);
        denial(create(peer,PIPELINE,ACTOR,"denied-peer","Synthetic cross tenant"),403);
        denial(create(owner,MISSING,ACTOR,"missing-pipeline","Synthetic missing"),404);
        var value=receipt(create(owner,PIPELINE,ACTOR,"same-reference","  Synthetic applicant  "));
        UUID id=UUID.fromString(value.get("id").asText());
        assertThat(id.version()).isEqualTo(4);
        assertThat(value.get("pipelineId").asText()).isEqualTo(PIPELINE.toString());
        assertThat(value.get("reference").asText()).isEqualTo("same-reference");
        assertThat(value.get("applicantName").asText()).isEqualTo("Synthetic applicant");
        assertThat(value.get("stageKey").asText()).isEqualTo("entry");
        assertThat(value.get("stageLabel").asText()).isEqualTo("Entry");
        assertThat(value.get("outcome").asText()).isEqualTo("OPEN");
        assertThat(value.get("revision").asLong()).isZero();
        try(var c=db()){
            assertThat(count(c,"select count(*) from admission_case where school_id=? and id=? and pipeline_id=? and reference='same-reference' and applicant_name='Synthetic applicant' and stage_key='entry' and revision=0",
                owner.school(),id,PIPELINE)).isOne();
            assertThat(count(c,"select count(*) from admission_case_history where school_id=? and case_id=? and revision=0 and actor_subject=? and previous_stage is null and next_stage='entry'",
                owner.school(),id,ACTOR)).isOne();
            assertThat(count(c,"select count(*) from audit_event where school_id=? and resource_id=? and actor_subject=? and action='admissions.case.created'",
                owner.school(),id,ACTOR)).isOne();
            for(String table:List.of("admission_case","admission_case_history","audit_event"))
                assertThat(count(c,"select count(*) from "+table+" where school_id=?",owner.school())).isOne();
        }
        var recorded=fingerprint(owner);
        denial(create(owner,PIPELINE,ACTOR,"same-reference","Synthetic duplicate"),409);
        assertThat(fingerprint(owner)).isEqualTo(recorded);
        assertThat(fingerprint(peer)).isEqualTo(peerBefore);
        noSideEffects(owner);noSideEffects(peer);
    }

    @Test void exactEntryRelationWaitReprovesJointAuthorityForPresentAndMissingPipeline()throws Exception{
        var peer=fixture(PEER);
        receipt(create(peer,PIPELINE,PEER,"private-peer","Synthetic peer"));
        String peerBefore=fingerprint(peer);
        for(boolean present:List.of(true,false)){
            var owner=fixture(ACTOR);
            String before=fingerprint(owner);
            try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);
                exec(blocker,"lock table admission_stage in access exclusive mode");
                int pid=pid(blocker);
                var pending=pool.submit(()->create(owner,present?PIPELINE:MISSING,ACTOR,"late-entry","Synthetic applicant"));
                try{
                    await(pid,"from admission_stage");
                    try(var independent=db()){
                        exec(independent,"delete from role_permission where school_id=? and role_id=? and permission=?",
                            owner.school(),owner.role(),present?"admissions.read":"admissions.intake");
                    }
                }finally{blocker.rollback();}
                denial(pending.get(30,TimeUnit.SECONDS),403);
            }
            assertThat(fingerprint(owner)).isEqualTo(before);
            assertThat(fingerprint(peer)).isEqualTo(peerBefore);
            noSideEffects(owner);
        }
    }

    @Test void exactEntryForeignKeyHistoryAndAuditWaitsRollbackOnLateGrantOrMemberLoss()throws Exception{
        var peer=fixture(PEER);
        receipt(create(peer,PIPELINE,PEER,"private-peer","Synthetic peer"));
        String peerBefore=fingerprint(peer);
        for(String wait:List.of("foreign-key","history","audit")){
            var owner=fixture(ACTOR);
            String before=fingerprint(owner);
            try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);
                switch(wait){
                    case "foreign-key" -> exec(blocker,"select stage_key from admission_stage where school_id=? and pipeline_id=? and stage_key='entry' for update",owner.school(),PIPELINE);
                    case "history" -> exec(blocker,"lock table admission_case_history in access exclusive mode");
                    case "audit" -> exec(blocker,"lock table audit_event in access exclusive mode");
                    default -> throw new AssertionError("Unexpected fixture wait");
                }
                int pid=pid(blocker);
                var pending=pool.submit(()->create(owner,PIPELINE,ACTOR,"late-write","Synthetic applicant"));
                try{
                    await(pid,switch(wait){
                        case "foreign-key" -> "insert into admission_case(";
                        case "history" -> "insert into admission_case_history";
                        case "audit" -> "insert into audit_event";
                        default -> throw new AssertionError("Unexpected fixture wait");
                    });
                    try(var independent=db()){
                        if(wait.equals("audit"))exec(independent,"update school_membership set active=false where school_id=? and subject=?",owner.school(),ACTOR);
                        else exec(independent,"delete from role_permission where school_id=? and role_id=? and permission=?",
                            owner.school(),owner.role(),wait.equals("history")?"admissions.read":"admissions.intake");
                    }
                }finally{blocker.rollback();}
                denial(pending.get(30,TimeUnit.SECONDS),403);
            }
            assertThat(fingerprint(owner)).isEqualTo(before);
            assertThat(fingerprint(peer)).isEqualTo(peerBefore);
            noSideEffects(owner);
        }
    }

    @Test void waitingDuplicateReferenceReprovesBeforeConflictWithoutChangingWitness()throws Exception{
        var owner=fixture(ACTOR);var peer=fixture(PEER);
        receipt(create(peer,PIPELINE,PEER,"same-reference","Synthetic peer"));
        String peerBefore=fingerprint(peer);
        UUID witness=UUID.randomUUID();
        try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            exec(blocker,"insert into admission_case(school_id,id,pipeline_id,reference,applicant_name,stage_key) values(?,?,?,'same-reference','Synthetic existing','entry')",
                owner.school(),witness,PIPELINE);
            int pid=pid(blocker);
            var pending=pool.submit(()->create(owner,PIPELINE,ACTOR,"same-reference","Synthetic applicant"));
            try{
                await(pid,"insert into admission_case(");
                try(var independent=db()){
                    exec(independent,"delete from role_permission where school_id=? and role_id=? and permission='admissions.intake'",owner.school(),owner.role());
                }
                blocker.commit();
            }finally{blocker.rollback();}
            denial(pending.get(30,TimeUnit.SECONDS),403);
        }
        try(var c=db()){
            assertThat(count(c,"select count(*) from admission_case where school_id=? and id=? and reference='same-reference' and applicant_name='Synthetic existing' and revision=0",owner.school(),witness)).isOne();
            assertThat(count(c,"select count(*) from admission_case where school_id=?",owner.school())).isOne();
            assertThat(count(c,"select count(*) from admission_case_history where school_id=?",owner.school())).isZero();
            assertThat(count(c,"select count(*) from audit_event where school_id=?",owner.school())).isZero();
        }
        assertThat(fingerprint(peer)).isEqualTo(peerBefore);
        noSideEffects(owner);
    }

    private ResultActions create(Fixture scope,UUID pipeline,String actor,String reference,String name)throws Exception{
        return mvc.perform(post("/api/v1/schools/"+scope.school()+"/admission-cases")
            .with(jwt().jwt(j->j.subject(actor))).contentType(MediaType.APPLICATION_JSON)
            .content(new ObjectMapper().writeValueAsString(java.util.Map.of("pipelineId",pipeline,"reference",reference,"applicantName",name))));
    }
    private static JsonNode receipt(ResultActions result)throws Exception{
        var raw=result.andExpect(status().isCreated()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(content().contentType(MediaType.APPLICATION_JSON)).andReturn().getResponse();
        assertThat(raw.getContentAsByteArray().length).isBetween(1,4096);
        assertThat(raw.getHeader("Content-Range")).isNull();
        var value=new ObjectMapper().readTree(raw.getContentAsByteArray());
        assertThat(value.isObject()).isTrue();
        var keys=new HashSet<String>();value.fieldNames().forEachRemaining(keys::add);
        assertThat(keys).isEqualTo(FIELDS);
        return value;
    }
    private static void denial(ResultActions result,int expected)throws Exception{
        var raw=result.andExpect(status().is(expected)).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(content().contentType(MediaType.APPLICATION_PROBLEM_JSON)).andReturn().getResponse();
        assertThat(raw.getContentAsByteArray().length).isBetween(1,4096);
        var problem=new ObjectMapper().readTree(raw.getContentAsByteArray());
        assertThat(problem.get("status").asInt()).isEqualTo(expected);
        for(String field:FIELDS)assertThat(problem.has(field)).isFalse();
    }
    private static Fixture fixture(String actor)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID();
        try(var c=db()){
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale) values (?,?,'Synthetic intake school','#123456','UTC','en-IN')",
                school,"synthetic-intake-"+school);
            for(String subject:List.of(actor,READ_ONLY,INTAKE_ONLY)){
                UUID granted=subject.equals(actor)?role:UUID.randomUUID();
                exec(c,"insert into school_membership(school_id,subject) values (?,?)",school,subject);
                exec(c,"insert into school_role(school_id,id,label) values (?,?,?)",school,granted,subject);
                exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,subject,granted);
                if(!subject.equals(INTAKE_ONLY))exec(c,"insert into role_permission(school_id,role_id,permission) values(?,?,'admissions.read')",school,granted);
                if(!subject.equals(READ_ONLY))exec(c,"insert into role_permission(school_id,role_id,permission) values(?,?,'admissions.intake')",school,granted);
            }
            exec(c,"insert into admission_pipeline(school_id,id,label) values(?,?,'Synthetic pipeline')",school,PIPELINE);
            exec(c,"insert into admission_stage(school_id,pipeline_id,stage_key,label,entry_point,outcome,sort_order) values(?,?,'entry','Entry',true,'OPEN',0)",
                school,PIPELINE);
        }
        return new Fixture(school,role,actor);
    }
    private static String fingerprint(Fixture fixture)throws Exception{
        try(var c=db();var p=c.prepareStatement("""
            select md5(
                coalesce((select string_agg(row_to_json(a)::text,'|' order by a.id) from admission_case a where a.school_id=?),'')||'/'||
                coalesce((select string_agg(row_to_json(h)::text,'|' order by h.case_id,h.revision) from admission_case_history h where h.school_id=?),'')||'/'||
                coalesce((select string_agg(row_to_json(e)::text,'|' order by e.id) from audit_event e where e.school_id=?),''))
            """)){
            for(int i=1;i<=3;i++)p.setObject(i,fixture.school());
            try(var r=p.executeQuery()){assertThat(r.next()).isTrue();return r.getString(1);}
        }
    }
    private static void noSideEffects(Fixture f)throws Exception{
        try(var c=db()){
            for(String table:List.of("admission_enrollment","admission_document","student","student_account","guardian_relationship"))
                assertThat(count(c,"select count(*) from "+table+" where school_id=?",f.school())).isZero();
        }
    }
    private static int pid(Connection c)throws Exception{return (int)count(c,"select pg_backend_pid()");}
    private static void await(int blocker,String query)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        try(var observer=db()){
            while(System.nanoTime()<deadline){
                if(count(observer,"select count(*) from pg_stat_activity where usename='edu_app' and wait_event_type='Lock' and ?=any(pg_blocking_pids(pid)) and query ilike ?",
                    blocker,"%"+query+"%")>0)return;
                Thread.sleep(25);
            }
        }
        throw new AssertionError("No expected PostgreSQL fixture wait: "+query);
    }
    private static long count(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){
            for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);
            try(var r=p.executeQuery()){if(!r.next())throw new AssertionError("Missing count");return r.getLong(1);}
        }
    }
    private static void exec(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
}
