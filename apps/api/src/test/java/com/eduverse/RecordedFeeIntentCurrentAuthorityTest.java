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
@Import(RecordedFeeIntentCurrentAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class RecordedFeeIntentCurrentAuthorityTest {
    private static final UUID YEAR=id(1),STUDENT=id(2),FIRST=id(3),SECOND=id(4),OTHER_CURRENCY=id(5),DRAFT=id(6),P1=id(11),P2=id(12),P3=id(13),P4=id(14),P5=id(15);
    private static final String WRITER="synthetic-fee-intent-writer",PEER="synthetic-fee-intent-peer",SECOND_ACTOR="synthetic-fee-intent-second";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic receipt observation identities");};}}
    record Fixture(UUID school,UUID role,LocalDate today,String actor){
        String path(UUID invoice){return "/api/v1/schools/"+school+"/fee-invoices/"+invoice+"/recorded-payments";}
        LocalDate day(){return today.minusDays(5);}
    }

    @Test void exactCurrentOperationObservationIsNoncausalAndPreservesHistoricalReplay()throws Exception{
        var f=fixture(WRITER,"fees.read","fees.payments.record","fees.payments.reverse");
        var peer=fixture(PEER,"fees.read","fees.payments.record");
        UUID operation=UUID.randomUUID();
        var before=snapshot(f);
        observe(f,FIRST,operation,45,WRITER).andExpect(status().isNotFound()).andExpect(content().string(""));
        assertThat(snapshot(f)).isEqualTo(before);
        record(peer,FIRST,operation,45,PEER).andExpect(status().isCreated());
        var otherBefore=snapshot(peer);
        observe(f,FIRST,operation,45,WRITER).andExpect(status().isNotFound());
        var created=record(f,FIRST,operation,45,WRITER).andExpect(status().isCreated()).andReturn().getResponse();
        String payment=json.readTree(created.getContentAsString()).path("id").asText();
        var after=snapshot(f);
        // Same current authorized role, not proof that this actor made the historical write.
        observe(f,FIRST,operation,45,SECOND_ACTOR).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.id").value(payment))
            .andExpect(jsonPath("$.amountMinor").value(45)).andExpect(jsonPath("$.method").value("CASH"))
            .andExpect(jsonPath("$.receivedOn").value(f.day().toString())).andExpect(jsonPath("$.reversed").value(false));
        record(f,FIRST,operation,45,SECOND_ACTOR).andExpect(status().isOk()).andExpect(jsonPath("$.id").value(payment));
        record(f,FIRST,operation,46,WRITER).andExpect(status().isConflict());
        observe(f,FIRST,operation,46,WRITER).andExpect(status().isNotFound());
        observe(f,SECOND,operation,45,WRITER).andExpect(status().isNotFound());
        observe(f,DRAFT,operation,45,WRITER).andExpect(status().isNotFound());
        observe(peer,FIRST,operation,45,WRITER).andExpect(status().isForbidden());
        assertThat(snapshot(f)).isEqualTo(after);assertThat(snapshot(peer)).isEqualTo(otherBefore);
        mvc.perform(put(f.path(FIRST)+"/"+payment+"/reverse").with(jwt().jwt(j->j.subject(WRITER)))
            .contentType("application/json").content("{\"reason\":\"Synthetic correction\"}")).andExpect(status().isOk());
        var reversed=snapshot(f);
        observe(f,FIRST,operation,45,SECOND_ACTOR).andExpect(status().isOk()).andExpect(jsonPath("$.id").value(payment))
            .andExpect(jsonPath("$.reversed").value(true));
        record(f,FIRST,operation,45,SECOND_ACTOR).andExpect(status().isOk()).andExpect(jsonPath("$.reversed").value(true));
        assertThat(snapshot(f)).isEqualTo(reversed);
    }

    @Test void strictKnownOperationAndBothExistingGrantsRequired()throws Exception{
        var reader=fixture(WRITER,"fees.read");var recorder=fixture(WRITER,"fees.payments.record");
        UUID op=UUID.randomUUID();var before=snapshot(reader);var otherBefore=snapshot(recorder);
        for(var f:List.of(reader,recorder)){
            record(f,FIRST,op,45,WRITER).andExpect(status().isForbidden());
            observe(f,FIRST,op,45,WRITER).andExpect(status().isForbidden());
        }
        var f=fixture(WRITER,"fees.read","fees.payments.record");var snapshot=snapshot(f);
        String path=f.path(FIRST)+"/recorded-observation",valid=input(f,op,45);
        mvc.perform(post(path+"?extra=1").with(jwt().jwt(j->j.subject(WRITER))).contentType("application/json").content(valid)).andExpect(status().isBadRequest());
        for(String bad:List.of("{}",valid+" {}",valid.replace("}",",\"amountMinor\":45}"),valid.replace("}",",\"extra\":true}"),
            valid.replace("\"amountMinor\":45","\"amountMinor\":45.0"),valid.replace("\"amountMinor\":45","\"amountMinor\":9007199254740992"))){
            mvc.perform(post(path).with(jwt().jwt(j->j.subject(WRITER))).contentType("application/json").content(bad)).andExpect(status().isBadRequest());
        }
        assertThat(snapshot(reader)).isEqualTo(before);assertThat(snapshot(recorder)).isEqualTo(otherBefore);assertThat(snapshot(f)).isEqualTo(snapshot);
    }

    @Test void currentJointAuthorityAfterActualInvoiceOperationLedgerAndAuditWaitsRollsBack()throws Exception{
        for(String gate:List.of("invoice","operation","lookup","balance","audit","replay","observe")){
            var f=fixture(WRITER,"fees.read","fees.payments.record");
            UUID op=UUID.randomUUID();
            if(gate.equals("replay")||gate.equals("observe"))record(f,FIRST,op,45,WRITER).andExpect(status().isCreated());
            var before=snapshot(f);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                String marker;
                switch(gate){
                    case "invoice" -> {marker="%for update of f%";exec(blocker,"select id from fee_invoice where school_id=? and id=? for update",f.school(),FIRST);}
                    case "operation" -> {marker="%fee_record_lock%";exec(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:fee-record-operation:"+f.school()+":"+op);}
                    case "lookup" -> {marker="%from fee_recorded_payment where%";exec(blocker,"lock table fee_recorded_payment in access exclusive mode");}
                    case "balance" -> {marker="%from fee_invoice_line%";exec(blocker,"lock table fee_invoice_line in access exclusive mode");}
                    case "audit" -> {marker="%insert into audit_event%";exec(blocker,"lock table audit_event in access exclusive mode");}
                    default -> {marker="%left join fee_recorded_payment_reversal%";exec(blocker,"lock table fee_recorded_payment_reversal in access exclusive mode");}
                }
                var pending=pool.submit(()->(gate.equals("observe")?observe(f,FIRST,op,45,WRITER):record(f,FIRST,op,45,WRITER)).andReturn().getResponse().getStatus());
                try{
                    await(observer,pid,marker,pending);
                    try(var owner=db()){
                        if(gate.equals("observe"))exec(owner,"update school_membership set active=false where school_id=? and subject=?",f.school(),WRITER);
                        else exec(owner,"delete from role_permission where school_id=? and role_id=? and permission=?",f.school(),f.role(),
                            gate.equals("operation")?"fees.read":"fees.payments.record");
                    }
                }finally{blocker.rollback();}
                assertThat(pending.get(30,TimeUnit.SECONDS)).isEqualTo(403);
            }
            assertThat(snapshot(f)).isEqualTo(before);
        }
    }

    private ResultActions record(Fixture f,UUID invoice,UUID op,long amount,String actor)throws Exception{
        return mvc.perform(post(f.path(invoice)).with(jwt().jwt(j->j.subject(actor))).contentType("application/json").content(input(f,op,amount)));
    }
    private ResultActions observe(Fixture f,UUID invoice,UUID op,long amount,String actor)throws Exception{
        return mvc.perform(post(f.path(invoice)+"/recorded-observation").with(jwt().jwt(j->j.subject(actor))).contentType("application/json").content(input(f,op,amount)));
    }
    private String input(Fixture f,UUID op,long amount)throws Exception{
        return json.writeValueAsString(java.util.Map.of("operationId",op.toString(),"amountMinor",amount,"method","CASH","receivedOn",f.day().toString()));
    }
    private static void await(Connection observer,long blocker,String marker,java.util.concurrent.Future<?> pending)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(observer,"select count(*) from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and query ilike ?",blocker,marker)==0){
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected receipt wait: "+marker);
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
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic fee intent','#164E63','UTC','en-IN',false)",school,"synth-fee-intent-"+school);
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
    private static UUID id(int n){return UUID.fromString("a1800000-0000-4000-8000-%012d".formatted(n));}
}
