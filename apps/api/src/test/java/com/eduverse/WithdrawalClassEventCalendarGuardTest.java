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
@Import(WithdrawalClassEventCalendarGuardTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class WithdrawalClassEventCalendarGuardTest {
    private static final UUID A=id(1),B=id(2),RACE=id(3),YEAR=id(4),CLASS=id(5),OTHER_CLASS=id(6),EXIT=id(7),SIBLING=id(8),FUTURE=id(9),
        HIDDEN=id(20),CURRENT_SEAT=id(21),CANCELLED_SEAT=id(22),OTHER_SEAT=id(23),CLOSURE=id(24),SCHOOLWIDE=id(25),EARLY=id(26),SPAN=id(27),PAST=id(90);
    private static final String GUARDIAN="synthetic-class-calendar-guardian",BOTH="synthetic-class-calendar-both",
        LATE="synthetic-class-calendar-late",STAFF="synthetic-class-calendar-staff",OVERFLOW="synthetic-class-calendar-overflow";
    private static final String TABLES="school_withdrawal_intent,school_withdrawal_intent_revision,school_withdrawal_approval_evidence";
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic only");};}
    }

    @Test void futureClassEventsFilteredBeforeCursorExceptExactCloseoutAndIndependentAuthority()throws Exception{
        fixture((owner,db,calendar,today)->{
            seed(owner,A,today);seed(owner,B,today);
            role(owner,true);
            var registrations=new SchoolEventRegistrationService(db,new SchoolService(db));
            var current=registrations.register(actor(EXIT),A,CURRENT_SEAT,id(40)).receipt();
            var cancelled=registrations.register(actor(EXIT),A,CANCELLED_SEAT,id(41)).receipt();
            registrations.cancel(actor(EXIT),A,CANCELLED_SEAT,cancelled.id(),0);
            registrations.register(actor(SIBLING),A,OTHER_SEAT,id(42));
            role(owner,false);
            // Late link cannot see a prior exact seat as if it were within
            // its current verification. Current guardian link remains.
            execute(owner,"insert into guardian_relationship(school_id,student_id,subject,verified_at) values (?,?,?,clock_timestamp())",A,EXIT,LATE);
            approved(owner,A,EXIT,id(30),null,today.minusDays(1),today.minusDays(3));
            approved(owner,A,FUTURE,id(31),OTHER_CLASS,today.plusDays(6),today.minusDays(1));
            role(owner,true);
            assertThat(page(calendar,GUARDIAN,A,today,100,null)).extracting(PublishedCalendarEvent::id)
                .containsExactly(HIDDEN,CURRENT_SEAT,CANCELLED_SEAT,OTHER_SEAT,CLOSURE,SCHOOLWIDE,PAST);
            flags(calendar,true,false);expect(503,()->page(calendar,GUARDIAN,A,today,1,null));
            flags(calendar,true,true);expect(503,()->page(calendar,GUARDIAN,A,today,1,null));
            role(owner,false);
            execute(owner,"grant select on "+TABLES+" to edu_app");
            var before=snapshot(owner,A);
            role(owner,true);
            // Raw leading HIDDEN UUID excluded; independent exact closeout
            // card fills the page, with no unrelated sibling's seat.
            assertThat(page(calendar,GUARDIAN,A,today,1,null)).extracting(PublishedCalendarEvent::id).containsExactly(CURRENT_SEAT);
            assertThat(page(calendar,GUARDIAN,A,today,1,CURRENT_SEAT)).extracting(PublishedCalendarEvent::id).containsExactly(CANCELLED_SEAT);
            assertThat(page(calendar,GUARDIAN,A,today,1,CANCELLED_SEAT)).extracting(PublishedCalendarEvent::id).containsExactly(CLOSURE);
            assertThat(page(calendar,GUARDIAN,A,today,100,null)).extracting(PublishedCalendarEvent::id)
                .containsExactly(CURRENT_SEAT,CANCELLED_SEAT,CLOSURE,SCHOOLWIDE,PAST);
            assertThat(page(calendar,actor(EXIT),A,today,100,null)).extracting(PublishedCalendarEvent::id)
                .containsExactly(CURRENT_SEAT,CANCELLED_SEAT,CLOSURE,SCHOOLWIDE,PAST);
            assertThat(page(calendar,LATE,A,today,100,null)).extracting(PublishedCalendarEvent::id)
                .containsExactly(CLOSURE,SCHOOLWIDE,PAST);
            assertThat(page(calendar,BOTH,A,today,100,null)).extracting(PublishedCalendarEvent::id)
                .containsExactly(HIDDEN,CURRENT_SEAT,CANCELLED_SEAT,OTHER_SEAT,CLOSURE,SCHOOLWIDE,PAST);
            assertThat(page(calendar,STAFF,A,today,100,null)).extracting(PublishedCalendarEvent::id)
                .containsExactly(HIDDEN,CURRENT_SEAT,CANCELLED_SEAT,OTHER_SEAT,CLOSURE,SCHOOLWIDE,PAST);
            assertThat(page(calendar,actor(FUTURE),A,today,100,null)).extracting(PublishedCalendarEvent::id)
                .containsExactly(SCHOOLWIDE,EARLY);
            assertThat(page(calendar,actor(EXIT),B,today,100,null)).extracting(PublishedCalendarEvent::id)
                .containsExactly(HIDDEN,CURRENT_SEAT,CANCELLED_SEAT,OTHER_SEAT,CLOSURE,SCHOOLWIDE,PAST);
            // Preserve original exact authorized receipt and cancel route,
            // without changing registration service or adding a new seat.
            assertThat(registrations.member(actor(EXIT),A,CURRENT_SEAT,null).registration()).isEqualTo(current);
            assertThat(registrations.member(actor(EXIT),A,CURRENT_SEAT,null).canCancel()).isTrue();
            assertThat(registrations.member(GUARDIAN,A,CURRENT_SEAT,EXIT).registration()).isEqualTo(current);
            assertThat(registrations.member(GUARDIAN,A,CANCELLED_SEAT,EXIT).registration().state()).isEqualTo("CANCELLED");
            assertThat(registrations.member(LATE,A,CANCELLED_SEAT,EXIT).registration()).isNull();
            role(owner,false);assertThat(snapshot(owner,A)).isEqualTo(before);role(owner,true);
            registrations.cancel(actor(EXIT),A,CURRENT_SEAT,current.id(),0);
            assertThat(page(calendar,actor(EXIT),A,today,100,null)).extracting(PublishedCalendarEvent::id).contains(CURRENT_SEAT);
            role(owner,false);
            execute(owner,"update guardian_relationship set revoked_at=clock_timestamp() where school_id=? and subject=? and student_id=?",A,BOTH,SIBLING);
            role(owner,true);
            assertThat(page(calendar,BOTH,A,today,100,null)).extracting(PublishedCalendarEvent::id)
                .containsExactly(CURRENT_SEAT,CANCELLED_SEAT,CLOSURE,SCHOOLWIDE,PAST);
            role(owner,false);
            execute(owner,"update school_module_setting set enabled=false where school_id=? and module_key='event_registration'",A);
            role(owner,true);
            // With the original receipt lane disabled, no seat-specific
            // exemption or extra access is manufactured; safety content
            // and school-wide/past event remain independent.
            assertThat(page(calendar,GUARDIAN,A,today,100,null)).extracting(PublishedCalendarEvent::id)
                .containsExactly(CLOSURE,SCHOOLWIDE,PAST);
            role(owner,false);
        });
    }

    @Test void tooManyCurrentLinksNeverProducesPartialScopedPage()throws Exception{
        fixture((owner,db,calendar,today)->{
            seed(owner,A,today);
            execute(owner,"insert into school_membership(school_id,subject) values (?,?)",A,OVERFLOW);
            for(int n=100;n<229;n++){
                UUID student=id(n);
                execute(owner,"insert into student(school_id,id,student_number,display_name) values (?,?,?,'Synthetic learner')",A,student,"BOUND-"+n);
                execute(owner,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",A,YEAR,student,CLASS);
                execute(owner,"insert into guardian_relationship(school_id,student_id,subject) values (?,?,?)",A,student,OVERFLOW);
            }
            execute(owner,"grant select on "+TABLES+" to edu_app");
            role(owner,true);
            assertThat(page(calendar,OVERFLOW,A,today,1,null)).extracting(PublishedCalendarEvent::id).containsExactly(HIDDEN);
            flags(calendar,true,true);expect(503,()->page(calendar,OVERFLOW,A,today,1,null));
            role(owner,false);assertThat(count(owner,"select count(*) from audit_event where school_id=?",A)).isZero();
        });
    }

    @Test void actualGateWaitBeforeModuleAndGuardianRevocationNeverDisclosesPriorSeatCard()throws Exception{
        try(var setup=owner()){
            setup.setAutoCommit(false);var today=LocalDate.now(ZoneOffset.UTC);seed(setup,RACE,today);
            approved(setup,RACE,EXIT,id(30),null,today.minusDays(1),today.minusDays(3));
            execute(setup,"""
                insert into school_event_registration_seat(school_id,event_id,id,student_id,actor_subject,linked_at,operation_id,registered_at)
                select school_id,?, ?,student_id,subject,linked_at,?,clock_timestamp() from student_account
                where school_id=? and student_id=?
                """,CURRENT_SEAT,id(44),id(45),RACE,EXIT);
            setup.commit();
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
                                catch(Exception failure){throw new IllegalStateException(failure);}
                                var db=JdbcClient.create(ds);
                                var calendar=new SchoolCalendarService(db,new SchoolService(db));flags(calendar,true,true);
                                var today=db.sql("select (clock_timestamp() at time zone 'UTC')::date").query(LocalDate.class).single();
                                return page(calendar,GUARDIAN,RACE,today,100,null);
                            }finally{status.setRollbackOnly();}
                        });
                    }
                });
                try{
                    await(gate,"enrollment_cutover_lock");
                    for(String module:List.of("calendar","event_registration"))
                        assertThat(count(gate,"select case when pg_try_advisory_xact_lock(hashtextextended(?,0)) then 1 else 0 end",
                            "eduverse:school-module:"+RACE+":"+module)).isEqualTo(1);
                    try(var admin=owner()){
                        execute(admin,"update guardian_relationship set revoked_at=clock_timestamp() where school_id=? and subject=?",RACE,GUARDIAN);
                    }
                }finally{gate.rollback();}
                assertThat(pending.get(15,TimeUnit.SECONDS)).extracting(PublishedCalendarEvent::id).containsExactly(SCHOOLWIDE);
            }
            try(var owner=owner()){
                assertNoSelect(owner);
                assertThat(count(owner,"select count(*) from school_event_registration_seat where school_id=? and state='REGISTERED'",RACE)).isEqualTo(1);
                assertThat(count(owner,"select count(*) from audit_event where school_id=?",RACE)).isZero();
            }
        }finally{
            try(var owner=owner()){
                owner.setAutoCommit(false);
                for(String table:List.of("school_withdrawal_approval_evidence","school_withdrawal_intent_revision","school_withdrawal_intent",
                    "school_event_registration_seat","school_event_seat_config","school_calendar_event","class_staff","guardian_relationship",
                    "student_account","school_membership","student_placement","student","academic_class","academic_year","school_module_setting"))
                    execute(owner,"delete from "+table+" where school_id=?",RACE);
                execute(owner,"delete from school where id=?",RACE);owner.commit();
            }
        }
    }

    private static List<PublishedCalendarEvent> page(SchoolCalendarService service,String actor,UUID school,LocalDate today,int limit,UUID after){
        return service.published(actor,school,today.minusDays(10),today.plusDays(20),limit,after);
    }
    @FunctionalInterface interface Work{void run(Connection owner,JdbcClient db,SchoolCalendarService service,LocalDate today)throws Exception;}
    private void fixture(Work work)throws Exception{
        try(var owner=owner()){
            assertNoSelect(owner);
            var ds=new SingleConnectionDataSource(owner,true);
            transaction(ds).executeWithoutResult(status->{
                try{
                    var db=JdbcClient.create(ds);var service=new SchoolCalendarService(db,new SchoolService(db));
                    var today=db.sql("select (clock_timestamp() at time zone 'UTC')::date").query(LocalDate.class).single();
                    work.run(owner,db,service,today);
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
    private static void flags(SchoolCalendarService service,boolean local,boolean cross){
        ReflectionTestUtils.setField(service,"withdrawalClassEventCalendarGuardEnabled",local);
        ReflectionTestUtils.setField(service,"withdrawalCrossDomainGatesApproved",cross);
    }
    private static void expect(int status,Runnable action){
        var denied=assertThrows(ResponseStatusException.class,action::run);assertThat(denied.getStatusCode().value()).isEqualTo(status);
    }
    private static String actor(UUID student){return "synthetic-class-calendar-"+student.toString().substring(34);}
    private static void role(Connection db,boolean app)throws Exception{execute(db,app?"set local role edu_app":"reset role");}
    private static void seed(Connection db,UUID school,LocalDate today)throws Exception{
        execute(db,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic class calendar cutoff','#164E63','UTC','en-IN',false)",
            school,"synthetic-class-calendar-"+school.toString().substring(34));
        execute(db,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'event_registration',true,1)",school);
        execute(db,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',?,?)",school,YEAR,today.minusDays(30),today.plusDays(30));
        execute(db,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A'),(?,?,?,'Other class','B')",school,YEAR,CLASS,school,YEAR,OTHER_CLASS);
        for(UUID student:List.of(EXIT,SIBLING,FUTURE)){
            execute(db,"insert into student(school_id,id,student_number,display_name) values (?,?,?,'Synthetic learner')",school,student,"SYNTH-"+student.toString().substring(34));
            execute(db,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,YEAR,student,student.equals(FUTURE)?OTHER_CLASS:CLASS);
            execute(db,"insert into school_membership(school_id,subject) values (?,?)",school,actor(student));
            execute(db,"insert into student_account(school_id,student_id,subject,linked_at) values (?,?,?,clock_timestamp()-interval '1 minute')",school,student,actor(student));
        }
        for(String actor:List.of(GUARDIAN,BOTH,LATE,STAFF))execute(db,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
        for(String actor:List.of(GUARDIAN,BOTH))
            execute(db,"insert into guardian_relationship(school_id,student_id,subject,verified_at) values (?,?,?,clock_timestamp()-interval '1 minute')",school,EXIT,actor);
        execute(db,"insert into guardian_relationship(school_id,student_id,subject,verified_at) values (?,?,?,clock_timestamp()-interval '1 minute')",school,SIBLING,BOTH);
        execute(db,"insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values (?,?,?,?,false)",school,YEAR,CLASS,STAFF);
        for(UUID event:List.of(HIDDEN,CURRENT_SEAT,CANCELLED_SEAT,OTHER_SEAT)){
            event(db,school,event,CLASS,"EVENT",today.plusDays(5),today.plusDays(7));
            execute(db,"insert into school_event_seat_config(school_id,event_id,capacity,opens_on,closes_on,enabled,revision) values (?,?,10,?,?,true,1)",
                school,event,today.minusDays(2),today.plusDays(1));
        }
        event(db,school,CLOSURE,CLASS,"CLOSURE",today.plusDays(5),today.plusDays(7));
        event(db,school,SCHOOLWIDE,null,"EVENT",today.plusDays(5),today.plusDays(7));
        event(db,school,EARLY,OTHER_CLASS,"EVENT",today.plusDays(2),today.plusDays(3));
        event(db,school,SPAN,OTHER_CLASS,"EVENT",today.plusDays(5),today.plusDays(7));
        event(db,school,PAST,CLASS,"EVENT",today.minusDays(4),today.minusDays(1));
    }
    private static void event(Connection db,UUID school,UUID event,UUID clazz,String kind,LocalDate start,LocalDate end)throws Exception{
        execute(db,"insert into school_calendar_event(school_id,id,year_id,class_id,title,event_kind,starts_on,ends_on,state,revision) values (?,?,?,?,'Synthetic event',?,?,?,'PUBLISHED',1)",
            school,event,YEAR,clazz,kind,start,end);
    }
    private static void approved(Connection db,UUID school,UUID student,UUID intent,UUID clazz,LocalDate effective,LocalDate reviewed)throws Exception{
        String kind=clazz==null?"SCHOOL":"PLACEMENT";UUID key=clazz==null?student:YEAR;
        execute(db,"insert into school_withdrawal_intent(school_id,student_id,id,scope,scope_key,year_id,class_id) values (?,?,?,?,?,?,?)",
            school,student,intent,kind,key,clazz==null?null:YEAR,clazz);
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
    private static List<String> snapshot(Connection db,UUID school)throws Exception{
        var state=new java.util.ArrayList<String>();
        for(String table:List.of("school_calendar_event","school_event_seat_config","school_event_registration_seat","audit_event","student_placement","guardian_relationship"))
            try(var p=db.prepareStatement("select coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                p.setObject(1,school);try(var rows=p.executeQuery()){rows.next();state.add(rows.getString(1));}
            }
        return List.copyOf(state);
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
    private static UUID id(int n){return UUID.fromString("a127f021-8f27-4018-8000-%012d".formatted(n));}
}
