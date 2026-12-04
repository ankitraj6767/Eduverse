package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.math.BigInteger;
import java.sql.DriverManager;
import java.time.LocalDate;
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
@Import(RecordedInvoiceIntegrityTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class RecordedInvoiceIntegrityTest {
    private static final UUID CEDAR=id(1),WILLOW=id(2),ODD=id(3),LARGE=id(4),ATOMIC=id(5),WAIT=id(6),FAMILY_WAIT=id(7),
        YEAR=id(10),PLAN=id(11),STUDENT=id(12),FIRST=id(20),DRAFT=id(21),EMPTY=id(22),GAP=id(23),
        OUTSIDE=id(24),UNSUPPORTED=id(25),OVER=id(26),ZERO_DIGITS=id(27),THREE_DIGITS=id(28);
    private static final String READER="integrity-synthetic-reader", WRITER="integrity-synthetic-writer",
        WRITE_ONLY="integrity-synthetic-write-only", OTHER="integrity-synthetic-other";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt { @Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic identities");};} }

    @BeforeAll
    void seed()throws Exception{
        for(var school:List.of(CEDAR,WILLOW,ODD,LARGE,ATOMIC,WAIT)){
            seedSchool(school);
            grant(school,READER,31,"fees.read");
            grant(school,WRITER,32,"fees.read","fees.payments.record","fees.payments.reverse");
            grant(school,WRITE_ONLY,33,"fees.payments.record","fees.payments.reverse");
            grant(school,OTHER,34,"students.read");
        }
        var date=today(CEDAR);
        invoice(CEDAR,FIRST,PLAN,"INR","ISSUED");
        line(CEDAR,FIRST,1,800,date);line(CEDAR,FIRST,2,200,date.plusDays(1));
        invoice(CEDAR,DRAFT,extraPlan(CEDAR,81),"INR","DRAFT");
        line(CEDAR,DRAFT,1,500,date);
        invoice(WILLOW,id(77),PLAN,"INR","ISSUED");
        line(WILLOW,id(77),1,999,today(WILLOW));

        var oddDay=today(ODD);
        invoice(ODD,EMPTY,PLAN,"INR","ISSUED");
        invoice(ODD,GAP,extraPlan(ODD,82),"INR","ISSUED");
        line(ODD,GAP,1,200,oddDay);line(ODD,GAP,3,100,oddDay);
        invoice(ODD,OUTSIDE,extraPlan(ODD,83),"INR","ISSUED");
        line(ODD,OUTSIDE,1,300,oddDay.minusDays(51));
        invoice(ODD,UNSUPPORTED,extraPlan(ODD,84,"ZZZ"),"ZZZ","ISSUED");
        line(ODD,UNSUPPORTED,1,300,oddDay);
        invoice(ODD,OVER,extraPlan(ODD,85),"INR","ISSUED");line(ODD,OVER,1,300,oddDay);
        try(var c=db();var s=c.createStatement()){
            s.execute(receipt(ODD,OVER,id(91),id(92),350,oddDay));
        }
        invoice(ODD,ZERO_DIGITS,extraPlan(ODD,86,"JPY"),"JPY","ISSUED");line(ODD,ZERO_DIGITS,1,500,oddDay);
        invoice(ODD,THREE_DIGITS,extraPlan(ODD,87,"KWD"),"KWD","ISSUED");line(ODD,THREE_DIGITS,1,740,oddDay);

        for(var school:List.of(LARGE,ATOMIC,WAIT)){
            invoice(school,FIRST,PLAN,"INR","ISSUED");line(school,FIRST,1,1000,today(school));
        }
        execute("""
            insert into fee_recorded_payment(school_id,invoice_id,id,operation_id,receipt_reference,method,received_on,amount_minor)
            select '%s','%s',md5('exact-amount-payment-'||n)::uuid,md5('exact-amount-op-'||n)::uuid,'SYN-EXTREME-'||n,
                'OTHER','%s',9007199254740991 from generate_series(1,1030) n
            """.formatted(LARGE,FIRST,today(LARGE)));
        execute("""
            insert into fee_recorded_payment_reversal(school_id,payment_id,invoice_id,reason)
            select school_id,id,invoice_id,'Synthetic aggregate only' from fee_recorded_payment where school_id='%s' and invoice_id='%s'
            """.formatted(LARGE,FIRST));
    }

    @Test
    void realInternalRecordingAndReversalReconcileAgainstExistingLedgerWithoutNewAudits()throws Exception{
        var date=today(CEDAR);
        var first=body(read(CEDAR,FIRST,READER).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store")));
        assertThat(fields(first)).containsExactlyInAnyOrder("currency","currencyMinorDigits","schoolToday","invoiceMinor",
            "scheduledThroughTodayMinor","grossRecordedMinor","reversedMinor","activeRecordedMinor","remainingMinor","status","discrepancies");
        assertThat(first.get("schoolToday").asText()).isEqualTo(date.toString());
        assertThat(first.get("currencyMinorDigits").asInt()).isEqualTo(2);
        assertThat(first.get("invoiceMinor").isTextual()).isTrue();
        assertThat(first.get("invoiceMinor").asText()).isEqualTo("1000");
        assertThat(first.get("scheduledThroughTodayMinor").asText()).isEqualTo("800");
        assertThat(first.get("status").asText()).isEqualTo("UNRECORDED");
        assertThat(audits(CEDAR)).isZero();

        var posted=body(record(CEDAR,FIRST,id(101),300,date).andExpect(status().isCreated()));
        read(CEDAR,FIRST,READER).andExpect(status().isOk()).andExpect(jsonPath("$.activeRecordedMinor").value("300"))
            .andExpect(jsonPath("$.remainingMinor").value("700")).andExpect(jsonPath("$.status").value("PARTIALLY_RECORDED"));
        record(CEDAR,FIRST,id(102),700,date).andExpect(status().isCreated());
        read(CEDAR,FIRST,READER).andExpect(status().isOk()).andExpect(jsonPath("$.grossRecordedMinor").value("1000"))
            .andExpect(jsonPath("$.activeRecordedMinor").value("1000")).andExpect(jsonPath("$.remainingMinor").value("0"))
            .andExpect(jsonPath("$.status").value("FULLY_RECORDED"));
        act(put(path(CEDAR,FIRST)+"/"+posted.get("id").asText()+"/reverse").contentType(MediaType.APPLICATION_JSON)
            .content("{\"reason\":\"Synthetic error correction\"}"),WRITER).andExpect(status().isOk());
        var result=body(read(CEDAR,FIRST,READER).andExpect(status().isOk())
            .andExpect(jsonPath("$.grossRecordedMinor").value("1000")).andExpect(jsonPath("$.reversedMinor").value("300"))
            .andExpect(jsonPath("$.activeRecordedMinor").value("700")).andExpect(jsonPath("$.remainingMinor").value("300"))
            .andExpect(jsonPath("$.status").value("PARTIALLY_RECORDED")));
        assertThat(result.toString()).doesNotContain(posted.get("id").asText(),"Synthetic error correction","Synthetic fictional learner",
            "receiptReference","actorSubject","paymentId","method","RCPT-");
        var legacy=body(act(get(path(CEDAR,FIRST)),READER).andExpect(status().isOk()));
        assertThat(legacy.at("/balance/recordedMinor").asLong()).isEqualTo(700);
        assertThat(legacy.at("/balance/remainingMinor").asLong()).isEqualTo(300);
        assertThat(legacy.at("/payments").size()).isEqualTo(2);
        assertThat(audits(CEDAR)).isEqualTo(3);
    }

    @Test
    void exactIssuedAndFeesReadOnlyNoFamilyOrForeignProbe()throws Exception{
        read(CEDAR,DRAFT,READER).andExpect(status().isNotFound());
        read(WILLOW,FIRST,READER).andExpect(status().isNotFound());
        read(CEDAR,id(77),READER).andExpect(status().isNotFound());
        read(CEDAR,FIRST,WRITE_ONLY).andExpect(status().isForbidden());
        read(CEDAR,FIRST,OTHER).andExpect(status().isForbidden());
        assertThat(act(get("/api/v1/schools/"+CEDAR+"/my-fee-invoices/"+FIRST+"/recorded-payments/integrity"),READER)
            .andReturn().getResponse().getStatus()).isNotEqualTo(200);
        assertThat(audits(WILLOW)).isZero();
    }

    @Test
    void invalidSnapshotAndAmountsNeedReviewRatherThanCallingItPaidOrInventingPrecision()throws Exception{
        read(ODD,EMPTY,READER).andExpect(status().isOk()).andExpect(jsonPath("$.invoiceMinor").value("0"))
            .andExpect(jsonPath("$.scheduledThroughTodayMinor").value(org.hamcrest.Matchers.nullValue()))
            .andExpect(jsonPath("$.remainingMinor").value(org.hamcrest.Matchers.nullValue()))
            .andExpect(jsonPath("$.status").value("NEEDS_REVIEW")).andExpect(jsonPath("$.discrepancies[0]").value("MISSING_ISSUED_LINES"));
        read(ODD,GAP,READER).andExpect(status().isOk()).andExpect(jsonPath("$.invoiceMinor").value("300"))
            .andExpect(jsonPath("$.scheduledThroughTodayMinor").value(org.hamcrest.Matchers.nullValue()))
            .andExpect(jsonPath("$.status").value("NEEDS_REVIEW")).andExpect(jsonPath("$.discrepancies[0]").value("INVALID_LINE_SEQUENCE"));
        read(ODD,OUTSIDE,READER).andExpect(status().isOk()).andExpect(jsonPath("$.scheduledThroughTodayMinor").value(org.hamcrest.Matchers.nullValue()))
            .andExpect(jsonPath("$.discrepancies[0]").value("INVALID_LINE_SCHEDULE"));
        read(ODD,UNSUPPORTED,READER).andExpect(status().isOk()).andExpect(jsonPath("$.currency").value("ZZZ"))
            .andExpect(jsonPath("$.currencyMinorDigits").value(org.hamcrest.Matchers.nullValue()))
            .andExpect(jsonPath("$.remainingMinor").value(org.hamcrest.Matchers.nullValue()))
            .andExpect(jsonPath("$.discrepancies[0]").value("UNSUPPORTED_CURRENCY"));
        read(ODD,ZERO_DIGITS,READER).andExpect(status().isOk()).andExpect(jsonPath("$.currencyMinorDigits").value(0));
        read(ODD,THREE_DIGITS,READER).andExpect(status().isOk()).andExpect(jsonPath("$.currencyMinorDigits").value(3));
        read(ODD,OVER,READER).andExpect(status().isOk()).andExpect(jsonPath("$.activeRecordedMinor").value("350"))
            .andExpect(jsonPath("$.remainingMinor").value(org.hamcrest.Matchers.nullValue())).andExpect(jsonPath("$.status").value("NEEDS_REVIEW"))
            .andExpect(jsonPath("$.discrepancies").isArray()).andExpect(jsonPath("$.discrepancies[0]").value("RECEIPT_EXCEEDS_INVOICE"))
            .andExpect(jsonPath("$.discrepancies[1]").value("ACTIVE_EXCEEDS_INVOICE"));
        act(get(path(ODD,OVER)),READER).andExpect(status().isConflict()); // unchanged legacy behavior
        assertThat(audits(ODD)).isZero();
    }

    @Test
    void hugeFullyReversedHistoryNeverRoundsOrOverflowsSignedLong()throws Exception{
        var gross=BigInteger.valueOf(9007199254740991L).multiply(BigInteger.valueOf(1030));
        assertThat(gross).isGreaterThan(BigInteger.valueOf(Long.MAX_VALUE));
        var result=body(read(LARGE,FIRST,READER).andExpect(status().isOk())
            .andExpect(jsonPath("$.grossRecordedMinor").value(gross.toString())).andExpect(jsonPath("$.reversedMinor").value(gross.toString()))
            .andExpect(jsonPath("$.activeRecordedMinor").value("0")).andExpect(jsonPath("$.status").value("NEEDS_REVIEW"))
            .andExpect(jsonPath("$.discrepancies[0]").value("RECEIPT_EXCEEDS_INVOICE")));
        assertThat(result.get("grossRecordedMinor").isTextual()).isTrue();
        assertThat(audits(LARGE)).isZero();
    }

    @Test
    void oneStatementSeesWholeCommittedSnapshotWithoutWaitingOnInvoiceWriter()throws Exception{
        var date=today(ATOMIC);
        var oldPayment=id(110);
        execute(receipt(ATOMIC,FIRST,oldPayment,id(111),100,date));
        try(var workers=Executors.newSingleThreadExecutor();var writer=db()){
            writer.setAutoCommit(false);
            try(var sql=writer.createStatement()){
                sql.executeQuery("select 1 from fee_invoice where school_id='%s' and id='%s' for update".formatted(ATOMIC,FIRST)).close();
                sql.execute(receipt(ATOMIC,FIRST,id(112),id(113),200,date));
                sql.execute("""
                    insert into fee_recorded_payment_reversal(school_id,payment_id,invoice_id,reason)
                    values('%s','%s','%s','Synthetic concurrent correction')
                    """.formatted(ATOMIC,oldPayment,FIRST));
            }
            try{
                var before=workers.submit(()->body(read(ATOMIC,FIRST,READER).andExpect(status().isOk()))).get(5,TimeUnit.SECONDS);
                assertThat(before.get("grossRecordedMinor").asText()).isEqualTo("100");
                assertThat(before.get("activeRecordedMinor").asText()).isEqualTo("100");
                assertThat(before.get("reversedMinor").asText()).isEqualTo("0");
                writer.commit();
            }finally{writer.rollback();}
        }
        read(ATOMIC,FIRST,READER).andExpect(status().isOk()).andExpect(jsonPath("$.grossRecordedMinor").value("300"))
            .andExpect(jsonPath("$.activeRecordedMinor").value("200")).andExpect(jsonPath("$.reversedMinor").value("100"))
            .andExpect(jsonPath("$.remainingMinor").value("800"));
        assertThat(audits(ATOMIC)).isZero();
    }

    @Test
    void alreadyAuthorizedReadCannotDiscloseAfterFeeGrantRevokedWhileWaitingOnStatement()throws Exception{
        try(var workers=Executors.newSingleThreadExecutor();var blocker=db()){
            blocker.setAutoCommit(false);
            try(var sql=blocker.createStatement()){sql.execute("lock table fee_invoice_line in access exclusive mode");}
            var pending=workers.submit(()->read(WAIT,FIRST,READER).andReturn().getResponse());
            try{
                var deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(7);
                boolean waiting=false;
                while(System.nanoTime()<deadline&&!waiting){
                    waiting=scalar("""
                        select count(*) from pg_stat_activity where datname=current_database() and usename='edu_app'
                         and wait_event_type='Lock' and wait_event='relation' and query ilike '%account as materialized%'
                        """)>0;
                    if(!waiting)Thread.sleep(15);
                }
                assertThat(waiting).isTrue();
                execute("delete from membership_role where school_id='%s' and subject='%s'".formatted(WAIT,READER));
            }finally{blocker.commit();}
            var response=pending.get(10,TimeUnit.SECONDS);
            assertThat(response.getStatus()).isEqualTo(403);
            assertThat(response.getContentAsString()).doesNotContain("invoiceMinor","Synthetic");
        }
        assertThat(audits(WAIT)).isZero();
    }

    @Test
    void waitingGuardianReceiptReadAndDeliberateRecheckDoNotDiscloseAfterExactChildUnlink()throws Exception{
        seedSchool(FAMILY_WAIT);
        var schoolDay=today(FAMILY_WAIT);
        var payment=id(116);
        String guardian="integrity-synthetic-receipt-guardian";
        invoice(FAMILY_WAIT,FIRST,PLAN,"INR","ISSUED");
        line(FAMILY_WAIT,FIRST,1,1000,schoolDay);
        execute(receipt(FAMILY_WAIT,FIRST,payment,id(117),300,schoolDay));
        // The ordinary family projection needs only an active member and the exact verified link, not staff fees grants.
        execute("""
            insert into school_membership(school_id,subject) values('%1$s','%2$s');
            insert into guardian_relationship(school_id,student_id,subject,verified_at)
                values('%1$s','%3$s','%2$s',clock_timestamp()-interval '1 day');
            """.formatted(FAMILY_WAIT,guardian,STUDENT));
        String familyRoute="/api/v1/schools/"+FAMILY_WAIT+"/my-fee-invoices/"+FIRST+"/recorded-payments";
        act(get(familyRoute).param("limit","1"),guardian).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.balance.recordedMinor").value(300))
            .andExpect(jsonPath("$.payments[0].id").value(payment.toString()))
            .andExpect(jsonPath("$.payments[0].amountMinor").value(300));
        try(var workers=Executors.newSingleThreadExecutor();var blocker=db()){
            blocker.setAutoCommit(false);
            int blockerPid;
            try(var sql=blocker.createStatement();var row=sql.executeQuery("""
                select pg_backend_pid() from fee_invoice where school_id='%s' and id='%s' for update
                """.formatted(FAMILY_WAIT,FIRST))){
                assertThat(row.next()).isTrue();
                blockerPid=row.getInt(1);
            }
            var pending=workers.submit(()->act(get(familyRoute).param("limit","1"),guardian).andReturn().getResponse());
            try{
                var deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(7);
                boolean waiting=false;
                while(System.nanoTime()<deadline&&!waiting){
                    waiting=scalar("""
                        select count(*) from pg_stat_activity where datname=current_database() and usename='edu_app'
                          and wait_event_type='Lock' and query ilike '%%for share of f%%'
                          and %s=any(pg_blocking_pids(pid))
                        """.formatted(blockerPid))>0;
                    if(!waiting)Thread.sleep(15);
                }
                assertThat(waiting).as("authorized family ledger waited on the exact invoice row").isTrue();
                execute("""
                    update guardian_relationship set revoked_at=clock_timestamp()
                     where school_id='%s' and student_id='%s' and subject='%s' and revoked_at is null
                    """.formatted(FAMILY_WAIT,STUDENT,guardian));
            }finally{blocker.rollback();}
            assertFamilyReceiptDenied(pending.get(10,TimeUnit.SECONDS),payment);
        }
        assertFamilyReceiptDenied(act(get(familyRoute).param("limit","1"),guardian).andReturn().getResponse(),payment);
        assertThat(scalar("""
            select count(*) from fee_recorded_payment where school_id='%s' and invoice_id='%s'
                and id='%s' and amount_minor=300
            """.formatted(FAMILY_WAIT,FIRST,payment))).isEqualTo(1);
        assertThat(scalar("select count(*) from fee_recorded_payment_reversal where school_id='"+FAMILY_WAIT+"'")).isZero();
        assertThat(audits(FAMILY_WAIT)).isZero();
    }

    private void assertFamilyReceiptDenied(org.springframework.mock.web.MockHttpServletResponse denied,UUID payment)throws Exception{
        assertThat(denied.getStatus()).isEqualTo(404);
        assertThat(denied.getHeader("Cache-Control")).contains("no-store");
        var problem=json.readTree(denied.getContentAsString());
        assertThat(problem.has("balance")).isFalse();
        assertThat(problem.has("payments")).isFalse();
        assertThat(denied.getContentAsString()).doesNotContain("receiptReference","recordedMinor",payment.toString());
    }

    private static void seedSchool(UUID school)throws Exception{
        execute("insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values('%s','integrity-%s','Synthetic school','#123456','%s','en-IN',false)"
            .formatted(school,school.toString().substring(32),school.equals(CEDAR)?"Pacific/Kiritimati":"Asia/Kolkata"));
        var date=today(school);
        execute("""
            insert into academic_year(school_id,id,label,starts_on,ends_on) values('%s','%s','Synthetic year','%s','%s')
            """.formatted(school,YEAR,date.minusDays(50),date.plusDays(50)));
        execute("""
            insert into fee_plan(school_id,id,year_id,label,currency,published,revision)
            values('%s','%s','%s','Synthetic fee plan','INR',true,1)
            """.formatted(school,PLAN,YEAR));
        execute("""
            insert into student(school_id,id,student_number,display_name)
            values('%s','%s','SYNTH-INTEGRITY','Synthetic fictional learner')
            """.formatted(school,STUDENT));
    }

    private ResultActions record(UUID school,UUID invoice,UUID operation,int amount,LocalDate date)throws Exception{
        return act(post(path(school,invoice)).contentType(MediaType.APPLICATION_JSON)
            .content("{\"operationId\":\""+operation+"\",\"method\":\"CASH\",\"amountMinor\":"+amount+",\"receivedOn\":\""+date+"\"}"),WRITER);
    }
    private ResultActions read(UUID school,UUID invoice,String actor)throws Exception{return act(get(path(school,invoice)+"/integrity"),actor);}
    private ResultActions act(MockHttpServletRequestBuilder request,String actor)throws Exception{
        return mvc.perform(request.with(jwt().jwt(j->j.subject(actor))));
    }
    private JsonNode body(ResultActions actions)throws Exception{return json.readTree(actions.andReturn().getResponse().getContentAsString());}
    private static List<String> fields(JsonNode node){
        var labels=new java.util.ArrayList<String>();node.fieldNames().forEachRemaining(labels::add);return labels;
    }
    private static String path(UUID school,UUID invoice){return "/api/v1/schools/"+school+"/fee-invoices/"+invoice+"/recorded-payments";}
    private static UUID id(int tail){return UUID.fromString("aa850000-0000-0000-0000-%012x".formatted(tail));}
    private static LocalDate today(UUID school)throws Exception{
        try(var c=db();var s=c.createStatement();var r=s.executeQuery("select (clock_timestamp() at time zone timezone)::date from school where id='"+school+"'")){
            if(!r.next())throw new AssertionError("Missing synthetic school");return r.getObject(1,LocalDate.class);
        }
    }
    private static long audits(UUID school)throws Exception{return scalar("select count(*) from audit_event where school_id='"+school+"'");}
    private static long scalar(String sql)throws Exception{
        try(var c=db();var s=c.createStatement();var r=s.executeQuery(sql)){r.next();return r.getLong(1);}
    }
    private static void execute(String sql)throws Exception{try(var c=db();var s=c.createStatement()){s.execute(sql);}}
    private static java.sql.Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static void grant(UUID school,String actor,int roleNo,String... permissions)throws Exception{
        UUID role=id(roleNo);
        execute("insert into school_membership(school_id,subject) values('%s','%s')".formatted(school,actor));
        execute("insert into school_role(school_id,id,label) values('%s','%s','Synthetic integrity %s')".formatted(school,role,roleNo));
        execute("insert into membership_role values('%s','%s','%s')".formatted(school,actor,role));
        for(String permission:permissions)execute("insert into role_permission values('%s','%s','%s')".formatted(school,role,permission));
    }
    private static UUID extraPlan(UUID school,int tail)throws Exception{return extraPlan(school,tail,"INR");}
    private static UUID extraPlan(UUID school,int tail,String currency)throws Exception{
        UUID plan=id(tail);
        execute("insert into fee_plan(school_id,id,year_id,label,currency,published,revision) values('%s','%s','%s','Synthetic fee plan %s','%s',true,1)"
            .formatted(school,plan,YEAR,tail,currency));
        return plan;
    }
    private static void invoice(UUID school,UUID invoice,UUID plan,String currency,String state)throws Exception{
        boolean issued=state.equals("ISSUED");
        execute("""
            insert into fee_invoice(school_id,id,plan_id,student_id,reference,currency,state,issued_at,revision)
            values('%s','%s','%s','%s','SYN-%s','%s','%s',%s,%s)
            """.formatted(school,invoice,plan,STUDENT,invoice.toString().replace("-",""),currency,state,
                issued?"clock_timestamp()-interval '3 days'":"null",issued?1:0));
    }
    private static void line(UUID school,UUID invoice,int position,long amount,LocalDate date)throws Exception{
        execute("""
            insert into fee_invoice_line(school_id,invoice_id,position,label,amount_minor,due_on)
            values('%s','%s',%s,'Synthetic invoice line',%s,'%s')
            """.formatted(school,invoice,position,amount,date));
    }
    private static String receipt(UUID school,UUID invoice,UUID payment,UUID operation,long amount,LocalDate date){
        return """
            insert into fee_recorded_payment(school_id,invoice_id,id,operation_id,receipt_reference,method,received_on,amount_minor)
            values('%s','%s','%s','%s','SYN-P-%s','CASH','%s',%s)
            """.formatted(school,invoice,payment,operation,payment.toString().replace("-",""),date,amount);
    }
}
