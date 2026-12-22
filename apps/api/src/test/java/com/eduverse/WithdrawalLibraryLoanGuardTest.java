package com.eduverse;

import java.sql.Connection;
import java.sql.DriverManager;
import java.time.LocalDate;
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
@Import(WithdrawalLibraryLoanGuardTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class WithdrawalLibraryLoanGuardTest{
    private static final UUID A=id(1),B=id(2),RACE=id(3),YEAR=id(4),OTHER_YEAR=id(5),CLASS=id(6),OTHER_CLASS=id(7),ROLE=id(8),
        LEARNER=id(9),SIBLING=id(10),FUTURE=id(11),AMBIGUOUS=id(12),DEFAULT=id(13),
        OLD_BOOK=id(14),HELD_BOOK=id(15),FREE_BOOK=id(16),DEFAULT_BOOK=id(17),OLD_COPY=id(18),HELD_COPY=id(19),
        FREE_COPY=id(20),SECOND_COPY=id(21),DEFAULT_COPY=id(22),OLD_LOAN=id(23),OLD_OP=id(24),HOLD=id(25);
    private static final String ACTOR="synthetic-library-cutoff-manager",MANAGE="library.loans.manage",OWN="synthetic-library-cutoff-learner";
    private static final String TABLES="school_withdrawal_intent,school_withdrawal_intent_revision,school_withdrawal_approval_evidence";
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture only");};}
    }
    @Test void prospectiveIssueDoesNotErasePriorLoanOrReservationAndRejectsAmbiguity()throws Exception{
        try(var owner=owner()){
            assertNoSelect(owner);
            var ds=new SingleConnectionDataSource(owner,true);
            transaction(ds).executeWithoutResult(status->{
                try{
                    var db=JdbcClient.create(ds);var loans=new SchoolLibraryLoanService(db,new SchoolService(db));
                    LocalDate today=db.sql("select (clock_timestamp() at time zone 'UTC')::date").query(LocalDate.class).single();
                    seed(owner,A,today);seed(owner,B,today);
                    execute(owner,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic overlapping year',?,?)",A,OTHER_YEAR,today.minusDays(15),today.plusDays(15));
                    execute(owner,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic second class','A')",A,OTHER_YEAR,OTHER_CLASS);
                    execute(owner,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",A,OTHER_YEAR,AMBIGUOUS,OTHER_CLASS);
                    approved(owner,A,LEARNER,id(30),"PLACEMENT",today.minusDays(1),today.minusDays(3));
                    approved(owner,A,DEFAULT,id(31),"SCHOOL",today.minusDays(1),today.minusDays(3));
                    approved(owner,A,FUTURE,id(32),"PLACEMENT",today.plusDays(2),today.minusDays(1));
                    execute(owner,"insert into library_loan(school_id,id,book_id,copy_id,student_id,operation_id,issued_on,due_on,issued_at) values (?,?,?,?,?,?,?,?,?)",
                        A,OLD_LOAN,OLD_BOOK,OLD_COPY,LEARNER,OLD_OP,today.minusDays(5),today.plusDays(5),today.minusDays(5).atTime(9,0).atOffset(ZoneOffset.UTC));
                    hold(owner,A,today);
                    role(owner,true);
                    assertThat(loans.issue(ACTOR,A,DEFAULT_BOOK,DEFAULT_COPY,input(DEFAULT,id(40),today)).created()).isTrue();
                    flags(loans,true,false);
                    expect(503,()->loans.issue(ACTOR,A,FREE_BOOK,FREE_COPY,input(SIBLING,id(41),today)));
                    flags(loans,true,true);
                    expect(503,()->loans.issue(ACTOR,A,FREE_BOOK,FREE_COPY,input(SIBLING,id(41),today)));
                    var oldIntent=new IssueLibraryLoan(OLD_OP,LEARNER,today.plusDays(5));
                    var replay=loans.issue(ACTOR,A,OLD_BOOK,OLD_COPY,oldIntent);
                    assertThat(replay.created()).isFalse();assertThat(replay.loan().id()).isEqualTo(OLD_LOAN);
                    assertThat(loans.ownLoan(OWN,A,OLD_LOAN)).isPresent();
                    var returned=loans.markReturn(ACTOR,A,OLD_LOAN);
                    assertThat(returned.returnedOn()).isEqualTo(today);
                    assertThat(loans.issue(ACTOR,A,OLD_BOOK,OLD_COPY,oldIntent).loan()).isEqualTo(returned);
                    role(owner,false);
                    execute(owner,"grant select on "+TABLES+" to edu_app");
                    role(owner,true);
                    expect(409,()->loans.issue(ACTOR,A,HELD_BOOK,HELD_COPY,input(LEARNER,id(42),today)));
                    // The withheld learner's still-live exact hold retains
                    // native queue priority; no auto cancellation or bypass.
                    expect(409,()->loans.issue(ACTOR,A,HELD_BOOK,HELD_COPY,input(SIBLING,id(43),today)));
                    expect(409,()->loans.issue(ACTOR,A,FREE_BOOK,FREE_COPY,input(AMBIGUOUS,id(44),today)));
                    expect(409,()->loans.issue(ACTOR,A,OLD_BOOK,OLD_COPY,input(LEARNER,id(45),today)));
                    assertThat(loans.issue(ACTOR,A,FREE_BOOK,FREE_COPY,input(SIBLING,id(41),today)).created()).isTrue();
                    assertThat(loans.issue(ACTOR,A,FREE_BOOK,SECOND_COPY,input(FUTURE,id(46),today)).created()).isTrue();
                    assertThat(loans.issue(ACTOR,B,FREE_BOOK,FREE_COPY,input(LEARNER,id(42),today)).created()).isTrue();
                    assertThat(loans.issue(ACTOR,A,OLD_BOOK,OLD_COPY,oldIntent).loan()).isEqualTo(returned);
                    role(owner,false);
                    assertThat(count(owner,"select count(*) from library_reservation where school_id=? and id=? and state='WAITING' and revision=0 and fulfilled_loan_id is null",A,HOLD)).isEqualTo(1);
                    assertThat(count(owner,"select count(*) from library_loan where school_id=? and book_id=?",A,HELD_BOOK)).isZero();
                    assertThat(count(owner,"select count(*) from library_loan where school_id=? and student_id=?",A,AMBIGUOUS)).isZero();
                    assertThat(count(owner,"select count(*) from library_loan where school_id=? and student_id=?",A,LEARNER)).isEqualTo(1);
                    assertThat(count(owner,"select count(*) from library_loan where school_id=?",A)).isEqualTo(4);
                    assertThat(count(owner,"select count(*) from library_loan where school_id=?",B)).isEqualTo(1);
                    assertThat(count(owner,"select count(*) from audit_event where school_id=? and action='library.loan.issued'",A)).isEqualTo(3);
                    assertThat(count(owner,"select count(*) from audit_event where school_id=? and action='library.loan.returned'",A)).isEqualTo(1);
                }catch(Exception failure){throw new IllegalStateException(failure);}
                finally{status.setRollbackOnly();}
            });
        }
        try(var owner=owner()){
            assertNoSelect(owner);assertThat(count(owner,"select count(*) from school where id in (?,?)",A,B)).isZero();
        }
    }
    @Test void realCutoverBeforeModuleAndLateLoanFkDenialRollBackNativeReservationFulfillment()throws Exception{
        try(var setup=owner()){
            setup.setAutoCommit(false);
            LocalDate today=LocalDate.now(ZoneOffset.UTC);seed(setup,RACE,today);hold(setup,RACE,today);setup.commit();
        }
        try{
            try(var gate=owner();var student=owner();var worker=Executors.newSingleThreadExecutor()){
                gate.setAutoCommit(false);student.setAutoCommit(false);
                execute(gate,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:enrollment-cutover:"+RACE);
                execute(student,"select id from student where school_id=? and id=? for update",RACE,LEARNER);
                var pending=worker.submit(()->{
                    try(var owner=owner()){
                        var ds=new SingleConnectionDataSource(owner,true);
                        var denial=assertThrows(ResponseStatusException.class,()->transaction(ds).executeWithoutResult(status->{
                            try{
                                try{
                                    execute(owner,"grant select on "+TABLES+" to edu_app");
                                    role(owner,true);
                                }catch(Exception ex){throw new IllegalStateException(ex);}
                                var db=JdbcClient.create(ds);var loans=new SchoolLibraryLoanService(db,new SchoolService(db));flags(loans,true,true);
                                var today=db.sql("select (clock_timestamp() at time zone 'UTC')::date").query(LocalDate.class).single();
                                loans.issue(ACTOR,RACE,HELD_BOOK,HELD_COPY,input(LEARNER,id(47),today));
                            }finally{status.setRollbackOnly();}
                        }));
                        return denial.getStatusCode().value();
                    }
                });
                try{
                    await(gate,"enrollment_cutover_lock");
                    assertThat(count(gate,"select case when pg_try_advisory_xact_lock(hashtextextended(?,0)) then 1 else 0 end","eduverse:school-module:"+RACE+":library")).isEqualTo(1);
                    gate.rollback();
                    await(student,"insert into library_loan");
                    try(var other=owner()){execute(other,"delete from role_permission where school_id=? and role_id=? and permission=?",RACE,ROLE,MANAGE);}
                }finally{gate.rollback();student.rollback();}
                assertThat(pending.get(15,TimeUnit.SECONDS)).isEqualTo(403);
            }
            try(var owner=owner()){
                assertNoSelect(owner);
                assertThat(count(owner,"select count(*) from library_loan where school_id=?",RACE)).isZero();
                assertThat(count(owner,"select count(*) from library_reservation where school_id=? and id=? and state='WAITING' and revision=0 and fulfilled_loan_id is null",RACE,HOLD)).isEqualTo(1);
                assertThat(count(owner,"select count(*) from audit_event where school_id=?",RACE)).isZero();
            }
        }finally{
            try(var owner=owner()){
                owner.setAutoCommit(false);
                for(String table:List.of("library_reservation","library_loan","library_copy","library_book","membership_role","role_permission","school_role","student_account","school_membership","student_placement","student","academic_class","academic_year","school_module_setting"))
                    execute(owner,"delete from "+table+" where school_id=?",RACE);
                execute(owner,"delete from school where id=?",RACE);owner.commit();
            }
        }
    }
    private static void await(Connection blocker,String query)throws Exception{
        long pid=count(blocker,"select pg_backend_pid()"),deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(blocker,"select count(*) from pg_stat_activity where ?=any(pg_blocking_pids(pid)) and query ilike ?",pid,"%"+query+"%")==0){
            if(System.nanoTime()>=deadline)throw new AssertionError("No expected wait: "+query);
            Thread.sleep(25);execute(blocker,"select pg_stat_clear_snapshot()");
        }
    }
    private static IssueLibraryLoan input(UUID student,UUID operation,LocalDate today){return new IssueLibraryLoan(operation,student,today.plusDays(5));}
    private static TransactionTemplate transaction(SingleConnectionDataSource ds){
        var result=new TransactionTemplate(new DataSourceTransactionManager(ds));
        result.setIsolationLevel(TransactionDefinition.ISOLATION_READ_COMMITTED);return result;
    }
    private static void flags(SchoolLibraryLoanService service,boolean local,boolean cross){
        ReflectionTestUtils.setField(service,"withdrawalLibraryLoanGuardEnabled",local);
        ReflectionTestUtils.setField(service,"withdrawalCrossDomainGatesApproved",cross);
    }
    private static void expect(int status,Runnable action){
        var denied=assertThrows(ResponseStatusException.class,action::run);assertThat(denied.getStatusCode().value()).isEqualTo(status);
    }
    private static void role(Connection db,boolean app)throws Exception{execute(db,app?"set local role edu_app":"reset role");}
    private static void seed(Connection db,UUID school,LocalDate today)throws Exception{
        execute(db,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic circulation cutoff','#164E63','UTC','en-IN',false)",school,"synthetic-library-cutoff-"+school.toString().substring(34));
        execute(db,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',?,?)",school,YEAR,today.minusDays(30),today.plusDays(30));
        execute(db,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A')",school,YEAR,CLASS);
        for(UUID student:List.of(LEARNER,SIBLING,FUTURE,AMBIGUOUS,DEFAULT)){
            execute(db,"insert into student(school_id,id,student_number,display_name) values (?,?,?,'Synthetic learner')",school,student,"SYNTH-"+student.toString().substring(34));
            execute(db,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,YEAR,student,CLASS);
        }
        execute(db,"insert into school_membership(school_id,subject) values (?,?),(?,?)",school,ACTOR,school,OWN);
        execute(db,"insert into student_account(school_id,student_id,subject,linked_at) values (?,?,?,?)",school,LEARNER,OWN,today.minusDays(10).atTime(9,0).atOffset(ZoneOffset.UTC));
        execute(db,"insert into school_role(school_id,id,label) values (?,?,'Synthetic manager')",school,ROLE);
        execute(db,"insert into membership_role values (?,?,?)",school,ACTOR,ROLE);
        execute(db,"insert into role_permission values (?,?,?)",school,ROLE,MANAGE);
        execute(db,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'library_reservations',true,1)",school);
        for(UUID book:List.of(OLD_BOOK,HELD_BOOK,FREE_BOOK,DEFAULT_BOOK))
            execute(db,"insert into library_book(school_id,id,title,state,revision) values (?,?,'Synthetic book','PUBLISHED',1)",school,book);
        for(UUID copy:List.of(OLD_COPY,HELD_COPY,FREE_COPY,SECOND_COPY,DEFAULT_COPY)){
            UUID book=copy.equals(OLD_COPY)?OLD_BOOK:copy.equals(HELD_COPY)?HELD_BOOK:copy.equals(DEFAULT_COPY)?DEFAULT_BOOK:FREE_BOOK;
            execute(db,"insert into library_copy(school_id,book_id,id,accession_code,status) values (?,?,?,?,'ACTIVE')",school,book,copy,"SYNTH-"+copy.toString().substring(34));
        }
    }
    private static void hold(Connection db,UUID school,LocalDate today)throws Exception{
        execute(db,"""
            insert into library_reservation(school_id,book_id,id,student_id,actor_subject,linked_at,operation_id,ordinal,requested_at,expires_at,expires_on)
            select ?,?,?,?,?,linked_at,?,1,?,?,? from student_account where school_id=? and student_id=?
            """,school,HELD_BOOK,HOLD,LEARNER,OWN,id(50),today.minusDays(2).atTime(9,0).atOffset(ZoneOffset.UTC),
            today.plusDays(5).atStartOfDay().atOffset(ZoneOffset.UTC),today.plusDays(5),school,LEARNER);
    }
    private static void approved(Connection db,UUID school,UUID student,UUID intent,String kind,LocalDate effective,LocalDate reviewed)throws Exception{
        boolean placement=kind.equals("PLACEMENT");UUID key=placement?YEAR:student;
        execute(db,"insert into school_withdrawal_intent(school_id,student_id,id,scope,scope_key,year_id,class_id) values (?,?,?,?,?,?,?)",school,student,intent,kind,key,placement?YEAR:null,placement?CLASS:null);
        var recorded=reviewed.atTime(10,0).atOffset(ZoneOffset.UTC);
        execute(db,"""
            insert into school_withdrawal_intent_revision(school_id,student_id,intent_id,revision,prior_revision,author_subject,reviewed_on,reviewed_timezone,recorded_at,effective_on,effective_onset)
            values (?,?,?,1,null,'synthetic-author',?,'UTC',?,?,?)
            """,school,student,intent,reviewed,recorded,effective,effective.atStartOfDay().atOffset(ZoneOffset.UTC));
        execute(db,"""
            insert into school_withdrawal_approval_evidence(school_id,student_id,intent_id,id,scope,scope_key,intent_revision,
                author_subject,reviewed_on,reviewed_timezone,intent_recorded_at,reviewer_subject,approved_at)
            values (?,?,?,?,?,?,1,'synthetic-author',?,'UTC',?,'synthetic-reviewer',?)
            """,school,student,intent,UUID.randomUUID(),kind,key,reviewed,recorded,reviewed.atTime(12,0).atOffset(ZoneOffset.UTC));
    }
    private static void assertNoSelect(Connection db)throws Exception{
        for(String table:TABLES.split(","))assertThat(count(db,"select count(*) where has_table_privilege('edu_app',?,'SELECT')",table)).isZero();
    }
    private static Connection owner()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static long count(Connection db,String sql,Object...args)throws Exception{
        try(var p=db.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var rows=p.executeQuery()){rows.next();return rows.getLong(1);}}
    }
    private static void execute(Connection db,String sql,Object...args)throws Exception{
        try(var p=db.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static UUID id(int n){return UUID.fromString("a127f008-8f27-4018-8000-%012d".formatted(n));}
}
