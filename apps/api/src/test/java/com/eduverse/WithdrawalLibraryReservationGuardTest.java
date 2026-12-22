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
@Import(WithdrawalLibraryReservationGuardTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class WithdrawalLibraryReservationGuardTest{
    private static final UUID A=id(1),B=id(2),RACE=id(3),YEAR=id(4),OTHER_YEAR=id(5),CLASS=id(6),OTHER_CLASS=id(7),ROLE=id(8),
        LEARNER=id(9),SIBLING=id(10),FUTURE=id(11),AMBIGUOUS=id(12),DEFAULT=id(13),BOOK=id(14),ALT=id(15),COPY=id(16),ALT_COPY=id(17),
        HOLD=id(18),HOLD_OP=id(19),EXPIRED_LEARNER=id(20),EXPIRED_SIBLING=id(21);
    private static final String OWN="synthetic-library-reservation-cutoff-learner",OTHER="synthetic-library-reservation-cutoff-sibling",
        STAFF="synthetic-library-reservation-cutoff-staff",GUARDIAN="synthetic-library-reservation-cutoff-guardian";
    private static final String TABLES="school_withdrawal_intent,school_withdrawal_intent_revision,school_withdrawal_approval_evidence";
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture only");};}
    }
    @Test void newRequestsRespectExactPlacementAndCutoffWithoutPruningExistingQueueOrCancelReceipts()throws Exception{
        try(var owner=owner()){
            assertNoSelect(owner);
            var ds=new SingleConnectionDataSource(owner,true);
            transaction(ds).executeWithoutResult(status->{
                try{
                    var db=JdbcClient.create(ds);
                    var service=new SchoolLibraryReservationService(db,new SchoolService(db));
                    LocalDate today=db.sql("select (clock_timestamp() at time zone 'UTC')::date").query(LocalDate.class).single();
                    seed(owner,A,today);seed(owner,B,today);
                    execute(owner,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic overlap',?,?)",A,OTHER_YEAR,today.minusDays(15),today.plusDays(15));
                    execute(owner,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic other class','A')",A,OTHER_YEAR,OTHER_CLASS);
                    execute(owner,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",A,OTHER_YEAR,AMBIGUOUS,OTHER_CLASS);
                    approved(owner,A,LEARNER,id(30),"PLACEMENT",today.minusDays(1),today.minusDays(3));
                    approved(owner,A,DEFAULT,id(31),"SCHOOL",today.minusDays(1),today.minusDays(3));
                    approved(owner,A,FUTURE,id(32),"PLACEMENT",today.plusDays(2),today.minusDays(1));
                    hold(owner,A,BOOK,HOLD,LEARNER,HOLD_OP,1,today.minusDays(3),today.plusDays(4));
                    hold(owner,A,ALT,EXPIRED_LEARNER,LEARNER,id(41),1,today.minusDays(9),today.minusDays(2));
                    hold(owner,A,ALT,EXPIRED_SIBLING,SIBLING,id(42),2,today.minusDays(8),today.minusDays(1));
                    role(owner,true);
                    assertThat(service.reserve(actor(DEFAULT),A,ALT,id(43)).created()).isTrue();
                    flags(service,true,false);
                    expect(503,()->service.reserve(OTHER,A,BOOK,id(44)));
                    flags(service,true,true);
                    expect(503,()->service.reserve(OTHER,A,BOOK,id(44)));
                    var prior=service.reserve(OWN,A,BOOK,HOLD_OP);
                    assertThat(prior.created()).isFalse();
                    assertThat(prior.receipt()).isEqualTo(new LibraryReservationReceipt(HOLD,0));
                    assertThat(service.member(OWN,A,null,50,null)).anyMatch(row->row.id().equals(HOLD)&&row.state().equals("READY"));
                    assertThat(service.member(GUARDIAN,A,LEARNER,50,null)).anyMatch(row->row.id().equals(HOLD));
                    expect(404,()->service.reserve(GUARDIAN,A,BOOK,id(45)));
                    role(owner,false);
                    execute(owner,"grant select on "+TABLES+" to edu_app");
                    role(owner,true);
                    expect(409,()->service.reserve(OWN,A,ALT,id(46)));
                    expect(409,()->service.reserve(actor(AMBIGUOUS),A,BOOK,id(47)));
                    expect(409,()->service.reserve(OTHER,A,BOOK,HOLD_OP));
                    assertThat(service.reserve(OWN,A,BOOK,HOLD_OP)).isEqualTo(prior);
                    var sibling=service.reserve(OTHER,A,BOOK,id(44));assertThat(sibling.created()).isTrue();
                    var future=service.reserve(actor(FUTURE),A,BOOK,id(48));assertThat(future.created()).isTrue();
                    assertThat(service.reserve(OWN,B,BOOK,HOLD_OP).created()).isTrue();
                    var queue=service.queue(STAFF,A,BOOK,50,0);
                    assertThat(queue.stream().map(StaffLibraryReservation::studentId)).containsExactly(LEARNER,SIBLING,FUTURE);
                    assertThat(queue.getFirst().state()).isEqualTo("READY");
                    assertThat(queue.get(1).state()).isEqualTo("WAITING");
                    assertThat(queue.get(1).position()).isEqualTo(2);
                    // Ordinary same-learner expiry is only performed as part
                    // of an authorized new request, not wholesale withdrawal pruning.
                    var replacement=service.reserve(OTHER,A,ALT,id(49));assertThat(replacement.created()).isTrue();
                    // Explicit own cancellation remains available after cutoff,
                    // even when prospective evidence is unavailable.
                    role(owner,false);
                    execute(owner,"revoke select on "+TABLES+" from edu_app");
                    role(owner,true);
                    assertThat(service.cancel(OWN,A,BOOK,HOLD,0,false)).isEqualTo(new LibraryReservationReceipt(HOLD,1));
                    assertThat(service.reserve(OWN,A,BOOK,HOLD_OP)).isEqualTo(prior);
                    expect(409,()->service.cancel(OWN,A,BOOK,HOLD,0,false));
                    var after=service.queue(STAFF,A,BOOK,50,0);
                    assertThat(after.stream().map(StaffLibraryReservation::studentId)).containsExactly(SIBLING,FUTURE);
                    assertThat(after.getFirst().state()).isEqualTo("READY");
                    assertThat(service.cancel(STAFF,A,BOOK,sibling.receipt().id(),0,true).revision()).isEqualTo(1);
                    role(owner,false);
                    assertThat(count(owner,"select count(*) from library_reservation where school_id=? and id=? and state='WAITING' and revision=0",A,EXPIRED_LEARNER)).isEqualTo(1);
                    assertThat(count(owner,"select count(*) from library_reservation where school_id=? and id=? and state='EXPIRED' and revision=1",A,EXPIRED_SIBLING)).isEqualTo(1);
                    assertThat(count(owner,"select count(*) from library_reservation where school_id=? and id=? and state='CANCELLED' and revision=1",A,HOLD)).isEqualTo(1);
                    assertThat(count(owner,"select count(*) from library_reservation where school_id=? and student_id=?",A,AMBIGUOUS)).isZero();
                    assertThat(count(owner,"select count(*) from library_reservation where school_id=?",A)).isEqualTo(7);
                    assertThat(count(owner,"select count(*) from library_reservation where school_id=?",B)).isEqualTo(1);
                    assertThat(count(owner,"select count(*) from audit_event where school_id=? and action='library.reservation.requested'",A)).isEqualTo(4);
                    assertThat(count(owner,"select count(*) from audit_event where school_id=? and action='library.reservation.cancelled'",A)).isEqualTo(2);
                    assertThat(count(owner,"select count(*) from library_loan where school_id in (?,?)",A,B)).isZero();
                }catch(Exception failure){throw new IllegalStateException(failure);}
                finally{status.setRollbackOnly();}
            });
        }
        try(var owner=owner()){
            assertNoSelect(owner);assertThat(count(owner,"select count(*) from school where id in (?,?)",A,B)).isZero();
        }
    }

    @Test void realCutoverBeforeModuleAndLateStudentFkMembershipLossRollBackNativeExpiryAndRequest()throws Exception{
        try(var setup=owner()){
            setup.setAutoCommit(false);LocalDate today=LocalDate.now(ZoneOffset.UTC);seed(setup,RACE,today);
            hold(setup,RACE,BOOK,EXPIRED_LEARNER,LEARNER,id(60),1,today.minusDays(9),today.minusDays(2));
            setup.commit();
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
                                    execute(owner,"grant select on "+TABLES+" to edu_app");role(owner,true);
                                }catch(Exception ex){throw new IllegalStateException(ex);}
                                var db=JdbcClient.create(ds);
                                var service=new SchoolLibraryReservationService(db,new SchoolService(db));flags(service,true,true);
                                service.reserve(OWN,RACE,BOOK,id(61));
                            }finally{status.setRollbackOnly();}
                        }));
                        return denial.getStatusCode().value();
                    }
                });
                try{
                    await(gate,"enrollment_cutover_lock");
                    assertThat(count(gate,"select case when pg_try_advisory_xact_lock(hashtextextended(?,0)) then 1 else 0 end","eduverse:school-module:"+RACE+":library")).isEqualTo(1);
                    gate.rollback();
                    await(student,"insert into library_reservation");
                    try(var other=owner()){execute(other,"update school_membership set active=false where school_id=? and subject=?",RACE,OWN);}
                }finally{gate.rollback();student.rollback();}
                assertThat(pending.get(15,TimeUnit.SECONDS)).isEqualTo(404);
            }
            try(var owner=owner()){
                assertNoSelect(owner);
                assertThat(count(owner,"select count(*) from library_reservation where school_id=?",RACE)).isEqualTo(1);
                assertThat(count(owner,"select count(*) from library_reservation where school_id=? and id=? and state='WAITING' and revision=0",RACE,EXPIRED_LEARNER)).isEqualTo(1);
                assertThat(count(owner,"select count(*) from audit_event where school_id=?",RACE)).isZero();
            }
        }finally{
            try(var owner=owner()){
                owner.setAutoCommit(false);
                for(String table:List.of("library_reservation","library_copy","library_book","membership_role","role_permission","school_role","guardian_relationship","student_account","school_membership","student_placement","student","academic_class","academic_year","school_module_setting"))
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
    private static TransactionTemplate transaction(SingleConnectionDataSource ds){
        var result=new TransactionTemplate(new DataSourceTransactionManager(ds));
        result.setIsolationLevel(TransactionDefinition.ISOLATION_READ_COMMITTED);return result;
    }
    private static void flags(SchoolLibraryReservationService service,boolean local,boolean cross){
        ReflectionTestUtils.setField(service,"withdrawalLibraryReservationGuardEnabled",local);
        ReflectionTestUtils.setField(service,"withdrawalCrossDomainGatesApproved",cross);
    }
    private static void expect(int status,Runnable action){
        var denied=assertThrows(ResponseStatusException.class,action::run);
        assertThat(denied.getStatusCode().value()).isEqualTo(status);
    }
    private static void role(Connection db,boolean app)throws Exception{execute(db,app?"set local role edu_app":"reset role");}
    private static String actor(UUID student){return student.equals(LEARNER)?OWN:student.equals(SIBLING)?OTHER:"synthetic-reservation-cutoff-"+student.toString().substring(34);}
    private static void seed(Connection db,UUID school,LocalDate today)throws Exception{
        execute(db,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic reservation cutoff','#164E63','UTC','en-IN',false)",school,"synthetic-reservation-cutoff-"+school.toString().substring(34));
        execute(db,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',?,?)",school,YEAR,today.minusDays(30),today.plusDays(30));
        execute(db,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A')",school,YEAR,CLASS);
        for(UUID student:List.of(LEARNER,SIBLING,FUTURE,AMBIGUOUS,DEFAULT)){
            execute(db,"insert into student(school_id,id,student_number,display_name) values (?,?,?,'Synthetic learner')",school,student,"SYNTH-"+student.toString().substring(34));
            execute(db,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,YEAR,student,CLASS);
            execute(db,"insert into school_membership(school_id,subject) values (?,?)",school,actor(student));
            execute(db,"insert into student_account(school_id,student_id,subject,linked_at) values (?,?,?,?)",school,student,actor(student),today.minusDays(15).atTime(9,0).atOffset(ZoneOffset.UTC));
        }
        execute(db,"insert into school_membership(school_id,subject) values (?,?),(?,?)",school,STAFF,school,GUARDIAN);
        execute(db,"insert into guardian_relationship(school_id,student_id,subject,verified_at) values (?,?,?,?)",school,LEARNER,GUARDIAN,today.minusDays(15).atTime(10,0).atOffset(ZoneOffset.UTC));
        execute(db,"insert into school_role(school_id,id,label) values (?,?,'Synthetic library manager')",school,ROLE);
        execute(db,"insert into membership_role values (?,?,?)",school,STAFF,ROLE);
        for(String permission:List.of("library_reservations.staff.read","library_reservations.staff.manage"))
            execute(db,"insert into role_permission values (?,?,?)",school,ROLE,permission);
        execute(db,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'library_reservations',true,1)",school);
        execute(db,"insert into library_book(school_id,id,title,state,revision) values (?,?,'Synthetic book','PUBLISHED',1),(?,?,'Synthetic alt','PUBLISHED',1)",school,BOOK,school,ALT);
        execute(db,"insert into library_copy(school_id,book_id,id,accession_code,status) values (?,?,?,'SYNTH-1','ACTIVE'),(?,?,?,'SYNTH-2','ACTIVE')",school,BOOK,COPY,school,ALT,ALT_COPY);
    }
    private static void hold(Connection db,UUID school,UUID book,UUID id,UUID student,UUID operation,long ordinal,LocalDate requested,LocalDate expires)throws Exception{
        execute(db,"""
            insert into library_reservation(school_id,book_id,id,student_id,actor_subject,linked_at,operation_id,ordinal,requested_at,expires_at,expires_on)
            select ?,?,?,?,?,linked_at,?,?,?,?,? from student_account where school_id=? and student_id=?
            """,school,book,id,student,actor(student),operation,ordinal,requested.atTime(9,0).atOffset(ZoneOffset.UTC),
            expires.atStartOfDay().atOffset(ZoneOffset.UTC),expires,school,student);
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
    private static UUID id(int n){return UUID.fromString("a127f009-8f27-4018-8000-%012d".formatted(n));}
}
