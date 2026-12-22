package com.eduverse;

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
import static org.hamcrest.Matchers.containsString;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(AdmissionDocumentIntentSafetyTest.ClaimsOnly.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class AdmissionDocumentIntentSafetyTest {
    private static final UUID A=id(1),B=id(2),FK=id(3),CASE_CHANGE=id(4),AUDIT=id(5),MODULE=id(6),OFF=id(7),
        CASE=id(8),PIPE=id(9),ROLE=id(10),READER_ROLE=id(11),EXISTING=id(12),OTHER_CASE=id(13);
    private static final String STAFF="synthetic-document-intent-staff",READER="synthetic-document-intent-reader",
        PEER="synthetic-document-intent-peer",ACTION="admissions.document.intent-created";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture only");};}
    }
    @BeforeAll void seed()throws Exception{
        try(var db=owner()){
            db.setAutoCommit(false);
            for(UUID school:List.of(A,B,FK,CASE_CHANGE,AUDIT,MODULE,OFF)){
                execute(db,"insert into school(id,slug,display_name,brand_color,timezone,locale) values (?,?,'Synthetic admission intent','#164E63','UTC','en-IN')",
                    school,"synthetic-doc-intent-"+school.toString().substring(34));
                execute(db,"insert into admission_pipeline(school_id,id,label) values (?,?,'Synthetic pipeline')",school,PIPE);
                execute(db,"insert into admission_stage(school_id,pipeline_id,stage_key,label,entry_point,outcome,sort_order) values (?,?,'new','Initial',true,'OPEN',0),(?,?,'admitted','Admitted',false,'ADMITTED',1)",
                    school,PIPE,school,PIPE);
                execute(db,"insert into admission_transition values (?,?,'new','admitted')",school,PIPE);
                execute(db,"insert into admission_case(school_id,id,pipeline_id,reference,applicant_name,stage_key) values (?,?,?,'SYN-1','Synthetic applicant','new')",
                    school,school.equals(B)?OTHER_CASE:CASE,PIPE);
                if(school.equals(OFF))execute(db,"update school set active=false where id=?",school);
                String actor=school.equals(B)?PEER:STAFF;
                execute(db,"insert into school_membership(school_id,subject) values (?,?),(?,?)",school,actor,school,READER);
                execute(db,"insert into school_role(school_id,id,label) values (?,?,'Synthetic docs'),(?,?,'Synthetic reader')",school,ROLE,school,READER_ROLE);
                execute(db,"insert into membership_role values (?,?,?),(?,?,?)",school,actor,ROLE,school,READER,READER_ROLE);
                execute(db,"insert into role_permission values (?,?,'admissions.read'),(?,?,'admissions.documents.manage'),(?,?,'admissions.read')",
                    school,ROLE,school,ROLE,school,READER_ROLE);
                execute(db,"insert into admission_document(school_id,case_id,id,label,object_key,object_version,sha256,size_bytes,state) values (?,?,?,'Synthetic retained',?,'synthetic-version',repeat('a',64),12,'QUARANTINED')",
                    school,school.equals(B)?OTHER_CASE:CASE,EXISTING,"staging/"+school);
                execute(db,"insert into admission_document_verdict(school_id,document_id,event_id,object_version,sha256,verdict) values (?,?,'synthetic-scan','synthetic-version',repeat('a',64),'FAILED')",school,EXISTING);
            }
            db.commit();
        }
    }

    @Test void exactPrivateListAndIntentPreserveQuarantinedHistoryAndMultilingualLabel()throws Exception{
        req(get(base(A,CASE)+"/documents"),STAFF,null).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].state").value("QUARANTINED"));
        var saved=req(post(base(A,CASE)+"/document-intents"),STAFF,"{\"label\":\"  शिक्षा 🏫  \"}")
            .andExpect(status().isCreated()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.state").value("PENDING")).andReturn().getResponse();
        var receipt=json.readTree(saved.getContentAsString());
        UUID doc=UUID.fromString(receipt.path("id").asText());
        assertThat(receipt.path("objectKey").asText()).matches("staging/[a-f0-9-]{36}");
        try(var db=owner()){
            assertThat(count(db,"select count(*) from admission_document where school_id=? and case_id=? and id=? and label=? and state='PENDING' and object_version is null",A,CASE,doc,"शिक्षा 🏫")).isEqualTo(1);
            assertThat(count(db,"select count(*) from audit_event where school_id=? and action=? and resource_id=?",A,ACTION,doc)).isEqualTo(1);
        }
        assertThat(rows(A)).isEqualTo(2);assertRetained(A);
        req(get(base(B,OTHER_CASE)+"/documents"),PEER,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1));
        req(get(base(B,OTHER_CASE)+"/documents"),STAFF,null).andExpect(status().isForbidden()).andExpect(header().string("Cache-Control",containsString("no-store")));
    }

    @Test void deniedMissingAndMalformedNeverCreateNewCustodyIntent()throws Exception{
        String input="{\"label\":\"Synthetic valid\"}";
        req(post(base(B,OTHER_CASE)+"/document-intents"),STAFF,input).andExpect(status().isForbidden());
        req(post(base(B,CASE)+"/document-intents"),PEER,input).andExpect(status().isNotFound());
        req(post(base(B,OTHER_CASE)+"/document-intents"),READER,input).andExpect(status().isForbidden());
        req(post(base(OFF,CASE)+"/document-intents"),STAFF,input).andExpect(status().isForbidden());
        for(String label:List.of("broken\\u0000label","broken\\u000Alabel","broken\\uD83Clabel","broken\\uDFEBlabeI")){
            req(post(base(B,OTHER_CASE)+"/document-intents"),PEER,"{\"label\":\""+label+"\"}")
                .andExpect(status().isBadRequest()).andExpect(header().string("Cache-Control",containsString("no-store")));
        }
        assertThat(rows(B)).isEqualTo(1);assertThat(audits(B)).isZero();assertRetained(B);
        assertThat(rows(OFF)).isEqualTo(1);assertThat(audits(OFF)).isZero();
    }

    @Test void realCaseFkWaitAndGrantLossRollbackIntentAndAudit()throws Exception{
        try(var blocker=owner();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            execute(blocker,"select id from admission_case where school_id=? and id=? for update",FK,CASE);
            var pending=pool.submit(()->newIntent(FK));
            try{
                await(blocker,"insert into admission_document");
                try(var other=owner()){execute(other,"delete from role_permission where school_id=? and role_id=? and permission='admissions.documents.manage'",FK,ROLE);}
            }finally{blocker.rollback();}
            assertThat(pending.get(15,TimeUnit.SECONDS)).isEqualTo(403);
        }
        unchanged(FK);
    }

    @Test void actualCaseRevisionTransitionWhileIntentWasWaitingRollsBackWithoutChangingOldDocument()throws Exception{
        try(var blocker=owner();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            execute(blocker,"select id from admission_case where school_id=? and id=? for update",CASE_CHANGE,CASE);
            var pending=pool.submit(()->newIntent(CASE_CHANGE));
            try{
                await(blocker,"insert into admission_document");
                execute(blocker,"update admission_case set stage_key='admitted',revision=revision+1 where school_id=? and id=?",CASE_CHANGE,CASE);
                execute(blocker,"insert into admission_case_history(school_id,case_id,revision,actor_subject,previous_stage,next_stage) values (?,?,1,?,'new','admitted')",CASE_CHANGE,CASE,STAFF);
                blocker.commit();
            }finally{blocker.rollback();}
            assertThat(pending.get(15,TimeUnit.SECONDS)).isEqualTo(409);
        }
        unchanged(CASE_CHANGE);
        // Fresh request after a settled case revision is still allowed. No
        // novel terminal-case or historical document policy is introduced.
        req(get(base(CASE_CHANGE,CASE)+"/documents"),STAFF,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1));
        assertThat(newIntent(CASE_CHANGE)).isEqualTo(201);
        assertThat(rows(CASE_CHANGE)).isEqualTo(2);assertRetained(CASE_CHANGE);
    }

    @Test void actualLateAuditWaitCurrentReadGrantOrSchoolDeactivationRollbackBothWrites()throws Exception{
        for(UUID school:List.of(AUDIT,MODULE)){
            try(var blocker=owner();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);execute(blocker,"lock table audit_event in access exclusive mode");
                var pending=pool.submit(()->newIntent(school));
                try{
                    await(blocker,"insert into audit_event");
                    try(var other=owner()){
                        if(school.equals(AUDIT))execute(other,"delete from role_permission where school_id=? and role_id=? and permission='admissions.read'",school,ROLE);
                        else execute(other,"update school set active=false where id=?",school);
                    }
                }finally{blocker.rollback();}
                assertThat(pending.get(15,TimeUnit.SECONDS)).isEqualTo(403);
            }
            unchanged(school);
        }
    }

    private static String base(UUID school,UUID cid){return "/api/v1/schools/"+school+"/admission-cases/"+cid;}
    private ResultActions req(MockHttpServletRequestBuilder request,String actor,String body)throws Exception{
        if(body!=null)request.contentType(MediaType.APPLICATION_JSON).characterEncoding("UTF-8").content(body);
        return mvc.perform(request.with(jwt().jwt(j->j.subject(actor))));
    }
    private int newIntent(UUID school)throws Exception{return req(post(base(school,CASE)+"/document-intents"),STAFF,"{\"label\":\"Synthetic intent\"}").andReturn().getResponse().getStatus();}
    private static void unchanged(UUID school)throws Exception{assertThat(rows(school)).isEqualTo(1);assertThat(audits(school)).isZero();assertRetained(school);}
    private static void assertRetained(UUID school)throws Exception{
        try(var db=owner()){
            assertThat(count(db,"select count(*) from admission_document where school_id=? and id=? and label='Synthetic retained' and object_version='synthetic-version' and sha256=repeat('a',64) and size_bytes=12 and state='QUARANTINED'",school,EXISTING)).isEqualTo(1);
            assertThat(count(db,"select count(*) from admission_document_verdict where school_id=? and document_id=? and event_id='synthetic-scan' and verdict='FAILED'",school,EXISTING)).isEqualTo(1);
        }
    }
    private static long rows(UUID school)throws Exception{try(var db=owner()){return count(db,"select count(*) from admission_document where school_id=?",school);}}
    private static long audits(UUID school)throws Exception{try(var db=owner()){return count(db,"select count(*) from audit_event where school_id=? and action=?",school,ACTION);}}
    private static void await(Connection blocker,String query)throws Exception{
        long pid=count(blocker,"select pg_backend_pid()"),deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(blocker,"select count(*) from pg_stat_activity where ?=any(pg_blocking_pids(pid)) and query ilike ?",pid,"%"+query+"%")==0){
            if(System.nanoTime()>=deadline)throw new AssertionError("No expected wait: "+query);
            Thread.sleep(25);execute(blocker,"select pg_stat_clear_snapshot()");
        }
    }
    private static Connection owner()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static long count(Connection db,String sql,Object...args)throws Exception{
        try(var p=db.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var rows=p.executeQuery()){rows.next();return rows.getLong(1);}}
    }
    private static void execute(Connection db,String sql,Object...args)throws Exception{
        try(var p=db.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static UUID id(int n){return UUID.fromString("a132f08b-8f27-4018-8000-%012d".formatted(n));}
}
