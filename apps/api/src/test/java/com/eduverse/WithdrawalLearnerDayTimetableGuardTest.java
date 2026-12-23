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
import org.springframework.mock.web.MockHttpServletRequest;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.test.util.ReflectionTestUtils;
import org.springframework.transaction.TransactionDefinition;
import org.springframework.transaction.support.TransactionTemplate;
import static org.assertj.core.api.Assertions.assertThat;

@SpringBootTest
@Import(WithdrawalLearnerDayTimetableGuardTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class WithdrawalLearnerDayTimetableGuardTest {
    private static final UUID A=id(1),B=id(2),RACE_LINK=id(3),RACE_MEMBER=id(4),RACE_ZONE=id(5),YEAR=id(6),NEXT_YEAR=id(7),
        CLASS=id(8),NEXT_CLASS=id(9),TERM=id(10),SUBJECT=id(11),SHADOW=id(12),EXIT=id(13),PLACEMENT_EXIT=id(14),SIBLING=id(15),BAD=id(16),
        RACE_TODAY=id(17);
    private static final String GUARDIAN="synthetic-withdrawal-timetable-guardian",STAFF="synthetic-withdrawal-timetable-staff";
    private static final String TABLES="school_withdrawal_intent,school_withdrawal_intent_revision,school_withdrawal_approval_evidence";
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic only");};}
    }

    @Test void explicitFutureProjectionOnlyUsesExactCutoffAndPreservesPastPatterns()throws Exception{
        fixture((owner,service,today)->{
            seed(owner,A,today);seed(owner,B,today);
            approved(owner,A,EXIT,id(30),null,today.minusDays(1),today.minusDays(3),false);
            approved(owner,A,PLACEMENT_EXIT,id(31),CLASS,today.plusDays(2),today.minusDays(1),false);
            approved(owner,A,BAD,id(32),null,today.plusDays(2),today.minusDays(1),true);
            role(owner,true);
            var endpoint=new LearnerDayTimetable(service);
            // The legacy route branch stays read-only and requires no V127
            // runtime ACL. The pattern is an observation, not enrollment.
            var original=available(endpoint,actor(EXIT),A,today.plusDays(1));
            assertThat(original.classId()).isEqualTo(CLASS);
            assertThat(original.regularPeriods()).hasSize(1);
            var past=available(endpoint,actor(EXIT),A,today.minusDays(2));
            assertThat(availableToday(endpoint,actor(EXIT),A)).isEqualTo(available(endpoint,actor(EXIT),A,today));
            flags(service,true,false);
            assertThat(available(endpoint,actor(EXIT),A,today.minusDays(2))).isEqualTo(past);
            unavailable(endpoint,actor(EXIT),A,today);
            unavailableToday(endpoint,actor(EXIT),A);
            unavailableToday(endpoint,actor(SIBLING),A);
            flags(service,true,true);
            // Incomplete guard denies only prospective data, not historical
            // patterns whose selected day is still before current school day.
            unavailable(endpoint,actor(SIBLING),A,today.plusDays(1));
            unavailableToday(endpoint,actor(SIBLING),A);
            assertThat(available(endpoint,actor(EXIT),A,today.minusDays(2))).isEqualTo(past);
            role(owner,false);
            execute(owner,"grant select on "+TABLES+" to edu_app");
            var before=snapshot(owner,A);
            role(owner,true);
            unavailable(endpoint,actor(EXIT),A,today);
            unavailable(endpoint,actor(EXIT),A,today.plusDays(2));
            unavailable(endpoint,actor(EXIT),A,today.plusDays(17));
            assertThat(available(endpoint,actor(EXIT),A,today.minusDays(2))).isEqualTo(past);
            assertThat(available(endpoint,actor(PLACEMENT_EXIT),A,today.plusDays(1)).classId()).isEqualTo(CLASS);
            unavailable(endpoint,actor(PLACEMENT_EXIT),A,today.plusDays(2));
            assertThat(available(endpoint,actor(PLACEMENT_EXIT),A,today.plusDays(17)).classId()).isEqualTo(NEXT_CLASS);
            assertThat(available(endpoint,actor(SIBLING),A,today).regularPeriods()).hasSize(1);
            unavailableToday(endpoint,actor(EXIT),A);
            assertThat(availableToday(endpoint,actor(PLACEMENT_EXIT),A)).isEqualTo(available(endpoint,actor(PLACEMENT_EXIT),A,today));
            assertThat(availableToday(endpoint,actor(SIBLING),A)).isEqualTo(available(endpoint,actor(SIBLING),A,today));
            assertThat(availableToday(endpoint,actor(EXIT),B)).isEqualTo(available(endpoint,actor(EXIT),B,today));
            unavailableToday(endpoint,GUARDIAN,A);unavailableToday(endpoint,STAFF,A);
            assertThat(available(endpoint,actor(EXIT),B,today.plusDays(1))).isEqualTo(
                new RecordedLearnerDay(B,original.on(),original.yearId(),original.classId(),original.termId(),original.regularPeriods()));
            unavailable(endpoint,actor(BAD),A,today.plusDays(1));
            assertThat(available(endpoint,actor(BAD),A,today.minusDays(2)).regularPeriods()).hasSize(1);
            unavailable(endpoint,GUARDIAN,A,today);unavailable(endpoint,STAFF,A,today);
            role(owner,false);assertThat(snapshot(owner,A)).isEqualTo(before);
            // A second covering term is still unavailable, never false empty
            // or arbitrary selection, regardless of the cutoff observation.
            execute(owner,"insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values (?,?,?,'Shadow',?,?)",
                A,YEAR,SHADOW,today,today.plusDays(1));
            role(owner,true);unavailable(endpoint,actor(SIBLING),A,today);
            unavailableToday(endpoint,actor(SIBLING),A);
            assertThat(available(endpoint,actor(SIBLING),A,today.minusDays(2)).regularPeriods()).hasSize(1);
            role(owner,false);
            assertThat(count(owner,"select count(*) from audit_event where school_id=?",A)).isZero();
        });
    }

    @Test void realCutoverBeforePeriodWaitAndLateLinkMembershipOrZoneChangeReturnGenericUnavailable()throws Exception{
        for(UUID school:List.of(RACE_LINK,RACE_MEMBER,RACE_ZONE,RACE_TODAY)){
            try(var setup=owner()){
                setup.setAutoCommit(false);seed(setup,school,LocalDate.now(ZoneOffset.UTC));setup.commit();
            }
            try{
                try(var gate=owner();var periods=owner();var worker=Executors.newSingleThreadExecutor()){
                    gate.setAutoCommit(false);periods.setAutoCommit(false);
                    execute(gate,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:enrollment-cutover:"+school);
                    execute(periods,"lock table class_timetable_period in access exclusive mode");
                    var pending=worker.submit(()->{
                        try(var owner=owner()){
                            var ds=new SingleConnectionDataSource(owner,true);
                            return transaction(ds).execute(status->{
                                try{
                                    try{execute(owner,"grant select on "+TABLES+" to edu_app");role(owner,true);}
                                    catch(Exception failure){throw new IllegalStateException(failure);}
                                    var db=JdbcClient.create(ds);var service=new LearnerDayTimetableService(db,new SchoolService(db));
                                    flags(service,true,true);
                                    var date=db.sql("select (clock_timestamp() at time zone 'UTC')::date").query(LocalDate.class).single().plusDays(1);
                                    return school.equals(RACE_TODAY)?selectedToday(new LearnerDayTimetable(service),actor(SIBLING),school):
                                        selected(new LearnerDayTimetable(service),actor(SIBLING),school,date);
                                }finally{status.setRollbackOnly();}
                            });
                        }
                    });
                    try{
                        await(gate,"enrollment_cutover_lock");gate.rollback();
                        // Actual period SELECT is blocked after the initial
                        // exact linked learner/term/date/cutoff observation.
                        awaitPeriodRead(periods);
                        if(school.equals(RACE_LINK))
                            execute(periods,"update student_account set revoked_at=clock_timestamp() where school_id=? and subject=?",school,actor(SIBLING));
                        else if(school.equals(RACE_MEMBER))
                            execute(periods,"update school_membership set active=false where school_id=? and subject=?",school,actor(SIBLING));
                        else
                            execute(periods,"update school set timezone=case when (clock_timestamp() at time zone 'Pacific/Kiritimati')::date > (clock_timestamp() at time zone 'UTC')::date then 'Pacific/Kiritimati' else 'Etc/GMT+12' end where id=?",school);
                        periods.commit();
                    }finally{gate.rollback();periods.rollback();}
                    var result=pending.get(15,TimeUnit.SECONDS);
                    assertThat(result.getStatusCode().value()).isEqualTo(404);
                    assertThat(result.getHeaders().getCacheControl()).isEqualTo("no-store");
                    assertThat(result.getBody()).isNull();
                }
                try(var owner=owner()){
                    assertNoSelect(owner);assertThat(count(owner,"select count(*) from audit_event where school_id=?",school)).isZero();
                }
            }finally{
                try(var owner=owner()){
                    owner.setAutoCommit(false);
                    for(String table:List.of("class_timetable_period","guardian_relationship","student_account","school_membership",
                        "student_placement","student","academic_term","academic_subject","academic_class","academic_year"))
                        execute(owner,"delete from "+table+" where school_id=?",school);
                    execute(owner,"delete from school where id=?",school);owner.commit();
                }
            }
        }
    }

    private static org.springframework.http.ResponseEntity<RecordedLearnerDay> selected(LearnerDayTimetable endpoint,String actor,UUID school,LocalDate date){
        var request=new MockHttpServletRequest();request.setParameter("on",date.toString());
        return endpoint.read(Jwt.withTokenValue("synthetic").header("alg","none").subject(actor).build(),school,request);
    }
    private static org.springframework.http.ResponseEntity<RecordedLearnerDay> selectedToday(LearnerDayTimetable endpoint,String actor,UUID school){
        var request=new MockHttpServletRequest();
        return endpoint.today(Jwt.withTokenValue("synthetic").header("alg","none").subject(actor).build(),school,request);
    }
    private static RecordedLearnerDay availableToday(LearnerDayTimetable endpoint,String actor,UUID school){
        var result=selectedToday(endpoint,actor,school);
        assertThat(result.getStatusCode().value()).isEqualTo(200);assertThat(result.getHeaders().getCacheControl()).isEqualTo("no-store");
        assertThat(result.getBody()).isNotNull();return result.getBody();
    }
    private static void unavailableToday(LearnerDayTimetable endpoint,String actor,UUID school){
        var result=selectedToday(endpoint,actor,school);
        assertThat(result.getStatusCode().value()).isEqualTo(404);assertThat(result.getHeaders().getCacheControl()).isEqualTo("no-store");
        assertThat(result.getBody()).isNull();
    }
    private static RecordedLearnerDay available(LearnerDayTimetable endpoint,String actor,UUID school,LocalDate date){
        var result=selected(endpoint,actor,school,date);
        assertThat(result.getStatusCode().value()).isEqualTo(200);assertThat(result.getHeaders().getCacheControl()).isEqualTo("no-store");
        assertThat(result.getBody()).isNotNull();return result.getBody();
    }
    private static void unavailable(LearnerDayTimetable endpoint,String actor,UUID school,LocalDate date){
        var result=selected(endpoint,actor,school,date);
        assertThat(result.getStatusCode().value()).isEqualTo(404);assertThat(result.getHeaders().getCacheControl()).isEqualTo("no-store");
        assertThat(result.getBody()).isNull();
    }
    @FunctionalInterface interface Work{void run(Connection owner,LearnerDayTimetableService service,LocalDate today)throws Exception;}
    private void fixture(Work work)throws Exception{
        try(var owner=owner()){
            assertNoSelect(owner);
            var ds=new SingleConnectionDataSource(owner,true);
            transaction(ds).executeWithoutResult(status->{
                try{
                    var db=JdbcClient.create(ds);var service=new LearnerDayTimetableService(db,new SchoolService(db));
                    var today=db.sql("select (clock_timestamp() at time zone 'UTC')::date").query(LocalDate.class).single();
                    work.run(owner,service,today);
                }catch(Exception failure){throw new IllegalStateException(failure);}
                finally{status.setRollbackOnly();}
            });
        }
        try(var owner=owner()){
            assertNoSelect(owner);assertThat(count(owner,"select count(*) from school where id in (?,?)",A,B)).isZero();
        }
    }
    private static TransactionTemplate transaction(SingleConnectionDataSource ds){
        var template=new TransactionTemplate(new DataSourceTransactionManager(ds));
        template.setIsolationLevel(TransactionDefinition.ISOLATION_READ_COMMITTED);return template;
    }
    private static void flags(LearnerDayTimetableService service,boolean local,boolean cross){
        ReflectionTestUtils.setField(service,"withdrawalLearnerDayGuardEnabled",local);
        ReflectionTestUtils.setField(service,"withdrawalCrossDomainGatesApproved",cross);
    }
    private static String actor(UUID student){return "synthetic-withdrawal-timetable-"+student.toString().substring(34);}
    private static void role(Connection db,boolean app)throws Exception{execute(db,app?"set local role edu_app":"reset role");}
    private static void seed(Connection db,UUID school,LocalDate today)throws Exception{
        execute(db,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic timetable cutoff','#164E63','UTC','en-IN',false)",
            school,"synthetic-withdrawal-timetable-"+school.toString().substring(34));
        for(UUID year:List.of(YEAR,NEXT_YEAR)){
            LocalDate start=year.equals(YEAR)?today.minusDays(30):today.plusDays(15),end=year.equals(YEAR)?today.plusDays(14):today.plusDays(60);
            UUID clazz=year.equals(YEAR)?CLASS:NEXT_CLASS;
            execute(db,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,?, ?,?)",school,year,"Synthetic year "+year,start,end);
            execute(db,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A')",school,year,clazz);
            execute(db,"insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values (?,?,?,'Synthetic term',?,?)",school,year,TERM,start,end);
            execute(db,"insert into academic_subject(school_id,year_id,id,code,label) values (?,?,?,'SYNTH','Synthetic subject')",school,year,SUBJECT);
            for(int weekday=1;weekday<=7;weekday++)
                execute(db,"insert into class_timetable_period(school_id,year_id,class_id,term_id,id,subject_id,weekday,starts_minute,ends_minute) values (?,?,?,?,?,?,?,540,600)",
                    school,year,clazz,TERM,id((year.equals(YEAR)?100:200)+weekday),SUBJECT,weekday);
        }
        for(UUID student:List.of(EXIT,PLACEMENT_EXIT,SIBLING,BAD)){
            execute(db,"insert into student(school_id,id,student_number,display_name) values (?,?,?,'Synthetic learner')",school,student,"SYNTH-"+student.toString().substring(34));
            execute(db,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,YEAR,student,CLASS);
            execute(db,"insert into school_membership(school_id,subject) values (?,?)",school,actor(student));
            execute(db,"insert into student_account(school_id,student_id,subject) values (?,?,?)",school,student,actor(student));
        }
        for(UUID student:List.of(EXIT,PLACEMENT_EXIT))
            execute(db,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,NEXT_YEAR,student,NEXT_CLASS);
        for(String actor:List.of(GUARDIAN,STAFF))execute(db,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
        execute(db,"insert into guardian_relationship(school_id,student_id,subject) values (?,?,?)",school,EXIT,GUARDIAN);
    }
    private static void approved(Connection db,UUID school,UUID student,UUID intent,UUID clazz,LocalDate effective,LocalDate reviewed,boolean malformed)throws Exception{
        String kind=clazz==null?"SCHOOL":"PLACEMENT";UUID key=clazz==null?student:YEAR;
        execute(db,"insert into school_withdrawal_intent(school_id,student_id,id,scope,scope_key,year_id,class_id) values (?,?,?,?,?,?,?)",school,student,intent,kind,key,clazz==null?null:YEAR,clazz);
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
        for(String table:List.of("class_timetable_period","student_placement","guardian_relationship","audit_event"))
            try(var p=db.prepareStatement("select coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                p.setObject(1,school);try(var rows=p.executeQuery()){rows.next();state.add(rows.getString(1));}
            }
        return List.copyOf(state);
    }
    private static void awaitPeriodRead(Connection blocker)throws Exception{
        // The period table occurs past the default pg_stat_activity query
        // text truncation boundary (after OWN_SCOPE). Prove the actual wait
        // by relation OID and AccessShareLock, not a missing SQL suffix.
        long pid=count(blocker,"select pg_backend_pid()"),deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(blocker,"""
            select count(*) from pg_locks l join pg_stat_activity a on a.pid=l.pid
            where l.locktype='relation' and l.relation=to_regclass('public.class_timetable_period')
                and l.mode='AccessShareLock' and not l.granted
                and ?=any(pg_blocking_pids(a.pid)) and a.query ilike 'with own_placements%'
            """,pid)==0){
            if(System.nanoTime()>=deadline)throw new AssertionError("No expected PG period relation read wait");
            Thread.sleep(25);execute(blocker,"select pg_stat_clear_snapshot()");
        }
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
    private static UUID id(int n){return UUID.fromString("a127f022-8f27-4018-8000-%012d".formatted(n));}
}
