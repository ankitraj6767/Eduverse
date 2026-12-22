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
@Import(WithdrawalClassEventRegistrationGuardTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class WithdrawalClassEventRegistrationGuardTest {
    private static final UUID A=id(1),B=id(2),RACE=id(3),YEAR=id(4),CLASS=id(5),OTHER_YEAR=id(6),OTHER_CLASS=id(7),
        SCHOOL_EXIT=id(8),PLACEMENT_EXIT=id(9),SIBLING=id(10),FUTURE=id(11),
        EVENT=id(12),EARLY=id(13),OTHER=id(14),YEAR_WIDE=id(15),OLD_OP=id(16),LEGACY_OP=id(17),LATE_OP=id(18);
    private static final String GUARDIAN="synthetic-withdrawal-event-guardian";
    private static final String TABLES="school_withdrawal_intent,school_withdrawal_intent_revision,school_withdrawal_approval_evidence";
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic only");};}
    }

    @Test void exactClassNewSeatsOnlyRespectCurrentAndWholeEventCutoff()throws Exception{
        fixture((owner,service,today)->{
            seed(owner,A,today);seed(owner,B,today);
            role(owner,true);
            var old=service.register(actor(SCHOOL_EXIT),A,EVENT,OLD_OP);
            assertThat(old.created()).isTrue();
            role(owner,false);
            approved(owner,A,SCHOOL_EXIT,id(30),"SCHOOL",today.minusDays(1),today.minusDays(3));
            approved(owner,A,PLACEMENT_EXIT,id(31),"PLACEMENT",today.minusDays(1),today.minusDays(3));
            // The learner may register now, but the full EVENT spans the
            // first excluded future school-local day. EARLY ends before it.
            approved(owner,A,FUTURE,id(32),"SCHOOL",today.plusDays(6),today.minusDays(1));
            role(owner,true);
            // Default-off existing endpoint remains unchanged even without
            // temporary V127 SELECT. No real activation.
            assertThat(service.register(actor(PLACEMENT_EXIT),A,EARLY,LEGACY_OP).created()).isTrue();
            flags(service,true,false);
            expect(503,()->service.register(actor(SIBLING),A,EVENT,id(40)));
            flags(service,true,true);
            expect(503,()->service.register(actor(SIBLING),A,EVENT,id(40)));
            assertThat(service.member(actor(SIBLING),A,EVENT,null).canRegister()).isFalse();
            // Existing exact receipt/replay, guardian status and cancellation
            // are independent of prospective participation evidence/ACL.
            assertThat(service.register(actor(SCHOOL_EXIT),A,EVENT,OLD_OP).created()).isFalse();
            assertThat(service.member(actor(SCHOOL_EXIT),A,EVENT,null).registration()).isEqualTo(old.receipt());
            assertThat(service.member(GUARDIAN,A,EVENT,SCHOOL_EXIT).registration()).isEqualTo(old.receipt());
            assertThat(service.cancel(actor(SCHOOL_EXIT),A,EVENT,old.receipt().id(),0).state()).isEqualTo("CANCELLED");
            assertThat(service.register(actor(SCHOOL_EXIT),A,EVENT,OLD_OP).receipt()).isEqualTo(old.receipt());
            role(owner,false);
            execute(owner,"grant select on "+TABLES+" to edu_app");
            var before=snapshot(owner,A);
            role(owner,true);
            assertThat(service.member(actor(SCHOOL_EXIT),A,EVENT,null).canRegister()).isFalse();
            assertThat(service.member(actor(FUTURE),A,EVENT,null).canRegister()).isFalse();
            assertThat(service.member(actor(FUTURE),A,EARLY,null).canRegister()).isTrue();
            assertThat(service.member(actor(PLACEMENT_EXIT),A,OTHER,null).canRegister()).isTrue();
            expect(409,()->service.register(actor(SCHOOL_EXIT),A,EVENT,id(40)));
            expect(409,()->service.register(actor(SCHOOL_EXIT),A,OTHER,id(41)));
            expect(409,()->service.register(actor(PLACEMENT_EXIT),A,EVENT,id(42)));
            expect(409,()->service.register(actor(FUTURE),A,EVENT,id(43)));
            expect(404,()->service.register(GUARDIAN,A,EVENT,id(44)));
            assertThat(service.member(GUARDIAN,A,EVENT,SCHOOL_EXIT).registration().state()).isEqualTo("CANCELLED");
            role(owner,false);assertThat(snapshot(owner,A)).isEqualTo(before);role(owner,true);
            assertThat(service.register(actor(FUTURE),A,EARLY,id(45)).created()).isTrue();
            assertThat(service.register(actor(PLACEMENT_EXIT),A,OTHER,id(46)).created()).isTrue();
            assertThat(service.register(actor(SIBLING),A,EVENT,id(47)).created()).isTrue();
            assertThat(service.register(actor(SCHOOL_EXIT),B,EVENT,id(48)).created()).isTrue();
            // Explicit unimplemented policy boundary: no class scope for
            // broader school events. Preserve legacy lane; never call this
            // whole-product cutover complete or activate from this test.
            assertThat(service.register(actor(SCHOOL_EXIT),A,YEAR_WIDE,id(49)).created()).isTrue();
            role(owner,false);
            assertThat(count(owner,"select count(*) from school_event_registration_seat where school_id=?",A)).isEqualTo(6);
            assertThat(count(owner,"select count(*) from audit_event where school_id=? and action='calendar.registration.created'",A)).isEqualTo(6);
            assertThat(count(owner,"select count(*) from audit_event where school_id=? and action='calendar.registration.cancelled'",A)).isEqualTo(1);
            assertThat(count(owner,"select count(*) from school_event_registration_seat where school_id=? and state='CANCELLED'",A)).isEqualTo(1);
            assertThat(count(owner,"select count(*) from school_event_registration_seat where school_id=?",B)).isEqualTo(1);
        });
    }

    @Test void realCutoverWaitBeforeBothModulesAndLateInsertWaitRevokesLearnerLink()throws Exception{
        try(var setup=owner()){
            setup.setAutoCommit(false);seed(setup,RACE,LocalDate.now(ZoneOffset.UTC));setup.commit();
        }
        try{
            List<String> before;
            try(var owner=owner()){before=snapshot(owner,RACE);}
            try(var gate=owner();var student=owner();var worker=Executors.newSingleThreadExecutor()){
                gate.setAutoCommit(false);student.setAutoCommit(false);
                execute(gate,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:enrollment-cutover:"+RACE);
                execute(student,"select id from student where school_id=? and id=? for update",RACE,SIBLING);
                var pending=worker.submit(()->{
                    try(var owner=owner()){
                        var ds=new SingleConnectionDataSource(owner,true);
                        var denied=assertThrows(ResponseStatusException.class,()->transaction(ds).executeWithoutResult(status->{
                            try{
                                try{execute(owner,"grant select on "+TABLES+" to edu_app");role(owner,true);}
                                catch(Exception failure){throw new IllegalStateException(failure);}
                                var db=JdbcClient.create(ds);
                                var service=new SchoolEventRegistrationService(db,new SchoolService(db));
                                flags(service,true,true);
                                service.register(actor(SIBLING),RACE,EVENT,LATE_OP);
                            }finally{status.setRollbackOnly();}
                        }));
                        return denied.getStatusCode().value();
                    }
                });
                try{
                    await(gate,"enrollment_cutover_lock");
                    for(String module:List.of("calendar","event_registration"))
                        assertThat(count(gate,"select case when pg_try_advisory_xact_lock(hashtextextended(?,0)) then 1 else 0 end",
                            "eduverse:school-module:"+RACE+":"+module)).isEqualTo(1);
                    gate.rollback();
                    // Actual INSERT FK wait after initial exact link, event,
                    // config, placement and withdrawal proof.
                    await(student,"insert into school_event_registration_seat");
                    try(var admin=owner()){
                        execute(admin,"update student_account set revoked_at=clock_timestamp() where school_id=? and subject=?",RACE,actor(SIBLING));
                    }
                }finally{gate.rollback();student.rollback();}
                assertThat(pending.get(15,TimeUnit.SECONDS)).isEqualTo(404);
            }
            try(var owner=owner()){
                assertNoSelect(owner);assertThat(snapshot(owner,RACE)).isEqualTo(before);
                assertThat(count(owner,"select count(*) from school_event_registration_seat where school_id=?",RACE)).isZero();
                assertThat(count(owner,"select count(*) from audit_event where school_id=?",RACE)).isZero();
            }
        }finally{
            try(var owner=owner()){
                owner.setAutoCommit(false);
                for(String table:List.of("school_event_registration_seat","school_event_seat_config","school_calendar_event",
                    "guardian_relationship","student_account","school_membership","student_placement","student",
                    "academic_class","academic_year","school_module_setting"))
                    execute(owner,"delete from "+table+" where school_id=?",RACE);
                execute(owner,"delete from school where id=?",RACE);owner.commit();
            }
        }
    }

    @Test void realPreGateLinkRevocationCannotCreateNewClassSeat()throws Exception{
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
                        var denied=assertThrows(ResponseStatusException.class,()->transaction(ds).executeWithoutResult(status->{
                            try{
                                try{execute(owner,"grant select on "+TABLES+" to edu_app");role(owner,true);}
                                catch(Exception failure){throw new IllegalStateException(failure);}
                                var db=JdbcClient.create(ds);
                                var service=new SchoolEventRegistrationService(db,new SchoolService(db));
                                flags(service,true,true);
                                service.register(actor(SIBLING),RACE,EVENT,LATE_OP);
                            }finally{status.setRollbackOnly();}
                        }));
                        return denied.getStatusCode().value();
                    }
                });
                try{
                    // V28's immutable school/subject identity cannot be
                    // reassigned by the runtime. Verify real revocation of
                    // this exact prewait link, not an invented owner reissue.
                    await(gate,"enrollment_cutover_lock");
                    try(var admin=owner()){
                        execute(admin,"update student_account set revoked_at=clock_timestamp() where school_id=? and subject=?",RACE,actor(SIBLING));
                    }
                }finally{gate.rollback();}
                assertThat(pending.get(15,TimeUnit.SECONDS)).isEqualTo(404);
            }
            try(var owner=owner()){
                assertNoSelect(owner);
                assertThat(count(owner,"select count(*) from school_event_registration_seat where school_id=?",RACE)).isZero();
                assertThat(count(owner,"select count(*) from audit_event where school_id=?",RACE)).isZero();
            }
        }finally{
            try(var owner=owner()){
                owner.setAutoCommit(false);
                for(String table:List.of("school_event_registration_seat","school_event_seat_config","school_calendar_event",
                    "guardian_relationship","student_account","school_membership","student_placement","student",
                    "academic_class","academic_year","school_module_setting"))
                    execute(owner,"delete from "+table+" where school_id=?",RACE);
                execute(owner,"delete from school where id=?",RACE);owner.commit();
            }
        }
    }

    @FunctionalInterface interface Work{void run(Connection owner,SchoolEventRegistrationService service,LocalDate today)throws Exception;}
    private void fixture(Work work)throws Exception{
        try(var owner=owner()){
            assertNoSelect(owner);
            var ds=new SingleConnectionDataSource(owner,true);
            transaction(ds).executeWithoutResult(status->{
                try{
                    var db=JdbcClient.create(ds);var service=new SchoolEventRegistrationService(db,new SchoolService(db));
                    var today=db.sql("select (clock_timestamp() at time zone 'UTC')::date").query(LocalDate.class).single();
                    work.run(owner,service,today);
                }catch(Exception failure){throw new IllegalStateException(failure);}
                finally{status.setRollbackOnly();}
            });
        }
        try(var owner=owner()){
            assertNoSelect(owner);
            assertThat(count(owner,"select count(*) from school where id in (?,?)",A,B)).isZero();
        }
    }
    private static TransactionTemplate transaction(SingleConnectionDataSource ds){
        var template=new TransactionTemplate(new DataSourceTransactionManager(ds));
        template.setIsolationLevel(TransactionDefinition.ISOLATION_READ_COMMITTED);return template;
    }
    private static void flags(SchoolEventRegistrationService service,boolean local,boolean cross){
        ReflectionTestUtils.setField(service,"withdrawalClassEventGuardEnabled",local);
        ReflectionTestUtils.setField(service,"withdrawalCrossDomainGatesApproved",cross);
    }
    private static void expect(int status,Runnable action){
        var denied=assertThrows(ResponseStatusException.class,action::run);assertThat(denied.getStatusCode().value()).isEqualTo(status);
    }
    private static String actor(UUID student){return "synthetic-withdrawal-event-"+student.toString().substring(34);}
    private static void role(Connection db,boolean app)throws Exception{execute(db,app?"set local role edu_app":"reset role");}
    private static void seed(Connection db,UUID school,LocalDate today)throws Exception{
        execute(db,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic event cutoff','#164E63','UTC','en-IN',false)",
            school,"synthetic-class-event-"+school.toString().substring(34));
        execute(db,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'event_registration',true,1)",school);
        execute(db,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',?,?),(?,?,'Synthetic other year',?,?)",
            school,YEAR,today.minusDays(30),today.plusDays(30),school,OTHER_YEAR,today.minusDays(15),today.plusDays(15));
        execute(db,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A'),(?,?,?,'Other class','B')",
            school,YEAR,CLASS,school,OTHER_YEAR,OTHER_CLASS);
        for(UUID student:List.of(SCHOOL_EXIT,PLACEMENT_EXIT,SIBLING,FUTURE)){
            execute(db,"insert into student(school_id,id,student_number,display_name) values (?,?,?,'Synthetic learner')",
                school,student,"SYNTH-"+student.toString().substring(34));
            execute(db,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,YEAR,student,CLASS);
            execute(db,"insert into school_membership(school_id,subject) values (?,?)",school,actor(student));
            execute(db,"insert into student_account(school_id,student_id,subject,linked_at) values (?,?,?,clock_timestamp()-interval '1 minute')",
                school,student,actor(student));
        }
        for(UUID student:List.of(SCHOOL_EXIT,PLACEMENT_EXIT))
            execute(db,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,OTHER_YEAR,student,OTHER_CLASS);
        execute(db,"insert into school_membership(school_id,subject) values (?,?)",school,GUARDIAN);
        execute(db,"insert into guardian_relationship(school_id,student_id,subject,verified_at) values (?,?,?,clock_timestamp()-interval '1 minute')",
            school,SCHOOL_EXIT,GUARDIAN);
        event(db,school,EVENT,YEAR,CLASS,today.plusDays(5),today.plusDays(7),today);
        event(db,school,EARLY,YEAR,CLASS,today.plusDays(2),today.plusDays(3),today);
        event(db,school,OTHER,OTHER_YEAR,OTHER_CLASS,today.plusDays(5),today.plusDays(7),today);
        event(db,school,YEAR_WIDE,YEAR,null,today.plusDays(5),today.plusDays(7),today);
    }
    private static void event(Connection db,UUID school,UUID event,UUID year,UUID clazz,LocalDate starts,LocalDate ends,LocalDate today)throws Exception{
        execute(db,"insert into school_calendar_event(school_id,id,year_id,class_id,title,event_kind,starts_on,ends_on,state,revision) values (?,?,?,?,'Synthetic event','EVENT',?,?,'PUBLISHED',1)",
            school,event,year,clazz,starts,ends);
        execute(db,"insert into school_event_seat_config(school_id,event_id,capacity,opens_on,closes_on,enabled,revision) values (?,?,10,?,?,true,1)",
            school,event,today.minusDays(2),today.plusDays(1));
    }
    private static void approved(Connection db,UUID school,UUID student,UUID intent,String kind,LocalDate effective,LocalDate reviewed)throws Exception{
        boolean placement=kind.equals("PLACEMENT");UUID key=placement?YEAR:student;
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
    private static List<String> snapshot(Connection db,UUID school)throws Exception{
        var state=new java.util.ArrayList<String>();
        for(String table:List.of("school_event_registration_seat","school_event_seat_config","school_calendar_event","audit_event","student_placement","guardian_relationship"))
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
    private static UUID id(int n){return UUID.fromString("a127f019-8f27-4018-8000-%012d".formatted(n));}
}
