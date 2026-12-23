package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.time.LocalDate;
import java.util.List;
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
import org.springframework.http.MediaType;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest(properties={"eduverse.withdrawal.fees-guard-enabled=false","eduverse.withdrawal.cross-domain-gates-approved=false"})
@AutoConfigureMockMvc(print=MockMvcPrint.NONE,printOnlyOnFailure=false)
@Import(StaffFeeInvoicePairLookupTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class StaffFeeInvoicePairLookupTest {
    static final UUID YEAR=id(1),CLASS=id(2),OTHER_CLASS=id(3),STUDENT=id(4),OTHER_STUDENT=id(5),
        DRAFT_PLAN=id(6),ISSUED_PLAN=id(7),NEW_PLAN=id(8),CLOSED_PLAN=id(9),YEAR_PLAN=id(10),UNKNOWN=id(11);
    static final String ACTOR="synthetic-fee-pair-writer",PEER="synthetic-fee-pair-peer",
        READ_ONLY="synthetic-fee-pair-reader",ISSUE_ONLY="synthetic-fee-pair-issue",
        HEADER="X-Eduverse-Fee-Invoice-Pair-Scope";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic invoice pair identities");};}}
    record Fixture(UUID school,UUID role,String actor){
        String path(UUID plan,UUID student){return "/api/v1/schools/"+school+"/fee-plans/"+plan+"/draft-invoices/"+student;}
        String issue(UUID invoice){return "/api/v1/schools/"+school+"/fee-invoices/"+invoice+"/issue";}
        String key(UUID plan,UUID student){return "eduverse:fee-invoice:"+school+":"+plan+":"+student;}
    }

    @Test void exactRecordedLocatorAndMarkedAbsenceHaveDistinctCurrentScopeAndNoWrites()throws Exception{
        var f=fixture(ACTOR);var peer=fixture(PEER);
        UUID originalDraft=draft(f,DRAFT_PLAN),originalIssued=draft(f,ISSUED_PLAN);
        mvc.perform(put(f.issue(originalIssued)).with(auth(ACTOR)).contentType(MediaType.APPLICATION_JSON)
            .content("{\"expectedRevision\":0}")).andExpect(status().isOk());
        UUID peerId=draft(peer,DRAFT_PLAN);
        assertThat(peerId).isNotEqualTo(originalDraft);
        // Prior pair lookup remains exact after the plan is closed, preserving
        // the existing native historical prior-first draft replay semantics.
        try(var c=db()){
            exec(c,"update fee_plan set published=false,revision=revision+1 where school_id=? and id in (?,?)",f.school(),DRAFT_PLAN,ISSUED_PLAN);
        }
        var before=stored(f);var peerBefore=stored(peer);
        locator(f,DRAFT_PLAN,STUDENT,originalDraft);
        locator(f,ISSUED_PLAN,STUDENT,originalIssued);
        locator(peer,DRAFT_PLAN,STUDENT,peerId);
        for(UUID plan:List.of(NEW_PLAN,YEAR_PLAN))
            read(f,plan,STUDENT,ACTOR).andExpect(status().isNotFound()).andExpect(header().string(HEADER,"current-v1"))
                .andExpect(header().string("Cache-Control","no-store")).andExpect(content().string(""));
        read(f,YEAR_PLAN,OTHER_STUDENT,ACTOR).andExpect(status().isNotFound()).andExpect(header().string(HEADER,"current-v1")).andExpect(content().string(""));
        for(var pair:List.of(List.of(CLOSED_PLAN,STUDENT),List.of(NEW_PLAN,OTHER_STUDENT),List.of(UNKNOWN,STUDENT),List.of(NEW_PLAN,UNKNOWN)))
            read(f,pair.get(0),pair.get(1),ACTOR).andExpect(status().isNotFound()).andExpect(header().doesNotExist(HEADER));
        for(String actor:List.of(READ_ONLY,ISSUE_ONLY))
            read(f,DRAFT_PLAN,STUDENT,actor).andExpect(status().isForbidden()).andExpect(header().doesNotExist(HEADER));
        read(peer,DRAFT_PLAN,STUDENT,ACTOR).andExpect(status().isForbidden()).andExpect(header().doesNotExist(HEADER));
        mvc.perform(get(f.path(DRAFT_PLAN,STUDENT))).andExpect(status().isUnauthorized()).andExpect(header().doesNotExist(HEADER));
        mvc.perform(get(f.path(DRAFT_PLAN,STUDENT)).queryParam("unexpected","1").with(auth(ACTOR)))
            .andExpect(status().isBadRequest()).andExpect(header().doesNotExist(HEADER));
        assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    @Test void exactLookupWaitsForNativeDraftCommitWithoutCreatingOrReplayingAWrite()throws Exception{
        var f=fixture(ACTOR);var peer=fixture(PEER);var peerBefore=stored(peer);
        try(var blocker=db();var observer=db();var pool=Executors.newFixedThreadPool(2)){
            blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
            exec(blocker,"lock table audit_event in access exclusive mode");
            var writer=pool.submit(()->draft(f,NEW_PLAN));
            java.util.concurrent.Future<org.springframework.mock.web.MockHttpServletResponse> reader=null;
            try{
                long writerPid=awaitBlocked(observer,pid,"%insert into audit_event%");
                reader=pool.submit(()->read(f,NEW_PLAN,STUDENT,ACTOR).andReturn().getResponse());
                awaitBlocked(observer,writerPid,"%pg_advisory_xact_lock_shared%");
            }finally{blocker.rollback();}
            UUID written=writer.get(30,TimeUnit.SECONDS);
            assertThat(reader).isNotNull();
            var response=reader.get(30,TimeUnit.SECONDS);
            assertThat(response.getStatus()).isEqualTo(200);assertThat(response.getHeader(HEADER)).isEqualTo("current-v1");
            assertThat(json.readTree(response.getContentAsString()).path("invoiceId").asText()).isEqualTo(written.toString());
            locator(f,NEW_PLAN,STUDENT,written);
            try(var c=db()){
                assertThat(count(c,"select count(*) from fee_invoice where school_id=?",f.school())).isEqualTo(1);
                assertThat(count(c,"select count(*) from fee_invoice_line where school_id=?",f.school())).isEqualTo(2);
                assertThat(count(c,"select count(*) from audit_event where school_id=? and action='fees.invoice.drafted'",f.school())).isEqualTo(1);
            }
        }
        assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    enum Wait {PAIR,INVOICE,PLACEMENT}
    @Test void currentAuthorityLossAfterActualPairOrRelationWaitNeverReturnsLocatorOrAbsenceMarker()throws Exception{
        for(Wait wait:Wait.values()){
            var f=fixture(ACTOR);
            UUID plan=wait==Wait.INVOICE?DRAFT_PLAN:NEW_PLAN;
            if(wait==Wait.INVOICE)draft(f,plan);
            var before=stored(f);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                switch(wait){
                    case PAIR -> exec(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))",f.key(plan,STUDENT));
                    case INVOICE -> exec(blocker,"lock table fee_invoice in access exclusive mode");
                    case PLACEMENT -> exec(blocker,"lock table student_placement in access exclusive mode");
                }
                var task=pool.submit(()->read(f,plan,STUDENT,ACTOR).andReturn().getResponse());
                try{
                    awaitBlocked(observer,pid,switch(wait){
                        case PAIR -> "%pg_advisory_xact_lock_shared%";
                        case INVOICE -> "%from fee_invoice%";
                        case PLACEMENT -> "%join student_placement%";
                    });
                    try(var c=db()){
                        switch(wait){
                            case PAIR -> exec(c,"delete from role_permission where school_id=? and role_id=? and permission='fees.issue'",f.school(),f.role());
                            case INVOICE -> exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),ACTOR);
                            case PLACEMENT -> exec(c,"update school set active=false where id=?",f.school());
                        }
                    }
                }finally{blocker.rollback();}
                var response=task.get(30,TimeUnit.SECONDS);
                assertThat(response.getStatus()).isEqualTo(403);assertThat(response.getHeader(HEADER)).isNull();
                assertThat(response.getHeader("Cache-Control")).contains("no-store");
                String raw=response.getContentAsString();
                if(!raw.isBlank()){
                    var denied=json.readTree(raw);
                    assertThat(denied.isObject()).isTrue();
                    if(denied.has("instance")){
                        assertThat(denied.path("instance").asText()).isEqualTo(f.path(plan,STUDENT));
                        ((com.fasterxml.jackson.databind.node.ObjectNode)denied).remove("instance");
                    }
                    assertThat(denied.toString()).doesNotContain("invoiceId","studentId","planId","reference","totalMinor",STUDENT.toString(),plan.toString());
                }
            }
            assertThat(stored(f)).isEqualTo(before);
        }
    }

    private void locator(Fixture f,UUID plan,UUID student,UUID invoice)throws Exception{
        var value=read(f,plan,student,f.actor()).andExpect(status().isOk()).andExpect(header().string(HEADER,"current-v1"))
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.schoolId").value(f.school().toString())).andExpect(jsonPath("$.planId").value(plan.toString()))
            .andExpect(jsonPath("$.studentId").value(student.toString())).andExpect(jsonPath("$.invoiceId").value(invoice.toString()))
            .andReturn().getResponse().getContentAsString();
        assertThat(json.readTree(value).size()).isEqualTo(4);
        assertThat(value).doesNotContain("FEE-","reference","amount","state","revision","line");
    }
    private ResultActions read(Fixture f,UUID plan,UUID student,String actor)throws Exception{
        return mvc.perform(get(f.path(plan,student)).with(auth(actor)));
    }
    private UUID draft(Fixture f,UUID plan)throws Exception{
        var raw=mvc.perform(put(f.path(plan,STUDENT)).with(auth(f.actor())).contentType(MediaType.APPLICATION_JSON)
            .content("{\"expectedPlanRevision\":1}")).andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        return UUID.fromString(json.readTree(raw).path("invoice").path("id").asText());
    }
    private static org.springframework.test.web.servlet.request.RequestPostProcessor auth(String actor){return jwt().jwt(j->j.subject(actor));}
    private static long awaitBlocked(Connection observer,long blocker,String query)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(true){
            long pid=count(observer,"select coalesce(min(pid),0) from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and query ilike ?",blocker,query);
            if(pid!=0)return pid;
            if(System.nanoTime()>=deadline)throw new AssertionError("No expected invoice pair wait: "+query);
            Thread.sleep(50);exec(observer,"select pg_stat_clear_snapshot()");
        }
    }
    private static Fixture fixture(String actor)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID();
        var start=LocalDate.of(2028,1,1);
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic invoice pair','#164E63','UTC','en-IN',false)",school,"synth-invoice-pair-"+school);
            exec(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',?,?)",school,YEAR,start,start.plusDays(300));
            exec(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class A','A'),(?,?,?,'Synthetic class B','B')",school,YEAR,CLASS,school,YEAR,OTHER_CLASS);
            exec(c,"insert into student(school_id,id,student_number,display_name) values (?,?,'SYNTH-PAIR-A','Synthetic fictional learner'),(?,?,'SYNTH-PAIR-B','Synthetic other learner')",school,STUDENT,school,OTHER_STUDENT);
            exec(c,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?),(?,?,?,?)",school,YEAR,STUDENT,CLASS,school,YEAR,OTHER_STUDENT,OTHER_CLASS);
            for(UUID plan:List.of(DRAFT_PLAN,ISSUED_PLAN,NEW_PLAN,CLOSED_PLAN,YEAR_PLAN)){
                exec(c,"insert into fee_plan(school_id,id,year_id,class_id,label,currency,published,revision) values (?,?,?,?,?,'INR',?,1)",
                    school,plan,YEAR,plan.equals(YEAR_PLAN)?null:CLASS,"Synthetic plan "+plan.toString().substring(30),!plan.equals(CLOSED_PLAN));
                exec(c,"insert into fee_plan_line(school_id,plan_id,position,label,amount_minor,due_on) values (?,?,1,'Synthetic installment A',100,?),(?,?,2,'Synthetic installment B',250,?)",school,plan,start.plusDays(10),school,plan,start.plusDays(20));
            }
            grant(c,school,actor,role,List.of("fees.read","fees.issue"));
            grant(c,school,READ_ONLY,UUID.randomUUID(),List.of("fees.read"));
            grant(c,school,ISSUE_ONLY,UUID.randomUUID(),List.of("fees.issue"));
            c.commit();return new Fixture(school,role,actor);
        }
    }
    private static void grant(Connection c,UUID school,String actor,UUID role,List<String> permissions)throws Exception{
        exec(c,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
        exec(c,"insert into school_role(school_id,id,label) values (?,?,?)",school,role,actor);
        exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,actor,role);
        for(String permission:permissions)exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,permission);
    }
    private static List<String> stored(Fixture f)throws Exception{
        try(var c=db()){
            var out=new java.util.ArrayList<String>();
            for(String table:List.of("fee_invoice","fee_invoice_line","fee_plan","fee_plan_line","student_placement","fee_recorded_payment","fee_recorded_payment_reversal","audit_event")){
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
    private static UUID id(int n){return UUID.fromString("a1590000-0000-4000-8000-%012d".formatted(n));}
}
