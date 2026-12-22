package com.eduverse;

import java.math.BigDecimal;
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
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.assertj.core.api.Assertions.assertThat;

@SpringBootTest
@Import(WithdrawalExamSplitRosterTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class WithdrawalExamSplitRosterTest{
    private static final UUID A=id(1),B=id(2),YEAR=id(3),CLASS=id(4),OTHER_CLASS=id(5),TERM=id(6),SUBJECT=id(7),
        LEARNER=id(8),SIBLING=id(9),PRE=id(10),DAY=id(11),AFTER=id(12),DRAFT=id(13),CANCELLED=id(14),
        OUTSIDE=id(15),INTENT=id(18),APPROVAL=id(19),ROLE=id(20),PRE_NEW=id(21),RACE=id(22),THIRD=id(23),OTHER_YEAR=id(24),OTHER_TERM=id(25),OTHER_SUBJECT=id(26),OTHER_YEAR_CLASS=id(27),OTHER_EXAM=id(28);
    private static final String ACTOR="synthetic-exam-split-roster-staff",OWN="synthetic-exam-split-roster-learner";
    private static final String TABLES="school_withdrawal_intent,school_withdrawal_intent_revision,school_withdrawal_approval_evidence";
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture only");};}
    }

    @Test void separatePurposePagesPreserveRecordedHistoryAndExactScope()throws Exception{
        boundary("PLACEMENT");
        boundary("SCHOOL");
    }
    private static void boundary(String cutoffScope)throws Exception{
        try(var owner=owner()){
            assertNoSelect(owner);
            var ds=new SingleConnectionDataSource(owner,true);
            transaction(ds).executeWithoutResult(status->{
                try{
                    var db=JdbcClient.create(ds);
                    LocalDate cutoff=db.sql("select (clock_timestamp() at time zone 'UTC')::date-10").query(LocalDate.class).single();
                    seed(owner,A,cutoff);seed(owner,B,cutoff);approved(owner,cutoff,cutoffScope);
                    execute(owner,"set local role edu_app");
                    var schools=new SchoolService(db);
                    var marks=new ExamMarkService(db,schools,new ClassStaffService(db,schools));
                    var rosters=new ExamMarkedRosterService(db,schools);
                    assertThat(rosters.mode(ACTOR,A,DAY)).isEqualTo(new ExamMarkRosterMode(A,DAY,ExamRosterMode.LEGACY,false,false));
                    expect(403,()->rosters.mode(OWN,A,DAY));
                    expect(404,()->rosters.mode(ACTOR,A,id(9999)));
                    expect(404,()->rosters.first(ACTOR,A,DAY,1,null));
                    expect(404,()->rosters.recorded(ACTOR,A,DAY,1,null));
                    assertThat(ids(marks.roster(ACTOR,A,DAY,3,null))).containsExactly(LEARNER,SIBLING,THIRD);
                    flags(rosters,true,false);
                    assertThat(rosters.mode(ACTOR,A,DAY)).isEqualTo(new ExamMarkRosterMode(A,DAY,ExamRosterMode.SPLIT,false,true));
                    expect(503,()->rosters.first(ACTOR,A,DAY,1,null));
                    assertThat(rosters.recorded(ACTOR,A,DAY,1,null)).isEmpty();
                    flags(rosters,true,true);
                    assertThat(rosters.mode(ACTOR,A,DAY)).isEqualTo(new ExamMarkRosterMode(A,DAY,ExamRosterMode.SPLIT,false,true));
                    expect(503,()->rosters.first(ACTOR,A,DAY,1,null));
                    execute(owner,"reset role");
                    execute(owner,"grant select on "+TABLES+" to edu_app");
                    execute(owner,"set local role edu_app");
                    assertThat(rosters.mode(ACTOR,A,DAY)).isEqualTo(new ExamMarkRosterMode(A,DAY,ExamRosterMode.SPLIT,true,true));
                    assertThat(rosters.mode(ACTOR,A,CANCELLED)).isEqualTo(new ExamMarkRosterMode(A,CANCELLED,ExamRosterMode.SPLIT,false,true));
                    // Lower UUID learner is excluded by scheduled date, but
                    // must not consume the first one-record page.
                    ReflectionTestUtils.setField(rosters,"firstMarkGuardEnabled",false);
                    expect(503,()->rosters.first(ACTOR,A,DAY,1,null));
                    assertThat(rosters.recorded(ACTOR,A,DAY,1,null)).isEmpty();
                    ReflectionTestUtils.setField(rosters,"firstMarkGuardEnabled",true);
                    assertThat(ids(rosters.first(ACTOR,A,DAY,1,null))).containsExactly(SIBLING);
                    assertThat(ids(rosters.first(ACTOR,A,DAY,1,SIBLING))).containsExactly(THIRD);
                    assertThat(rosters.first(ACTOR,A,DAY,1,THIRD)).isEmpty();
                    assertThat(ids(rosters.first(ACTOR,A,PRE_NEW,1,null))).containsExactly(LEARNER);
                    assertThat(ids(rosters.first(ACTOR,B,DAY,1,null))).containsExactly(LEARNER);
                    if(cutoffScope.equals("PLACEMENT"))assertThat(ids(rosters.first(ACTOR,A,OTHER_EXAM,1,null))).containsExactly(LEARNER);
                    else assertThat(rosters.first(ACTOR,A,OTHER_EXAM,1,null)).isEmpty();
                    expect(404,()->rosters.first(ACTOR,A,CANCELLED,1,null));
                    expect(404,()->rosters.first(ACTOR,A,OUTSIDE,1,null));
                    expect(403,()->rosters.first(OWN,A,DAY,1,null));
                    expect(403,()->rosters.recorded(OWN,A,DAY,1,null));
                    expect(404,()->rosters.first(ACTOR,A,id(9999),1,null));
                    assertThat(ids(marks.roster(ACTOR,A,DAY,3,null))).containsExactly(LEARNER,SIBLING,THIRD);
                    // Existing historical post-cutoff mark, created by the
                    // still-default-off native write. It is not a new
                    // participation candidate and must stay in the recorded list.
                    var old=marks.record(ACTOR,A,DAY,LEARNER,new SaveExamMark("SCORED",new BigDecimal("81"),0L));
                    assertThat(old.version()).isEqualTo(1);
                    assertThat(ids(rosters.recorded(ACTOR,A,DAY,1,null))).containsExactly(LEARNER);
                    assertThat(rosters.recorded(ACTOR,A,DAY,1,LEARNER)).isEmpty();
                    assertThat(ids(rosters.first(ACTOR,A,DAY,1,null))).containsExactly(SIBLING);
                    var pre=marks.record(ACTOR,A,PRE_NEW,LEARNER,new SaveExamMark("SCORED",new BigDecimal("77"),0L));
                    assertThat(pre.version()).isEqualTo(1);
                    assertThat(ids(rosters.recorded(ACTOR,A,PRE_NEW,1,null))).containsExactly(LEARNER);
                    assertThat(ids(rosters.first(ACTOR,A,PRE_NEW,1,null))).containsExactly(SIBLING);
                    // Role switch: APPROVE/PUBLISH can use recorded only,
                    // assigned ENTER-only can still reach corrective records.
                    execute(owner,"reset role");
                    execute(owner,"delete from role_permission where school_id=? and role_id=? and permission='exams.marks.enter'",A,ROLE);
                    execute(owner,"set local role edu_app");
                    expect(403,()->rosters.first(ACTOR,A,DAY,1,null));
                    assertThat(rosters.mode(ACTOR,A,DAY)).isEqualTo(new ExamMarkRosterMode(A,DAY,ExamRosterMode.SPLIT,false,true));
                    assertThat(ids(rosters.recorded(ACTOR,A,DAY,1,null))).containsExactly(LEARNER);
                    execute(owner,"reset role");
                    execute(owner,"delete from role_permission where school_id=? and role_id=? and permission like 'exams.%'",A,ROLE);
                    execute(owner,"insert into role_permission values (?,?,'exams.marks.enter')",A,ROLE);
                    execute(owner,"set local role edu_app");
                    expect(404,()->rosters.recorded(ACTOR,A,DAY,1,null));
                    expect(404,()->rosters.mode(ACTOR,A,DAY));
                    execute(owner,"reset role");
                    execute(owner,"insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values (?,?,?,?,false)",A,YEAR,CLASS,ACTOR);
                    execute(owner,"set local role edu_app");
                    assertThat(ids(rosters.recorded(ACTOR,A,DAY,1,null))).containsExactly(LEARNER);
                    assertThat(ids(rosters.first(ACTOR,A,DAY,1,null))).containsExactly(SIBLING);
                    execute(owner,"reset role");
                    // Entire exact unmarked population is bounded before cursor; no partial page on overflow.
                    for(int n=100;n<227;n++){
                        UUID extra=id(n);
                        execute(owner,"insert into student(school_id,id,student_number,display_name) values (?,?,?,'Synthetic bound')",A,extra,"B-"+n);
                        execute(owner,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",A,YEAR,extra,CLASS);
                    }
                    execute(owner,"set local role edu_app");
                    expect(503,()->rosters.first(ACTOR,A,DAY,1,THIRD));
                    assertThat(ids(rosters.recorded(ACTOR,A,DAY,1,null))).containsExactly(LEARNER);
                    execute(owner,"reset role");
                    assertThat(count(owner,"select count(*) from exam_mark where school_id=?",A)).isEqualTo(2);
                    assertThat(count(owner,"select count(*) from audit_event where school_id=?",A)).isEqualTo(2);
                }catch(Exception e){throw new IllegalStateException(e);}
                finally{status.setRollbackOnly();}
            });
        }
        try(var owner=owner()){assertNoSelect(owner);assertThat(count(owner,"select count(*) from school where id in (?,?)",A,B)).isZero();}
    }

    @Test void actualRosterWaitRechecksRevokedAuthorityAndHasNoWrite()throws Exception{
        try(var setup=owner()){
            setup.setAutoCommit(false);seed(setup,RACE,LocalDate.now(ZoneOffset.UTC));setup.commit();
        }
        try{
            try(var gate=owner();var placement=owner();var worker=Executors.newSingleThreadExecutor()){
                gate.setAutoCommit(false);placement.setAutoCommit(false);
                execute(gate,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:enrollment-cutover:"+RACE);
                execute(placement,"lock table student_placement in access exclusive mode");
                var pending=worker.submit(()->{
                    try(var own=owner()){
                        var ds=new SingleConnectionDataSource(own,true);
                        var denied=assertThrows(ResponseStatusException.class,()->transaction(ds).executeWithoutResult(status->{
                            try{
                                try{execute(own,"grant select on "+TABLES+" to edu_app");execute(own,"set local role edu_app");}
                                catch(Exception failure){throw new IllegalStateException(failure);}
                                var db=JdbcClient.create(ds);var service=new ExamMarkedRosterService(db,new SchoolService(db));
                                flags(service,true,true);service.first(ACTOR,RACE,PRE_NEW,1,null);
                            }finally{status.setRollbackOnly();}
                        }));
                        return denied.getStatusCode().value();
                    }
                });
                try{
                    await(gate,"enrollment_cutover_lock");
                    assertThat(count(gate,"select case when pg_try_advisory_xact_lock(hashtextextended(?,0)) then 1 else 0 end",
                        "eduverse:school-module:"+RACE+":exams")).isEqualTo(1);
                    gate.rollback();
                    await(placement,"select p.student_id from student_placement");
                    try(var admin=owner()){
                        execute(admin,"delete from role_permission where school_id=? and role_id=? and permission='exams.marks.enter'",RACE,ROLE);
                    }
                }finally{gate.rollback();placement.rollback();}
                assertThat(pending.get(15,TimeUnit.SECONDS)).isEqualTo(404);
            }
            // A separate actual gate wait with session change must not
            // silently present a different reviewed session scope.
            try(var admin=owner()){
                execute(admin,"insert into role_permission values (?,?,'exams.marks.enter')",RACE,ROLE);
            }
            try(var gate=owner();var worker=Executors.newSingleThreadExecutor()){
                gate.setAutoCommit(false);
                execute(gate,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:enrollment-cutover:"+RACE);
                var pending=worker.submit(()->{
                    try(var own=owner()){
                        var ds=new SingleConnectionDataSource(own,true);
                        var denied=assertThrows(ResponseStatusException.class,()->transaction(ds).executeWithoutResult(status->{
                            try{
                                try{execute(own,"grant select on "+TABLES+" to edu_app");execute(own,"set local role edu_app");}
                                catch(Exception failure){throw new IllegalStateException(failure);}
                                var db=JdbcClient.create(ds);var service=new ExamMarkedRosterService(db,new SchoolService(db));
                                flags(service,true,true);service.first(ACTOR,RACE,PRE_NEW,1,null);
                            }finally{status.setRollbackOnly();}
                        }));
                        return denied.getStatusCode().value();
                    }
                });
                try{
                    await(gate,"enrollment_cutover_lock");
                    try(var admin=owner()){execute(admin,"update exam_session set state='CANCELLED',revision=revision+1 where school_id=? and id=?",RACE,PRE_NEW);}
                }finally{gate.rollback();}
                assertThat(pending.get(15,TimeUnit.SECONDS)).isEqualTo(409);
            }
            // An ordinary placement removal that wins before the gate
            // completes must not leave a stale pre-gate learner on the page.
            try(var gate=owner();var worker=Executors.newSingleThreadExecutor()){
                gate.setAutoCommit(false);
                execute(gate,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:enrollment-cutover:"+RACE);
                var pending=worker.submit(()->{
                    try(var own=owner()){
                        var ds=new SingleConnectionDataSource(own,true);
                        return transaction(ds).execute(status->{
                            try{
                                try{execute(own,"grant select on "+TABLES+" to edu_app");execute(own,"set local role edu_app");}
                                catch(Exception failure){throw new IllegalStateException(failure);}
                                var db=JdbcClient.create(ds);var service=new ExamMarkedRosterService(db,new SchoolService(db));
                                flags(service,true,true);return ids(service.first(ACTOR,RACE,DAY,1,null));
                            }finally{status.setRollbackOnly();}
                        });
                    }
                });
                try{
                    await(gate,"enrollment_cutover_lock");
                    try(var admin=owner()){
                        execute(admin,"delete from student_placement where school_id=? and year_id=? and student_id=?",RACE,YEAR,LEARNER);
                    }
                }finally{gate.rollback();}
                assertThat(pending.get(15,TimeUnit.SECONDS)).containsExactly(SIBLING);
            }
            try(var owner=owner()){
                assertNoSelect(owner);assertThat(count(owner,"select count(*) from exam_mark where school_id=?",RACE)).isZero();
                assertThat(count(owner,"select count(*) from audit_event where school_id=?",RACE)).isZero();
            }
        }finally{
            try(var owner=owner()){
                owner.setAutoCommit(false);
                for(String table:List.of("student_account","membership_role","role_permission","school_role","school_membership",
                    "exam_mark_policy","exam_session","student_placement","student","academic_subject","academic_term","academic_class","academic_year","school"))
                    execute(owner,"delete from "+table+" where "+(table.equals("school")?"id":"school_id")+"=?",RACE);
                owner.commit();
            }
        }
    }

    private static List<UUID> ids(List<ExamMarkRosterEntry> rows){return rows.stream().map(ExamMarkRosterEntry::studentId).toList();}
    private static void flags(ExamMarkedRosterService service,boolean enabled,boolean cross){
        ReflectionTestUtils.setField(service,"enabled",enabled);ReflectionTestUtils.setField(service,"crossDomainApproved",cross);
        ReflectionTestUtils.setField(service,"firstMarkGuardEnabled",enabled);
    }
    private static void expect(int status,Runnable action){
        var denied=assertThrows(ResponseStatusException.class,action::run);assertThat(denied.getStatusCode().value()).isEqualTo(status);
    }
    private static TransactionTemplate transaction(SingleConnectionDataSource ds){
        var tx=new TransactionTemplate(new DataSourceTransactionManager(ds));tx.setIsolationLevel(TransactionDefinition.ISOLATION_READ_COMMITTED);return tx;
    }
    private static void seed(Connection db,UUID school,LocalDate cutoff)throws Exception{
        execute(db,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic exam cutoff','#164E63','UTC','en-IN',false)",school,"synthetic-exam-split-roster-"+school.toString().substring(34));
        execute(db,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',?,?)",school,YEAR,cutoff.minusDays(30),cutoff.plusDays(30));
        execute(db,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A'),(?,?,?,'Synthetic class','B')",school,YEAR,CLASS,school,YEAR,OTHER_CLASS);
        execute(db,"insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values (?,?,?,'Synthetic term',?,?)",school,YEAR,TERM,cutoff.minusDays(20),cutoff.plusDays(20));
        execute(db,"insert into academic_subject(school_id,year_id,id,code,label) values (?,?,?,'SYNTH','Synthetic subject')",school,YEAR,SUBJECT);
        for(UUID learner:List.of(LEARNER,SIBLING,THIRD)){
            execute(db,"insert into student(school_id,id,student_number,display_name) values (?,?,?,'Synthetic learner')",school,learner,"SYNTH-"+learner.toString().substring(34));
            execute(db,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,YEAR,learner,CLASS);
        }
        execute(db,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic independent year',?,?)",school,OTHER_YEAR,cutoff.minusDays(12),cutoff.plusDays(40));
        execute(db,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic independent class','A')",school,OTHER_YEAR,OTHER_YEAR_CLASS);
        execute(db,"insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values (?,?,?,'Synthetic independent term',?,?)",school,OTHER_YEAR,OTHER_TERM,cutoff.minusDays(7),cutoff.plusDays(20));
        execute(db,"insert into academic_subject(school_id,year_id,id,code,label) values (?,?,?,'SYNTH','Synthetic subject')",school,OTHER_YEAR,OTHER_SUBJECT);
        execute(db,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,OTHER_YEAR,LEARNER,OTHER_YEAR_CLASS);
        execute(db,"insert into exam_session(school_id,year_id,term_id,class_id,subject_id,id,title,exam_on,starts_minute,ends_minute,state,revision) values (?,?,?,?,?,?,'Synthetic independent exam',?,540,600,'PUBLISHED',1)",school,OTHER_YEAR,OTHER_TERM,OTHER_YEAR_CLASS,OTHER_SUBJECT,OTHER_EXAM,cutoff);
        execute(db,"insert into exam_mark_policy(school_id,exam_id,maximum_points) values (?,?,100)",school,OTHER_EXAM);
        execute(db,"insert into school_membership(school_id,subject) values (?,?),(?,?)",school,ACTOR,school,OWN);
        execute(db,"insert into student_account(school_id,student_id,subject) values (?,?,?)",school,LEARNER,OWN);
        execute(db,"insert into school_role(school_id,id,label) values (?,?,'Synthetic manager')",school,ROLE);
        execute(db,"insert into membership_role values (?,?,?)",school,ACTOR,ROLE);
        for(String permission:List.of("academics.manage","reports.cards.publish","exams.manage","exams.marks.enter","exams.marks.approve","exams.marks.publish"))
            execute(db,"insert into role_permission values (?,?,?)",school,ROLE,permission);
        for(UUID exam:List.of(PRE,PRE_NEW,DAY,AFTER,DRAFT,CANCELLED,OUTSIDE)){
            LocalDate date=(exam.equals(PRE)||exam.equals(PRE_NEW))?cutoff.minusDays(1):exam.equals(AFTER)?cutoff.plusDays(1):exam.equals(OUTSIDE)?cutoff.plusDays(21):cutoff;
            String state=exam.equals(DRAFT)?"DRAFT":exam.equals(CANCELLED)?"CANCELLED":"PUBLISHED";
            execute(db,"insert into exam_session(school_id,year_id,term_id,class_id,subject_id,id,title,exam_on,starts_minute,ends_minute,state,revision) values (?,?,?,?,?,?,'Synthetic exam',?,540,600,?,1)",
                school,YEAR,TERM,CLASS,SUBJECT,exam,date,state);
        }
        for(UUID exam:List.of(PRE,PRE_NEW,DAY,AFTER,DRAFT,CANCELLED,OUTSIDE))
            execute(db,"insert into exam_mark_policy(school_id,exam_id,maximum_points) values (?,?,100)",school,exam);
    }
    private static void approved(Connection db,LocalDate cutoff,String scope)throws Exception{
        LocalDate reviewed=cutoff.minusDays(3);
        var recorded=reviewed.atTime(10,0).atOffset(ZoneOffset.UTC);
        UUID key=scope.equals("SCHOOL")?LEARNER:YEAR;
        execute(db,"insert into school_withdrawal_intent(school_id,student_id,id,scope,scope_key,year_id,class_id) values (?,?,?,?,?,?,?)",A,LEARNER,INTENT,scope,key,scope.equals("SCHOOL")?null:YEAR,scope.equals("SCHOOL")?null:CLASS);
        execute(db,"""
            insert into school_withdrawal_intent_revision(school_id,student_id,intent_id,revision,prior_revision,author_subject,reviewed_on,reviewed_timezone,recorded_at,effective_on,effective_onset)
            values (?,?,?,1,null,'synthetic-author',?,'UTC',?,?,?)
            """,A,LEARNER,INTENT,reviewed,recorded,cutoff,cutoff.atStartOfDay().atOffset(ZoneOffset.UTC));
        execute(db,"""
            insert into school_withdrawal_approval_evidence(school_id,student_id,intent_id,id,scope,scope_key,intent_revision,
                author_subject,reviewed_on,reviewed_timezone,intent_recorded_at,reviewer_subject,approved_at)
            values (?,?,?,?,?,?,1,'synthetic-author',?,'UTC',?,'synthetic-reviewer',?)
            """,A,LEARNER,INTENT,APPROVAL,scope,key,reviewed,recorded,reviewed.atTime(12,0).atOffset(ZoneOffset.UTC));
    }
    private static void await(Connection blocker,String part)throws Exception{
        long pid=count(blocker,"select pg_backend_pid()"),deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(blocker,"select count(*) from pg_stat_activity where ?=any(pg_blocking_pids(pid)) and query ilike ?",pid,"%"+part+"%")==0){
            if(System.nanoTime()>=deadline)throw new AssertionError("No expected PG wait: "+part);
            Thread.sleep(25);execute(blocker,"select pg_stat_clear_snapshot()");
        }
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
    private static UUID id(int n){return UUID.fromString("a127f024-8f27-4018-8000-%012d".formatted(n));}
}
