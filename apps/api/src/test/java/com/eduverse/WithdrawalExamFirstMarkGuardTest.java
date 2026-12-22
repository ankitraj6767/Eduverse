package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.math.BigDecimal;
import java.sql.Connection;
import java.sql.DriverManager;
import java.time.LocalDate;
import java.time.ZoneOffset;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import org.springframework.test.util.ReflectionTestUtils;
import org.springframework.web.server.ResponseStatusException;
import static org.junit.jupiter.api.Assertions.assertThrows;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Import;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.jdbc.datasource.DataSourceTransactionManager;
import org.springframework.jdbc.datasource.SingleConnectionDataSource;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.transaction.TransactionDefinition;
import org.springframework.transaction.support.TransactionTemplate;
import static org.assertj.core.api.Assertions.assertThat;

@SpringBootTest
@Import(WithdrawalExamFirstMarkGuardTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class WithdrawalExamFirstMarkGuardTest{
    private static final UUID A=id(1),B=id(2),YEAR=id(3),CLASS=id(4),OTHER_CLASS=id(5),TERM=id(6),SUBJECT=id(7),
        LEARNER=id(8),SIBLING=id(9),PRE=id(10),DAY=id(11),AFTER=id(12),DRAFT=id(13),CANCELLED=id(14),
        OUTSIDE=id(15),TEMPLATE=id(16),CARD=id(17),INTENT=id(18),APPROVAL=id(19),ROLE=id(20),PRE_NEW=id(21),RACE=id(22);
    private static final String ACTOR="synthetic-exam-first-mark-staff",OWN="synthetic-exam-first-mark-learner";
    private static final String TABLES="school_withdrawal_intent,school_withdrawal_intent_revision,school_withdrawal_approval_evidence";
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture only");};}
    }
    @Test void firstMarkUsesScheduledDayAndPreservesHistory()throws Exception{
        boundary("PLACEMENT");
        boundary("SCHOOL");
    }
    private void boundary(String cutoffScope)throws Exception{
        try(var owner=owner()){
            assertNoSelect(owner);
            var ds=new SingleConnectionDataSource(owner,true);
            transaction(ds).executeWithoutResult(status->{
                try{
                    var db=JdbcClient.create(ds);
                    LocalDate cutoff=db.sql("select (clock_timestamp() at time zone 'UTC')::date-10").query(LocalDate.class).single();
                    seed(owner,A,cutoff);seed(owner,B,cutoff);
                    approved(owner,cutoff,cutoffScope);
                    historical(owner,cutoff);
                    execute(owner,"set local role edu_app");
                    var schools=new SchoolService(db);var staff=new ClassStaffService(db,schools);
                    var marks=new ExamMarkService(db,schools,staff);
                    var drafts=new ReportCardDraftService(db,schools,staff,null,json);
                    var reports=new ReportCardReleaseService(db,schools,drafts,null);
                    // Legacy first record and existing released history do
                    // not require new ACLs while the local guard is off.
                    var legacy=marks.record(ACTOR,A,AFTER,LEARNER,save(0));
                    assertThat(legacy.version()).isEqualTo(1);
                    var originalReport=reports.releasedOwnExact(OWN,A,YEAR,TERM,new ExactOwnReportSelection(CARD,1));
                    assertThat(marks.released(OWN,A,PRE,null).points()).isEqualByComparingTo("64");
                    flags(marks,true,false);
                    expect(503,()->marks.record(ACTOR,A,DAY,LEARNER,save(0)));
                    flags(marks,true,true);
                    expect(503,()->marks.record(ACTOR,A,DAY,LEARNER,save(0)));
                    // Existing correction/revision and delivery remain
                    // separate even if new-participation gates are unavailable.
                    assertThat(marks.record(ACTOR,A,AFTER,LEARNER,save(legacy.revision())).version()).isEqualTo(2);
                    execute(owner,"reset role");
                    execute(owner,"grant select on "+TABLES+" to edu_app");
                    var before=fingerprint(owner);
                    execute(owner,"set local role edu_app");
                    expect(409,()->marks.record(ACTOR,A,DAY,LEARNER,save(0)));
                    expect(409,()->marks.record(ACTOR,A,DRAFT,LEARNER,save(0)));
                    expect(409,()->marks.record(ACTOR,A,CANCELLED,LEARNER,save(0)));
                    expect(404,()->marks.record(ACTOR,A,OUTSIDE,LEARNER,save(0)));
                    expect(404,()->marks.record(ACTOR,A,DAY,id(99),save(0)));
                    expect(409,()->marks.record(ACTOR,A,AFTER,LEARNER,save(0)));
                    execute(owner,"reset role");
                    assertThat(fingerprint(owner)).isEqualTo(before);
                    execute(owner,"set local role edu_app");
                    // The DB wall clock is already after exit. Native late
                    // first grading of a PRE-cutoff scheduled date is not
                    // denied; it does not attest that a sitting occurred.
                    assertThat(marks.record(ACTOR,A,PRE_NEW,LEARNER,save(0)).version()).isEqualTo(1);
                    // Existing exact assigned-staff authority, not the attendance marking bit.
                    execute(owner,"reset role");
                    execute(owner,"delete from role_permission where school_id=? and role_id=? and permission='exams.manage'",A,ROLE);
                    execute(owner,"set local role edu_app");
                    expect(404,()->marks.record(ACTOR,A,DAY,SIBLING,save(0)));
                    execute(owner,"reset role");
                    execute(owner,"insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values (?,?,?,?,false)",A,YEAR,CLASS,ACTOR);
                    execute(owner,"set local role edu_app");
                    assertThat(marks.record(ACTOR,A,DAY,SIBLING,save(0)).version()).isEqualTo(1);
                    assertThat(marks.record(ACTOR,B,DAY,LEARNER,save(0)).version()).isEqualTo(1);
                    var graded=marks.record(ACTOR,A,PRE,LEARNER,new SaveExamMark("SCORED",new BigDecimal("91"),3L));
                    assertThat(graded.version()).isEqualTo(2);
                    assertThat(graded.releasedVersion()).isEqualTo(1);
                    var approved=marks.transition(ACTOR,A,PRE,LEARNER,new ExamMarkTransition("APPROVE",4L,2L));
                    assertThat(approved.approvedVersion()).isEqualTo(2);
                    var released=marks.transition(ACTOR,A,PRE,LEARNER,new ExamMarkTransition("RELEASE",5L,2L));
                    assertThat(released.releasedVersion()).isEqualTo(2);
                    assertThat(marks.released(OWN,A,PRE,null).points()).isEqualByComparingTo("91");
                    assertThat(reports.releasedOwnExact(OWN,A,YEAR,TERM,new ExactOwnReportSelection(CARD,1))).isEqualTo(originalReport);
                    execute(owner,"reset role");
                    assertThat(count(owner,"select count(*) from exam_mark where school_id=? and exam_id=? and student_id=?",A,DAY,LEARNER)).isZero();
                    assertThat(count(owner,"select count(*) from audit_event where school_id=? and resource_id=? and target_resource_id=?",A,DAY,LEARNER)).isZero();
                    assertThat(count(owner,"select count(*) from exam_mark_delivery where school_id=? and exam_id=? and student_id=? and withdrawn_at is null",A,PRE,LEARNER)).isEqualTo(2);
                    assertThat(count(owner,"select count(*) from school_report_card_revision where school_id=? and card_id=?",A,CARD)).isEqualTo(1);
                }catch(Exception failure){throw new IllegalStateException(failure);}
                finally{status.setRollbackOnly();}
            });
        }
        try(var owner=owner()){
            assertNoSelect(owner);
            assertThat(count(owner,"select count(*) from school where id in (?,?)",A,B)).isZero();
        }
    }

    @Test void actualGateThenFirstMarkInsertWaitAndRevocationRollsBack()throws Exception{
        try(var setup=owner()){
            setup.setAutoCommit(false);
            seed(setup,RACE,LocalDate.now(ZoneOffset.UTC));setup.commit();
        }
        try{
            try(var gate=owner();var mark=owner();var worker=Executors.newSingleThreadExecutor()){
                gate.setAutoCommit(false);mark.setAutoCommit(false);
                execute(gate,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:enrollment-cutover:"+RACE);
                // No first-mark query touches this table before the INSERT.
                // Block the actual first assertion in native DML, not a sleep.
                execute(mark,"lock table exam_mark in access exclusive mode");
                var pending=worker.submit(()->{
                    try(var own=owner()){
                        var ds=new SingleConnectionDataSource(own,true);
                        var denied=assertThrows(ResponseStatusException.class,()->transaction(ds).executeWithoutResult(status->{
                            try{
                                try{execute(own,"grant select on "+TABLES+" to edu_app");execute(own,"set local role edu_app");}
                                catch(Exception failure){throw new IllegalStateException(failure);}
                                var db=JdbcClient.create(ds);
                                var schools=new SchoolService(db);
                                var marks=new ExamMarkService(db,schools,new ClassStaffService(db,schools));
                                flags(marks,true,true);
                                marks.record(ACTOR,RACE,PRE_NEW,LEARNER,save(0));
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
                    await(mark,"insert into exam_mark");
                    try(var admin=owner()){
                        execute(admin,"delete from role_permission where school_id=? and role_id=? and permission='exams.marks.enter'",RACE,ROLE);
                    }
                }finally{gate.rollback();mark.rollback();}
                assertThat(pending.get(15,TimeUnit.SECONDS)).isEqualTo(404);
            }
            try(var owner=owner()){
                assertNoSelect(owner);
                for(String table:List.of("exam_mark","exam_mark_version","exam_mark_delivery","audit_event"))
                    assertThat(count(owner,"select count(*) from "+table+" where school_id=?",RACE)).isZero();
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
    private static SaveExamMark save(long revision){return new SaveExamMark("SCORED",new BigDecimal("77"),revision);}
    private static void flags(ExamMarkService marks,boolean local,boolean cross){
        ReflectionTestUtils.setField(marks,"withdrawalFirstMarkGuardEnabled",local);
        ReflectionTestUtils.setField(marks,"withdrawalCrossDomainGatesApproved",cross);
    }
    private static void expect(int status,Runnable action){
        var denied=assertThrows(ResponseStatusException.class,action::run);assertThat(denied.getStatusCode().value()).isEqualTo(status);
    }
    private static TransactionTemplate transaction(SingleConnectionDataSource ds){
        var tx=new TransactionTemplate(new DataSourceTransactionManager(ds));
        tx.setIsolationLevel(TransactionDefinition.ISOLATION_READ_COMMITTED);
        return tx;
    }
    private static void seed(Connection db,UUID school,LocalDate cutoff)throws Exception{
        execute(db,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic exam cutoff','#164E63','UTC','en-IN',false)",school,"synthetic-exam-first-mark-"+school.toString().substring(34));
        execute(db,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',?,?)",school,YEAR,cutoff.minusDays(30),cutoff.plusDays(30));
        execute(db,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A'),(?,?,?,'Synthetic class','B')",school,YEAR,CLASS,school,YEAR,OTHER_CLASS);
        execute(db,"insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values (?,?,?,'Synthetic term',?,?)",school,YEAR,TERM,cutoff.minusDays(20),cutoff.plusDays(20));
        execute(db,"insert into academic_subject(school_id,year_id,id,code,label) values (?,?,?,'SYNTH','Synthetic subject')",school,YEAR,SUBJECT);
        for(UUID learner:List.of(LEARNER,SIBLING)){
            execute(db,"insert into student(school_id,id,student_number,display_name) values (?,?,?,'Synthetic learner')",school,learner,"SYNTH-"+learner.toString().substring(34));
            execute(db,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,YEAR,learner,CLASS);
        }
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
    private static void historical(Connection db,LocalDate cutoff)throws Exception{
        execute(db,"insert into exam_mark(school_id,exam_id,year_id,class_id,student_id,revision) values (?,?,?,?,?,3)",A,PRE,YEAR,CLASS,LEARNER);
        execute(db,"insert into exam_mark_version(school_id,exam_id,student_id,version,mark_status,points,recorded_at) values (?,?,?,1,'SCORED',64,?)",
            A,PRE,LEARNER,cutoff.minusDays(1).atTime(13,0).atOffset(ZoneOffset.UTC));
        execute(db,"update exam_mark set current_version=1,approved_version=1,released_version=1 where school_id=? and exam_id=? and student_id=?",A,PRE,LEARNER);
        execute(db,"insert into exam_mark_delivery(school_id,exam_id,student_id,mark_version) values (?,?,?,1)",A,PRE,LEARNER);
        execute(db,"insert into report_card_template(school_id,id,template_key,label,version) values (?,?,'synthetic-exam-first-mark','Synthetic template',1)",A,TEMPLATE);
        execute(db,"insert into report_card_template_section(school_id,template_id,position,section_key,heading) values (?,?,1,'EXAM_RESULTS','Results')",A,TEMPLATE);
        execute(db,"insert into school_report_card(school_id,id,year_id,term_id,class_id,student_id,revision) values (?,?,?,?,?,?,1)",A,CARD,YEAR,TERM,CLASS,LEARNER);
        execute(db,"""
            insert into school_report_card_revision(school_id,card_id,version,template_id,snapshot,created_at)
            values (?,?,1,?,jsonb_build_object(
                'studentName','Synthetic learner','classLabel','Synthetic class','section','A',
                'termLabel','Synthetic term','templateLabel','Synthetic template',
                'sections','[{"kind":"EXAM_RESULTS","heading":"Results"}]'::jsonb,
                'exams',jsonb_build_array(jsonb_build_object('examId',cast(? as text),'markVersion',1,
                    'examTitle','Synthetic exam','subjectLabel','Synthetic subject','status','SCORED','points',64,'maximumPoints',100,'gradeLabel',null)),
                'attendance','[]'::jsonb,'teacherRemarks',null,'principalRemarks',null),?)
            """,A,CARD,TEMPLATE,PRE,cutoff.minusDays(1).atTime(15,0).atOffset(ZoneOffset.UTC));
        execute(db,"insert into school_report_card_review(school_id,card_id,review_revision,approved_version,released_version) values (?,?,2,1,1)",A,CARD);
    }
    private static String fingerprint(Connection db)throws Exception{
        StringBuilder result=new StringBuilder();
        for(String table:List.of("exam_session","exam_mark","exam_mark_version","exam_mark_delivery","school_report_card","school_report_card_revision","school_report_card_review","student_placement","audit_event")){
            try(var p=db.prepareStatement("select coalesce(jsonb_agg(to_jsonb(v) order by to_jsonb(v)::text),'[]'::jsonb)::text from "+table+" v where school_id in (?,?)")){
                p.setObject(1,A);p.setObject(2,B);try(var rows=p.executeQuery()){rows.next();result.append(rows.getString(1));}
            }
        }
        return result.toString();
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
    private static UUID id(int n){return UUID.fromString("a127f023-8f27-4018-8000-%012d".formatted(n));}
}
