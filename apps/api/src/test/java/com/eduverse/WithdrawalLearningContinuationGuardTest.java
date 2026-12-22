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
@Import(WithdrawalLearningContinuationGuardTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class WithdrawalLearningContinuationGuardTest{
    private static final UUID A=id(1),B=id(2),RACE_LINK=id(3),RACE_MEMBER=id(4),YEAR=id(5),OTHER_YEAR=id(6),CLASS=id(7),OTHER_CLASS=id(8),
        SUBJECT=id(9),COURSE=id(10),OTHER_COURSE=id(11),FIRST=id(12),SECOND=id(13),OTHER_FIRST=id(14),OTHER_SECOND=id(15),
        EXIT=id(16),SCHOOL_EXIT=id(17),SIBLING=id(18),EARLY=id(19),MALFORMED=id(20);
    private static final String GUARDIAN="synthetic-learning-continuation-guardian";
    private static final String TABLES="school_withdrawal_intent,school_withdrawal_intent_revision,school_withdrawal_approval_evidence";
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{ @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic only");};} }

    @Test void prospectiveNavigationStopsAtFrozenOnsetNotRecordedProgress()throws Exception{
        try(var owner=owner()){
            assertNoSelect(owner);
            var ds=new SingleConnectionDataSource(owner,true);
            transaction(ds).executeWithoutResult(status->{
                try{
                    var db=JdbcClient.create(ds);
                    LocalDate today=db.sql("select (clock_timestamp() at time zone 'UTC')::date").query(LocalDate.class).single();
                    seed(owner,A,today);seed(owner,B,today);
                    approved(owner,A,EXIT,id(30),false,today.minusDays(1),today.minusDays(3),false);
                    approved(owner,A,SCHOOL_EXIT,id(31),true,today.minusDays(1),today.minusDays(3),false);
                    approved(owner,A,EARLY,id(32),false,today.plusDays(2),today.minusDays(1),false);
                    approved(owner,A,MALFORMED,id(33),true,today.plusDays(2),today.minusDays(1),true);
                    role(owner,true);
                    var service=service(db);
                    var old=service.progress(actor(EXIT),A,null,COURSE);
                    var schoolHistory=service.progress(actor(SCHOOL_EXIT),A,null,COURSE);
                    var guardianHistory=service.progress(GUARDIAN,A,EXIT,COURSE);
                    assertThat(old.completed()).hasSize(1);
                    assertThat(schoolHistory.completed()).hasSize(2);
                    assertThat(service.firstUnmarked(actor(EXIT),A,COURSE).lessonId()).isEqualTo(SECOND);
                    assertThat(service.firstUnmarked(actor(SCHOOL_EXIT),A,COURSE).state()).isEqualTo(LearningContinuationState.ALL_MARKED_COMPLETE);
                    flags(service,true,false);
                    expect(503,()->service.firstUnmarked(actor(EXIT),A,COURSE));
                    assertThat(service.progress(actor(EXIT),A,null,COURSE)).isEqualTo(old);
                    flags(service,true,true);
                    expect(503,()->service.firstUnmarked(actor(SIBLING),A,COURSE));
                    role(owner,false);execute(owner,"grant select on "+TABLES+" to edu_app");
                    var before=snapshot(owner,A);
                    role(owner,true);
                    // No navigation/false all-marked-complete after onset,
                    // even though all prior completions remain readable.
                    expect(404,()->service.firstUnmarked(actor(EXIT),A,COURSE));
                    expect(404,()->service.firstUnmarked(actor(SCHOOL_EXIT),A,COURSE));
                    expect(404,()->service.firstUnmarked(actor(SCHOOL_EXIT),A,OTHER_COURSE));
                    expect(404,()->service.firstUnmarked(actor(MALFORMED),A,COURSE));
                    assertThat(service.firstUnmarked(actor(EXIT),A,OTHER_COURSE).lessonId()).isEqualTo(OTHER_FIRST);
                    assertThat(service.firstUnmarked(actor(SIBLING),A,COURSE).state()).isEqualTo(LearningContinuationState.ALL_MARKED_COMPLETE);
                    assertThat(service.firstUnmarked(actor(EARLY),A,COURSE).lessonId()).isEqualTo(SECOND);
                    assertThat(service.firstUnmarked(actor(EXIT),B,COURSE).lessonId()).isEqualTo(SECOND);
                    expect(404,()->service.firstUnmarked(GUARDIAN,A,COURSE));
                    assertThat(service.progress(actor(EXIT),A,null,COURSE)).isEqualTo(old);
                    assertThat(service.progress(actor(SCHOOL_EXIT),A,null,COURSE)).isEqualTo(schoolHistory);
                    assertThat(service.progress(GUARDIAN,A,EXIT,COURSE)).isEqualTo(guardianHistory);
                    role(owner,false);assertThat(snapshot(owner,A)).isEqualTo(before);
                    assertThat(count(owner,"select count(*) from audit_event where school_id=?",A)).isZero();
                }catch(Exception e){throw new IllegalStateException(e);}
                finally{status.setRollbackOnly();}
            });
        }
        try(var owner=owner()){assertNoSelect(owner);assertThat(count(owner,"select count(*) from school where id in (?,?)",A,B)).isZero();}
    }

    @Test void realCutoverAndLessonWaitRecheckLinkAndMembershipBeforeReturningNavigation()throws Exception{
        try(var setup=owner()){
            setup.setAutoCommit(false);
            LocalDate today=LocalDate.now(ZoneOffset.UTC);
            seed(setup,RACE_LINK,today);seed(setup,RACE_MEMBER,today);setup.commit();
        }
        try{
            for(UUID school:List.of(RACE_LINK,RACE_MEMBER)){
                try(var gate=owner();var lessons=owner();var worker=Executors.newSingleThreadExecutor()){
                    gate.setAutoCommit(false);lessons.setAutoCommit(false);
                    execute(gate,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:enrollment-cutover:"+school);
                    if(school.equals(RACE_MEMBER))execute(lessons,"lock table learning_lesson in access exclusive mode");
                    var pending=worker.submit(()->{
                        try(var own=owner()){
                            var ds=new SingleConnectionDataSource(own,true);
                            var denied=assertThrows(ResponseStatusException.class,()->transaction(ds).executeWithoutResult(status->{
                                try{
                                    try{execute(own,"grant select on "+TABLES+" to edu_app");role(own,true);}
                                    catch(Exception failure){throw new IllegalStateException(failure);}
                                    var service=service(JdbcClient.create(ds));flags(service,true,true);
                                    service.firstUnmarked(actor(EARLY),school,COURSE);
                                }finally{status.setRollbackOnly();}
                            }));
                            return denied.getStatusCode().value();
                        }
                    });
                    try{
                        awaitGate(gate);
                        assertThat(count(gate,"select case when pg_try_advisory_xact_lock(hashtextextended(?,0)) then 1 else 0 end",
                            "eduverse:school-module:"+school+":learning")).isEqualTo(1);
                        if(school.equals(RACE_LINK)){
                            // The native course/link row shares have not been
                            // acquired before cutover: revoke original account.
                            try(var admin=owner()){execute(admin,"update student_account set revoked_at=clock_timestamp() where school_id=? and subject=?",school,actor(EARLY));}
                            gate.rollback();
                        }else{
                            gate.rollback();
                            awaitLessonRead(lessons);
                            // Access holds course/link share but not membership:
                            // independent suspension can commit while the real
                            // lesson continuation query is waiting.
                            execute(lessons,"update school_membership set active=false where school_id=? and subject=?",school,actor(EARLY));lessons.commit();
                        }
                    }finally{gate.rollback();lessons.rollback();}
                    assertThat(pending.get(15,TimeUnit.SECONDS)).isEqualTo(404);
                }
                try(var owner=owner()){
                    assertNoSelect(owner);assertThat(count(owner,"select count(*) from audit_event where school_id=?",school)).isZero();
                    assertThat(count(owner,"select count(*) from learning_completion where school_id=?",school)).isEqualTo(6);
                }
            }
        }finally{
            try(var owner=owner()){
                owner.setAutoCommit(false);
                for(UUID school:List.of(RACE_LINK,RACE_MEMBER)){
                    for(String table:List.of("learning_completion","learning_lesson","learning_course","guardian_relationship","student_account","school_membership",
                        "student_placement","student","academic_subject","academic_class","academic_year","school_module_setting"))
                        execute(owner,"delete from "+table+" where school_id=?",school);
                    execute(owner,"delete from school where id=?",school);
                }
                owner.commit();
            }
        }
    }

    private static void seed(Connection db,UUID school,LocalDate today)throws Exception{
        execute(db,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic continuation','#164E63','UTC','en-IN',false)",school,"synthetic-continuation-"+school.toString().substring(34));
        execute(db,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'learning',true,1)",school);
        for(UUID year:List.of(YEAR,OTHER_YEAR)){
            UUID clazz=year.equals(YEAR)?CLASS:OTHER_CLASS,course=year.equals(YEAR)?COURSE:OTHER_COURSE,first=year.equals(YEAR)?FIRST:OTHER_FIRST,second=year.equals(YEAR)?SECOND:OTHER_SECOND;
            execute(db,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,?,?,?)",school,year,"Synthetic year "+year,today.minusDays(30),today.plusDays(30));
            execute(db,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A')",school,year,clazz);
            execute(db,"insert into academic_subject(school_id,year_id,id,code,label) values (?,?,?,'SYNTH','Synthetic subject')",school,year,SUBJECT);
            execute(db,"insert into learning_course(school_id,year_id,class_id,subject_id,id,title,summary,state,created_at,published_at) values (?,?,?,?,?,'Synthetic course','Synthetic summary','PUBLISHED',?,?)",
                school,year,clazz,SUBJECT,course,today.minusDays(10).atTime(10,0).atOffset(ZoneOffset.UTC),today.minusDays(9).atTime(10,0).atOffset(ZoneOffset.UTC));
            execute(db,"insert into learning_lesson(school_id,course_id,id,position,title,body) values (?,?,?,1,'Synthetic first','Synthetic body'),(?,?,?,2,'Synthetic second','Synthetic body')",
                school,course,first,school,course,second);
        }
        for(UUID student:List.of(EXIT,SCHOOL_EXIT,SIBLING,EARLY,MALFORMED)){
            execute(db,"insert into student(school_id,id,student_number,display_name) values (?,?,?,'Synthetic learner')",school,student,"SYNTH-"+student.toString().substring(34));
            execute(db,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,YEAR,student,CLASS);
            if(student.equals(EXIT)||student.equals(SCHOOL_EXIT))
                execute(db,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,OTHER_YEAR,student,OTHER_CLASS);
            execute(db,"insert into school_membership(school_id,subject) values (?,?)",school,actor(student));
            execute(db,"insert into student_account(school_id,student_id,subject) values (?,?,?)",school,student,actor(student));
        }
        execute(db,"insert into school_membership(school_id,subject) values (?,?)",school,GUARDIAN);
        execute(db,"insert into guardian_relationship(school_id,student_id,subject) values (?,?,?)",school,EXIT,GUARDIAN);
        for(UUID student:List.of(EXIT,SCHOOL_EXIT,SIBLING,EARLY))execute(db,
            "insert into learning_completion(school_id,course_id,student_id,lesson_id,completed_on) values (?,?,?,?,?)",school,COURSE,student,FIRST,today.minusDays(2));
        for(UUID student:List.of(SCHOOL_EXIT,SIBLING))execute(db,
            "insert into learning_completion(school_id,course_id,student_id,lesson_id,completed_on) values (?,?,?,?,?)",school,COURSE,student,SECOND,today.minusDays(2));
    }
    private static void approved(Connection db,UUID school,UUID student,UUID intent,boolean schoolwide,LocalDate effective,LocalDate reviewed,boolean malformed)throws Exception{
        String kind=schoolwide?"SCHOOL":"PLACEMENT";UUID key=schoolwide?student:YEAR;
        execute(db,"insert into school_withdrawal_intent(school_id,student_id,id,scope,scope_key,year_id,class_id) values (?,?,?,?,?,?,?)",school,student,intent,kind,key,schoolwide?null:YEAR,schoolwide?null:CLASS);
        OffsetDateTime recorded=reviewed.atTime(10,0).atOffset(ZoneOffset.UTC),approval=reviewed.atTime(12,0).atOffset(ZoneOffset.UTC);
        execute(db,"""
            insert into school_withdrawal_intent_revision(school_id,student_id,intent_id,revision,prior_revision,
                author_subject,reviewed_on,reviewed_timezone,recorded_at,effective_on,effective_onset)
            values (?,?,?,1,null,'synthetic-author',?,'UTC',?,?,?)
            """,school,student,intent,reviewed,recorded,effective,effective.atStartOfDay().atOffset(ZoneOffset.UTC).plusHours(malformed?12:0));
        execute(db,"""
            insert into school_withdrawal_approval_evidence(school_id,student_id,intent_id,id,scope,scope_key,intent_revision,
                author_subject,reviewed_on,reviewed_timezone,intent_recorded_at,reviewer_subject,approved_at)
            values (?,?,?,?,?,?,1,'synthetic-author',?,'UTC',?,'synthetic-reviewer',?)
            """,school,student,intent,UUID.randomUUID(),kind,key,reviewed,recorded,approval);
    }
    private static List<String> snapshot(Connection db,UUID school)throws Exception{
        var state=new java.util.ArrayList<String>();
        for(String table:List.of("learning_course","learning_lesson","learning_completion","student_placement","guardian_relationship","audit_event"))
            try(var p=db.prepareStatement("select coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                p.setObject(1,school);try(var rows=p.executeQuery()){rows.next();state.add(rows.getString(1));}
            }
        return List.copyOf(state);
    }
    private static void awaitGate(Connection blocker)throws Exception{
        long pid=count(blocker,"select pg_backend_pid()"),deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(blocker,"select count(*) from pg_stat_activity where ?=any(pg_blocking_pids(pid)) and query ilike '%enrollment_cutover_lock%'",pid)==0){
            if(System.nanoTime()>=deadline)throw new AssertionError("No expected shared gate wait");
            Thread.sleep(25);execute(blocker,"select pg_stat_clear_snapshot()");
        }
    }
    private static void awaitLessonRead(Connection blocker)throws Exception{
        long pid=count(blocker,"select pg_backend_pid()"),deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(blocker,"""
            select count(*) from pg_locks l join pg_stat_activity a on a.pid=l.pid
            where l.locktype='relation' and l.relation=to_regclass('public.learning_lesson')
                and l.mode='AccessShareLock' and not l.granted
                and ?=any(pg_blocking_pids(a.pid)) and a.query ilike 'with course_lessons%'
            """,pid)==0){
            if(System.nanoTime()>=deadline)throw new AssertionError("No expected actual lesson continuation relation wait");
            Thread.sleep(25);execute(blocker,"select pg_stat_clear_snapshot()");
        }
    }
    private static SchoolLearningCompletionService service(JdbcClient db){
        var schools=new SchoolService(db);return new SchoolLearningCompletionService(db,new SchoolLearningService(db,schools,new ClassStaffService(db,schools)));
    }
    private static String actor(UUID student){return "synthetic-learning-continuation-"+student.toString().substring(34);}
    private static void flags(SchoolLearningCompletionService service,boolean local,boolean cross){
        ReflectionTestUtils.setField(service,"withdrawalContinuationGuardEnabled",local);
        ReflectionTestUtils.setField(service,"withdrawalCrossDomainGatesApproved",cross);
    }
    private static void expect(int code,Runnable action){
        assertThat(assertThrows(ResponseStatusException.class,action::run).getStatusCode().value()).isEqualTo(code);
    }
    private static void role(Connection db,boolean app)throws Exception{execute(db,app?"set local role edu_app":"reset role");}
    private static TransactionTemplate transaction(SingleConnectionDataSource ds){
        var tx=new TransactionTemplate(new DataSourceTransactionManager(ds));
        tx.setIsolationLevel(TransactionDefinition.ISOLATION_READ_COMMITTED);return tx;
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
    private static UUID id(int n){return UUID.fromString("a127f026-8f27-4018-8000-%012d".formatted(n));}
}
