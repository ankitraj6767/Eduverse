package com.eduverse;

import java.sql.Connection;
import java.sql.DriverManager;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.time.ZoneOffset;
import java.time.ZoneId;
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
@Import(WithdrawalClassActivityParticipationGuardTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class WithdrawalClassActivityParticipationGuardTest {
    private static final UUID A=id(1),B=id(2),RACE=id(3),YEAR=id(4),CLASS=id(5),OTHER_YEAR=id(6),OTHER_CLASS=id(7),
        SCHOOL_EXIT=id(8),PLACEMENT_EXIT=id(9),SIBLING=id(10),FUTURE=id(11),ROLE=id(12),HISTORICAL=id(15);
    private static final String ACTOR="synthetic-withdrawal-activity-marker";
    private static final String TABLES="school_withdrawal_intent,school_withdrawal_intent_revision,school_withdrawal_approval_evidence";
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic only");};}
    }

    private static ParticipationScope scope(UUID school,UUID student,UUID year,LocalDate day){
        return new ParticipationScope(school,year,year.equals(YEAR)?CLASS:OTHER_CLASS,day,ClassActivityCategory.ART,student);
    }

    @Test void exactExistingReceiptAndIndependentScopesArePreserved()throws Exception{
        fixture((owner,service,today)->{
            seed(owner,A,today);seed(owner,B,today);
            var historic=scope(A,HISTORICAL,YEAR,today);
            role(owner,true);
            service.record(ACTOR,historic);
            assertThat(service.read(ACTOR,historic).recorded()).isTrue();
            role(owner,false);
            approved(owner,A,SCHOOL_EXIT,id(30),"SCHOOL",today,today.minusDays(2));
            approved(owner,A,PLACEMENT_EXIT,id(31),"PLACEMENT",today,today.minusDays(2));
            approved(owner,A,FUTURE,id(32),"SCHOOL",today.plusDays(1),today.minusDays(2));
            approved(owner,A,HISTORICAL,id(33),"SCHOOL",today,today.minusDays(2));
            var before=snapshot(owner,A);var peerBefore=snapshot(owner,B);
            role(owner,true);
            assertThat(service.read(ACTOR,scope(A,SCHOOL_EXIT,YEAR,today)).recorded()).isFalse();
            flags(service,true,false);
            expect(503,()->service.read(ACTOR,scope(A,SIBLING,YEAR,today)));
            expect(503,()->service.record(ACTOR,scope(A,SIBLING,YEAR,today)));
            assertThat(service.read(ACTOR,historic).recorded()).isTrue();
            service.record(ACTOR,historic);
            flags(service,true,true);
            expect(503,()->service.read(ACTOR,scope(A,SIBLING,YEAR,today)));
            expect(503,()->service.record(ACTOR,scope(A,SIBLING,YEAR,today)));
            assertThat(service.read(ACTOR,historic).recorded()).isTrue();
            service.record(ACTOR,historic);
            role(owner,false);
            execute(owner,"grant select on "+TABLES+" to edu_app");
            role(owner,true);
            for(var excluded:List.of(scope(A,SCHOOL_EXIT,YEAR,today),scope(A,SCHOOL_EXIT,OTHER_YEAR,today),scope(A,PLACEMENT_EXIT,YEAR,today))){
                expect(409,()->service.read(ACTOR,excluded));expect(409,()->service.record(ACTOR,excluded));
            }
            assertThat(service.read(ACTOR,historic).recorded()).isTrue();
            service.record(ACTOR,historic);
            role(owner,false);assertThat(snapshot(owner,A)).isEqualTo(before);assertThat(snapshot(owner,B)).isEqualTo(peerBefore);role(owner,true);
            for(var permitted:List.of(scope(A,PLACEMENT_EXIT,OTHER_YEAR,today),scope(A,FUTURE,YEAR,today),scope(A,SIBLING,YEAR,today),scope(B,SCHOOL_EXIT,YEAR,today))){
                assertThat(service.read(ACTOR,permitted).recorded()).isFalse();
                service.record(ACTOR,permitted);service.record(ACTOR,permitted);
                assertThat(service.read(ACTOR,permitted).recorded()).isTrue();
            }
            expect(404,()->service.read(ACTOR,scope(A,SIBLING,OTHER_YEAR,today)));
            expect(404,()->service.record(ACTOR,scope(A,SIBLING,OTHER_YEAR,today)));
            expect(400,()->service.record(ACTOR,scope(A,SIBLING,YEAR,today.minusDays(1))));
            role(owner,false);
            assertThat(count(owner,"select count(*) from school_class_activity_participation where school_id=?",A)).isEqualTo(4);
            assertThat(count(owner,"select count(*) from audit_event where school_id=? and action='class.activity.participation.recorded'",A)).isEqualTo(4);
            assertThat(count(owner,"select count(*) from school_class_activity_participation where school_id=?",B)).isOne();
            assertThat(count(owner,"select count(*) from student_placement where school_id=?",A)).isEqualTo(7);
        });
    }

    @Test void actualOuterWaitAndLateAuditGrantLossCannotCreateMarker()throws Exception{
        for(String mode:List.of("approval","audit")){
            var today=LocalDate.now(ZoneOffset.UTC);
            try(var setup=owner()){setup.setAutoCommit(false);seed(setup,RACE,today);setup.commit();}
            try{
                List<String> before;
                try(var owner=owner()){before=snapshot(owner,RACE);}
                try(var blocker=owner();var worker=Executors.newSingleThreadExecutor()){
                    blocker.setAutoCommit(false);
                    if(mode.equals("approval"))execute(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:enrollment-cutover:"+RACE);
                    else execute(blocker,"lock table audit_event in access exclusive mode");
                    var pending=worker.submit(()->{
                        try(var owner=owner()){
                            var ds=new SingleConnectionDataSource(owner,true);
                            var denied=assertThrows(ResponseStatusException.class,()->transaction(ds).executeWithoutResult(status->{
                                try{
                                    try{execute(owner,"grant select on "+TABLES+" to edu_app");role(owner,true);}
                                    catch(Exception failure){throw new IllegalStateException(failure);}
                                    var db=JdbcClient.create(ds);var service=new ClassActivityParticipationService(db,new SchoolService(db));
                                    flags(service,true,true);
                                    service.record(ACTOR,scope(RACE,SCHOOL_EXIT,YEAR,today));
                                }finally{status.setRollbackOnly();}
                            }));
                            return denied.getStatusCode().value();
                        }
                    });
                    try{
                        await(blocker,mode.equals("approval")?"enrollment_cutover_lock":"insert into audit_event");
                        if(mode.equals("approval")){
                            assertThat(count(blocker,"select case when pg_try_advisory_xact_lock(hashtextextended(?,0)) then 1 else 0 end",
                                "eduverse:school-module:"+RACE+":class_activities")).isOne();
                            approved(blocker,RACE,SCHOOL_EXIT,id(36),"SCHOOL",today,today.minusDays(2));
                            blocker.commit();
                        }else{
                            try(var other=owner()){
                                execute(other,"delete from role_permission where school_id=? and role_id=? and permission='class_activity_participation.record'",RACE,ROLE);
                            }
                        }
                    }finally{blocker.rollback();}
                    assertThat(pending.get(25,TimeUnit.SECONDS)).isEqualTo(mode.equals("approval")?409:403);
                }
                try(var owner=owner()){assertNoSelect(owner);assertThat(snapshot(owner,RACE)).isEqualTo(before);}
            }finally{cleanup(RACE);}
        }
    }

    private static void cleanup(UUID school)throws Exception{
        try(var owner=owner()){
            owner.setAutoCommit(false);
            for(String table:List.of("school_withdrawal_approval_evidence","school_withdrawal_intent_revision","school_withdrawal_intent",
                "school_class_activity_participation","school_class_activity","class_staff","audit_event","membership_role","role_permission",
                "school_role","school_membership","student_placement","student","academic_class","academic_year","school_module_setting"))
                execute(owner,"delete from "+table+" where school_id=?",school);
            execute(owner,"delete from school where id=?",school);owner.commit();
        }
    }
    @FunctionalInterface interface Work{void run(Connection owner,ClassActivityParticipationService service,LocalDate day)throws Exception;}
    private void fixture(Work work)throws Exception{
        try(var owner=owner()){
            assertNoSelect(owner);
            var ds=new SingleConnectionDataSource(owner,true);
            transaction(ds).executeWithoutResult(status->{
                try{
                    var db=JdbcClient.create(ds);var service=new ClassActivityParticipationService(db,new SchoolService(db));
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
    private static void flags(ClassActivityParticipationService service,boolean local,boolean cross){
        ReflectionTestUtils.setField(service,"withdrawalParticipationGuardEnabled",local);
        ReflectionTestUtils.setField(service,"withdrawalCrossDomainGatesApproved",cross);
    }
    private static void expect(int status,Runnable action){
        var denied=assertThrows(ResponseStatusException.class,action::run);assertThat(denied.getStatusCode().value()).isEqualTo(status);
    }
    private static void role(Connection db,boolean app)throws Exception{execute(db,app?"set local role edu_app":"reset role");}
    private static void seed(Connection db,UUID school,LocalDate today)throws Exception{
        execute(db,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic class marker cutoff','#164E63','UTC','en-IN',false)",
            school,"synthetic-class-marker-cutoff-"+school.toString().substring(34));
        execute(db,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'class_activities',true,1),(?,'class_activity_participation',true,1)",school,school);
        execute(db,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',?,?),(?,?,'Synthetic other year',?,?)",
            school,YEAR,today.minusDays(30),today.plusDays(30),school,OTHER_YEAR,today.minusDays(15),today.plusDays(15));
        execute(db,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A'),(?,?,?,'Other class','B')",
            school,YEAR,CLASS,school,OTHER_YEAR,OTHER_CLASS);
        for(UUID student:List.of(SCHOOL_EXIT,PLACEMENT_EXIT,SIBLING,FUTURE,HISTORICAL)){
            execute(db,"insert into student(school_id,id,student_number,display_name) values (?,?,?,'Synthetic learner')",school,student,"SYNTH-"+student.toString().substring(34));
            execute(db,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,YEAR,student,CLASS);
        }
        for(UUID student:List.of(SCHOOL_EXIT,PLACEMENT_EXIT))
            execute(db,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,OTHER_YEAR,student,OTHER_CLASS);
        execute(db,"insert into school_membership(school_id,subject) values (?,?)",school,ACTOR);
        execute(db,"insert into school_role(school_id,id,label) values (?,?,?)",school,ROLE,ACTOR);
        for(String grant:List.of("students.read","class_activities.read","class_activity_participation.read","class_activity_participation.record"))
            execute(db,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,ROLE,grant);
        execute(db,"insert into membership_role values (?,?,?)",school,ACTOR,ROLE);
        execute(db,"insert into class_staff values (?,?,?,?,false),(?,?,?,?,false)",school,YEAR,CLASS,ACTOR,school,OTHER_YEAR,OTHER_CLASS,ACTOR);
        execute(db,"insert into school_class_activity(school_id,year_id,class_id,activity_on,category,id) values (?,?,?,?,'ART',?),(?,?,?,?,'ART',?)",
            school,YEAR,CLASS,today,UUID.randomUUID(),school,OTHER_YEAR,OTHER_CLASS,today,UUID.randomUUID());
    }
    private static void approved(Connection db,UUID school,UUID student,UUID intent,String kind,LocalDate effective,LocalDate reviewed)throws Exception{
        approved(db,school,student,intent,kind,effective,reviewed,"UTC");
    }
    private static void approved(Connection db,UUID school,UUID student,UUID intent,String kind,LocalDate effective,LocalDate reviewed,String timezone)throws Exception{
        boolean placement=kind.equals("PLACEMENT");UUID key=placement?YEAR:student;
        execute(db,"insert into school_withdrawal_intent(school_id,student_id,id,scope,scope_key,year_id,class_id) values (?,?,?,?,?,?,?)",
            school,student,intent,kind,key,placement?YEAR:null,placement?CLASS:null);
        var zone=ZoneId.of(timezone);
        OffsetDateTime recorded=reviewed.atTime(10,0).atZone(zone).toOffsetDateTime(),
            approval=reviewed.atTime(12,0).atZone(zone).toOffsetDateTime();
        execute(db,"""
            insert into school_withdrawal_intent_revision(school_id,student_id,intent_id,revision,prior_revision,
                author_subject,reviewed_on,reviewed_timezone,recorded_at,effective_on,effective_onset)
            values (?,?,?,1,null,'synthetic-author',?,?,?,?,?)
            """,school,student,intent,reviewed,timezone,recorded,effective,effective.atStartOfDay(zone).toOffsetDateTime());
        execute(db,"""
            insert into school_withdrawal_approval_evidence(school_id,student_id,intent_id,id,scope,scope_key,intent_revision,
                author_subject,reviewed_on,reviewed_timezone,intent_recorded_at,reviewer_subject,approved_at)
            values (?,?,?,?,?,?,1,'synthetic-author',?,?,?,'synthetic-reviewer',?)
            """,school,student,intent,UUID.randomUUID(),kind,key,reviewed,timezone,recorded,approval);
    }
    private static List<String> snapshot(Connection db,UUID school)throws Exception{
        var state=new java.util.ArrayList<String>();
        for(String table:List.of("school_class_activity_participation","audit_event","student_placement","school_class_activity"))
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
    private static UUID id(int n){return UUID.fromString("a127f030-8f27-4018-8000-%012d".formatted(n));}
}
