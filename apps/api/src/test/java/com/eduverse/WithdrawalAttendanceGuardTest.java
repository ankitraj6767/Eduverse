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
@Import(WithdrawalAttendanceGuardTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class WithdrawalAttendanceGuardTest {
    private static final UUID A=id(1),B=id(2),LEARNER=id(3),SIBLING=id(4),FUTURE=id(5),YEAR=id(6),CLASS=id(7),PEER=id(8),
        ROLE=id(9),OLD_OPERATION=id(10),NEW_OPERATION=id(11),INTENT=id(12),FUTURE_INTENT=id(13);
    private static final String ACTOR="synthetic-withdrawal-attendance-manager";
    private static final String TABLES="school_withdrawal_intent,school_withdrawal_intent_revision,school_withdrawal_approval_evidence";
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic scoped database only");};}
    }
    @Test void exactCutoffProtectsNewDirectAndReviewedWritesWithoutChangingHistoricalReceipt()throws Exception{
        fixture((owner,db,service,today)->{
            seed(owner,A,today);seed(owner,B,today);
            role(owner,true);
            // Both flags default off on the manually constructed legacy
            // service; the existing writer does not need V127 privileges.
            var original=new ReviewedAttendanceInput(OLD_OPERATION,List.of(item(LEARNER,0,"PRESENT")));
            var first=service.reviewedBatch(ACTOR,A,YEAR,CLASS,today.minusDays(4),original);
            assertThat(first.replayed()).isFalse();
            assertThat(first.receipt().appliedCount()).isEqualTo(1);
            flags(service,true,false);
            expect(503,()->service.mark(ACTOR,A,YEAR,CLASS,today.minusDays(3),SIBLING,new AttendanceInput("PRESENT",0L)));
            flags(service,true,true);
            expect(503,()->service.mark(ACTOR,A,YEAR,CLASS,today.minusDays(3),SIBLING,new AttendanceInput("PRESENT",0L)));
            // Historical verification and exact committed replay remain
            // available even when the prospective ACL is absent.
            assertThat(service.verifyReviewedBatch(ACTOR,A,YEAR,CLASS,today.minusDays(4),original).receipt()).isEqualTo(first.receipt());
            assertThat(service.reviewedBatch(ACTOR,A,YEAR,CLASS,today.minusDays(4),original).replayed()).isTrue();
            role(owner,false);
            // First excluded day yesterday; direct backfill dates before
            // that day also fail after the fixed stored onset.
            approved(owner,A,LEARNER,INTENT,"PLACEMENT",today.minusDays(1),today.minusDays(3));
            // Another learner's future reviewed evidence is not yet cut off.
            approved(owner,A,FUTURE,FUTURE_INTENT,"SCHOOL",today.plusDays(2),today.minusDays(1));
            execute(owner,"grant select on "+TABLES+" to edu_app");
            role(owner,true);
            flags(service,false,false);
            assertThat(service.mark(ACTOR,A,YEAR,CLASS,today.minusDays(5),LEARNER,new AttendanceInput("PRESENT",0L)).revision()).isEqualTo(1);
            flags(service,true,true);
            expect(409,()->service.mark(ACTOR,A,YEAR,CLASS,today.minusDays(2),LEARNER,new AttendanceInput("PRESENT",0L)));
            expect(409,()->service.mark(ACTOR,A,YEAR,CLASS,today.minusDays(1),LEARNER,new AttendanceInput("PRESENT",0L)));
            expect(409,()->service.mark(ACTOR,A,YEAR,CLASS,today,LEARNER,new AttendanceInput("PRESENT",0L)));
            expect(409,()->service.mark(ACTOR,A,YEAR,CLASS,today.minusDays(4),LEARNER,new AttendanceInput("ABSENT",1L)));
            var mixed=new AttendanceBatchInput(List.of(item(SIBLING,0,"PRESENT"),item(LEARNER,0,"ABSENT")));
            expect(409,()->service.batch(ACTOR,A,YEAR,CLASS,today,mixed));
            expect(409,()->service.reviewedBatch(ACTOR,A,YEAR,CLASS,today,new ReviewedAttendanceInput(NEW_OPERATION,mixed.marks())));
            assertThat(service.verifyReviewedBatch(ACTOR,A,YEAR,CLASS,today.minusDays(4),original).receipt()).isEqualTo(first.receipt());
            assertThat(service.reviewedBatch(ACTOR,A,YEAR,CLASS,today.minusDays(4),original).receipt()).isEqualTo(first.receipt());
            assertThat(service.verifyReviewedBatch(ACTOR,A,YEAR,CLASS,today,new ReviewedAttendanceInput(NEW_OPERATION,mixed.marks())).receipt()).isNull();
            // The prior direct mark and both historical receipt surfaces are
            // intact. Sibling, future evidence and same IDs in peer are independent.
            assertThat(service.list(ACTOR,A,YEAR,CLASS,today.minusDays(4),50,null)).containsExactly(new AttendanceMark(LEARNER,AttendanceStatus.PRESENT,1));
            assertThat(service.batch(ACTOR,A,YEAR,CLASS,today,new AttendanceBatchInput(List.of(item(SIBLING,0,"PRESENT"),item(FUTURE,0,"LATE")))).marks()).hasSize(2);
            assertThat(service.mark(ACTOR,B,YEAR,CLASS,today,LEARNER,new AttendanceInput("PRESENT",0L)).revision()).isEqualTo(1);
            expect(404,()->service.mark(ACTOR,A,YEAR,PEER,today,LEARNER,new AttendanceInput("PRESENT",0L)));
            role(owner,false);
            assertThat(count(owner,"select count(*) from class_attendance where school_id=?",A)).isEqualTo(4);
            assertThat(count(owner,"select count(*) from class_attendance where school_id=?",B)).isEqualTo(1);
            assertThat(count(owner,"select count(*) from reviewed_attendance_receipt where school_id=?",A)).isEqualTo(1);
            assertThat(count(owner,"select count(*) from audit_event where school_id=? and action='academic.attendance.marked'",A)).isEqualTo(4);
        });
    }

    @Test void realExclusiveCutoverWaitPrecedesDomainLocksAndPeerRemainsIndependent()throws Exception{
        try(var blocker=owner();var worker=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            execute(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:enrollment-cutover:"+A);
            var pending=worker.submit(()->{
                fixture((owner,db,service,today)->{
                    seed(owner,A,today);seed(owner,B,today);
                    approved(owner,A,LEARNER,INTENT,"PLACEMENT",today.minusDays(1),today.minusDays(3));
                    execute(owner,"grant select on "+TABLES+" to edu_app");
                    role(owner,true);flags(service,true,true);
                    assertThat(service.mark(ACTOR,B,YEAR,CLASS,today,LEARNER,new AttendanceInput("PRESENT",0L)).revision()).isEqualTo(1);
                    expect(409,()->service.mark(ACTOR,A,YEAR,CLASS,today,LEARNER,new AttendanceInput("PRESENT",0L)));
                    role(owner,false);
                    assertThat(count(owner,"select count(*) from class_attendance where school_id=?",A)).isZero();
                    assertThat(count(owner,"select count(*) from audit_event where school_id=?",A)).isZero();
                    assertThat(count(owner,"select count(*) from class_attendance where school_id=?",B)).isEqualTo(1);
                });
                return true;
            });
            try{
                long pid=count(blocker,"select pg_backend_pid()");
                long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
                while(count(blocker,"select count(*) from pg_stat_activity where ?=any(pg_blocking_pids(pid)) and query like '%enrollment_cutover_lock%'",pid)==0){
                    if(System.nanoTime()>=deadline)throw new AssertionError("No prospective enrollment cutover lock wait");
                    Thread.sleep(25);execute(blocker,"select pg_stat_clear_snapshot()");
                }
                // Existing attendance and class-staff keys for A must
                // still be available while its prospective writer waits.
                assertThat(count(blocker,"select case when pg_try_advisory_xact_lock(hashtextextended(?,0)) then 1 else 0 end","eduverse:class-staff:"+A+":"+YEAR+":"+CLASS+":"+ACTOR)).isEqualTo(1);
            }finally{blocker.rollback();}
            assertThat(pending.get(15,TimeUnit.SECONDS)).isTrue();
        }
    }

    @FunctionalInterface interface Work { void run(Connection owner,JdbcClient db,AttendanceService service,LocalDate today)throws Exception; }
    private void fixture(Work work)throws Exception{
        try(var owner=owner()){
            assertNoSelect(owner);
            var ds=new SingleConnectionDataSource(owner,true);
            var template=new TransactionTemplate(new DataSourceTransactionManager(ds));
            template.setIsolationLevel(TransactionDefinition.ISOLATION_READ_COMMITTED);
            template.executeWithoutResult(status->{
                try{
                    var db=JdbcClient.create(ds);var schools=new SchoolService(db);
                    var service=new AttendanceService(db,schools,new ClassStaffService(db,schools));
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
    private static void flags(AttendanceService service,boolean local,boolean cross){
        ReflectionTestUtils.setField(service,"withdrawalAttendanceGuardEnabled",local);
        ReflectionTestUtils.setField(service,"withdrawalCrossDomainGatesApproved",cross);
    }
    private static AttendanceBatchItem item(UUID student,long revision,String state){return new AttendanceBatchItem(student,state,revision);}
    private static void expect(int status,Runnable action){
        var denied=assertThrows(ResponseStatusException.class,action::run);
        assertThat(denied.getStatusCode().value()).isEqualTo(status);
    }
    private static void role(Connection db,boolean app)throws Exception{execute(db,app?"set local role edu_app":"reset role");}
    private static void seed(Connection db,UUID school,LocalDate today)throws Exception{
        execute(db,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic attendance cutoff','#164E63','UTC','en-IN',false)",
            school,"synthetic-withdrawal-attendance-"+school.toString().substring(34));
        execute(db,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',?,?)",school,YEAR,today.minusDays(30),today.plusDays(30));
        execute(db,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A'),(?,?,?,'Synthetic class','B')",school,YEAR,CLASS,school,YEAR,PEER);
        for(UUID student:List.of(LEARNER,SIBLING,FUTURE)){
            execute(db,"insert into student(school_id,id,student_number,display_name) values (?,?,?,'Synthetic learner')",school,student,"SYNTH-"+student.toString().substring(34));
            execute(db,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,YEAR,student,CLASS);
        }
        execute(db,"insert into school_membership(school_id,subject) values (?,?)",school,ACTOR);
        execute(db,"insert into school_role(school_id,id,label) values (?,?,'Synthetic attendance manager')",school,ROLE);
        execute(db,"insert into role_permission(school_id,role_id,permission) values (?,?,'attendance.manage'),(?,?,'attendance.read')",school,ROLE,school,ROLE);
        execute(db,"insert into membership_role values (?,?,?)",school,ACTOR,ROLE);
        execute(db,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'attendance_reviewed_batches',true,1)",school);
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
    private static UUID id(int n){return UUID.fromString("a127f003-8f27-4018-8000-%012d".formatted(n));}
}
