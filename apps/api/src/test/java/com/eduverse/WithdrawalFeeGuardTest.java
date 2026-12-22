package com.eduverse;

import java.sql.Connection;
import java.sql.DriverManager;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.time.ZoneOffset;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Import;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.jdbc.datasource.DataSourceTransactionManager;
import org.springframework.jdbc.datasource.SingleConnectionDataSource;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.test.util.ReflectionTestUtils;
import org.springframework.transaction.TransactionDefinition;
import org.springframework.transaction.support.TransactionTemplate;
import org.springframework.web.server.ResponseStatusException;
import static org.assertj.core.api.Assertions.assertThat;
import static org.junit.jupiter.api.Assertions.assertThrows;

@SpringBootTest
@Import(WithdrawalFeeGuardTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class WithdrawalFeeGuardTest {
    private static final UUID A=id(1),B=id(2),LEARNER=id(3),SIBLING=id(4),FUTURE=id(5),YEAR=id(6),CLASS=id(7),PEER=id(8),
        ROLE=id(9),ISSUED_PLAN=id(10),DRAFT_PLAN=id(11),NEW_PLAN=id(12),YEAR_PLAN=id(13),WRONG_PLAN=id(14),
        INTENT=id(15),FUTURE_INTENT=id(16),PAYMENT=id(17),RACE=id(18),LATE_INVOICE=id(19);
    private static final String ACTOR="synthetic-withdrawal-fee-manager";
    private static final String TABLES="school_withdrawal_intent,school_withdrawal_intent_revision,school_withdrawal_approval_evidence";
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic scoped database only");};}
    }

    @Test void newBillingStopsAtCutoffWithoutChangingExistingDraftIssuedReceiptOrReversal()throws Exception{
        fixture((owner,db,service,today)->{
            seed(owner,A,today);seed(owner,B,today);
            role(owner,true);
            // Both flags default off: create legacy records before installing
            // synthetic evidence, including actual offline receipt + reversal.
            var issuedDraft=service.draft(ACTOR,A,ISSUED_PLAN,LEARNER,1);
            var issued=service.issue(ACTOR,A,issuedDraft.invoice().id(),issuedDraft.invoice().revision());
            var pending=service.draft(ACTOR,A,DRAFT_PLAN,LEARNER,1);
            var payments=new FeeRecordedPaymentService(db,new SchoolService(db),null);
            var command=new NewRecordedFeePayment(PAYMENT,"CASH",200L,today);
            var payment=payments.record(ACTOR,A,issued.invoice().id(),command);
            assertThat(payment.created()).isTrue();
            var reversed=payments.reverse(ACTOR,A,issued.invoice().id(),payment.payment().id(),
                new ReverseRecordedFeePayment("Synthetic correction"));
            assertThat(reversed.reversed()).isTrue();
            var ledger=payments.list(ACTOR,A,issued.invoice().id(),50,null);

            // Incomplete rollout fails closed only for new billing.
            flags(service,true,false);
            expect(503,()->service.draft(ACTOR,A,NEW_PLAN,LEARNER,1));
            flags(service,true,true);
            expect(503,()->service.draft(ACTOR,A,NEW_PLAN,LEARNER,1));
            expect(503,()->service.issue(ACTOR,A,pending.invoice().id(),pending.invoice().revision()));
            assertThat(service.draft(ACTOR,A,ISSUED_PLAN,LEARNER,999)).isEqualTo(issued);
            assertThat(service.draft(ACTOR,A,DRAFT_PLAN,LEARNER,999)).isEqualTo(pending);
            assertThat(service.locateIssued(ACTOR,A,issued.invoice().reference()).orElseThrow().id())
                .isEqualTo(issued.invoice().id());

            role(owner,false);
            approved(owner,A,LEARNER,INTENT,"PLACEMENT",today.minusDays(1),today.minusDays(3));
            approved(owner,A,FUTURE,FUTURE_INTENT,"SCHOOL",today.plusDays(2),today.minusDays(1));
            execute(owner,"grant select on "+TABLES+" to edu_app");
            var prior=snapshot(owner,A);
            role(owner,true);

            expect(409,()->service.draft(ACTOR,A,NEW_PLAN,LEARNER,1));
            expect(409,()->service.draft(ACTOR,A,YEAR_PLAN,LEARNER,1));
            expect(409,()->service.issue(ACTOR,A,pending.invoice().id(),pending.invoice().revision()));
            expect(409,()->service.issue(ACTOR,A,issued.invoice().id(),issued.invoice().revision()));
            expect(422,()->service.draft(ACTOR,A,WRONG_PLAN,LEARNER,1));
            assertThat(service.read(ACTOR,A,pending.invoice().id())).isEqualTo(pending);
            assertThat(service.read(ACTOR,A,issued.invoice().id())).isEqualTo(issued);
            assertThat(service.draft(ACTOR,A,ISSUED_PLAN,LEARNER,999)).isEqualTo(issued);
            assertThat(service.draft(ACTOR,A,DRAFT_PLAN,LEARNER,999)).isEqualTo(pending);
            assertThat(service.locateIssued(ACTOR,A,issued.invoice().reference()).orElseThrow().id())
                .isEqualTo(issued.invoice().id());
            assertThat(payments.list(ACTOR,A,issued.invoice().id(),50,null)).isEqualTo(ledger);
            assertThat(payments.record(ACTOR,A,issued.invoice().id(),command).created()).isFalse();
            assertThat(payments.reverse(ACTOR,A,issued.invoice().id(),payment.payment().id(),
                new ReverseRecordedFeePayment("Synthetic correction"))).isEqualTo(reversed);
            role(owner,false);
            assertThat(snapshot(owner,A)).isEqualTo(prior);

            role(owner,true);
            // Future cutoff doesn't block an undated bill today, even for a
            // line due after the recorded future onset. Siblings and peers
            // with identical UUIDs remain independent.
            for(UUID student:List.of(SIBLING,FUTURE)){
                var draft=service.draft(ACTOR,A,YEAR_PLAN,student,1);
                assertThat(service.issue(ACTOR,A,draft.invoice().id(),draft.invoice().revision()).invoice().state())
                    .isEqualTo("ISSUED");
            }
            var peer=service.draft(ACTOR,B,NEW_PLAN,LEARNER,1);
            assertThat(service.issue(ACTOR,B,peer.invoice().id(),peer.invoice().revision()).invoice().state()).isEqualTo("ISSUED");
            role(owner,false);
            assertThat(count(owner,"select count(*) from fee_invoice where school_id=?",A)).isEqualTo(4);
            assertThat(count(owner,"select count(*) from fee_invoice where school_id=? and state='DRAFT'",A)).isEqualTo(1);
            assertThat(count(owner,"select count(*) from audit_event where school_id=? and action='fees.invoice.drafted'",A)).isEqualTo(4);
            assertThat(count(owner,"select count(*) from audit_event where school_id=? and action='fees.invoice.issued'",A)).isEqualTo(3);
            assertThat(count(owner,"select count(*) from fee_recorded_payment where school_id=?",A)).isEqualTo(1);
            assertThat(count(owner,"select count(*) from fee_recorded_payment_reversal where school_id=?",A)).isEqualTo(1);
            assertThat(count(owner,"select count(*) from fee_invoice where school_id=?",B)).isEqualTo(1);
        });
    }

    @Test void actualExclusiveCutoverWaitPrecedesFeeDraftLockAndPeerCanBill()throws Exception{
        try(var blocker=owner();var worker=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            execute(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:enrollment-cutover:"+A);
            var future=worker.submit(()->{
                fixture((owner,db,service,today)->{
                    seed(owner,A,today);seed(owner,B,today);
                    approved(owner,A,LEARNER,INTENT,"SCHOOL",today.minusDays(1),today.minusDays(3));
                    execute(owner,"grant select on "+TABLES+" to edu_app");
                    role(owner,true);flags(service,true,true);
                    var independent=service.draft(ACTOR,B,NEW_PLAN,LEARNER,1);
                    assertThat(independent.invoice().state()).isEqualTo("DRAFT");
                    expect(409,()->service.draft(ACTOR,A,NEW_PLAN,LEARNER,1));
                    role(owner,false);
                    assertThat(count(owner,"select count(*) from fee_invoice where school_id=?",A)).isZero();
                    assertThat(count(owner,"select count(*) from audit_event where school_id=?",A)).isZero();
                    assertThat(count(owner,"select count(*) from fee_invoice where school_id=?",B)).isEqualTo(1);
                });
                return true;
            });
            try{
                long pid=count(blocker,"select pg_backend_pid()");
                long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
                while(count(blocker,"select count(*) from pg_stat_activity where ?=any(pg_blocking_pids(pid)) and query like '%enrollment_cutover_lock%'",pid)==0){
                    if(System.nanoTime()>=deadline)throw new AssertionError("No prospective fee cutover lock wait");
                    Thread.sleep(25);execute(blocker,"select pg_stat_clear_snapshot()");
                }
                assertThat(count(blocker,"select case when pg_try_advisory_xact_lock(hashtextextended(?,0)) then 1 else 0 end",
                    "eduverse:fee-invoice:"+A+":"+NEW_PLAN+":"+LEARNER)).isEqualTo(1);
            }finally{blocker.rollback();}
            assertThat(future.get(15,TimeUnit.SECONDS)).isTrue();
        }
    }

    @Test void actualIssueRowWaitReprovesBothGrantsAndRollsBackOnLateRevocation()throws Exception{
        // Dedicated synthetic committed setup permits real interconnection
        // row waits; the worker's temporary ACL and attempted write never
        // commit, including on unexpected regression success.
        try(var setup=owner()){
            setup.setAutoCommit(false);
            LocalDate today=LocalDate.now(ZoneOffset.UTC);
            seed(setup,RACE,today);
            execute(setup,"insert into fee_invoice(school_id,id,plan_id,student_id,reference,currency) values (?,?,?,?,'FEE-A127F0058F2740188000000000000019','INR')",
                RACE,LATE_INVOICE,DRAFT_PLAN,LEARNER);
            execute(setup,"insert into fee_invoice_line(school_id,invoice_id,position,label,amount_minor,due_on) values (?,?,1,'Synthetic fee',1000,?)",
                RACE,LATE_INVOICE,today.plusDays(10));
            setup.commit();
        }
        try{
            List<String> before;
            try(var owner=owner()){before=snapshot(owner,RACE);}
            try(var blocker=owner();var worker=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);
                execute(blocker,"select id from fee_invoice where school_id=? and id=? for update",RACE,LATE_INVOICE);
                var future=worker.submit(()->{
                    try(var owner=owner()){
                        var ds=new SingleConnectionDataSource(owner,true);
                        var template=new TransactionTemplate(new DataSourceTransactionManager(ds));
                        template.setIsolationLevel(TransactionDefinition.ISOLATION_READ_COMMITTED);
                        var denied=assertThrows(ResponseStatusException.class,()->template.executeWithoutResult(status->{
                            try{
                                try{
                                    execute(owner,"grant select on "+TABLES+" to edu_app");
                                    role(owner,true);
                                }catch(Exception failure){throw new IllegalStateException(failure);}
                                var db=JdbcClient.create(ds);
                                var service=new FeeInvoiceService(db,new SchoolService(db));
                                flags(service,true,true);
                                service.issue(ACTOR,RACE,LATE_INVOICE,0);
                            }finally{status.setRollbackOnly();}
                        }));
                        return denied.getStatusCode().value();
                    }
                });
                try{
                    long pid=count(blocker,"select pg_backend_pid()");
                    long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
                    while(count(blocker,"select count(*) from pg_stat_activity where ?=any(pg_blocking_pids(pid)) and query ilike '%update fee_invoice set state%'",pid)==0){
                        if(System.nanoTime()>=deadline)throw new AssertionError("No actual invoice issue row wait");
                        Thread.sleep(25);execute(blocker,"select pg_stat_clear_snapshot()");
                    }
                    // Independent trusted synthetic role editor; the worker
                    // has already passed the exact pre-write observation.
                    try(var admin=owner()){
                        execute(admin,"delete from role_permission where school_id=? and role_id=? and permission='fees.issue'",RACE,ROLE);
                    }
                }finally{blocker.rollback();}
                assertThat(future.get(15,TimeUnit.SECONDS)).isEqualTo(403);
            }
            try(var owner=owner()){
                assertNoSelect(owner);
                assertThat(snapshot(owner,RACE)).isEqualTo(before);
                assertThat(count(owner,"select count(*) from fee_invoice where school_id=? and id=? and state='DRAFT' and revision=0 and issued_at is null",RACE,LATE_INVOICE)).isEqualTo(1);
            }
        }finally{
            try(var owner=owner()){
                owner.setAutoCommit(false);
                for(String table:List.of("fee_invoice_line","fee_invoice","fee_plan_line","fee_plan","membership_role",
                        "role_permission","school_role","school_membership","student_placement","student","academic_class","academic_year"))
                    execute(owner,"delete from "+table+" where school_id=?",RACE);
                execute(owner,"delete from school where id=?",RACE);owner.commit();
            }
        }
    }

    @FunctionalInterface interface Work { void run(Connection owner,JdbcClient db,FeeInvoiceService service,LocalDate today)throws Exception; }
    private void fixture(Work work)throws Exception{
        try(var owner=owner()){
            assertNoSelect(owner);
            var ds=new SingleConnectionDataSource(owner,true);
            var template=new TransactionTemplate(new DataSourceTransactionManager(ds));
            template.setIsolationLevel(TransactionDefinition.ISOLATION_READ_COMMITTED);
            template.executeWithoutResult(status->{
                try{
                    var db=JdbcClient.create(ds);
                    var service=new FeeInvoiceService(db,new SchoolService(db));
                    LocalDate today=db.sql("select (clock_timestamp() at time zone 'UTC')::date").query(LocalDate.class).single();
                    work.run(owner,db,service,today);
                }catch(Exception failure){throw new IllegalStateException(failure);}
                finally{status.setRollbackOnly();}
            });
        }
        try(var owner=owner()){
            assertNoSelect(owner);
            assertThat(count(owner,"select count(*) from school where id in (?,?)",A,B)).isZero();
        }
    }
    private static void flags(FeeInvoiceService service,boolean local,boolean cross){
        ReflectionTestUtils.setField(service,"withdrawalFeesGuardEnabled",local);
        ReflectionTestUtils.setField(service,"withdrawalCrossDomainGatesApproved",cross);
    }
    private static void expect(int status,Runnable action){
        var denied=assertThrows(ResponseStatusException.class,action::run);
        assertThat(denied.getStatusCode().value()).isEqualTo(status);
    }
    private static void role(Connection db,boolean app)throws Exception{execute(db,app?"set local role edu_app":"reset role");}
    private static void seed(Connection db,UUID school,LocalDate today)throws Exception{
        execute(db,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic fees cutoff','#164E63','UTC','en-IN',false)",
            school,"synthetic-withdrawal-fees-"+school.toString().substring(34));
        execute(db,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',?,?)",school,YEAR,today.minusDays(30),today.plusDays(30));
        execute(db,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A'),(?,?,?,'Synthetic class','B')",school,YEAR,CLASS,school,YEAR,PEER);
        for(UUID student:List.of(LEARNER,SIBLING,FUTURE)){
            execute(db,"insert into student(school_id,id,student_number,display_name) values (?,?,?,'Synthetic learner')",school,student,"SYNTH-"+student.toString().substring(34));
            execute(db,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,YEAR,student,CLASS);
        }
        for(UUID plan:List.of(ISSUED_PLAN,DRAFT_PLAN,NEW_PLAN,YEAR_PLAN,WRONG_PLAN)){
            UUID clazz=plan.equals(YEAR_PLAN)?null:plan.equals(WRONG_PLAN)?PEER:CLASS;
            execute(db,"insert into fee_plan(school_id,id,year_id,class_id,label,currency,published,revision) values (?,?,?,?,?,'INR',true,1)",
                school,plan,YEAR,clazz,"Synthetic plan "+plan.toString().substring(34));
            execute(db,"insert into fee_plan_line(school_id,plan_id,position,label,amount_minor,due_on) values (?,?,1,'Synthetic fee',1000,?)",
                school,plan,today.plusDays(10));
        }
        execute(db,"insert into school_membership(school_id,subject) values (?,?)",school,ACTOR);
        execute(db,"insert into school_role(school_id,id,label) values (?,?,'Synthetic fee manager')",school,ROLE);
        for(String grant:List.of("fees.read","fees.issue","fees.payments.record","fees.payments.reverse"))
            execute(db,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,ROLE,grant);
        execute(db,"insert into membership_role values (?,?,?)",school,ACTOR,ROLE);
    }
    private static void approved(Connection db,UUID school,UUID student,UUID intent,String kind,LocalDate effective,LocalDate reviewed)throws Exception{
        boolean placement=kind.equals("PLACEMENT");
        UUID key=placement?YEAR:student;
        execute(db,"insert into school_withdrawal_intent(school_id,student_id,id,scope,scope_key,year_id,class_id) values (?,?,?,?,?,?,?)",
            school,student,intent,kind,key,placement?YEAR:null,placement?CLASS:null);
        OffsetDateTime recorded=reviewed.atTime(10,0).atOffset(ZoneOffset.UTC),approval=reviewed.atTime(12,0).atOffset(ZoneOffset.UTC);
        execute(db,"""
            insert into school_withdrawal_intent_revision(school_id,student_id,intent_id,revision,prior_revision,
                author_subject,reviewed_on,reviewed_timezone,recorded_at,effective_on,effective_onset)
            values (?,?,?,1,null,'synthetic-author',?,'UTC',?,?,?)
            """,school,student,intent,reviewed,recorded,effective,effective.atStartOfDay().atOffset(ZoneOffset.UTC));
        execute(db,"""
            insert into school_withdrawal_approval_evidence(school_id,student_id,intent_id,id,scope,scope_key,intent_revision,
                author_subject,reviewed_on,reviewed_timezone,intent_recorded_at,reviewer_subject,approved_at)
            values (?,?,?,?,?,?,1,'synthetic-author',?,'UTC',?,'synthetic-reviewer',?)
            """,school,student,intent,UUID.randomUUID(),kind,key,reviewed,recorded,approval);
    }
    private static List<String> snapshot(Connection db,UUID school)throws Exception{
        var state=new java.util.ArrayList<String>();
        for(String table:List.of("fee_invoice","fee_invoice_line","fee_recorded_payment","fee_recorded_payment_reversal","audit_event"))
            try(var p=db.prepareStatement("select coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                p.setObject(1,school);
                try(var rows=p.executeQuery()){rows.next();state.add(rows.getString(1));}
            }
        return List.copyOf(state);
    }
    private static void assertNoSelect(Connection db)throws Exception{
        for(String table:TABLES.split(","))assertThat(count(db,"select count(*) where has_table_privilege('edu_app',?,'SELECT')",table)).isZero();
    }
    private static Connection owner()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static long count(Connection db,String sql,Object...args)throws Exception{
        try(var p=db.prepareStatement(sql)){
            for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);
            try(var rows=p.executeQuery()){rows.next();return rows.getLong(1);}
        }
    }
    private static void execute(Connection db,String sql,Object...args)throws Exception{
        try(var p=db.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static UUID id(int n){return UUID.fromString("a127f005-8f27-4018-8000-%012d".formatted(n));}
}
