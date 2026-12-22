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
@Import(WithdrawalLearnerWritersTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class WithdrawalLearnerWritersTest{
    private static final UUID A=id(1),B=id(2),LEARNER=id(3),SIBLING=id(4),YEAR=id(5),CLASS=id(6),SUBJECT=id(7),TERM=id(8),
        OLD_HOMEWORK=id(9),NEW_HOMEWORK=id(10),COURSE=id(11),OLD_LESSON=id(12),NEW_LESSON=id(13),
        RACE_HOMEWORK=id(14),RACE_LEARNING=id(15),INTENT=id(16);
    private static final String ACTOR="synthetic-withdrawal-learner",OTHER="synthetic-withdrawal-sibling";
    private static final String TABLES="school_withdrawal_intent,school_withdrawal_intent_revision,school_withdrawal_approval_evidence";
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture only");};}
    }

    @Test void flagsAclAndFixedOnsetProtectNewWritesButSavedOwnEvidenceAndPeersRemain()throws Exception{
        try(var owner=owner()){
            assertNoSelect(owner);
            var ds=new SingleConnectionDataSource(owner,true);
            var transaction=transaction(ds);
            transaction.executeWithoutResult(status->{
                try{
                    var db=JdbcClient.create(ds);var services=services(db);LocalDate today=today(db);
                    seed(owner,A,today);seed(owner,B,today);
                    // Exact synthetic historical records actually predate the
                    // future fixture's first excluded day, not just its insertion.
                    execute(owner,"insert into homework_submission(school_id,homework_id,student_id,answer,submitted_at) values (?,?,?,'Synthetic prior answer',?)",
                        A,OLD_HOMEWORK,LEARNER,today.minusDays(3).atTime(13,0).atOffset(ZoneOffset.UTC));
                    execute(owner,"insert into learning_completion(school_id,course_id,student_id,lesson_id,completed_on,created_at) values (?,?,?,?,?,?)",
                        A,COURSE,LEARNER,OLD_LESSON,today.minusDays(3),today.minusDays(3).atTime(13,0).atOffset(ZoneOffset.UTC));
                    role(owner,true);
                    // Existing writer default remains usable without V127 ACL.
                    assertThat(services.homework().submit(OTHER,A,OLD_HOMEWORK,new SubmissionInput("Default-off sibling",0L)).revision()).isEqualTo(1);
                    assertThat(services.learning().complete(OTHER,A,COURSE,OLD_LESSON).lessonId()).isEqualTo(OLD_LESSON);
                    var answer=services.homework().answer(ACTOR,A,OLD_HOMEWORK);
                    var completion=services.learning().complete(ACTOR,A,COURSE,OLD_LESSON);
                    flags(services,true,false);
                    expect(503,()->services.homework().submit(ACTOR,A,NEW_HOMEWORK,new SubmissionInput("Blocked",0L)));
                    expect(503,()->services.learning().complete(ACTOR,A,COURSE,NEW_LESSON));
                    flags(services,true,true);
                    expect(503,()->services.homework().submit(ACTOR,A,NEW_HOMEWORK,new SubmissionInput("Blocked",0L)));
                    expect(503,()->services.learning().complete(ACTOR,A,COURSE,NEW_LESSON));
                    assertThat(services.homework().answer(ACTOR,A,OLD_HOMEWORK)).isEqualTo(answer);
                    assertThat(services.learning().complete(ACTOR,A,COURSE,OLD_LESSON)).isEqualTo(completion);
                    role(owner,false);
                    approved(owner,A,today.minusDays(1),today.minusDays(3));
                    approved(owner,B,today.plusDays(1),today.minusDays(1));
                    execute(owner,"grant select on "+TABLES+" to edu_app");
                    role(owner,true);
                    expect(409,()->services.homework().submit(ACTOR,A,NEW_HOMEWORK,new SubmissionInput("Blocked",0L)));
                    expect(409,()->services.homework().submit(ACTOR,A,OLD_HOMEWORK,new SubmissionInput("Blocked revision",1L)));
                    expect(409,()->services.learning().complete(ACTOR,A,COURSE,NEW_LESSON));
                    assertThat(services.homework().answer(ACTOR,A,OLD_HOMEWORK)).isEqualTo(answer);
                    assertThat(services.learning().complete(ACTOR,A,COURSE,OLD_LESSON)).isEqualTo(completion);
                    assertThat(services.learning().progress(ACTOR,A,null,COURSE).completed()).containsExactly(completion);
                    // Distinct own account in exact same class and peer with
                    // identical local object IDs are not excluded by A's learner.
                    assertThat(services.homework().submit(OTHER,A,NEW_HOMEWORK,new SubmissionInput("Sibling",0L)).revision()).isEqualTo(1);
                    assertThat(services.learning().complete(OTHER,A,COURSE,NEW_LESSON).lessonId()).isEqualTo(NEW_LESSON);
                    assertThat(services.homework().submit(ACTOR,B,NEW_HOMEWORK,new SubmissionInput("Peer",0L)).revision()).isEqualTo(1);
                    assertThat(services.learning().complete(ACTOR,B,COURSE,NEW_LESSON).lessonId()).isEqualTo(NEW_LESSON);
                    role(owner,false);
                    assertThat(count(owner,"select count(*) from homework_submission where school_id=?",A)).isEqualTo(3);
                    assertThat(count(owner,"select count(*) from learning_completion where school_id=?",A)).isEqualTo(3);
                    assertThat(count(owner,"select count(*) from audit_event where school_id=? and action in ('academic.homework.submitted','learning.lesson.completed')",A)).isEqualTo(4);
                    assertThat(count(owner,"select count(*) from homework_submission where school_id=?",B)).isEqualTo(1);
                    assertThat(count(owner,"select count(*) from learning_completion where school_id=?",B)).isEqualTo(1);
                }catch(Exception failure){throw new IllegalStateException(failure);}
                finally{status.setRollbackOnly();}
            });
        }
        try(var owner=owner()){
            assertNoSelect(owner);
            assertThat(count(owner,"select count(*) from school where id in (?,?)",A,B)).isZero();
        }
    }

    @Test void lateLiveRowAndStudentFkWaitsReproveActiveAccountAndRollback()throws Exception{
        // Only the disposable PG test fixture is committed for cross-
        // connection lock visibility; V127 SELECT grants never commit.
        try(var setup=owner()){
            setup.setAutoCommit(false);
            LocalDate today=LocalDate.now(ZoneOffset.UTC);
            seed(setup,RACE_HOMEWORK,today);seed(setup,RACE_LEARNING,today);
            execute(setup,"insert into homework_submission(school_id,homework_id,student_id,answer) values (?,?,?,'Synthetic saved answer')",
                RACE_HOMEWORK,OLD_HOMEWORK,LEARNER);
            setup.commit();
        }
        try{
            race(RACE_HOMEWORK,false);
            race(RACE_LEARNING,true);
            try(var db=owner()){
                assertNoSelect(db);
                assertThat(count(db,"select count(*) from homework_submission where school_id=? and homework_id=? and student_id=? and answer='Synthetic saved answer' and revision=1",
                    RACE_HOMEWORK,OLD_HOMEWORK,LEARNER)).isEqualTo(1);
                assertThat(count(db,"select count(*) from learning_completion where school_id=?",RACE_LEARNING)).isZero();
                assertThat(count(db,"select count(*) from audit_event where school_id in (?,?)",RACE_HOMEWORK,RACE_LEARNING)).isZero();
            }
        }finally{
            try(var db=owner()){
                db.setAutoCommit(false);
                for(UUID school:List.of(RACE_HOMEWORK,RACE_LEARNING)){
                    for(String table:List.of("homework_submission","learning_completion","learning_lesson","learning_course","class_homework",
                        "student_account","student_placement","student","school_membership","academic_term","academic_subject","academic_class","academic_year","school_module_setting"))
                        execute(db,"delete from "+table+" where school_id=?",school);
                    execute(db,"delete from school where id=?",school);
                }
                db.commit();
            }
        }
    }
    private void race(UUID school,boolean learning)throws Exception{
        try(var blocker=owner();var worker=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            if(learning)execute(blocker,"select id from student where school_id=? and id=? for update",school,LEARNER);
            else execute(blocker,"select student_id from homework_submission where school_id=? and homework_id=? and student_id=? for update",school,OLD_HOMEWORK,LEARNER);
            var pending=worker.submit(()->{
                try(var owner=owner()){
                    var ds=new SingleConnectionDataSource(owner,true);
                    var failure=assertThrows(ResponseStatusException.class,()->transaction(ds).executeWithoutResult(status->{
                        try{
                            execute(owner,"grant select on "+TABLES+" to edu_app");
                            role(owner,true);
                            var services=services(JdbcClient.create(ds));flags(services,true,true);
                            if(learning)services.learning().complete(ACTOR,school,COURSE,NEW_LESSON);
                            else services.homework().submit(ACTOR,school,OLD_HOMEWORK,new SubmissionInput("Must rollback",1L));
                        }catch(java.sql.SQLException error){throw new IllegalStateException(error);}
                        catch(Exception error){
                            // Preserve the exact domain denial expected by assertThrows.
                            if(error instanceof ResponseStatusException denial)throw denial;
                            throw new IllegalStateException(error);
                        }finally{
                            // Never commit temporary ACL, row or audit even
                            // when the service unexpectedly allows the write.
                            status.setRollbackOnly();
                        }
                    }));
                    return failure.getStatusCode().value();
                }
            });
            try{
                long pid=count(blocker,"select pg_backend_pid()");
                long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
                String query=learning?"insert into learning_completion":"update homework_submission";
                while(count(blocker,"select count(*) from pg_stat_activity where ?=any(pg_blocking_pids(pid)) and query ilike ?",pid,"%"+query+"%")==0){
                    if(System.nanoTime()>=deadline)throw new AssertionError("No expected learner write wait: "+query);
                    Thread.sleep(25);execute(blocker,"select pg_stat_clear_snapshot()");
                }
                try(var owner=owner()){
                    execute(owner,"update school_membership set active=false where school_id=? and subject=?",school,ACTOR);
                }
            }finally{blocker.rollback();}
            assertThat(pending.get(15,TimeUnit.SECONDS)).isEqualTo(learning?404:403);
        }
    }

    private record Services(HomeworkSubmissionService homework,SchoolLearningCompletionService learning){}
    private static Services services(JdbcClient db){
        var schools=new SchoolService(db);var staff=new ClassStaffService(db,schools);
        return new Services(new HomeworkSubmissionService(db,schools,new HomeworkService(db,schools,staff)),
            new SchoolLearningCompletionService(db,new SchoolLearningService(db,schools,staff)));
    }
    private static void flags(Services services,boolean local,boolean cross){
        ReflectionTestUtils.setField(services.homework(),"withdrawalHomeworkGuardEnabled",local);
        ReflectionTestUtils.setField(services.homework(),"withdrawalCrossDomainGatesApproved",cross);
        ReflectionTestUtils.setField(services.learning(),"withdrawalLearningGuardEnabled",local);
        ReflectionTestUtils.setField(services.learning(),"withdrawalCrossDomainGatesApproved",cross);
    }
    private static TransactionTemplate transaction(SingleConnectionDataSource ds){
        var result=new TransactionTemplate(new DataSourceTransactionManager(ds));
        result.setIsolationLevel(TransactionDefinition.ISOLATION_READ_COMMITTED);return result;
    }
    private static LocalDate today(JdbcClient db){return db.sql("select (clock_timestamp() at time zone 'UTC')::date").query(LocalDate.class).single();}
    private static void expect(int status,Runnable action){
        var denial=assertThrows(ResponseStatusException.class,action::run);
        assertThat(denial.getStatusCode().value()).isEqualTo(status);
    }
    private static void role(Connection db,boolean app)throws Exception {execute(db,app?"set local role edu_app":"reset role");}
    private static void seed(Connection db,UUID school,LocalDate today)throws Exception{
        execute(db,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic learner writer','#164E63','UTC','en-IN',false)",school,"synthetic-learner-writer-"+school.toString().substring(34));
        execute(db,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',?,?)",school,YEAR,today.minusDays(30),today.plusDays(30));
        execute(db,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A')",school,YEAR,CLASS);
        execute(db,"insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values (?,?,?,'Synthetic term',?,?)",school,YEAR,TERM,today.minusDays(20),today.plusDays(20));
        execute(db,"insert into academic_subject(school_id,year_id,id,code,label) values (?,?,?,'SYNTH','Synthetic subject')",school,YEAR,SUBJECT);
        for(UUID student:List.of(LEARNER,SIBLING)){
            String actor=student.equals(LEARNER)?ACTOR:OTHER;
            execute(db,"insert into student(school_id,id,student_number,display_name) values (?,?,?,'Synthetic learner')",school,student,"SYNTH-"+student.toString().substring(34));
            execute(db,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,YEAR,student,CLASS);
            execute(db,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
            execute(db,"insert into student_account(school_id,student_id,subject) values (?,?,?)",school,student,actor);
        }
        for(UUID item:List.of(OLD_HOMEWORK,NEW_HOMEWORK))
            execute(db,"insert into class_homework(school_id,year_id,class_id,term_id,subject_id,id,title,instructions,due_on,published) values (?,?,?,?,?,?,'Synthetic homework','Synthetic instructions',?,true)",school,YEAR,CLASS,TERM,SUBJECT,item,today.plusDays(5));
        execute(db,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'learning',true,1)",school);
        execute(db,"insert into learning_course(school_id,year_id,class_id,subject_id,id,title,summary,state,created_at,published_at) values (?,?,?,?,?,'Synthetic course','Synthetic summary','PUBLISHED',?,?)",school,YEAR,CLASS,SUBJECT,COURSE,
            today.minusDays(10).atTime(10,0).atOffset(ZoneOffset.UTC),today.minusDays(9).atTime(10,0).atOffset(ZoneOffset.UTC));
        execute(db,"insert into learning_lesson(school_id,course_id,id,position,title,body) values (?,?,?,1,'Synthetic first','Synthetic text'),(?,?,?,2,'Synthetic second','Synthetic text')",
            school,COURSE,OLD_LESSON,school,COURSE,NEW_LESSON);
    }
    private static void approved(Connection db,UUID school,LocalDate effective,LocalDate reviewed)throws Exception{
        execute(db,"insert into school_withdrawal_intent(school_id,student_id,id,scope,scope_key,year_id,class_id) values (?,?,?,'PLACEMENT',?,?,?)",school,LEARNER,INTENT,YEAR,YEAR,CLASS);
        OffsetDateTime recorded=reviewed.atTime(10,0).atOffset(ZoneOffset.UTC),approval=reviewed.atTime(12,0).atOffset(ZoneOffset.UTC);
        execute(db,"""
            insert into school_withdrawal_intent_revision(school_id,student_id,intent_id,revision,prior_revision,author_subject,reviewed_on,reviewed_timezone,recorded_at,effective_on,effective_onset)
            values (?,?,?,1,null,'synthetic-author',?,'UTC',?,?,?)
            """,school,LEARNER,INTENT,reviewed,recorded,effective,effective.atStartOfDay().atOffset(ZoneOffset.UTC));
        execute(db,"""
            insert into school_withdrawal_approval_evidence(school_id,student_id,intent_id,id,scope,scope_key,intent_revision,
                author_subject,reviewed_on,reviewed_timezone,intent_recorded_at,reviewer_subject,approved_at)
            values (?,?,?,?,'PLACEMENT',?,1,'synthetic-author',?,'UTC',?,'synthetic-reviewer',?)
            """,school,LEARNER,INTENT,id(17),YEAR,reviewed,recorded,approval);
    }
    private static void assertNoSelect(Connection db)throws Exception{
        for(String table:TABLES.split(","))assertThat(count(db,"select count(*) where has_table_privilege('edu_app',?,'SELECT')",table)).isZero();
    }
    private static Connection owner()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static long count(Connection db,String sql,Object...args)throws Exception{
        try(var p=db.prepareStatement(sql)){
            for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var rows=p.executeQuery()){rows.next();return rows.getLong(1);}
        }
    }
    private static void execute(Connection db,String sql,Object...args)throws Exception{
        try(var p=db.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static UUID id(int n){return UUID.fromString("a127f010-8f27-4018-8000-%012d".formatted(n));}
}
