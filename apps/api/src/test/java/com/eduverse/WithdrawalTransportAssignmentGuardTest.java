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
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.test.util.ReflectionTestUtils;
import org.springframework.transaction.TransactionDefinition;
import org.springframework.transaction.support.TransactionTemplate;
import org.springframework.web.server.ResponseStatusException;
import static org.assertj.core.api.Assertions.assertThat;
import static org.junit.jupiter.api.Assertions.assertThrows;

@SpringBootTest
@Import(WithdrawalTransportAssignmentGuardTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class WithdrawalTransportAssignmentGuardTest{
    private static final UUID A=id(1),B=id(2),RACE=id(3),YEAR=id(4),OTHER_YEAR=id(5),CLASS=id(6),OTHER_CLASS=id(7),ROUTE=id(8),STOP=id(9),ROLE=id(10),
        LEARNER=id(11),SIBLING=id(12),FUTURE=id(13),AMBIGUOUS=id(14),DEFAULT=id(15),OLD_ASSIGNMENT=id(16),TRIP=id(17);
    private static final String ACTOR="synthetic-transport-cutoff-manager",MANAGE="transport.assignments.manage";
    private static final String TABLES="school_withdrawal_intent,school_withdrawal_intent_revision,school_withdrawal_approval_evidence";
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture only");};}
    }
    @Test void newAssignmentRequiresUniqueCurrentScopeAndLeavesFrozenRiderAndRevokeIntact()throws Exception{
        try(var owner=owner()){
            assertNoSelect(owner);
            var ds=new SingleConnectionDataSource(owner,true);
            transaction(ds).executeWithoutResult(status->{
                try{
                    var db=JdbcClient.create(ds);var schools=new SchoolService(db);
                    var assignments=new SchoolTransportAssignmentService(db,schools);
                    var trips=new TransportTripService(db,schools);
                    LocalDate today=db.sql("select (clock_timestamp() at time zone 'UTC')::date").query(LocalDate.class).single();
                    seed(owner,A,today);seed(owner,B,today);
                    execute(owner,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic overlapping year',?,?)",A,OTHER_YEAR,today.minusDays(15),today.plusDays(15));
                    execute(owner,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic other class','A')",A,OTHER_YEAR,OTHER_CLASS);
                    execute(owner,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",A,OTHER_YEAR,AMBIGUOUS,OTHER_CLASS);
                    approved(owner,A,LEARNER,id(20),"PLACEMENT",today.minusDays(1),today.minusDays(3));
                    approved(owner,A,DEFAULT,id(21),"SCHOOL",today.minusDays(1),today.minusDays(3));
                    approved(owner,A,FUTURE,id(22),"PLACEMENT",today.plusDays(2),today.minusDays(1));
                    // Already frozen physical obligation predates the cutoff.
                    execute(owner,"insert into transport_assignment(school_id,id,student_id,route_id,stop_id,assigned_on,assigned_at) values (?,?,?,?,?,?,?)",
                        A,OLD_ASSIGNMENT,LEARNER,ROUTE,STOP,today.minusDays(5),today.minusDays(5).atTime(8,0).atOffset(ZoneOffset.UTC));
                    execute(owner,"insert into transport_trip(school_id,route_id,id,service_on,direction,state,revision,started_at) values (?,?,?,?,'PICKUP','STARTED',1,?)",
                        A,ROUTE,TRIP,today.minusDays(3),today.minusDays(3).atTime(8,0).atOffset(ZoneOffset.UTC));
                    execute(owner,"insert into transport_trip_rider(school_id,route_id,trip_id,student_id,stop_id,assignment_id) values (?,?,?,?,?,?)",
                        A,ROUTE,TRIP,LEARNER,STOP,OLD_ASSIGNMENT);
                    role(owner,true);
                    var input=new NewTransportAssignment(ROUTE,STOP);
                    // Existing writer defaults off even with owner-only evidence.
                    assertThat(assignments.assign(ACTOR,A,DEFAULT,input).active()).isTrue();
                    flags(assignments,true,false);
                    expect(503,()->assignments.assign(ACTOR,A,SIBLING,input));
                    flags(assignments,true,true);
                    expect(503,()->assignments.assign(ACTOR,A,SIBLING,input));
                    assertThat(assignments.staff(ACTOR,A,LEARNER).id()).isEqualTo(OLD_ASSIGNMENT);
                    // Revoke/physical rider history remain independently
                    // available even with no prospective evidence ACL.
                    assertThat(assignments.revoke(ACTOR,A,LEARNER,OLD_ASSIGNMENT).active()).isFalse();
                    assertThat(trips.riders(ACTOR,A,ROUTE,TRIP,50,null)).hasSize(1);
                    assertThat(trips.mark(ACTOR,A,ROUTE,TRIP,LEARNER,new TransportRiderMark(TransportRiderStatus.BOARDED,0L)).mark()).isEqualTo("BOARDED");
                    assertThat(trips.transition(ACTOR,A,ROUTE,TRIP,new TransportTripTransition(TransportStateChange.ENDED,1L)).state()).isEqualTo("ENDED");
                    role(owner,false);
                    execute(owner,"grant select on "+TABLES+" to edu_app");
                    role(owner,true);
                    expect(409,()->assignments.assign(ACTOR,A,LEARNER,input));
                    expect(409,()->assignments.assign(ACTOR,A,AMBIGUOUS,input));
                    assertThat(assignments.assign(ACTOR,A,SIBLING,input).active()).isTrue();
                    assertThat(assignments.assign(ACTOR,A,FUTURE,input).active()).isTrue();
                    assertThat(assignments.assign(ACTOR,B,LEARNER,input).active()).isTrue();
                    // A prior revoked route assignment does not delete or
                    // change the snapshot, and cannot reopen new eligibility.
                    assertThat(trips.riders(ACTOR,A,ROUTE,TRIP,50,null).getFirst().mark()).isEqualTo("BOARDED");
                    role(owner,false);
                    assertThat(count(owner,"select count(*) from transport_assignment where school_id=? and student_id=?",A,LEARNER)).isEqualTo(1);
                    assertThat(count(owner,"select count(*) from transport_assignment where school_id=? and student_id=? and revoked_at is not null",A,LEARNER)).isEqualTo(1);
                    assertThat(count(owner,"select count(*) from transport_assignment where school_id=? and student_id=?",A,AMBIGUOUS)).isZero();
                    assertThat(count(owner,"select count(*) from transport_assignment where school_id=?",A)).isEqualTo(4);
                    assertThat(count(owner,"select count(*) from transport_assignment where school_id=?",B)).isEqualTo(1);
                    assertThat(count(owner,"select count(*) from transport_trip_rider where school_id=? and trip_id=? and assignment_id=? and mark='BOARDED'",A,TRIP,OLD_ASSIGNMENT)).isEqualTo(1);
                    assertThat(count(owner,"select count(*) from audit_event where school_id=? and action='transport.assignment.created'",A)).isEqualTo(3);
                    assertThat(count(owner,"select count(*) from audit_event where school_id=? and action='transport.assignment.revoked'",A)).isEqualTo(1);
                }catch(Exception failure){throw new IllegalStateException(failure);}
                finally{status.setRollbackOnly();}
            });
        }
        try(var owner=owner()){
            assertNoSelect(owner);
            assertThat(count(owner,"select count(*) from school where id in (?,?)",A,B)).isZero();
        }
    }
    @Test void sharedGatePrecedesModuleAndLateStudentFkWaitRollsBackIfManagerGrantLost()throws Exception{
        // Only dedicated disposable synthetic fixture is committed to
        // permit real cross-connection waits; temporary V127 ACL never commits.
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
                        var denied=assertThrows(ResponseStatusException.class,()->transaction(ds).executeWithoutResult(status->{
                            try{
                                try{
                                    execute(owner,"grant select on "+TABLES+" to edu_app");
                                    role(owner,true);
                                }catch(Exception ex){throw new IllegalStateException(ex);}
                                var db=JdbcClient.create(ds);
                                var service=new SchoolTransportAssignmentService(db,new SchoolService(db));
                                flags(service,true,true);
                                service.assign(ACTOR,RACE,LEARNER,new NewTransportAssignment(ROUTE,STOP));
                            }finally{
                                // No ACL or live mutation survives even if a
                                // regression unexpectedly permits this write.
                                status.setRollbackOnly();
                            }
                        }));
                        return denied.getStatusCode().value();
                    }
                });
                try{
                    await(gate,"enrollment_cutover_lock");
                    assertThat(count(gate,"select case when pg_try_advisory_xact_lock(hashtextextended(?,0)) then 1 else 0 end","eduverse:school-module:"+RACE+":transport")).isEqualTo(1);
                    gate.rollback();
                    await(student,"insert into transport_assignment");
                    try(var other=owner()){
                        execute(other,"delete from role_permission where school_id=? and role_id=? and permission=?",RACE,ROLE,MANAGE);
                    }
                }finally{gate.rollback();student.rollback();}
                assertThat(pending.get(15,TimeUnit.SECONDS)).isEqualTo(403);
            }
            try(var owner=owner()){
                assertNoSelect(owner);
                assertThat(count(owner,"select count(*) from transport_assignment where school_id=?",RACE)).isZero();
                assertThat(count(owner,"select count(*) from audit_event where school_id=?",RACE)).isZero();
            }
        }finally{
            try(var owner=owner()){
                owner.setAutoCommit(false);
                for(String table:List.of("transport_assignment","transport_stop","transport_route","membership_role","role_permission","school_role","school_membership","student_placement","student","academic_class","academic_year","school_module_setting"))
                    execute(owner,"delete from "+table+" where school_id=?",RACE);
                execute(owner,"delete from school where id=?",RACE);owner.commit();
            }
        }
    }
    private static void await(Connection blocker,String query)throws Exception{
        long pid=count(blocker,"select pg_backend_pid()"),deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(blocker,"select count(*) from pg_stat_activity where ?=any(pg_blocking_pids(pid)) and query ilike ?",pid,"%"+query+"%")==0){
            if(System.nanoTime()>=deadline)throw new AssertionError("No expected wait: "+query);
            Thread.sleep(25);execute(blocker,"select pg_stat_clear_snapshot()");
        }
    }
    private static TransactionTemplate transaction(SingleConnectionDataSource ds){
        var result=new TransactionTemplate(new DataSourceTransactionManager(ds));
        result.setIsolationLevel(TransactionDefinition.ISOLATION_READ_COMMITTED);return result;
    }
    private static void flags(SchoolTransportAssignmentService service,boolean local,boolean cross){
        ReflectionTestUtils.setField(service,"withdrawalTransportGuardEnabled",local);
        ReflectionTestUtils.setField(service,"withdrawalCrossDomainGatesApproved",cross);
    }
    private static void expect(int status,Runnable action){
        var denied=assertThrows(ResponseStatusException.class,action::run);
        assertThat(denied.getStatusCode().value()).isEqualTo(status);
    }
    private static void role(Connection db,boolean app)throws Exception{execute(db,app?"set local role edu_app":"reset role");}
    private static void seed(Connection db,UUID school,LocalDate today)throws Exception{
        execute(db,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic transport cutoff','#164E63','UTC','en-IN',false)",school,"synthetic-transport-cutoff-"+school.toString().substring(34));
        execute(db,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',?,?)",school,YEAR,today.minusDays(30),today.plusDays(30));
        execute(db,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A')",school,YEAR,CLASS);
        for(UUID student:List.of(LEARNER,SIBLING,FUTURE,AMBIGUOUS,DEFAULT)){
            execute(db,"insert into student(school_id,id,student_number,display_name) values (?,?,?,'Synthetic learner')",school,student,"SYNTH-"+student.toString().substring(34));
            execute(db,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,YEAR,student,CLASS);
        }
        execute(db,"insert into school_membership(school_id,subject) values (?,?)",school,ACTOR);
        execute(db,"insert into school_role(school_id,id,label) values (?,?,'Synthetic manager')",school,ROLE);
        execute(db,"insert into membership_role values (?,?,?)",school,ACTOR,ROLE);
        for(String permission:List.of(MANAGE,"students.read","transport.trips.manage"))
            execute(db,"insert into role_permission values (?,?,?)",school,ROLE,permission);
        execute(db,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'transport',true,1)",school);
        execute(db,"insert into transport_route(school_id,id,code,label,state,revision) values (?,?,'SYNTH','Synthetic route','PUBLISHED',1)",school,ROUTE);
        execute(db,"insert into transport_stop(school_id,route_id,id,position,label,pickup,drop_off) values (?,?,?,1,'Synthetic stop',time '08:00',time '15:00')",school,ROUTE,STOP);
    }
    private static void approved(Connection db,UUID school,UUID student,UUID intent,String kind,LocalDate effective,LocalDate reviewed)throws Exception{
        boolean placement=kind.equals("PLACEMENT");
        UUID key=placement?YEAR:student;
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
    private static UUID id(int n){return UUID.fromString("a127f006-8f27-4018-8000-%012d".formatted(n));}
}
