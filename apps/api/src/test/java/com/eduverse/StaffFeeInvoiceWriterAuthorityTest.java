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
@Import(StaffFeeInvoiceWriterAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class StaffFeeInvoiceWriterAuthorityTest {
    static final UUID YEAR=id(1),CLASS=id(2),STUDENT=id(3),DRAFT_PLAN=id(4),ISSUED_PLAN=id(5),NEW_PLAN=id(6);
    static final String ACTOR="synthetic-fee-writer-authority",PEER="synthetic-fee-writer-peer";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic invoice writer identities");};}}
    record Fixture(UUID school,UUID role,String actor,UUID draftId,UUID issuedId){
        String draft(UUID plan){return "/api/v1/schools/"+school+"/fee-plans/"+plan+"/draft-invoices/"+STUDENT;}
        String issue(UUID invoice){return "/api/v1/schools/"+school+"/fee-invoices/"+invoice+"/issue";}
    }
    enum Loss {READ,ISSUE,MEMBER,SCHOOL}
    enum Wait {DRAFT_AUDIT,ISSUE_AUDIT,ISSUE_ROW,DRAFT_REPLAY,ISSUED_REPLAY}

    @Test void defaultOffNewDraftAndIssueRollBackBothRecordAndAuditAfterActualWait()throws Exception{
        var peer=fixture(PEER);var peerBefore=stored(peer);
        for(var wait:List.of(Wait.DRAFT_AUDIT,Wait.ISSUE_AUDIT,Wait.ISSUE_ROW)){
            for(var loss:List.of(Loss.READ,Loss.ISSUE,Loss.MEMBER,Loss.SCHOOL)){
                var f=fixture(ACTOR);var before=stored(f);
                blocked(f,wait,loss);
                assertThat(stored(f)).isEqualTo(before);
                assertThat(stored(peer)).isEqualTo(peerBefore);
                // Even when fees.read survives, an issuer-only role loss is
                // not allowed to return the private prior/new write receipt.
                restore(f,loss);
                if(wait==Wait.DRAFT_AUDIT){
                    var receipt=body(call(f.draft(NEW_PLAN),f.actor(),"expectedPlanRevision",1).andExpect(status().isOk()));
                    assertThat(receipt.path("invoice").path("state").asText()).isEqualTo("DRAFT");
                    assertThat(receipt.path("invoice").path("revision").asLong()).isZero();
                    assertThat(receipt.path("totalMinor").asLong()).isEqualTo(350);
                    assertThat(body(call(f.draft(NEW_PLAN),f.actor(),"expectedPlanRevision",999).andExpect(status().isOk()))).isEqualTo(receipt);
                    try(var c=db()){
                        assertThat(count(c,"select count(*) from fee_invoice where school_id=? and plan_id=?",f.school(),NEW_PLAN)).isEqualTo(1);
                        assertThat(count(c,"select count(*) from audit_event where school_id=? and action='fees.invoice.drafted'",f.school())).isEqualTo(3);
                    }
                }else{
                    var receipt=body(call(f.issue(f.draftId()),f.actor(),"expectedRevision",0).andExpect(status().isOk()));
                    assertThat(receipt.path("invoice").path("state").asText()).isEqualTo("ISSUED");
                    assertThat(receipt.path("invoice").path("revision").asLong()).isEqualTo(1);
                    assertThat(receipt.path("invoice").path("issuedAt").isNull()).isFalse();
                    assertThat(receipt.path("totalMinor").asLong()).isEqualTo(350);
                    call(f.issue(f.draftId()),f.actor(),"expectedRevision",0).andExpect(status().isConflict());
                    try(var c=db()){
                        assertThat(count(c,"select count(*) from audit_event where school_id=? and action='fees.invoice.issued'",f.school())).isEqualTo(2);
                    }
                }
            }
        }
        assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    @Test void exactHistoricalDraftAndIssuedReplayRequiresBothCurrentGrantsAfterLineWait()throws Exception{
        for(var wait:List.of(Wait.DRAFT_REPLAY,Wait.ISSUED_REPLAY)){
            var f=fixture(ACTOR);UUID plan=wait==Wait.DRAFT_REPLAY?DRAFT_PLAN:ISSUED_PLAN;
            var prior=body(call(f.draft(plan),ACTOR,"expectedPlanRevision",999).andExpect(status().isOk()));
            var before=stored(f);
            blocked(f,wait,Loss.ISSUE);
            assertThat(stored(f)).isEqualTo(before);
            // fees.read was never removed. The historical replay still
            // requires the exact original current joint writer authority.
            call(f.draft(plan),ACTOR,"expectedPlanRevision",999).andExpect(status().isForbidden());
            restore(f,Loss.ISSUE);
            assertThat(body(call(f.draft(plan),ACTOR,"expectedPlanRevision",999).andExpect(status().isOk()))).isEqualTo(prior);
            assertThat(stored(f)).isEqualTo(before);
        }
    }

    private void blocked(Fixture f,Wait wait,Loss loss)throws Exception{
        boolean draft=wait==Wait.DRAFT_AUDIT||wait==Wait.DRAFT_REPLAY||wait==Wait.ISSUED_REPLAY;
        String path=switch(wait){
            case DRAFT_AUDIT -> f.draft(NEW_PLAN);
            case ISSUE_AUDIT,ISSUE_ROW -> f.issue(f.draftId());
            case DRAFT_REPLAY -> f.draft(DRAFT_PLAN);
            case ISSUED_REPLAY -> f.draft(ISSUED_PLAN);
        };
        String field=draft?"expectedPlanRevision":"expectedRevision";
        long revision=switch(wait){case DRAFT_AUDIT -> 1;case DRAFT_REPLAY,ISSUED_REPLAY -> 999;default -> 0;};
        String query=switch(wait){
            case DRAFT_AUDIT,ISSUE_AUDIT -> "%insert into audit_event%";
            case ISSUE_ROW -> "%update fee_invoice set state%";
            case DRAFT_REPLAY,ISSUED_REPLAY -> "%from fee_invoice_line%";
        };
        try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
            switch(wait){
                case DRAFT_AUDIT,ISSUE_AUDIT -> exec(blocker,"lock table audit_event in access exclusive mode");
                case ISSUE_ROW -> assertThat(count(blocker,"select 1 from fee_invoice where school_id=? and id=? for update",f.school(),f.draftId())).isEqualTo(1);
                case DRAFT_REPLAY,ISSUED_REPLAY -> exec(blocker,"lock table fee_invoice_line in access exclusive mode");
            }
            var pending=pool.submit(()->call(path,f.actor(),field,revision).andReturn().getResponse());
            try{
                long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
                while(count(observer,"select count(*) from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and query ilike ?",pid,query)==0){
                    if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected invoice writer relation wait: "+wait);
                    Thread.sleep(50);exec(observer,"select pg_stat_clear_snapshot()");
                }
                try(var c=db()){
                    switch(loss){
                        case READ,ISSUE -> exec(c,"delete from role_permission where school_id=? and role_id=? and permission=?",f.school(),f.role(),permission(loss));
                        case MEMBER -> exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),f.actor());
                        case SCHOOL -> exec(c,"update school set active=false where id=?",f.school());
                    }
                }
            }finally{blocker.rollback();}
            var reply=pending.get(30,TimeUnit.SECONDS);
            assertThat(reply.getStatus()).isEqualTo(403);
            assertThat(reply.getHeader("Cache-Control")).contains("no-store");
            String raw=reply.getContentAsString();
            if(!raw.isBlank()){
                var denied=json.readTree(raw);
                assertThat(denied.isObject()).isTrue();
                if(denied.has("instance")){
                    assertThat(denied.path("instance").asText()).isEqualTo(path);
                    ((com.fasterxml.jackson.databind.node.ObjectNode)denied).remove("instance");
                }
                assertThat(denied.toString()).doesNotContain("FEE-","reference","invoice","studentId","totalMinor","Synthetic installment",
                    f.draftId().toString(),f.issuedId().toString(),STUDENT.toString());
            }
        }
    }

    private static String permission(Loss loss){return loss==Loss.READ?"fees.read":"fees.issue";}
    private static void restore(Fixture f,Loss loss)throws Exception{
        try(var c=db()){
            switch(loss){
                case READ,ISSUE -> exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",f.school(),f.role(),permission(loss));
                case MEMBER -> exec(c,"update school_membership set active=true where school_id=? and subject=?",f.school(),f.actor());
                case SCHOOL -> exec(c,"update school set active=true where id=?",f.school());
            }
        }
    }
    private ResultActions call(String path,String actor,String field,long revision)throws Exception{
        return mvc.perform(put(path).with(jwt().jwt(j->j.subject(actor))).contentType(MediaType.APPLICATION_JSON)
            .content("{\""+field+"\":"+revision+"}"));
    }
    private com.fasterxml.jackson.databind.JsonNode body(ResultActions result)throws Exception{
        return json.readTree(result.andReturn().getResponse().getContentAsString());
    }
    private Fixture fixture(String actor)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID();
        var start=LocalDate.of(2028,1,1);
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic invoice writer','#164E63','UTC','en-IN',false)",school,"synth-invoice-writer-"+school);
            exec(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',?,?)",school,YEAR,start,start.plusDays(300));
            exec(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A')",school,YEAR,CLASS);
            exec(c,"insert into student(school_id,id,student_number,display_name) values (?,?,'SYNTH-WRITER','Synthetic fictional learner')",school,STUDENT);
            exec(c,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,YEAR,STUDENT,CLASS);
            for(UUID plan:List.of(DRAFT_PLAN,ISSUED_PLAN,NEW_PLAN)){
                exec(c,"insert into fee_plan(school_id,id,year_id,class_id,label,currency,published,revision) values (?,?,?,?,?,'INR',true,1)",school,plan,YEAR,CLASS,"Synthetic plan "+plan.toString().substring(30));
                exec(c,"insert into fee_plan_line(school_id,plan_id,position,label,amount_minor,due_on) values (?,?,1,'Synthetic installment A',100,?),(?,?,2,'Synthetic installment B',250,?)",school,plan,start.plusDays(10),school,plan,start.plusDays(20));
            }
            exec(c,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,?)",school,role,actor);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,actor,role);
            for(String permission:List.of("fees.read","fees.issue"))exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,permission);
            c.commit();
        }
        var skeleton=new Fixture(school,role,actor,null,null);
        UUID draft=UUID.fromString(body(call(skeleton.draft(DRAFT_PLAN),actor,"expectedPlanRevision",1).andExpect(status().isOk())).path("invoice").path("id").asText());
        UUID issued=UUID.fromString(body(call(skeleton.draft(ISSUED_PLAN),actor,"expectedPlanRevision",1).andExpect(status().isOk())).path("invoice").path("id").asText());
        call(skeleton.issue(issued),actor,"expectedRevision",0).andExpect(status().isOk());
        return new Fixture(school,role,actor,draft,issued);
    }
    private static List<String> stored(Fixture f)throws Exception{
        try(var c=db()){
            var out=new java.util.ArrayList<String>();
            for(String table:List.of("fee_invoice","fee_invoice_line","fee_plan","fee_plan_line","fee_recorded_payment","fee_recorded_payment_reversal","audit_event")){
                try(var p=c.prepareStatement("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                    p.setObject(1,f.school());try(var r=p.executeQuery()){r.next();out.add(r.getString(1));}
                }
            }
            return List.copyOf(out);
        }
    }
    private static Connection db()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static void exec(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static long count(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var r=p.executeQuery()){r.next();return r.getLong(1);}}
    }
    private static UUID id(int n){return UUID.fromString("a1580000-0000-4000-8000-%012d".formatted(n));}
}
