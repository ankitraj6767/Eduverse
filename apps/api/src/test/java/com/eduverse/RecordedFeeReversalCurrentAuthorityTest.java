package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.time.LocalDate;
import java.util.ArrayList;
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
@Import(RecordedFeeReversalCurrentAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class RecordedFeeReversalCurrentAuthorityTest {
    private static final UUID YEAR=id(1),STUDENT=id(2),FIRST=id(3),SECOND=id(4),OTHER_CURRENCY=id(5),DRAFT=id(6),P1=id(11),P2=id(12),P3=id(13),P4=id(14),P5=id(15);
    private static final String WRITER="synthetic-fee-reversal-writer",PEER="synthetic-fee-reversal-peer",SECOND_ACTOR="synthetic-fee-reversal-second";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic reversal identities");};}}
    record Fixture(UUID school,UUID role,LocalDate today,String actor){
        String path(UUID invoice){return "/api/v1/schools/"+school+"/fee-invoices/"+invoice+"/recorded-payments";}
        LocalDate day(){return today.minusDays(5);}
    }

    @Test void exactExistingReverseAndSameReasonReplayKeepOriginalReceiptAndOtherHistory()throws Exception{
        var f=fixture(WRITER,"fees.read","fees.payments.reverse");
        var peer=fixture(PEER,"fees.read","fees.payments.reverse");var peerBefore=snapshot(peer);
        var original=snapshot(f);
        var result=reverse(f,FIRST,P1,WRITER," Synthetic correction ").andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.id").value(P1.toString()))
            .andExpect(jsonPath("$.amountMinor").value(45)).andExpect(jsonPath("$.method").value("CASH"))
            .andExpect(jsonPath("$.receivedOn").value(f.day().toString())).andExpect(jsonPath("$.reversed").value(true))
            .andExpect(jsonPath("$.reversedAt").isString()).andReturn().getResponse();
        var after=snapshot(f);
        assertThat(after.subList(0,3)).isEqualTo(original.subList(0,3));
        reverse(f,FIRST,P1,SECOND_ACTOR,"Synthetic correction").andExpect(status().isOk()).andExpect(content().json(result.getContentAsString()));
        reverse(f,FIRST,P1,WRITER,"Different reason").andExpect(status().isConflict());
        reverse(f,SECOND,P1,WRITER,"Synthetic correction").andExpect(status().isNotFound());
        reverse(f,DRAFT,P1,WRITER,"Synthetic correction").andExpect(status().isNotFound());
        reverse(peer,FIRST,P1,WRITER,"Synthetic correction").andExpect(status().isForbidden());
        assertThat(snapshot(f)).isEqualTo(after);assertThat(snapshot(peer)).isEqualTo(peerBefore);
        try(var c=db()){
            assertThat(count(c,"select count(*) from fee_recorded_payment_reversal where school_id=? and invoice_id=? and payment_id=? and reason='Synthetic correction'",f.school(),FIRST,P1)).isOne();
            assertThat(count(c,"select count(*) from audit_event where school_id=? and resource_id=? and target_resource_id=? and action='fees.payment.offline-reversed'",f.school(),P1,FIRST)).isOne();
            assertThat(count(c,"select count(*) from fee_recorded_payment_reversal where school_id=?",f.school())).isOne();
        }
    }

    @Test void bothExistingGrantsRequiredEvenForExactKnownReceipt()throws Exception{
        for(var f:List.of(fixture(WRITER,"fees.read"),fixture(WRITER,"fees.payments.reverse"),fixture(WRITER,"fees.read","fees.payments.record"))){
            var before=snapshot(f);
            reverse(f,FIRST,P1,WRITER,"Synthetic correction").andExpect(status().isForbidden());
            assertThat(snapshot(f)).isEqualTo(before);
        }
    }

    @Test void actualInvoicePaymentReversalAndAuditWaitsRequireCurrentJointAuthorityAndRollback()throws Exception{
        for(String gate:List.of("invoice","payment","missing","replay","auditRead","auditReverse","auditMember","auditSchool")){
            var f=fixture(WRITER,"fees.read","fees.payments.reverse");
            var peer=fixture(PEER,"fees.read","fees.payments.reverse");var peerBefore=snapshot(peer);
            if(gate.equals("replay"))reverse(f,FIRST,P1,WRITER,"Synthetic correction").andExpect(status().isOk());
            var before=snapshot(f);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                String marker;
                switch(gate){
                    case "invoice" -> {marker="%for update of f%";exec(blocker,"select id from fee_invoice where school_id=? and id=? for update",f.school(),FIRST);}
                    case "payment","missing" -> {marker="%from fee_recorded_payment p%";exec(blocker,"lock table fee_recorded_payment in access exclusive mode");}
                    case "replay" -> {marker="%left join fee_recorded_payment_reversal%";exec(blocker,"lock table fee_recorded_payment_reversal in access exclusive mode");}
                    default -> {marker="%insert into audit_event%";exec(blocker,"lock table audit_event in access exclusive mode");}
                }
                var pending=pool.submit(()->reverse(f,FIRST,gate.equals("missing")?P3:P1,WRITER,"Synthetic correction").andReturn().getResponse());
                try{
                    await(observer,pid,marker,pending);
                    try(var owner=db()){
                        switch(gate){
                            case "auditMember"->exec(owner,"update school_membership set active=false where school_id=? and subject=?",f.school(),WRITER);
                            case "auditSchool"->exec(owner,"update school set active=false where id=?",f.school());
                            default->exec(owner,"delete from role_permission where school_id=? and role_id=? and permission=?",f.school(),f.role(),gate.equals("auditRead")||gate.equals("invoice")?"fees.read":"fees.payments.reverse");
                        }
                    }
                }finally{blocker.rollback();}
                var denied=pending.get(30,TimeUnit.SECONDS);
                assertThat(denied.getStatus()).as(gate).isEqualTo(403);
                assertThat(denied.getHeader("Cache-Control")).contains("no-store");
                assertThat(denied.getContentAsString()).doesNotContain("RCPT-","receiptReference","amountMinor","Synthetic correction","reversedAt");
            }
            assertThat(snapshot(f)).isEqualTo(before);assertThat(snapshot(peer)).isEqualTo(peerBefore);
        }
    }

    private ResultActions reverse(Fixture f,UUID invoice,UUID payment,String actor,String reason)throws Exception{
        return mvc.perform(put(f.path(invoice)+"/"+payment+"/reverse").with(jwt().jwt(j->j.subject(actor))).contentType("application/json")
            .content(json.writeValueAsString(java.util.Map.of("reason",reason))));
    }

    private static void await(Connection observer,long blocker,String marker,java.util.concurrent.Future<?> pending)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(observer,"select count(*) from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and query ilike ?",blocker,marker)==0){
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected reversal wait: "+marker);
            Thread.sleep(50);exec(observer,"select pg_stat_clear_snapshot()");
        }
    }
    private static Fixture fixture(String actor,String...permissions)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);LocalDate today;
            try(var p=c.prepareStatement("select (clock_timestamp() at time zone 'UTC')::date");var r=p.executeQuery()){
                r.next();today=r.getObject(1,LocalDate.class);
            }
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic fee reversal','#164E63','UTC','en-IN',false)",school,"synth-fee-reverse-"+school);
            exec(c,"insert into school_membership(school_id,subject) values (?,?),(?,?)",school,actor,school,SECOND_ACTOR);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic fee reader')",school,role);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?),(?,?,?)",school,actor,role,school,SECOND_ACTOR,role);
            for(String permission:permissions)exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,permission);
            exec(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',?,?)",school,YEAR,today.minusDays(40),today.plusDays(40));
            exec(c,"insert into student(school_id,id,student_number,display_name) values (?,?,'SYN-FEE-REPORT','Synthetic learner')",school,STUDENT);
            int n=30;
            for(var invoice:List.of(FIRST,SECOND,OTHER_CURRENCY,DRAFT)){
                UUID plan=id(n++);String currency=invoice.equals(OTHER_CURRENCY)?"KWD":"INR";
                exec(c,"insert into fee_plan(school_id,id,year_id,label,currency,published,revision) values (?,?,?,?,?,true,1)",school,plan,YEAR,"Synthetic plan "+n,currency);
                String state=invoice.equals(DRAFT)?"DRAFT":"ISSUED";
                exec(c,"""
                    insert into fee_invoice(school_id,id,plan_id,student_id,reference,currency,state,issued_at,revision)
                    values (?,?,?,?,?,?,?,case when ?='ISSUED' then clock_timestamp()-interval '10 days' else null end,?)
                    """,school,invoice,plan,STUDENT,"SYN-"+invoice.toString().replace("-",""),currency,state,state,state.equals("ISSUED")?1:0);
                exec(c,"insert into fee_invoice_line(school_id,invoice_id,position,label,amount_minor,due_on) values (?,?,1,'Synthetic line',1000,?)",school,invoice,today.minusDays(10));
            }
            for(UUID invoice:List.of(FIRST,SECOND)){
                UUID payment=invoice.equals(FIRST)?P1:P2;
                exec(c,"insert into fee_recorded_payment(school_id,invoice_id,id,operation_id,receipt_reference,method,received_on,amount_minor) values (?,?,?,?,?,'CASH',?,45)",
                    school,invoice,payment,payment,"RCPT-"+payment.toString().replace("-","").toUpperCase(java.util.Locale.ROOT),today.minusDays(5));
            }
            c.commit();return new Fixture(school,role,today,actor);
        }
    }
    private static List<String> snapshot(Fixture f)throws Exception{
        try(var c=db()){
            var result=new ArrayList<String>();
            for(String table:List.of("fee_invoice","fee_invoice_line","fee_recorded_payment","fee_recorded_payment_reversal","audit_event")){
                try(var p=c.prepareStatement("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                    p.setObject(1,f.school());try(var r=p.executeQuery()){r.next();result.add(r.getString(1));}
                }
            }
            return List.copyOf(result);
        }
    }
    private static Connection db()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static void exec(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static long count(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var r=p.executeQuery()){r.next();return r.getLong(1);}}
    }
    private static UUID id(int n){return UUID.fromString("a2800000-0000-4000-8000-%012d".formatted(n));}
}
