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
import org.springframework.mock.web.MockHttpServletRequest;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.test.util.ReflectionTestUtils;
import org.springframework.transaction.TransactionDefinition;
import org.springframework.transaction.support.TransactionTemplate;
import static org.assertj.core.api.Assertions.assertThat;

@SpringBootTest
@Import(WithdrawalOwnExamScheduleGuardTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class WithdrawalOwnExamScheduleGuardTest{
    private static final UUID A=id(1),B=id(2),RACE=id(3),YEAR=id(4),CLASS=id(5),TERM=id(6),SUBJECT=id(7),
        COURSE=id(8),LEARNER=id(9),SIBLING=id(10),BAD=id(11),FIRST=id(100),SECOND=id(101);
    private static final String OWN="synthetic-exam-feed-own",OTHER="synthetic-exam-feed-sibling",MALFORMED="synthetic-exam-feed-malformed",GUARDIAN="synthetic-exam-feed-guardian";
    private static final String TABLES="school_withdrawal_intent,school_withdrawal_intent_revision,school_withdrawal_approval_evidence";
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{ @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture only");};} }
    @Test void exactUpcomingScheduleFiltersBeforeLookaheadAndDistinguishesEmptyFromUnavailable()throws Exception{
        try(var owner=owner()){
            assertNoSelect(owner);
            var ds=new SingleConnectionDataSource(owner,true);
            transaction(ds).executeWithoutResult(status->{
                try{
                    var db=JdbcClient.create(ds);
                    var service=new OwnCourseExamScheduleService(db,new SchoolService(db));
                    var endpoint=new OwnCourseExamSchedules(service);
                    LocalDate today=db.sql("select (clock_timestamp() at time zone 'UTC')::date").query(LocalDate.class).single();
                    seed(owner,A,today);seed(owner,B,today);
                    approved(owner,A,LEARNER,id(20),"PLACEMENT",today.plusDays(2),today.minusDays(1),false);
                    approved(owner,A,LEARNER,id(21),"SCHOOL",today.plusDays(4),today.minusDays(1),false);
                    approved(owner,A,SIBLING,id(22),"SCHOOL",today.minusDays(1),today.minusDays(3),false);
                    approved(owner,A,BAD,id(23),"PLACEMENT",today.plusDays(2),today.minusDays(1),true);
                    long examCount=count(owner,"select count(*) from exam_session where school_id in (?,?)",A,B);
                    role(owner,true);
                    var legacy=endpoint.read(jwt(OWN),A,COURSE.toString(),new MockHttpServletRequest());
                    assertThat(legacy.getStatusCode().value()).isEqualTo(200);
                    assertThat(legacy.getHeaders().getCacheControl()).isEqualTo("no-store");
                    assertThat(legacy.getBody().exams()).hasSize(30);
                    assertThat(legacy.getBody().truncated()).isTrue();
                    flags(service,true,false);unavailable(endpoint,OWN,A);
                    flags(service,true,true);unavailable(endpoint,OWN,A);
                    var guardian=endpoint.read(jwt(GUARDIAN),A,COURSE.toString(),new MockHttpServletRequest());
                    assertThat(guardian.getStatusCode().value()).isEqualTo(404);
                    assertThat(guardian.getHeaders().getCacheControl()).isEqualTo("no-store");
                    role(owner,false);execute(owner,"grant select on "+TABLES+" to edu_app");role(owner,true);
                    var result=endpoint.read(jwt(OWN),A,COURSE.toString(),new MockHttpServletRequest());
                    assertThat(result.getStatusCode().value()).isEqualTo(200);
                    assertThat(result.getHeaders().getCacheControl()).isEqualTo("no-store");
                    assertThat(result.getBody().fromSchoolDay()).isEqualTo(today);
                    assertThat(result.getBody().exams().stream().map(OwnCourseScheduledExam::id)).containsExactly(FIRST,SECOND);
                    // Thirty-eight excluded rows cannot create a false overflow
                    // indication; the bound is applied after the cutoff predicate.
                    assertThat(result.getBody().truncated()).isFalse();
                    var excluded=endpoint.read(jwt(OTHER),A,COURSE.toString(),new MockHttpServletRequest());
                    assertThat(excluded.getStatusCode().value()).isEqualTo(200);
                    assertThat(excluded.getHeaders().getCacheControl()).isEqualTo("no-store");
                    assertThat(excluded.getBody().exams()).isEmpty();
                    assertThat(excluded.getBody().truncated()).isFalse();
                    unavailable(endpoint,MALFORMED,A);
                    var peer=endpoint.read(jwt(OWN),B,COURSE.toString(),new MockHttpServletRequest());
                    assertThat(peer.getStatusCode().value()).isEqualTo(200);assertThat(peer.getBody().exams()).hasSize(30);
                    assertThat(peer.getBody().truncated()).isTrue();
                    assertThat(endpoint.read(jwt(OWN),A,id(99).toString(),new MockHttpServletRequest()).getStatusCode().value()).isEqualTo(404);
                    role(owner,false);
                    assertThat(count(owner,"select count(*) from exam_session where school_id in (?,?)",A,B)).isEqualTo(examCount);
                    assertThat(count(owner,"select count(*) from audit_event where school_id in (?,?)",A,B)).isZero();
                }catch(Exception failure){throw new IllegalStateException(failure);}
                finally{status.setRollbackOnly();}
            });
        }
        try(var owner=owner()){assertNoSelect(owner);assertThat(count(owner,"select count(*) from school where id in (?,?)",A,B)).isZero();}
    }
    @Test void exactOwnAccountRecheckedAfterSchoolGateWaitBeforeExamAndLearningModuleLocks()throws Exception{
        try(var setup=owner()){
            setup.setAutoCommit(false);seed(setup,RACE,LocalDate.now(ZoneOffset.UTC));setup.commit();
        }
        try{
            try(var gate=owner();var worker=Executors.newSingleThreadExecutor()){
                gate.setAutoCommit(false);
                execute(gate,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:enrollment-cutover:"+RACE);
                var pending=worker.submit(()->{
                    try(var owner=owner()){
                        var ds=new SingleConnectionDataSource(owner,true);
                        return transaction(ds).execute(status->{
                            try{
                                try{execute(owner,"grant select on "+TABLES+" to edu_app");role(owner,true);}
                                catch(Exception ex){throw new IllegalStateException(ex);}
                                var db=JdbcClient.create(ds);
                                var service=new OwnCourseExamScheduleService(db,new SchoolService(db));flags(service,true,true);
                                return new OwnCourseExamSchedules(service).read(jwt(OWN),RACE,COURSE.toString(),new MockHttpServletRequest());
                            }finally{status.setRollbackOnly();}
                        });
                    }
                });
                try{
                    long pid=count(gate,"select pg_backend_pid()"),deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
                    while(count(gate,"select count(*) from pg_stat_activity where ?=any(pg_blocking_pids(pid)) and query ilike '%enrollment_cutover_lock%'",pid)==0){
                        if(System.nanoTime()>=deadline)throw new AssertionError("No exact own feed cutover wait");
                        Thread.sleep(25);execute(gate,"select pg_stat_clear_snapshot()");
                    }
                    for(String module:List.of("exams","learning"))
                        assertThat(count(gate,"select case when pg_try_advisory_xact_lock(hashtextextended(?,0)) then 1 else 0 end",
                            "eduverse:school-module:"+RACE+":"+module)).isEqualTo(1);
                    try(var other=owner()){execute(other,"update school_membership set active=false where school_id=? and subject=?",RACE,OWN);}
                }finally{gate.rollback();}
                var denied=pending.get(15,TimeUnit.SECONDS);
                assertThat(denied.getStatusCode().value()).isEqualTo(404);
                assertThat(denied.getHeaders().getCacheControl()).isEqualTo("no-store");assertThat(denied.getBody()).isNull();
            }
            try(var owner=owner()){assertNoSelect(owner);assertThat(count(owner,"select count(*) from audit_event where school_id=?",RACE)).isZero();}
        }finally{
            try(var owner=owner()){
                owner.setAutoCommit(false);
                for(String table:List.of("exam_session","learning_course","guardian_relationship","student_account","school_membership","student_placement","student","academic_term","academic_subject","academic_class","academic_year","school_module_setting"))
                    execute(owner,"delete from "+table+" where school_id=?",RACE);
                execute(owner,"delete from school where id=?",RACE);owner.commit();
            }
        }
    }
    private static void unavailable(OwnCourseExamSchedules endpoint,String actor,UUID school){
        var result=endpoint.read(jwt(actor),school,COURSE.toString(),new MockHttpServletRequest());
        assertThat(result.getStatusCode().value()).isEqualTo(503);assertThat(result.getHeaders().getCacheControl()).isEqualTo("no-store");assertThat(result.getBody()).isNull();
    }
    private static Jwt jwt(String subject){return Jwt.withTokenValue("synthetic").header("alg","none").claim("sub",subject).build();}
    private static TransactionTemplate transaction(SingleConnectionDataSource ds){
        var result=new TransactionTemplate(new DataSourceTransactionManager(ds));result.setIsolationLevel(TransactionDefinition.ISOLATION_READ_COMMITTED);return result;
    }
    private static void flags(OwnCourseExamScheduleService service,boolean local,boolean cross){
        ReflectionTestUtils.setField(service,"withdrawalOwnExamScheduleGuardEnabled",local);
        ReflectionTestUtils.setField(service,"withdrawalCrossDomainGatesApproved",cross);
    }
    private static void role(Connection db,boolean app)throws Exception{execute(db,app?"set local role edu_app":"reset role");}
    private static String actor(UUID student){return student.equals(LEARNER)?OWN:student.equals(SIBLING)?OTHER:MALFORMED;}
    private static void seed(Connection db,UUID school,LocalDate today)throws Exception{
        execute(db,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic feed cutoff','#164E63','UTC','en-IN',false)",school,"synthetic-exam-feed-"+school.toString().substring(34));
        execute(db,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',?,?)",school,YEAR,today.minusDays(30),today.plusDays(90));
        execute(db,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A')",school,YEAR,CLASS);
        execute(db,"insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values (?,?,?,'Synthetic term',?,?)",school,YEAR,TERM,today.minusDays(20),today.plusDays(80));
        execute(db,"insert into academic_subject(school_id,year_id,id,code,label) values (?,?,?,'SYNTH','Synthetic subject')",school,YEAR,SUBJECT);
        for(UUID student:List.of(LEARNER,SIBLING,BAD)){
            execute(db,"insert into student(school_id,id,student_number,display_name) values (?,?,?,'Synthetic learner')",school,student,"SYNTH-"+student.toString().substring(34));
            execute(db,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,YEAR,student,CLASS);
            execute(db,"insert into school_membership(school_id,subject) values (?,?)",school,actor(student));
            execute(db,"insert into student_account(school_id,student_id,subject) values (?,?,?)",school,student,actor(student));
        }
        execute(db,"insert into school_membership(school_id,subject) values (?,?)",school,GUARDIAN);
        execute(db,"insert into guardian_relationship(school_id,student_id,subject) values (?,?,?)",school,LEARNER,GUARDIAN);
        execute(db,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'learning',true,1)",school);
        execute(db,"insert into learning_course(school_id,year_id,class_id,subject_id,id,title,summary,state,published_at) values (?,?,?,?,?,'Synthetic course','Summary','PUBLISHED',clock_timestamp())",school,YEAR,CLASS,SUBJECT,COURSE);
        for(int day=0;day<40;day++)execute(db,"""
            insert into exam_session(school_id,year_id,term_id,class_id,subject_id,id,title,exam_on,starts_minute,ends_minute,state,revision)
            values (?,?,?,?,?,?,'Synthetic exam',?,540,600,'PUBLISHED',1)
            """,school,YEAR,TERM,CLASS,SUBJECT,id(100+day),today.plusDays(day));
    }
    private static void approved(Connection db,UUID school,UUID student,UUID intent,String kind,LocalDate effective,LocalDate reviewed,boolean malformed)throws Exception{
        boolean placement=kind.equals("PLACEMENT");UUID key=placement?YEAR:student;
        execute(db,"insert into school_withdrawal_intent(school_id,student_id,id,scope,scope_key,year_id,class_id) values (?,?,?,?,?,?,?)",school,student,intent,kind,key,placement?YEAR:null,placement?CLASS:null);
        var recorded=reviewed.atTime(10,0).atOffset(ZoneOffset.UTC);
        var onset=effective.atStartOfDay().atOffset(ZoneOffset.UTC).plusHours(malformed?12:0);
        execute(db,"""
            insert into school_withdrawal_intent_revision(school_id,student_id,intent_id,revision,prior_revision,author_subject,reviewed_on,reviewed_timezone,recorded_at,effective_on,effective_onset)
            values (?,?,?,1,null,'synthetic-author',?,'UTC',?,?,?)
            """,school,student,intent,reviewed,recorded,effective,onset);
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
    private static UUID id(int n){return UUID.fromString("a127f00e-8f27-4018-8000-%012d".formatted(n));}
}
