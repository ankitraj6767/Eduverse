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
@Import(WithdrawalConferenceBookingGuardTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class WithdrawalConferenceBookingGuardTest{
    private static final UUID A=id(1),B=id(2),RACE_BOOK=id(3),RACE_MOVE=id(4),YEAR=id(5),OTHER_YEAR=id(6),CLS=id(7),OTHER_CLS=id(8),
        CHILD=id(9),SIBLING=id(10),EXITED=id(11),SOURCE=id(12),PRE=id(13),ON=id(14),AFTER=id(15),PRE_ALT=id(16),
        OTHER_YEAR_SLOT=id(17),SIBLING_SLOT=id(18),EXITED_SOURCE=id(19),EXITED_DEST=id(20),EXITED_NEW=id(21),EXITED_LEGACY=id(22),OLD=id(23),OTHER_YEAR_EXIT=id(24),CROSS_LATE=id(25),CROSS_EARLY=id(26),CROSS_INTERVAL=id(27),END_EXACT=id(28);
    private static final String GUARDIAN="synthetic-ptc-withdrawal-guardian",TEACHER="synthetic-ptc-withdrawal-educator",ALT_TEACHER="synthetic-ptc-withdrawal-alt-educator";
    private static final String TABLES="school_withdrawal_intent,school_withdrawal_intent_revision,school_withdrawal_approval_evidence";
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture only");};}
    }
    @Test void stagedExactScheduledCutoffPreservesLegacyBookingsHistoryAndIndependentYearSiblingPeer()throws Exception{
        try(var owner=owner()){
            assertNoSelect(owner);
            var ds=new SingleConnectionDataSource(owner,true);
            transaction(ds).executeWithoutResult(status->{
                try{
                    var db=JdbcClient.create(ds);var service=service(db);
                    LocalDate today=db.sql("select (clock_timestamp() at time zone 'UTC')::date").query(LocalDate.class).single();
                    seed(owner,A,today);seed(owner,B,today);
                    approved(owner,A,CHILD,id(30),"PLACEMENT",today.plusDays(3),today.minusDays(1));
                    approved(owner,A,EXITED,id(31),"SCHOOL",today.minusDays(1),today.minusDays(3));
                    // A later school timezone must not shift the immutable
                    // reviewed cutoff or recast a V55 stored service date.
                    execute(owner,"update school set timezone='Asia/Kolkata' where id=?",A);
                    role(owner,true);
                    var original=service.book(GUARDIAN,A,CHILD,SOURCE).booking();
                    var exited=service.book(GUARDIAN,A,EXITED,EXITED_SOURCE).booking();
                    var exitedReview=service.reviewMove(GUARDIAN,A,EXITED,exited.id(),EXITED_DEST);
                    var exitedMove=service.move(GUARDIAN,A,EXITED,exited.id(),EXITED_DEST,exitedReview.fingerprint());
                    assertThat(exitedMove.created()).isTrue();
                    var legacy=service.book(GUARDIAN,A,EXITED,EXITED_LEGACY).booking();
                    var exitDayMove=service.reviewMove(GUARDIAN,A,CHILD,original.id(),ON);
                    flags(service,true,false);
                    expect(503,()->service.book(GUARDIAN,A,CHILD,PRE));
                    expect(503,()->service.move(GUARDIAN,A,CHILD,original.id(),ON,exitDayMove.fingerprint()));
                    flags(service,true,true);
                    expect(503,()->service.book(GUARDIAN,A,CHILD,PRE));
                    // Exact previously recorded booking and move remain
                    // readable under current native guardian authority, not
                    // prospective withdrawal SELECT permissions.
                    assertThat(service.book(GUARDIAN,A,EXITED,EXITED_LEGACY).created()).isFalse();
                    assertThat(service.move(GUARDIAN,A,EXITED,exited.id(),EXITED_DEST,exitedReview.fingerprint()).created()).isFalse();
                    assertThat(service.reviewMove(GUARDIAN,A,EXITED,exited.id(),EXITED_DEST).recordedReceipt()).isEqualTo(exitedMove.receipt());
                    role(owner,false);execute(owner,"grant select on "+TABLES+" to edu_app");role(owner,true);
                    // PRE is 23:00 UTC on the previous stored service day;
                    // current Asia/Kolkata interpretation would be the first
                    // excluded date, but the recorded V55 zone/day control.
                    assertThat(service.book(GUARDIAN,A,CHILD,PRE).created()).isTrue();
                    // Immutable reviewed zone UTC: a prior local date in New
                    // York can start after UTC onset, and cutoff-local-date
                    // in Tokyo can start before it. Compare actual instants.
                    expect(409,()->service.book(GUARDIAN,A,CHILD,CROSS_LATE));
                    assertThat(service.book(GUARDIAN,A,CHILD,CROSS_EARLY).created()).isTrue();
                    // Tokyo same local date: 08:50-09:10 spans the frozen
                    // reviewed UTC midnight. The half-open exact-end slot
                    // 08:40-09:00 ends exactly at that instant and is valid.
                    expect(409,()->service.book(GUARDIAN,A,CHILD,CROSS_INTERVAL));
                    var crossingMove=service.reviewMove(GUARDIAN,A,CHILD,original.id(),CROSS_INTERVAL);
                    expect(409,()->service.move(GUARDIAN,A,CHILD,original.id(),CROSS_INTERVAL,crossingMove.fingerprint()));
                    assertThat(service.mine(GUARDIAN,A,CHILD,50,null)).anyMatch(row->row.id().equals(original.id())&&row.active());
                    assertThat(service.book(GUARDIAN,A,CHILD,END_EXACT).created()).isTrue();
                    var exactScope=new WithdrawalParticipationEvidence.Scope(A,CHILD,YEAR,CLS);
                    var frozen=today.plusDays(3).atStartOfDay().atOffset(ZoneOffset.UTC).toInstant();
                    assertThat(WithdrawalParticipationEvidence.onExclusiveIntervalEnd(db,exactScope,frozen))
                        .isEqualTo(WithdrawalParticipationEvidence.Observation.BEFORE_RECORDED_CUTOFF);
                    assertThat(WithdrawalParticipationEvidence.onExclusiveIntervalEnd(db,exactScope,frozen.plusNanos(1)))
                        .isEqualTo(WithdrawalParticipationEvidence.Observation.EXCLUDED_BY_CUTOFF);
                    expect(409,()->service.book(GUARDIAN,A,CHILD,ON));
                    expect(409,()->service.book(GUARDIAN,A,CHILD,AFTER));
                    expect(409,()->service.move(GUARDIAN,A,CHILD,original.id(),ON,exitDayMove.fingerprint()));
                    assertThat(service.mine(GUARDIAN,A,CHILD,50,null)).anyMatch(row->row.id().equals(original.id())&&row.active());
                    var allowedReview=service.reviewMove(GUARDIAN,A,CHILD,original.id(),PRE_ALT);
                    var allowed=service.move(GUARDIAN,A,CHILD,original.id(),PRE_ALT,allowedReview.fingerprint());
                    assertThat(allowed.created()).isTrue();
                    assertThat(service.book(GUARDIAN,A,CHILD,OTHER_YEAR_SLOT).created()).isTrue();
                    assertThat(service.book(GUARDIAN,A,SIBLING,SIBLING_SLOT).created()).isTrue();
                    assertThat(service.book(GUARDIAN,B,CHILD,AFTER).created()).isTrue();
                    expect(409,()->service.book(GUARDIAN,A,EXITED,EXITED_NEW));
                    expect(409,()->service.book(GUARDIAN,A,EXITED,OTHER_YEAR_EXIT));
                    role(owner,false);execute(owner,"revoke select on "+TABLES+" from edu_app");role(owner,true);
                    assertThat(service.cancelBooking(GUARDIAN,A,EXITED,legacy.id()).active()).isFalse();
                    assertThat(service.cancelBooking(GUARDIAN,A,EXITED,exitedMove.receipt().destinationBookingId()).active()).isFalse();
                    assertThat(service.move(GUARDIAN,A,EXITED,exited.id(),EXITED_DEST,exitedReview.fingerprint()).receipt().destinationCancelled()).isTrue();
                    assertThat(service.move(GUARDIAN,A,CHILD,original.id(),PRE_ALT,allowedReview.fingerprint()).receipt()).isEqualTo(allowed.receipt());
                    role(owner,false);
                    assertThat(count(owner,"select count(*) from school_conference_booking where school_id=? and slot_id in (?,?,?,?,?,?)",A,ON,AFTER,EXITED_NEW,OTHER_YEAR_EXIT,CROSS_LATE,CROSS_INTERVAL)).isZero();
                    assertThat(count(owner,"select count(*) from audit_event where school_id=? and action='conferences.reservation.rescheduled'",A)).isEqualTo(2);
                    assertThat(count(owner,"select count(*) from school_conference_booking where school_id=? and slot_id=? and cancelled_at is null",A,PRE_ALT)).isEqualTo(1);
                    assertThat(count(owner,"select count(*) from school_conference_booking where school_id=? and id=? and cancelled_at is not null",A,original.id())).isEqualTo(1);
                    assertThat(count(owner,"select count(*) from school_conference_booking where school_id=? and id=? and cancelled_at is not null",A,legacy.id())).isEqualTo(1);
                    assertThat(count(owner,"select count(*) from guardian_relationship where school_id=? and revoked_at is null",A)).isEqualTo(3);
                }catch(Exception failure){throw new IllegalStateException(failure);}
                finally{status.setRollbackOnly();}
            });
        }
        try(var owner=owner()){assertNoSelect(owner);assertThat(count(owner,"select count(*) from school where id in (?,?)",A,B)).isZero();}
    }
    @Test void actualCutoverWaitBeforeConferenceLocksAndLateGuardianLossRollBackNewBookAndMove()throws Exception{
        String fingerprint;
        try(var setup=owner()){
            setup.setAutoCommit(false);
            LocalDate today=LocalDate.now(ZoneOffset.UTC);
            seed(setup,RACE_BOOK,today);seed(setup,RACE_MOVE,today);
            execute(setup,"insert into school_conference_booking(school_id,id,slot_id,student_id,guardian_subject) values (?,?,?,?,?)",
                RACE_MOVE,OLD,SOURCE,CHILD,GUARDIAN);
            execute(setup,"update school_conference_slot set revision=1 where school_id=? and id=?",RACE_MOVE,SOURCE);
            setup.commit();
        }
        try{
            try(var owner=owner()){
                var ds=new SingleConnectionDataSource(owner,true);
                fingerprint=transaction(ds).execute(status->{
                    try{role(owner,true);return service(JdbcClient.create(ds)).reviewMove(GUARDIAN,RACE_MOVE,CHILD,OLD,PRE_ALT).fingerprint();}
                    catch(Exception failure){throw new IllegalStateException(failure);}
                    finally{status.setRollbackOnly();}
                });
            }
            for(UUID school:List.of(RACE_BOOK,RACE_MOVE)){
                try(var gate=owner();var student=owner();var worker=Executors.newSingleThreadExecutor()){
                    gate.setAutoCommit(false);student.setAutoCommit(false);
                    execute(gate,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:enrollment-cutover:"+school);
                    execute(student,"select id from student where school_id=? and id=? for update",school,CHILD);
                    var pending=worker.submit(()->{
                        try(var owner=owner()){
                            var ds=new SingleConnectionDataSource(owner,true);
                            var denied=assertThrows(ResponseStatusException.class,()->transaction(ds).executeWithoutResult(status->{
                                try{
                                    try{execute(owner,"grant select on "+TABLES+" to edu_app");role(owner,true);}
                                    catch(Exception failure){throw new IllegalStateException(failure);}
                                    var service=service(JdbcClient.create(ds));flags(service,true,true);
                                    if(school.equals(RACE_BOOK))service.book(GUARDIAN,school,CHILD,PRE_ALT);
                                    else service.move(GUARDIAN,school,CHILD,OLD,PRE_ALT,fingerprint);
                                }finally{status.setRollbackOnly();}
                            }));
                            return denied.getStatusCode().value();
                        }
                    });
                    try{
                        await(gate,"enrollment_cutover_lock");
                        for(String key:List.of("eduverse:school-module:"+school+":conferences","eduverse:conference:guardian:"+school+":"+GUARDIAN,
                            "eduverse:conference:learner:"+school+":"+CHILD,"eduverse:class-staff:"+school+":"+YEAR+":"+CLS+":"+TEACHER))
                            assertThat(count(gate,"select case when pg_try_advisory_xact_lock(hashtextextended(?,0)) then 1 else 0 end",key)).isEqualTo(1);
                        gate.rollback();
                        await(student,"insert into school_conference_booking");
                        try(var other=owner()){execute(other,"update school_membership set active=false where school_id=? and subject=?",school,GUARDIAN);}
                    }finally{gate.rollback();student.rollback();}
                    assertThat(pending.get(15,TimeUnit.SECONDS)).isEqualTo(404);
                }
                try(var owner=owner()){
                    assertNoSelect(owner);
                    assertThat(count(owner,"select count(*) from school_conference_booking where school_id=? and slot_id=?",school,PRE_ALT)).isZero();
                    assertThat(count(owner,"select revision from school_conference_slot where school_id=? and id=?",school,PRE_ALT)).isZero();
                    assertThat(count(owner,"select count(*) from audit_event where school_id=?",school)).isZero();
                    if(school.equals(RACE_MOVE)){
                        assertThat(count(owner,"select count(*) from school_conference_booking where school_id=? and id=? and cancelled_at is null",school,OLD)).isEqualTo(1);
                        assertThat(count(owner,"select revision from school_conference_slot where school_id=? and id=?",school,SOURCE)).isEqualTo(1);
                    }
                }
            }
        }finally{
            try(var owner=owner()){
                owner.setAutoCommit(false);
                for(UUID school:List.of(RACE_BOOK,RACE_MOVE)){
                    for(String table:List.of("school_conference_booking","school_conference_slot","guardian_relationship","class_staff",
                        "student_placement","student","school_membership","academic_class","academic_year","school_module_setting"))
                        execute(owner,"delete from "+table+" where school_id=?",school);
                    execute(owner,"delete from school where id=?",school);
                }
                owner.commit();
            }
        }
    }
    private static SchoolConferenceService service(JdbcClient db){
        var schools=new SchoolService(db);return new SchoolConferenceService(db,schools,new ClassStaffService(db,schools));
    }
    private static void seed(Connection db,UUID school,LocalDate today)throws Exception{
        execute(db,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic PTC cutoff','#164E63','UTC','en-IN',false)",school,"synthetic-ptc-cutoff-"+school.toString().substring(34));
        execute(db,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'conferences',true,1)",school);
        execute(db,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',?,?),(?,?,'Synthetic other year',?,?)",school,YEAR,today.minusDays(20),today.plusDays(20),school,OTHER_YEAR,today.minusDays(15),today.plusDays(25));
        execute(db,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A'),(?,?,?,'Synthetic other class','B')",school,YEAR,CLS,school,OTHER_YEAR,OTHER_CLS);
        execute(db,"insert into school_membership(school_id,subject) values (?,?),(?,?),(?,?)",school,GUARDIAN,school,TEACHER,school,ALT_TEACHER);
        execute(db,"insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values (?,?,?,?,false),(?,?,?,?,false),(?,?,?,?,false)",school,YEAR,CLS,TEACHER,school,OTHER_YEAR,OTHER_CLS,TEACHER,school,YEAR,CLS,ALT_TEACHER);
        for(UUID child:List.of(CHILD,SIBLING,EXITED)){
            execute(db,"insert into student(school_id,id,student_number,display_name) values (?,?,?,'Synthetic learner')",school,child,"SYN-"+child.toString().substring(30));
            execute(db,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?),(?,?,?,?)",school,YEAR,child,CLS,school,OTHER_YEAR,child,OTHER_CLS);
            execute(db,"insert into guardian_relationship(school_id,student_id,subject,verified_at) values (?,?,?,?)",school,child,GUARDIAN,today.minusDays(10).atTime(10,0).atOffset(ZoneOffset.UTC));
        }
        slot(db,school,SOURCE,YEAR,CLS,today.plusDays(1),9);
        slot(db,school,PRE,YEAR,CLS,today.plusDays(2),23);
        slot(db,school,ON,YEAR,CLS,today.plusDays(3),9);
        slot(db,school,AFTER,YEAR,CLS,today.plusDays(4),9);
        slot(db,school,PRE_ALT,YEAR,CLS,today.plusDays(2),10);
        slot(db,school,OTHER_YEAR_SLOT,OTHER_YEAR,OTHER_CLS,today.plusDays(4),11);
        slot(db,school,OTHER_YEAR_EXIT,OTHER_YEAR,OTHER_CLS,today.plusDays(4),15);
        slot(db,school,SIBLING_SLOT,YEAR,CLS,today.plusDays(4),12);
        slot(db,school,EXITED_SOURCE,YEAR,CLS,today.plusDays(1),13);
        slot(db,school,EXITED_DEST,YEAR,CLS,today.plusDays(2),13);
        slot(db,school,EXITED_NEW,YEAR,CLS,today.plusDays(4),13);
        slot(db,school,EXITED_LEGACY,YEAR,CLS,today.plusDays(4),14);
        zonedSlot(db,school,CROSS_LATE,YEAR,CLS,today.plusDays(2),21,0,"America/New_York");
        zonedSlot(db,school,CROSS_EARLY,YEAR,CLS,today.plusDays(3),0,30,"Asia/Tokyo");
        // Distinct assigned educators keep the fixtures compatible with
        // native nonoverlapping educator planning despite these test slots
        // straddling the same absolute cutoff.
        zonedSlot(db,school,CROSS_INTERVAL,YEAR,CLS,today.plusDays(3),8,50,"Asia/Tokyo",TEACHER);
        zonedSlot(db,school,END_EXACT,YEAR,CLS,today.plusDays(3),8,40,"Asia/Tokyo",ALT_TEACHER);
    }
    private static void slot(Connection db,UUID school,UUID id,UUID year,UUID cls,LocalDate day,int hour)throws Exception{
        zonedSlot(db,school,id,year,cls,day,hour,0,"UTC");
    }
    private static void zonedSlot(Connection db,UUID school,UUID id,UUID year,UUID cls,LocalDate day,int hour,int minute,String zone)throws Exception{
        zonedSlot(db,school,id,year,cls,day,hour,minute,zone,TEACHER);
    }
    private static void zonedSlot(Connection db,UUID school,UUID id,UUID year,UUID cls,LocalDate day,int hour,int minute,String zone,String educator)throws Exception{
        var start=day.atTime(hour,minute).atZone(java.time.ZoneId.of(zone)).toOffsetDateTime();
        execute(db,"insert into school_conference_slot(school_id,year_id,class_id,id,facilitator_subject,facilitator_label,label,timezone,service_on,starts_at,ends_at) values (?,?,?,?,?,'Synthetic educator','Synthetic meeting',?,?,?,?)",
            school,year,cls,id,educator,zone,day,start,start.plusMinutes(20));
    }
    private static void approved(Connection db,UUID school,UUID student,UUID intent,String kind,LocalDate effective,LocalDate reviewed)throws Exception{
        boolean placement=kind.equals("PLACEMENT");UUID key=placement?YEAR:student;
        execute(db,"insert into school_withdrawal_intent(school_id,student_id,id,scope,scope_key,year_id,class_id) values (?,?,?,?,?,?,?)",school,student,intent,kind,key,placement?YEAR:null,placement?CLS:null);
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
    private static void await(Connection blocker,String query)throws Exception{
        long pid=count(blocker,"select pg_backend_pid()"),deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(blocker,"select count(*) from pg_stat_activity where ?=any(pg_blocking_pids(pid)) and query ilike ?",pid,"%"+query+"%")==0){
            if(System.nanoTime()>=deadline)throw new AssertionError("No expected wait: "+query);
            Thread.sleep(25);execute(blocker,"select pg_stat_clear_snapshot()");
        }
    }
    private static TransactionTemplate transaction(SingleConnectionDataSource ds){
        var result=new TransactionTemplate(new DataSourceTransactionManager(ds));result.setIsolationLevel(TransactionDefinition.ISOLATION_READ_COMMITTED);return result;
    }
    private static void flags(SchoolConferenceService service,boolean local,boolean cross){
        ReflectionTestUtils.setField(service,"withdrawalConferenceBookingGuardEnabled",local);
        ReflectionTestUtils.setField(service,"withdrawalCrossDomainGatesApproved",cross);
    }
    private static void expect(int status,Runnable action){assertThat(assertThrows(ResponseStatusException.class,action::run).getStatusCode().value()).isEqualTo(status);}
    private static void role(Connection db,boolean app)throws Exception{execute(db,app?"set local role edu_app":"reset role");}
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
    private static UUID id(int n){return UUID.fromString("a127f011-8f27-4018-8000-%012d".formatted(n));}
}
