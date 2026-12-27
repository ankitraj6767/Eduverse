package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.lang.reflect.InvocationTargetException;
import java.lang.reflect.Proxy;
import java.sql.Connection;
import java.sql.DriverManager;
import java.time.LocalDate;
import java.time.ZoneOffset;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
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
import org.springframework.test.util.ReflectionTestUtils;
import org.springframework.transaction.TransactionDefinition;
import org.springframework.transaction.support.TransactionTemplate;
import org.springframework.web.server.ResponseStatusException;
import static org.assertj.core.api.Assertions.assertThat;
import static org.junit.jupiter.api.Assertions.assertThrows;

@SpringBootTest
@Import(WithdrawalQuizAttemptGuardTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class WithdrawalQuizAttemptGuardTest{
    private static final UUID A=id(1),B=id(2),RACE=id(3),YEAR=id(4),CLASS=id(5),SUBJECT=id(6),LEARNER=id(7),SIBLING=id(8),
        FUTURE=id(9),DEFAULT=id(10),COURSE=id(11),OLD_QUIZ=id(12),NEW_QUIZ=id(13),OLD_QUESTION=id(14),NEW_QUESTION=id(15),OLD_OP=id(16),OLD_ATTEMPT=id(17);
    private static final UUID PAPER_RACE=id(70),PAPER_FINAL=id(71);
    private static final String OWN="synthetic-quiz-cutoff-learner",OTHER="synthetic-quiz-cutoff-sibling",GUARDIAN="synthetic-quiz-cutoff-guardian";
    private static final String TABLES="school_withdrawal_intent,school_withdrawal_intent_revision,school_withdrawal_approval_evidence";
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture only");};}
    }

    @Test void newAttemptsDeniedAfterCutoffButHistoricalExactScoreReplayAndGuardianReadRemain()throws Exception{
        try(var owner=owner()){
            assertNoSelect(owner);
            var ds=new SingleConnectionDataSource(owner,true);
            transaction(ds).executeWithoutResult(status->{
                try{
                    var db=JdbcClient.create(ds);var service=service(db);
                    LocalDate today=db.sql("select (clock_timestamp() at time zone 'UTC')::date").query(LocalDate.class).single();
                    seed(owner,A,today);seed(owner,B,today);
                    approved(owner,A,LEARNER,id(20),"PLACEMENT",today.minusDays(1),today.minusDays(3));
                    approved(owner,A,DEFAULT,id(21),"SCHOOL",today.minusDays(1),today.minusDays(3));
                    approved(owner,A,FUTURE,id(22),"PLACEMENT",today.plusDays(2),today.minusDays(1));
                    execute(owner,"""
                        insert into learning_quiz_attempt(school_id,course_id,quiz_id,student_id,id,operation_id,answers,score,total,submitted_at)
                        values (?,?,?,?,?,?,jsonb_build_object(cast(? as text),0),1,1,?)
                        """,A,COURSE,OLD_QUIZ,LEARNER,OLD_ATTEMPT,OLD_OP,OLD_QUESTION,today.minusDays(3).atTime(9,0).atOffset(ZoneOffset.UTC));
                    role(owner,true);
                    assertThat(service.submit(actor(DEFAULT),A,COURSE,NEW_QUIZ,input(id(30),NEW_QUESTION,0)).created()).isTrue();
                    flags(service,true,false);
                    expect(503,()->service.submit(OTHER,A,COURSE,NEW_QUIZ,input(id(31),NEW_QUESTION,0)));
                    flags(service,true,true);
                    expect(503,()->service.submit(OTHER,A,COURSE,NEW_QUIZ,input(id(31),NEW_QUESTION,0)));
                    var original=input(OLD_OP,OLD_QUESTION,0);
                    var prior=service.submit(OWN,A,COURSE,OLD_QUIZ,original);
                    assertThat(prior.created()).isFalse();
                    assertThat(prior.summary()).isEqualTo(new LearningQuizScore(1,1));
                    assertThat(service.score(OWN,A,null,COURSE,OLD_QUIZ)).isEqualTo(prior.summary());
                    assertThat(service.score(GUARDIAN,A,LEARNER,COURSE,OLD_QUIZ)).isEqualTo(prior.summary());
                    expect(409,()->service.submit(OWN,A,COURSE,OLD_QUIZ,input(OLD_OP,OLD_QUESTION,1)));
                    expect(409,()->service.submit(OWN,A,COURSE,OLD_QUIZ,input(id(32),OLD_QUESTION,0)));
                    expect(404,()->service.submit(GUARDIAN,A,COURSE,NEW_QUIZ,input(id(33),NEW_QUESTION,0)));
                    role(owner,false);execute(owner,"grant select on "+TABLES+" to edu_app");role(owner,true);
                    expect(409,()->service.submit(OWN,A,COURSE,NEW_QUIZ,input(id(34),NEW_QUESTION,0)));
                    assertThat(service.submit(OWN,A,COURSE,OLD_QUIZ,original)).isEqualTo(prior);
                    assertThat(service.score(GUARDIAN,A,LEARNER,COURSE,OLD_QUIZ)).isEqualTo(prior.summary());
                    expect(404,()->service.score(OWN,A,null,COURSE,NEW_QUIZ));
                    assertThat(service.submit(OTHER,A,COURSE,NEW_QUIZ,input(id(31),NEW_QUESTION,0)).created()).isTrue();
                    assertThat(service.submit(actor(FUTURE),A,COURSE,NEW_QUIZ,input(id(35),NEW_QUESTION,1)).summary()).isEqualTo(new LearningQuizScore(0,1));
                    assertThat(service.submit(OWN,B,COURSE,NEW_QUIZ,input(id(34),NEW_QUESTION,0)).created()).isTrue();
                    role(owner,false);
                    assertThat(count(owner,"select count(*) from learning_quiz_attempt where school_id=? and student_id=?",A,LEARNER)).isEqualTo(1);
                    assertThat(count(owner,"select count(*) from learning_quiz_attempt where school_id=? and id=? and score=1 and total=1 and operation_id=?",A,OLD_ATTEMPT,OLD_OP)).isEqualTo(1);
                    assertThat(count(owner,"select count(*) from learning_quiz_attempt where school_id=?",A)).isEqualTo(4);
                    assertThat(count(owner,"select count(*) from learning_quiz_attempt where school_id=?",B)).isEqualTo(1);
                    assertThat(count(owner,"select count(*) from audit_event where school_id=? and action='learning.quiz.attempt.submitted'",A)).isEqualTo(3);
                }catch(Exception failure){throw new IllegalStateException(failure);}
                finally{status.setRollbackOnly();}
            });
        }
        try(var owner=owner()){assertNoSelect(owner);assertThat(count(owner,"select count(*) from school where id in (?,?)",A,B)).isZero();}
    }
    @Test void realCutoverWaitBeforeLearningModuleAndLateStudentFkMembershipLossRollBackAttempt()throws Exception{
        try(var setup=owner()){
            setup.setAutoCommit(false);seed(setup,RACE,LocalDate.now(ZoneOffset.UTC));setup.commit();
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
                                try{execute(owner,"grant select on "+TABLES+" to edu_app");role(owner,true);}
                                catch(Exception ex){throw new IllegalStateException(ex);}
                                var service=service(JdbcClient.create(ds));flags(service,true,true);
                                service.submit(OWN,RACE,COURSE,NEW_QUIZ,input(id(36),NEW_QUESTION,0));
                            }finally{status.setRollbackOnly();}
                        }));
                        return denial.getStatusCode().value();
                    }
                });
                try{
                    await(gate,"enrollment_cutover_lock");
                    assertThat(count(gate,"select case when pg_try_advisory_xact_lock(hashtextextended(?,0)) then 1 else 0 end","eduverse:school-module:"+RACE+":learning")).isEqualTo(1);
                    gate.rollback();
                    await(student,"insert into learning_quiz_attempt");
                    try(var other=owner()){execute(other,"update school_membership set active=false where school_id=? and subject=?",RACE,OWN);}
                }finally{gate.rollback();student.rollback();}
                assertThat(pending.get(15,TimeUnit.SECONDS)).isEqualTo(404);
            }
            try(var owner=owner()){
                assertNoSelect(owner);
                assertThat(count(owner,"select count(*) from learning_quiz_attempt where school_id=?",RACE)).isZero();
                assertThat(count(owner,"select count(*) from audit_event where school_id=?",RACE)).isZero();
            }
        }finally{
            try(var owner=owner()){
                owner.setAutoCommit(false);
                for(String table:List.of("learning_quiz_attempt","learning_quiz_question","learning_quiz","learning_course","guardian_relationship","student_account","school_membership","student_placement","student","academic_subject","academic_class","academic_year","school_module_setting"))
                    execute(owner,"delete from "+table+" where school_id=?",RACE);
                execute(owner,"delete from school where id=?",RACE);owner.commit();
            }
        }
    }
    @Test void exactUnattemptedPaperIsProspectiveButRecordedPaperAndScoresStayHistorical()throws Exception{
        try(var owner=owner()){
            assertNoSelect(owner);
            var ds=new SingleConnectionDataSource(owner,true);
            transaction(ds).executeWithoutResult(status->{
                try{
                    var db=JdbcClient.create(ds);var service=service(db);
                    LocalDate today=db.sql("select (clock_timestamp() at time zone 'UTC')::date").query(LocalDate.class).single();
                    seed(owner,A,today);seed(owner,B,today);
                    approved(owner,A,LEARNER,id(72),"PLACEMENT",today.minusDays(1),today.minusDays(3));
                    approved(owner,A,DEFAULT,id(73),"SCHOOL",today.minusDays(1),today.minusDays(3));
                    approved(owner,A,FUTURE,id(74),"PLACEMENT",today.plusDays(2),today.minusDays(1));
                    execute(owner,"""
                        insert into learning_quiz_attempt(school_id,course_id,quiz_id,student_id,id,operation_id,answers,score,total,submitted_at)
                        values (?,?,?,?,?,?,jsonb_build_object(cast(? as text),0),1,1,?)
                        """,A,COURSE,OLD_QUIZ,LEARNER,OLD_ATTEMPT,OLD_OP,OLD_QUESTION,today.minusDays(3).atTime(9,0).atOffset(ZoneOffset.UTC));
                    role(owner,true);
                    // The independent attempt flag cannot activate paper reads.
                    flags(service,true,false);
                    assertThat(service.learnerPaper(OWN,A,COURSE,NEW_QUIZ).questions()).extracting(LearnerQuizQuestion::id).containsExactly(NEW_QUESTION);
                    var original=service.learnerPaper(OWN,A,COURSE,OLD_QUIZ);
                    var listing=service.learnerList(OWN,A,COURSE,30,null);
                    assertThat(listing).extracting(LearningQuiz::id).containsExactly(OLD_QUIZ,NEW_QUIZ);
                    paperFlags(service,true,false);
                    expect(503,()->service.learnerPaper(OWN,A,COURSE,NEW_QUIZ));
                    paperFlags(service,true,true);
                    expect(503,()->service.learnerPaper(OTHER,A,COURSE,NEW_QUIZ));
                    assertThat(service.learnerPaper(OWN,A,COURSE,OLD_QUIZ)).isEqualTo(original);
                    assertThat(service.score(OWN,A,null,COURSE,OLD_QUIZ)).isEqualTo(new LearningQuizScore(1,1));
                    assertThat(service.score(GUARDIAN,A,LEARNER,COURSE,OLD_QUIZ)).isEqualTo(new LearningQuizScore(1,1));
                    assertThat(service.guardianScores(GUARDIAN,A,LEARNER,COURSE,30,null)).extracting(GuardianQuizScore::id).containsExactly(OLD_QUIZ);
                    assertThat(service.submit(OWN,A,COURSE,OLD_QUIZ,input(OLD_OP,OLD_QUESTION,0)).created()).isFalse();
                    assertThat(service.learnerList(OWN,A,COURSE,30,null)).isEqualTo(listing);
                    expect(404,()->service.learnerPaper(GUARDIAN,A,COURSE,OLD_QUIZ));
                    role(owner,false);execute(owner,"grant select on "+TABLES+" to edu_app");role(owner,true);
                    expect(409,()->service.learnerPaper(OWN,A,COURSE,NEW_QUIZ));
                    expect(409,()->service.learnerPaper(actor(DEFAULT),A,COURSE,NEW_QUIZ));
                    assertThat(service.learnerPaper(OWN,A,COURSE,OLD_QUIZ)).isEqualTo(original);
                    assertThat(service.learnerPaper(OTHER,A,COURSE,NEW_QUIZ).questions()).extracting(LearnerQuizQuestion::id).containsExactly(NEW_QUESTION);
                    assertThat(service.learnerPaper(actor(FUTURE),A,COURSE,NEW_QUIZ).questions()).extracting(LearnerQuizQuestion::id).containsExactly(NEW_QUESTION);
                    assertThat(service.learnerPaper(OWN,B,COURSE,NEW_QUIZ).questions()).extracting(LearnerQuizQuestion::id).containsExactly(NEW_QUESTION);
                    assertThat(service.learnerList(OWN,A,COURSE,30,null)).isEqualTo(listing);
                    assertThat(service.score(GUARDIAN,A,LEARNER,COURSE,OLD_QUIZ)).isEqualTo(new LearningQuizScore(1,1));
                    expect(404,()->service.score(OWN,A,null,COURSE,NEW_QUIZ));
                    role(owner,false);
                    assertThat(count(owner,"select count(*) from learning_quiz_attempt where school_id=?",A)).isEqualTo(1);
                    assertThat(count(owner,"select count(*) from learning_quiz_attempt where school_id=? and id=? and operation_id=? and score=1 and total=1",A,OLD_ATTEMPT,OLD_OP)).isEqualTo(1);
                    assertThat(count(owner,"select count(*) from learning_quiz_attempt where school_id=?",B)).isZero();
                    assertThat(count(owner,"select count(*) from audit_event where school_id in (?,?)",A,B)).isZero();
                }catch(Exception failure){throw new IllegalStateException(failure);}
                finally{status.setRollbackOnly();}
            });
        }
        try(var owner=owner()){assertNoSelect(owner);assertThat(count(owner,"select count(*) from school where id in (?,?)",A,B)).isZero();}
    }

    @Test void exactPaperWaitsBeforeModuleLockAndReprovesMembershipAfterCutoverGate()throws Exception{
        try(var setup=owner()){
            setup.setAutoCommit(false);seed(setup,PAPER_RACE,LocalDate.now(ZoneOffset.UTC));setup.commit();
        }
        try{
            try(var gate=owner();var worker=Executors.newSingleThreadExecutor()){
                gate.setAutoCommit(false);
                execute(gate,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:enrollment-cutover:"+PAPER_RACE);
                var pending=worker.submit(()->{
                    try(var owner=owner()){
                        var ds=new SingleConnectionDataSource(owner,true);
                        var denial=assertThrows(ResponseStatusException.class,()->transaction(ds).executeWithoutResult(status->{
                            try{
                                try{role(owner,true);}catch(Exception failure){throw new IllegalStateException(failure);}
                                var service=service(JdbcClient.create(ds));paperFlags(service,true,true);
                                service.learnerPaper(OWN,PAPER_RACE,COURSE,NEW_QUIZ);
                            }finally{status.setRollbackOnly();}
                        }));
                        return denial.getStatusCode().value();
                    }
                });
                try{
                    await(gate,"enrollment_cutover_lock");
                    assertThat(count(gate,"select case when pg_try_advisory_xact_lock(hashtextextended(?,0)) then 1 else 0 end","eduverse:school-module:"+PAPER_RACE+":learning")).isEqualTo(1);
                    try(var other=owner()){execute(other,"update school_membership set active=false where school_id=? and subject=?",PAPER_RACE,OWN);}
                }finally{gate.rollback();}
                // A lost membership denies before prospective evidence/ACL.
                assertThat(pending.get(15,TimeUnit.SECONDS)).isEqualTo(404);
            }
            try(var owner=owner()){
                assertNoSelect(owner);
                assertThat(count(owner,"select count(*) from learning_quiz_attempt where school_id=?",PAPER_RACE)).isZero();
                assertThat(count(owner,"select count(*) from audit_event where school_id=?",PAPER_RACE)).isZero();
            }
        }finally{
            try(var owner=owner()){
                owner.setAutoCommit(false);
                for(String table:List.of("learning_quiz_attempt","learning_quiz_question","learning_quiz","learning_course","guardian_relationship","student_account","school_membership","student_placement","student","academic_subject","academic_class","academic_year","school_module_setting"))
                    execute(owner,"delete from "+table+" where school_id=?",PAPER_RACE);
                execute(owner,"delete from school where id=?",PAPER_RACE);owner.commit();
            }
        }
    }
    @Test void exactPaperReprovesMembershipAfterFinalProspectiveEvidenceRead()throws Exception{
        try(var setup=owner()){
            setup.setAutoCommit(false);seed(setup,PAPER_FINAL,LocalDate.now(ZoneOffset.UTC));setup.commit();
        }
        try{
            try(var owner=owner()){
                var ds=new SingleConnectionDataSource(owner,true);
                var observations=new AtomicInteger();
                JdbcClient delegate=JdbcClient.create(ds);
                // Deterministically interleave a committed membership change
                // after the final scope read, immediately before its evidence
                // SQL. No claim of a real relation-lock wait is made here.
                var interleaved=(JdbcClient)Proxy.newProxyInstance(JdbcClient.class.getClassLoader(),
                    new Class<?>[]{JdbcClient.class},(proxy,method,args)->{
                        if(method.getName().equals("sql")&&args!=null&&args.length==1&&
                            args[0] instanceof String sql&&sql.contains("with exact_scope as materialized")&&
                            observations.incrementAndGet()==2){
                            try(var other=owner()){
                                execute(other,"update school_membership set active=false where school_id=? and subject=?",PAPER_FINAL,OWN);
                            }
                        }
                        try{return method.invoke(delegate,args);}
                        catch(InvocationTargetException failure){throw failure.getCause();}
                    });
                var denial=assertThrows(ResponseStatusException.class,()->transaction(ds).executeWithoutResult(status->{
                    try{
                        try{execute(owner,"grant select on "+TABLES+" to edu_app");role(owner,true);}
                        catch(Exception failure){throw new IllegalStateException(failure);}
                        var service=service(interleaved);paperFlags(service,true,true);
                        service.learnerPaper(OWN,PAPER_FINAL,COURSE,NEW_QUIZ);
                    }finally{status.setRollbackOnly();}
                }));
                assertThat(denial.getStatusCode().value()).isEqualTo(404);
                assertThat(observations.get()).isEqualTo(2);
            }
            try(var owner=owner()){
                assertNoSelect(owner);
                assertThat(count(owner,"select count(*) from school_membership where school_id=? and subject=? and not active",PAPER_FINAL,OWN)).isEqualTo(1);
                assertThat(count(owner,"select count(*) from learning_quiz_attempt where school_id=?",PAPER_FINAL)).isZero();
                assertThat(count(owner,"select count(*) from audit_event where school_id=?",PAPER_FINAL)).isZero();
            }
        }finally{
            try(var owner=owner()){
                owner.setAutoCommit(false);
                for(String table:List.of("learning_quiz_attempt","learning_quiz_question","learning_quiz","learning_course","guardian_relationship","student_account","school_membership","student_placement","student","academic_subject","academic_class","academic_year","school_module_setting"))
                    execute(owner,"delete from "+table+" where school_id=?",PAPER_FINAL);
                execute(owner,"delete from school where id=?",PAPER_FINAL);owner.commit();
            }
        }
    }
    private static void paperFlags(LearningQuizService service,boolean local,boolean cross){
        ReflectionTestUtils.setField(service,"withdrawalLearningQuizPaperGuardEnabled",local);
        ReflectionTestUtils.setField(service,"withdrawalCrossDomainGatesApproved",cross);
    }
    private LearningQuizService service(JdbcClient db){
        var schools=new SchoolService(db);var staff=new ClassStaffService(db,schools);
        return new LearningQuizService(db,schools,new SchoolLearningService(db,schools,staff),staff,json);
    }
    private static void await(Connection blocker,String query)throws Exception{
        long pid=count(blocker,"select pg_backend_pid()"),deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(blocker,"select count(*) from pg_stat_activity where ?=any(pg_blocking_pids(pid)) and query ilike ?",pid,"%"+query+"%")==0){
            if(System.nanoTime()>=deadline)throw new AssertionError("No expected wait: "+query);
            Thread.sleep(25);execute(blocker,"select pg_stat_clear_snapshot()");
        }
    }
    private static SubmitLearningQuiz input(UUID op,UUID q,int answer){return new SubmitLearningQuiz(op,List.of(new QuizAnswer(q,answer)));}
    private static TransactionTemplate transaction(SingleConnectionDataSource ds){
        var result=new TransactionTemplate(new DataSourceTransactionManager(ds));result.setIsolationLevel(TransactionDefinition.ISOLATION_READ_COMMITTED);return result;
    }
    private static void flags(LearningQuizService service,boolean local,boolean cross){
        ReflectionTestUtils.setField(service,"withdrawalLearningQuizGuardEnabled",local);
        ReflectionTestUtils.setField(service,"withdrawalCrossDomainGatesApproved",cross);
    }
    private static void expect(int status,Runnable action){var denied=assertThrows(ResponseStatusException.class,action::run);assertThat(denied.getStatusCode().value()).isEqualTo(status);}
    private static void role(Connection db,boolean app)throws Exception{execute(db,app?"set local role edu_app":"reset role");}
    private static String actor(UUID student){return student.equals(LEARNER)?OWN:student.equals(SIBLING)?OTHER:"synthetic-quiz-cutoff-"+student.toString().substring(34);}
    private static void seed(Connection db,UUID school,LocalDate today)throws Exception{
        execute(db,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic quiz cutoff','#164E63','UTC','en-IN',false)",school,"synthetic-quiz-cutoff-"+school.toString().substring(34));
        execute(db,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',?,?)",school,YEAR,today.minusDays(30),today.plusDays(30));
        execute(db,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A')",school,YEAR,CLASS);
        execute(db,"insert into academic_subject(school_id,year_id,id,code,label) values (?,?,?,'SYNTH','Synthetic subject')",school,YEAR,SUBJECT);
        for(UUID student:List.of(LEARNER,SIBLING,FUTURE,DEFAULT)){
            execute(db,"insert into student(school_id,id,student_number,display_name) values (?,?,?,'Synthetic learner')",school,student,"SYNTH-"+student.toString().substring(34));
            execute(db,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,YEAR,student,CLASS);
            execute(db,"insert into school_membership(school_id,subject) values (?,?)",school,actor(student));
            execute(db,"insert into student_account(school_id,student_id,subject,linked_at) values (?,?,?,?)",school,student,actor(student),today.minusDays(15).atTime(9,0).atOffset(ZoneOffset.UTC));
        }
        execute(db,"insert into school_membership(school_id,subject) values (?,?)",school,GUARDIAN);
        execute(db,"insert into guardian_relationship(school_id,student_id,subject,verified_at) values (?,?,?,?)",school,LEARNER,GUARDIAN,today.minusDays(15).atTime(10,0).atOffset(ZoneOffset.UTC));
        execute(db,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'learning',true,1)",school);
        execute(db,"insert into learning_course(school_id,year_id,class_id,subject_id,id,title,summary,state,created_at,published_at) values (?,?,?,?,?,'Synthetic course','Summary','PUBLISHED',?,?)",school,YEAR,CLASS,SUBJECT,COURSE,today.minusDays(12).atTime(10,0).atOffset(ZoneOffset.UTC),today.minusDays(11).atTime(10,0).atOffset(ZoneOffset.UTC));
        execute(db,"insert into learning_quiz(school_id,course_id,id,title,state,revision) values (?,?,?,'Synthetic old quiz','PUBLISHED',1),(?,?,?,'Synthetic new quiz','PUBLISHED',1)",school,COURSE,OLD_QUIZ,school,COURSE,NEW_QUIZ);
        execute(db,"""
            insert into learning_quiz_question(school_id,course_id,quiz_id,id,position,prompt,choices,correct_index) values
            (?,?,?,?,1,'Synthetic question','["one","two"]'::jsonb,0),(?,?,?,?,1,'Synthetic question','["one","two"]'::jsonb,0)
            """,school,COURSE,OLD_QUIZ,OLD_QUESTION,school,COURSE,NEW_QUIZ,NEW_QUESTION);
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
    private static void assertNoSelect(Connection db)throws Exception{for(String table:TABLES.split(","))assertThat(count(db,"select count(*) where has_table_privilege('edu_app',?,'SELECT')",table)).isZero();}
    private static Connection owner()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static long count(Connection db,String sql,Object...args)throws Exception{
        try(var p=db.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var rows=p.executeQuery()){rows.next();return rows.getLong(1);}}
    }
    private static void execute(Connection db,String sql,Object...args)throws Exception{
        try(var p=db.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static UUID id(int n){return UUID.fromString("a127f00d-8f27-4018-8000-%012d".formatted(n));}
}
