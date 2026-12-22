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
@Import(ReviewedSchoolModuleChangeTest.ClaimsOnly.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class ReviewedSchoolModuleChangeTest{
    private static final UUID A=id(1),B=id(2),RACE=id(3),AUDIT=id(4),LEGACY=id(5),PARTIAL=id(6),LATE=id(7),
        ROLE=id(8),PEER_ROLE=id(9);
    private static final String ADMIN="synthetic-module-review-admin",SECOND="synthetic-module-review-second",
        PEER="synthetic-module-review-peer",READER="synthetic-module-review-reader",MODULE="attendance";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture only");};}
    }
    @BeforeAll void seed()throws Exception{
        try(var db=owner()){
            db.setAutoCommit(false);
            for(UUID school:List.of(A,B,RACE,AUDIT,LEGACY,PARTIAL,LATE)){
                execute(db,"insert into school(id,slug,display_name,brand_color,timezone,locale) values (?,?,'Synthetic module review','#164E63','UTC','en-IN')",
                    school,"synthetic-module-review-"+school.toString().substring(34));
                execute(db,"insert into school_membership(school_id,subject) values (?,?),(?,?)",school,school.equals(B)?PEER:ADMIN,school,READER);
                execute(db,"insert into school_role(school_id,id,label) values (?,?,'Synthetic module manager')",school,ROLE);
                execute(db,"insert into membership_role values (?,?,?)",school,school.equals(B)?PEER:ADMIN,ROLE);
                execute(db,"insert into role_permission values (?,?,'schools.modules.manage')",school,ROLE);
            }
            execute(db,"insert into school_membership(school_id,subject) values (?,?)",A,SECOND);
            execute(db,"insert into school_role(school_id,id,label) values (?,?,'Synthetic second manager')",A,PEER_ROLE);
            execute(db,"insert into membership_role values (?,?,?)",A,SECOND,PEER_ROLE);
            execute(db,"insert into role_permission values (?,?,'schools.modules.manage')",A,PEER_ROLE);
            db.commit();
        }
    }

    @Test void hyphenatedKnownCatalogueKeyIsAcceptedOnlyInsideSyntheticExactScope()throws Exception{
        // Test-only synthetic catalogue key in a rollback-only owner
        // transaction; never persist a new catalogue key or setting.
        // The actual service then runs with the restricted app DB role.
        String hyphenated="synthetic-module-review";
        var ds=new org.springframework.jdbc.datasource.DriverManagerDataSource(System.getenv("EDU_DB_URL"),
            System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
        var db=org.springframework.jdbc.core.simple.JdbcClient.create(ds);
        var tx=new org.springframework.transaction.support.TransactionTemplate(
            new org.springframework.jdbc.datasource.DataSourceTransactionManager(ds));
        tx.executeWithoutResult(status->{
            try{
                db.sql("insert into school_module_catalog(module_key,default_enabled) values(:key,false)").param("key",hyphenated).update();
                db.sql("set local role edu_app").update();
                var service=new SchoolModuleService(db,new SchoolService(db));
                String exact=ReviewedModuleInput.module(hyphenated);
                var review=service.review(ADMIN,RACE,exact);
                assertThat(review.beforeRevision()).isZero();assertThat(review.beforeEnabled()).isFalse();
                var request=new ReviewedModuleInput(review.operationId(),review.beforeEnabled(),review.beforeRevision(),review.targetEnabled());
                var changed=service.reviewedChange(ADMIN,RACE,exact,request);
                assertThat(changed.created()).isTrue();assertThat(changed.receipt().recordedEnabled()).isTrue();
                assertThat(service.reviewedReceipt(ADMIN,RACE,exact,request)).isEqualTo(changed.receipt());
                org.junit.jupiter.api.Assertions.assertThrows(org.springframework.web.server.ResponseStatusException.class,
                    ()->service.review(ADMIN,RACE,"unknown-module-review"));
                org.junit.jupiter.api.Assertions.assertThrows(org.springframework.web.server.ResponseStatusException.class,
                    ()->ReviewedModuleInput.module("bad/module"));
            }finally{status.setRollbackOnly();}
        });
        try(var owner=owner()){
            assertThat(count(owner,"select count(*) from school_module_catalog where module_key=?",hyphenated)).isZero();
            assertThat(count(owner,"select count(*) from school_module_setting where module_key=?",hyphenated)).isZero();
            assertThat(count(owner,"select count(*) from audit_event where action='school.module.synthetic-module-review.enabled'")).isZero();
        }
    }

    @Test void exactReviewRevisionZeroFirstToggleAndLaterReversalPreserveHistoricalReceipt()throws Exception{
        var first=review(A,MODULE,ADMIN);
        assertThat(first.path("beforeEnabled").asBoolean()).isTrue();assertThat(first.path("beforeRevision").asLong()).isZero();
        assertThat(first.path("targetEnabled").asBoolean()).isFalse();
        String input=input(first);
        var receipt=body(req(post(path(A,MODULE)),ADMIN,input).andExpect(status().isCreated()).andExpect(header().string("Cache-Control","no-store")));
        assertThat(receipt.path("recordedEnabled").asBoolean()).isFalse();assertThat(receipt.path("recordedRevision").asLong()).isEqualTo(1);
        assertThat(receipt.path("operationId").asText()).isEqualTo(first.path("operationId").asText());
        assertThat(body(req(post(path(A,MODULE)),ADMIN,input).andExpect(status().isOk()))).isEqualTo(receipt);
        assertThat(body(req(get(receiptPath(A,MODULE,first)),ADMIN,null).andExpect(status().isOk()))).isEqualTo(receipt);
        req(get(receiptPath(A,MODULE,first)),SECOND,null).andExpect(status().isNotFound());
        req(post(path(A,MODULE)),SECOND,input).andExpect(status().isConflict());
        var reversal=review(A,MODULE,ADMIN);
        assertThat(reversal.path("beforeRevision").asLong()).isEqualTo(1);
        assertThat(reversal.path("operationId").asText()).isNotEqualTo(first.path("operationId").asText());
        req(post(path(A,MODULE)),ADMIN,input(reversal)).andExpect(status().isCreated()).andExpect(jsonPath("$.recordedEnabled").value(true));
        // The old ID cannot be reused with a newly reviewed basis.
        req(post(path(A,MODULE)),ADMIN,input(reversal).replace(reversal.path("operationId").asText(),first.path("operationId").asText()))
            .andExpect(status().isConflict());
        assertThat(body(req(get(receiptPath(A,MODULE,first)),ADMIN,null).andExpect(status().isOk()))).isEqualTo(receipt);
        assertThat(body(req(post(path(A,MODULE)),ADMIN,input).andExpect(status().isOk()))).isEqualTo(receipt);
        assertSetting(A,true,2);
        // Legacy PUT retains the existing no-op revision semantics.
        req(put(legacy(A,MODULE)),ADMIN,"{\"enabled\":true,\"expectedRevision\":2}").andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(3));
        assertSetting(A,true,3);assertThat(audits(A)).isEqualTo(3);
        assertThat(body(req(get(receiptPath(A,MODULE,first)),ADMIN,null).andExpect(status().isOk()))).isEqualTo(receipt);
        assertThat(review(B,MODULE,PEER).path("beforeRevision").asLong()).isZero();
    }
    @Test void strictScopeUnknownGrantNoOpAndMalformedRequestCannotCreateSettings()throws Exception{
        var first=review(B,MODULE,PEER);String input=input(first);
        req(get(path(B,MODULE)),ADMIN,null).andExpect(status().isForbidden());
        req(get(path(B,MODULE)),READER,null).andExpect(status().isForbidden());
        req(get(path(B,"unknown_module")),PEER,null).andExpect(status().isNotFound());
        req(post(path(B,MODULE)),ADMIN,input).andExpect(status().isForbidden());
        req(post(path(B,"exams")),PEER,input).andExpect(status().isConflict());
        req(get(path(B,MODULE)).queryParam("unknown","1"),PEER,null).andExpect(status().isBadRequest());
        req(post(path(B,MODULE)+"?unknown=1"),PEER,input).andExpect(status().isBadRequest());
        req(post(path(B,MODULE)).param("unknown","1"),PEER,input).andExpect(status().isBadRequest());
        req(post(path(B,MODULE)),PEER,input.replace("\"enabled\":false","\"enabled\":true")).andExpect(status().isConflict());
        req(post(path(B,MODULE)),PEER,input.replace("\"beforeRevision\":0","\"beforeRevision\":1")).andExpect(status().isConflict());
        req(post(path(B,MODULE)),PEER,input.replace("\"beforeRevision\":0","\"beforeRevision\":0.0")).andExpect(status().isBadRequest());
        req(post(path(B,MODULE)),PEER,input.replace("\"beforeEnabled\":true","\"beforeEnabled\":\"true\"")).andExpect(status().isBadRequest());
        req(post(path(B,MODULE)),PEER,input.substring(0,input.length()-1)+",\"enabled\":false}").andExpect(status().isBadRequest());
        req(get(receiptPath(B,MODULE,first)),PEER,null).andExpect(status().isNotFound());
        unchanged(B);
    }
    @Test void actualAdvisoryLockWaitAndConcurrentSameReviewCommitOnlyOneToggle()throws Exception{
        String input=input(review(RACE,MODULE,ADMIN));
        try(var blocker=owner();var pool=Executors.newFixedThreadPool(2)){
            blocker.setAutoCommit(false);execute(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:school-module:"+RACE+":"+MODULE);
            var one=pool.submit(()->req(post(path(RACE,MODULE)),ADMIN,input).andReturn().getResponse().getStatus());
            var two=pool.submit(()->req(post(path(RACE,MODULE)),ADMIN,input).andReturn().getResponse().getStatus());
            try{await(blocker,"module_lock");}finally{blocker.rollback();}
            assertThat(List.of(one.get(15,TimeUnit.SECONDS),two.get(15,TimeUnit.SECONDS))).containsExactlyInAnyOrder(201,200);
        }
        assertSetting(RACE,false,1);assertThat(audits(RACE)).isEqualTo(1);
    }
    @Test void actualAuditWaitAndManagerLossRollsBackReviewedAndLegacy()throws Exception{
        for(UUID school:List.of(AUDIT,LEGACY)){
            final String request=school.equals(AUDIT)?input(review(school,MODULE,ADMIN)):"{\"enabled\":false,\"expectedRevision\":0}";
            try(var blocker=owner();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);execute(blocker,"lock table audit_event in access exclusive mode");
                var pending=pool.submit(()->req(school.equals(AUDIT)?post(path(school,MODULE)):put(legacy(school,MODULE)),ADMIN,request).andReturn().getResponse().getStatus());
                try{
                    // The reviewed operation reads the exact marker before it
                    // writes; that initial read can also block at a table lock.
                    // For legacy proof and the reviewed late wait below, verify
                    // the exact phase that actually blocks.
                    await(blocker,school.equals(AUDIT)?"select action from audit_event":"insert into audit_event");
                    try(var other=owner()){execute(other,"delete from role_permission where school_id=? and role_id=? and permission='schools.modules.manage'",school,ROLE);}
                }finally{blocker.rollback();}
                assertThat(pending.get(15,TimeUnit.SECONDS)).isEqualTo(403);
            }
            unchanged(school);
        }
    }
    @Test void partialMarkerCannotPretendAChangeAndLateAuditWaitRollsBackActualSettingWrite()throws Exception{
        var review=review(PARTIAL,MODULE,ADMIN);var parsed=parsed(review);
        UUID marker=SchoolModuleService.moduleMarker(ADMIN,PARTIAL,MODULE,parsed);
        try(var db=owner()){addMarker(db,PARTIAL,marker);}
        req(post(path(PARTIAL,MODULE)),ADMIN,input(review)).andExpect(status().isConflict());
        req(get(receiptPath(PARTIAL,MODULE,review)),ADMIN,null).andExpect(status().isConflict());
        try(var db=owner()){assertThat(count(db,"select count(*) from school_module_setting where school_id=?",PARTIAL)).isZero();}
        var late=review(LATE,MODULE,ADMIN);var lateInput=parsed(late);
        UUID lateMarker=SchoolModuleService.moduleMarker(ADMIN,LATE,MODULE,lateInput);
        try(var blocker=owner();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);addMarker(blocker,LATE,lateMarker);
            String wire=input(late);var waiting=pool.submit(()->req(post(path(LATE,MODULE)),ADMIN,wire).andReturn().getResponse().getStatus());
            try{
                await(blocker,"insert into audit_event");
                // Actual setting write precedes this deterministic marker
                // wait. Revoke current authority and roll back blocker so
                // marker insertion succeeds then final proof denies commit.
                try(var other=owner()){execute(other,"delete from role_permission where school_id=? and role_id=? and permission='schools.modules.manage'",LATE,ROLE);}
            }finally{blocker.rollback();}
            assertThat(waiting.get(15,TimeUnit.SECONDS)).isEqualTo(403);
        }
        unchanged(LATE);
    }

    private static String legacy(UUID school,String module){return "/api/v1/schools/"+school+"/modules/"+module;}
    private static String path(UUID school,String module){return legacy(school,module)+"/reviewed-change";}
    private static String receiptPath(UUID school,String module,JsonNode r){return path(school,module)+"/receipt/"+r.path("operationId").asText()+"/"+
        r.path("beforeRevision").asLong()+"/"+r.path("beforeEnabled").asBoolean()+"/"+r.path("targetEnabled").asBoolean();}
    private ResultActions req(MockHttpServletRequestBuilder request,String actor,String body)throws Exception{
        if(body!=null)request.contentType(MediaType.APPLICATION_JSON).content(body);
        return mvc.perform(request.with(jwt().jwt(j->j.subject(actor))));
    }
    private JsonNode body(ResultActions r)throws Exception{return json.readTree(r.andReturn().getResponse().getContentAsString());}
    private JsonNode review(UUID school,String module,String actor)throws Exception{return body(req(get(path(school,module)),actor,null).andExpect(status().isOk())
        .andExpect(header().string("Cache-Control","no-store")));}
    private String input(JsonNode r)throws Exception{return json.writeValueAsString(json.createObjectNode().put("operationId",r.path("operationId").asText())
        .put("beforeEnabled",r.path("beforeEnabled").asBoolean()).put("beforeRevision",r.path("beforeRevision").asLong()).put("enabled",r.path("targetEnabled").asBoolean()));}
    private static ReviewedModuleInput parsed(JsonNode r){return new ReviewedModuleInput(UUID.fromString(r.path("operationId").asText()),r.path("beforeEnabled").asBoolean(),
        r.path("beforeRevision").asLong(),r.path("targetEnabled").asBoolean());}
    private static void addMarker(Connection db,UUID school,UUID marker)throws Exception{execute(db,"insert into audit_event(id,school_id,actor_subject,action,resource_id) values (?,?,?,'school.module.attendance.disabled',?)",marker,school,ADMIN,school);}
    private static void unchanged(UUID school)throws Exception{
        try(var db=owner()){assertThat(count(db,"select count(*) from school_module_setting where school_id=?",school)).isZero();}
        assertThat(audits(school)).isZero();
    }
    private static void assertSetting(UUID school,boolean enabled,long revision)throws Exception{
        try(var db=owner()){assertThat(count(db,"select count(*) from school_module_setting where school_id=? and module_key=? and enabled=? and revision=?",school,MODULE,enabled,revision)).isEqualTo(1);}
    }
    private static long audits(UUID school)throws Exception{try(var db=owner()){return count(db,"select count(*) from audit_event where school_id=? and action like 'school.module.%'",school);}}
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
    private static UUID id(int n){return UUID.fromString("a132f09c-8f27-4018-8000-%012d".formatted(n));}
}
