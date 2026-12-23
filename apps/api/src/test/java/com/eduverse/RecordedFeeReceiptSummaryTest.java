package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.math.BigInteger;
import java.sql.Connection;
import java.sql.DriverManager;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.HashSet;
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
@Import(RecordedFeeReceiptSummaryTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class RecordedFeeReceiptSummaryTest {
    private static final UUID YEAR=id(1),STUDENT=id(2),FIRST=id(3),SECOND=id(4),OTHER_CURRENCY=id(5),DRAFT=id(6),P1=id(11),P2=id(12),P3=id(13),P4=id(14),P5=id(15);
    private static final String READER="synthetic-fee-summary-reader",PEER="synthetic-fee-summary-peer",WRITER="synthetic-fee-summary-write-only";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic receipt summary identities");};}}
    record Fixture(UUID school,UUID role,LocalDate today,String actor){
        String path(){return "/api/v1/schools/"+school+"/fee-recorded-receipt-summary";}
        LocalDate day(){return today.minusDays(5);}
    }

    @Test void completePastReceiptCohortsAcrossIssuedInvoicesPreserveCurrentCorrectionAndCurrencyBoundary()throws Exception{
        var f=fixture(READER,"fees.read");var peer=fixture(PEER,"fees.read");
        seedReceipt(f,FIRST,P1,100,f.day());seedReceipt(f,SECOND,P2,200,f.day());seedReceipt(f,FIRST,P3,50,f.day().plusDays(2));
        seedReceipt(f,OTHER_CURRENCY,P4,733,f.day());seedReceipt(f,DRAFT,P5,900,f.day());
        seedReceipt(peer,FIRST,P1,999,f.day());
        try(var c=db()){
            exec(c,"insert into fee_recorded_payment_reversal(school_id,payment_id,invoice_id,reason,reversed_at) values(?,?,?,'Synthetic correction today',clock_timestamp())",f.school(),P1,FIRST);
        }
        var before=snapshot(f);var peerBefore=snapshot(peer);
        var result=read(f,f.day(),f.day().plusDays(2),"INR",READER).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.schoolId").value(f.school().toString()))
            .andExpect(jsonPath("$.currency").value("INR")).andExpect(jsonPath("$.currencyMinorDigits").value(2))
            .andExpect(jsonPath("$.timezone").value("UTC")).andExpect(jsonPath("$.from").value(f.day().toString()))
            .andExpect(jsonPath("$.to").value(f.day().plusDays(2).toString()))
            .andExpect(jsonPath("$.days.length()").value(2)).andExpect(jsonPath("$.days[0].receivedOn").value(f.day().toString()))
            .andExpect(jsonPath("$.days[0].grossCount").value(2)).andExpect(jsonPath("$.days[0].grossMinor").value("300"))
            .andExpect(jsonPath("$.days[0].currentlyReversedCount").value(1)).andExpect(jsonPath("$.days[0].currentlyReversedMinor").value("100"))
            .andExpect(jsonPath("$.days[0].currentlyActiveCount").value(1)).andExpect(jsonPath("$.days[0].currentlyActiveMinor").value("200"))
            .andExpect(jsonPath("$.days[1].receivedOn").value(f.day().plusDays(2).toString()))
            .andExpect(jsonPath("$.days[1].grossMinor").value("50")).andReturn().getResponse().getContentAsString();
        var body=json.readTree(result);var keys=new HashSet<String>();body.fieldNames().forEachRemaining(keys::add);
        assertThat(keys).containsExactlyInAnyOrder("schoolId","currency","currencyMinorDigits","from","to","schoolToday","timezone","days");
        keys.clear();body.path("days").get(0).fieldNames().forEachRemaining(keys::add);
        assertThat(keys).containsExactlyInAnyOrder("receivedOn","grossCount","grossMinor","currentlyReversedCount","currentlyReversedMinor","currentlyActiveCount","currentlyActiveMinor");
        assertThat(result).doesNotContain(P1.toString(),FIRST.toString(),STUDENT.toString(),"Synthetic correction","receiptReference","actorSubject","remaining","settlement");
        read(f,f.day(),f.day(),"KWD",READER).andExpect(status().isOk()).andExpect(jsonPath("$.currencyMinorDigits").value(3))
            .andExpect(jsonPath("$.days[0].grossMinor").value("733"));
        read(f,f.day().plusDays(1),f.day().plusDays(1),"INR",READER).andExpect(status().isOk()).andExpect(jsonPath("$.days.length()").value(0));
        read(f,f.day(),f.day(),"JPY",READER).andExpect(status().isOk()).andExpect(jsonPath("$.days.length()").value(0));
        read(peer,f.day(),f.day(),"INR",PEER).andExpect(status().isOk()).andExpect(jsonPath("$.days[0].grossMinor").value("999"));
        read(peer,f.day(),f.day(),"INR",READER).andExpect(status().isForbidden());
        assertThat(snapshot(f)).isEqualTo(before);assertThat(snapshot(peer)).isEqualTo(peerBefore);
    }

    @Test void strictRangeCurrencyAndCurrentReadPermissionNoOtherGrantFallback()throws Exception{
        var f=fixture(READER,"fees.read");var writeOnly=fixture(WRITER,"fees.payments.record");var before=snapshot(f);
        read(writeOnly,writeOnly.day(),writeOnly.day(),"INR",WRITER).andExpect(status().isForbidden());
        read(f,f.today().minusDays(31),f.today().minusDays(1),"INR",READER).andExpect(status().isOk());
        read(f,f.today().minusDays(32),f.today().minusDays(1),"INR",READER).andExpect(status().isBadRequest());
        read(f,f.day(),f.today(),"INR",READER).andExpect(status().isBadRequest());
        read(f,f.day().plusDays(1),f.day(),"INR",READER).andExpect(status().isBadRequest());
        for(String c:List.of("inr","ZZZ","XXX","INR ","USD,INR"))read(f,f.day(),f.day(),c,READER).andExpect(status().isBadRequest());
        mvc.perform(get(f.path()).queryParam("from",f.day().toString()).queryParam("to",f.day().toString()).queryParam("currency","INR"))
            .andExpect(status().isUnauthorized());
        mvc.perform(get(f.path()).queryParam("from",f.day().toString()).queryParam("to",f.day().toString())
            .queryParam("currency","INR","INR").with(jwt().jwt(j->j.subject(READER)))).andExpect(status().isBadRequest());
        mvc.perform(get(f.path()).queryParam("from","2026-02-30").queryParam("to",f.day().toString())
            .queryParam("currency","INR").with(jwt().jwt(j->j.subject(READER)))).andExpect(status().isBadRequest());
        mvc.perform(get(f.path()).queryParam("from",f.day().toString()).queryParam("to",f.day().toString())
            .queryParam("currency","INR").queryParam("other","1").with(jwt().jwt(j->j.subject(READER)))).andExpect(status().isBadRequest());
        assertThat(snapshot(f)).isEqualTo(before);
    }

    @Test void capCompleteOrConflictAndExactNumericSumBeyondSignedLong()throws Exception{
        var f=fixture(READER,"fees.read");long amount=9007199254740991L;
        try(var c=db()){
            exec(c,"""
                insert into fee_recorded_payment(school_id,invoice_id,id,operation_id,receipt_reference,method,received_on,amount_minor)
                select ?,?,md5('summary-large-payment-'||n)::uuid,md5('summary-large-operation-'||n)::uuid,'SYN-LARGE-'||n,
                    'OTHER',?,? from generate_series(1,10000) n
                """,f.school(),FIRST,f.day(),amount);
            exec(c,"""
                insert into fee_recorded_payment_reversal(school_id,payment_id,invoice_id,reason)
                select school_id,id,invoice_id,'Synthetic large correction' from fee_recorded_payment where school_id=? and invoice_id=?
                """,f.school(),FIRST);
        }
        var total=BigInteger.valueOf(amount).multiply(BigInteger.valueOf(10000));
        assertThat(total).isGreaterThan(BigInteger.valueOf(Long.MAX_VALUE));
        var before=snapshot(f);
        read(f,f.day(),f.day(),"INR",READER).andExpect(status().isOk()).andExpect(jsonPath("$.days[0].grossCount").value(10000))
            .andExpect(jsonPath("$.days[0].grossMinor").value(total.toString())).andExpect(jsonPath("$.days[0].currentlyReversedMinor").value(total.toString()))
            .andExpect(jsonPath("$.days[0].currentlyActiveMinor").value("0"));
        assertThat(snapshot(f)).isEqualTo(before);
        seedReceipt(f,SECOND,P1,1,f.day());var after=snapshot(f);
        var denied=read(f,f.day(),f.day(),"INR",READER).andExpect(status().isConflict())
            .andExpect(header().string("Cache-Control","no-store")).andReturn().getResponse().getContentAsString();
        assertThat(denied).doesNotContain("grossMinor","days",total.toString());assertThat(snapshot(f)).isEqualTo(after);
    }

    @Test void actualReceiptTableWaitRechecksGrantAndMemberBeforeDisclosure()throws Exception{
        for(boolean memberLoss:List.of(false,true)){
            var f=fixture(READER,"fees.read");seedReceipt(f,FIRST,P1,123,f.day());var before=snapshot(f);
            try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                exec(blocker,"lock table fee_recorded_payment in access exclusive mode");
                var pending=pool.submit(()->read(f,f.day(),f.day(),"INR",READER).andReturn().getResponse());
                try{
                    long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(12);
                    while(count(blocker,"""
                        select count(*) from pg_stat_activity a join pg_locks l on l.pid=a.pid and l.database=a.datid
                        where l.locktype='relation' and l.relation='fee_recorded_payment'::regclass and l.mode='AccessShareLock'
                            and not l.granted and a.usename='edu_app' and a.wait_event_type='Lock'
                            and ?=any(pg_blocking_pids(a.pid))
                        """,pid)==0){
                        if(System.nanoTime()>=deadline)throw new AssertionError("Expected exact receipt summary read wait");
                        Thread.sleep(20);exec(blocker,"select pg_stat_clear_snapshot()");
                    }
                    try(var owner=db()){
                        if(memberLoss)exec(owner,"update school_membership set active=false where school_id=? and subject=?",f.school(),READER);
                        else exec(owner,"delete from role_permission where school_id=? and role_id=? and permission='fees.read'",f.school(),f.role());
                    }
                }finally{blocker.rollback();}
                var result=pending.get(30,TimeUnit.SECONDS);
                assertThat(result.getStatus()).isEqualTo(403);assertThat(result.getHeader("Cache-Control")).isEqualTo("no-store");
                assertThat(result.getContentAsString()).doesNotContain("grossMinor","days",P1.toString(),FIRST.toString());
            }
            assertThat(snapshot(f)).isEqualTo(before);
        }
    }

    private ResultActions read(Fixture f,LocalDate from,LocalDate to,String currency,String actor)throws Exception{
        return mvc.perform(get(f.path()).queryParam("from",from.toString()).queryParam("to",to.toString()).queryParam("currency",currency)
            .with(jwt().jwt(j->j.subject(actor))));
    }
    private static Fixture fixture(String actor,String permission)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);LocalDate today;
            try(var p=c.prepareStatement("select (clock_timestamp() at time zone 'UTC')::date");var r=p.executeQuery()){
                r.next();today=r.getObject(1,LocalDate.class);
            }
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic fee summary','#164E63','UTC','en-IN',false)",school,"synth-fee-report-"+school);
            exec(c,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic fee reader')",school,role);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,actor,role);
            exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,permission);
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
            c.commit();return new Fixture(school,role,today,actor);
        }
    }
    private static void seedReceipt(Fixture f,UUID invoice,UUID payment,long amount,LocalDate day)throws Exception{
        try(var c=db()){
            exec(c,"""
                insert into fee_recorded_payment(school_id,invoice_id,id,operation_id,receipt_reference,method,received_on,amount_minor)
                values (?,?,?,?,?,'CASH',?,?)
                """,f.school(),invoice,payment,UUID.randomUUID(),"SYN-"+payment.toString().replace("-",""),day,amount);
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
    private static UUID id(int n){return UUID.fromString("a1520000-0000-4000-8000-%012d".formatted(n));}
}
