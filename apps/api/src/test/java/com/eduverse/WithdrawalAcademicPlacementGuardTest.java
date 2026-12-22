package com.eduverse;

import java.sql.Connection;
import java.sql.DriverManager;
import java.time.LocalDate;
import java.time.ZoneOffset;
import java.util.ArrayList;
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
@Import(WithdrawalAcademicPlacementGuardTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class WithdrawalAcademicPlacementGuardTest {
    private static final UUID A=id(1),B=id(2),RACE=id(3),SOURCE=id(4),TARGET=id(5),SOURCE_CLASS=id(6),TARGET_CLASS=id(7),
        TARGET_PEER=id(8),ROLE=id(9),SCHOOL_EXIT=id(10),SOURCE_EXIT=id(11),TARGET_EXIT=id(12),HISTORIC=id(13),FUTURE=id(14),SIBLING=id(15);
    private static final String ACTOR="synthetic-withdrawal-placement-manager";
    private static final String TABLES="school_withdrawal_intent,school_withdrawal_intent_revision,school_withdrawal_approval_evidence";
    private static final PromotionInput PROMOTION=new PromotionInput(TARGET,TARGET_CLASS);
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic scope only");};}
    }

    @Test void schoolAndExactPlacementCutoffsStopOnlyNewActionsPreservingLegacyReplay()throws Exception{
        fixture((owner,db,academics,promotions,today)->{
            seed(owner,A,today);seed(owner,B,today);
            role(owner,true);
            var historic=promotions.promote(ACTOR,A,SOURCE,HISTORIC,PROMOTION);
            var historicTarget=academics.place(ACTOR,A,TARGET,HISTORIC,TARGET_CLASS);
            var targetExisting=academics.place(ACTOR,A,TARGET,TARGET_EXIT,TARGET_CLASS);
            flags(academics,true,false);
            expect(503,()->academics.place(ACTOR,A,TARGET,SCHOOL_EXIT,TARGET_CLASS));
            expect(503,()->promotions.promote(ACTOR,A,SOURCE,SOURCE_EXIT,PROMOTION));
            flags(academics,true,true);
            expect(503,()->academics.place(ACTOR,A,TARGET,SCHOOL_EXIT,TARGET_CLASS));
            assertThat(academics.place(ACTOR,A,TARGET,HISTORIC,TARGET_CLASS)).isEqualTo(historicTarget);
            assertThat(promotions.promote(ACTOR,A,SOURCE,HISTORIC,PROMOTION)).isEqualTo(historic);
            role(owner,false);
            approved(owner,A,SCHOOL_EXIT,id(21),"SCHOOL",null,null,today.minusDays(1),today.minusDays(3));
            approved(owner,A,SOURCE_EXIT,id(22),"PLACEMENT",SOURCE,SOURCE_CLASS,today.minusDays(20),today.minusDays(22));
            approved(owner,A,TARGET_EXIT,id(23),"PLACEMENT",TARGET,TARGET_CLASS,today.minusDays(1),today.minusDays(3));
            approved(owner,A,HISTORIC,id(24),"SCHOOL",null,null,today.minusDays(1),today.minusDays(3));
            approved(owner,A,FUTURE,id(25),"SCHOOL",null,null,today.plusDays(2),today.minusDays(1));
            execute(owner,"grant select on "+TABLES+" to edu_app");
            var preserved=snapshot(owner,A);
            role(owner,true);

            // No target row is necessary to observe school-wide cutoff.
            expect(409,()->academics.place(ACTOR,A,TARGET,SCHOOL_EXIT,TARGET_CLASS));
            expect(409,()->promotions.promote(ACTOR,A,SOURCE,SCHOOL_EXIT,PROMOTION));
            expect(409,()->promotions.promote(ACTOR,A,SOURCE,SOURCE_EXIT,PROMOTION));
            // A new promotion is not an existing target placement replay.
            expect(409,()->promotions.promote(ACTOR,A,SOURCE,TARGET_EXIT,PROMOTION));
            assertThat(academics.place(ACTOR,A,TARGET,TARGET_EXIT,TARGET_CLASS)).isEqualTo(targetExisting);
            assertThat(academics.place(ACTOR,A,TARGET,HISTORIC,TARGET_CLASS)).isEqualTo(historicTarget);
            assertThat(promotions.promote(ACTOR,A,SOURCE,HISTORIC,PROMOTION)).isEqualTo(historic);
            expect(409,()->academics.place(ACTOR,A,TARGET,HISTORIC,TARGET_PEER));
            expect(409,()->promotions.promote(ACTOR,A,SOURCE,HISTORIC,new PromotionInput(TARGET,TARGET_PEER)));
            expect(404,()->academics.place(ACTOR,A,TARGET,id(99),TARGET_CLASS));
            expect(404,()->academics.place(ACTOR,A,TARGET,SIBLING,SOURCE_CLASS));
            role(owner,false);
            assertThat(snapshot(owner,A)).isEqualTo(preserved);

            role(owner,true);
            // An exited source cannot promote, but exact placement withdrawal
            // doesn't prevent an independent different-year direct placement.
            assertThat(academics.place(ACTOR,A,TARGET,SOURCE_EXIT,TARGET_CLASS).yearId()).isEqualTo(TARGET);
            expect(409,()->promotions.promote(ACTOR,A,SOURCE,SOURCE_EXIT,PROMOTION));
            for(UUID learner:List.of(FUTURE,SIBLING))
                assertThat(promotions.promote(ACTOR,A,SOURCE,learner,PROMOTION).targetYearId()).isEqualTo(TARGET);
            // Same local IDs in another school remain independent.
            assertThat(promotions.promote(ACTOR,B,SOURCE,SCHOOL_EXIT,PROMOTION).targetYearId()).isEqualTo(TARGET);
            role(owner,false);
            assertThat(count(owner,"select count(*) from student_placement where school_id=? and year_id=?",A,TARGET)).isEqualTo(5);
            assertThat(count(owner,"select count(*) from student_promotion where school_id=?",A)).isEqualTo(3);
            assertThat(count(owner,"select count(*) from audit_event where school_id=? and action='academic.student.placed'",A)).isEqualTo(5);
            assertThat(count(owner,"select count(*) from audit_event where school_id=? and action='academic.student.promoted'",A)).isEqualTo(3);
            assertThat(count(owner,"select count(*) from student_placement where school_id=? and year_id=?",B,TARGET)).isEqualTo(1);
            assertThat(count(owner,"select count(*) from student_promotion where school_id=?",B)).isEqualTo(1);
        });
    }

    @Test void promotionWaitsForCutoverBeforeLearnerThenLateSourceFkDenialRollsBackTargetAndBothAudits()throws Exception{
        // Dedicated synthetic committed rows solely to create actual PG
        // interconnection lock waits. Temporary ACL and worker writes roll
        // back even if a regression unexpectedly allows the request.
        try(var setup=owner()){
            setup.setAutoCommit(false);seed(setup,RACE,LocalDate.now(ZoneOffset.UTC));setup.commit();
        }
        try{
            List<String> before;
            try(var owner=owner()){before=snapshot(owner,RACE);}
            try(var gate=owner();var source=owner();var worker=Executors.newSingleThreadExecutor()){
                gate.setAutoCommit(false);source.setAutoCommit(false);
                execute(gate,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:enrollment-cutover:"+RACE);
                execute(source,"select 1 from student_placement where school_id=? and year_id=? and student_id=? for update",RACE,SOURCE,SIBLING);
                var pending=worker.submit(()->{
                    try(var owner=owner()){
                        var ds=new SingleConnectionDataSource(owner,true);
                        var denied=assertThrows(ResponseStatusException.class,()->transaction(ds).executeWithoutResult(status->{
                            try{
                                try{
                                    execute(owner,"grant select on "+TABLES+" to edu_app");role(owner,true);
                                }catch(Exception failure){throw new IllegalStateException(failure);}
                                var db=JdbcClient.create(ds);var schools=new SchoolService(db);
                                var academics=new AcademicService(db,schools,new ClassStaffService(db,schools));
                                var promotions=new StudentPromotionService(db,schools,academics);
                                flags(academics,true,true);
                                promotions.promote(ACTOR,RACE,SOURCE,SIBLING,PROMOTION);
                            }finally{status.setRollbackOnly();}
                        }));
                        return denied.getStatusCode().value();
                    }
                });
                try{
                    await(gate,"enrollment_cutover_lock");
                    assertThat(count(gate,"select case when pg_try_advisory_xact_lock(hashtextextended(?,0)) then 1 else 0 end",
                        "eduverse:placement-writer:"+RACE+":"+SIBLING)).isEqualTo(1);
                    assertThat(count(gate,"select case when pg_try_advisory_xact_lock(hashtextextended(?,0)) then 1 else 0 end",
                        "eduverse:promotion:"+RACE+":"+SOURCE+":"+SIBLING)).isEqualTo(1);
                    gate.rollback();
                    // Actual V24 promotion INSERT waits on its source FK.
                    // Target placement and its audit have already been written.
                    await(source,"insert into student_promotion");
                    try(var admin=owner()){
                        execute(admin,"delete from role_permission where school_id=? and role_id=? and permission='academics.manage'",RACE,ROLE);
                    }
                }finally{gate.rollback();source.rollback();}
                assertThat(pending.get(15,TimeUnit.SECONDS)).isEqualTo(403);
            }
            try(var owner=owner()){
                assertNoSelect(owner);
                assertThat(snapshot(owner,RACE)).isEqualTo(before);
                assertThat(count(owner,"select count(*) from student_placement where school_id=? and year_id=?",RACE,TARGET)).isZero();
                assertThat(count(owner,"select count(*) from student_promotion where school_id=?",RACE)).isZero();
                assertThat(count(owner,"select count(*) from audit_event where school_id=?",RACE)).isZero();
            }
        }finally{
            try(var owner=owner()){
                owner.setAutoCommit(false);
                for(String table:List.of("membership_role","role_permission","school_role","school_membership",
                        "student_placement","student","academic_class","academic_year"))
                    execute(owner,"delete from "+table+" where school_id=?",RACE);
                execute(owner,"delete from school where id=?",RACE);owner.commit();
            }
        }
    }

    @FunctionalInterface interface Work {
        void run(Connection owner,JdbcClient db,AcademicService academics,StudentPromotionService promotions,LocalDate today)throws Exception;
    }
    private void fixture(Work work)throws Exception{
        try(var owner=owner()){
            assertNoSelect(owner);
            var ds=new SingleConnectionDataSource(owner,true);
            transaction(ds).executeWithoutResult(status->{
                try{
                    var db=JdbcClient.create(ds);var schools=new SchoolService(db);
                    var academics=new AcademicService(db,schools,new ClassStaffService(db,schools));
                    var promotions=new StudentPromotionService(db,schools,academics);
                    LocalDate today=db.sql("select (clock_timestamp() at time zone 'UTC')::date").query(LocalDate.class).single();
                    work.run(owner,db,academics,promotions,today);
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
        template.setIsolationLevel(TransactionDefinition.ISOLATION_READ_COMMITTED);
        return template;
    }
    private static void flags(AcademicService service,boolean local,boolean cross){
        ReflectionTestUtils.setField(service,"withdrawalPlacementGuardEnabled",local);
        ReflectionTestUtils.setField(service,"withdrawalCrossDomainGatesApproved",cross);
    }
    private static void expect(int status,Runnable action){
        var denied=assertThrows(ResponseStatusException.class,action::run);
        assertThat(denied.getStatusCode().value()).isEqualTo(status);
    }
    private static void role(Connection db,boolean app)throws Exception{execute(db,app?"set local role edu_app":"reset role");}
    private static void seed(Connection db,UUID school,LocalDate today)throws Exception{
        execute(db,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic placement cutoff','#164E63','UTC','en-IN',false)",
            school,"synthetic-withdrawal-placement-"+school.toString().substring(34));
        execute(db,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic source',?,?),(?,?,'Synthetic target',?,?)",
            school,SOURCE,today.minusDays(60),today.minusDays(15),school,TARGET,today.minusDays(10),today.plusDays(30));
        execute(db,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Source class','A'),(?,?,?,'Target class','A'),(?,?,?,'Target class','B')",
            school,SOURCE,SOURCE_CLASS,school,TARGET,TARGET_CLASS,school,TARGET,TARGET_PEER);
        for(UUID student:List.of(SCHOOL_EXIT,SOURCE_EXIT,TARGET_EXIT,HISTORIC,FUTURE,SIBLING)){
            execute(db,"insert into student(school_id,id,student_number,display_name) values (?,?,?,'Synthetic learner')",school,student,"SYNTH-"+student.toString().substring(34));
            execute(db,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,SOURCE,student,SOURCE_CLASS);
        }
        execute(db,"insert into school_membership(school_id,subject) values (?,?)",school,ACTOR);
        execute(db,"insert into school_role(school_id,id,label) values (?,?,'Synthetic placement manager')",school,ROLE);
        for(String grant:List.of("academics.manage","students.read"))
            execute(db,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,ROLE,grant);
        execute(db,"insert into membership_role values (?,?,?)",school,ACTOR,ROLE);
    }
    private static void approved(Connection db,UUID school,UUID student,UUID intent,String kind,UUID year,UUID clazz,LocalDate effective,LocalDate reviewed)throws Exception{
        UUID key=kind.equals("PLACEMENT")?year:student;
        execute(db,"insert into school_withdrawal_intent(school_id,student_id,id,scope,scope_key,year_id,class_id) values (?,?,?,?,?,?,?)",
            school,student,intent,kind,key,year,clazz);
        var recorded=reviewed.atTime(10,0).atOffset(ZoneOffset.UTC);
        execute(db,"""
            insert into school_withdrawal_intent_revision(school_id,student_id,intent_id,revision,prior_revision,
                author_subject,reviewed_on,reviewed_timezone,recorded_at,effective_on,effective_onset)
            values (?,?,?,1,null,'synthetic-author',?,'UTC',?,?,?)
            """,school,student,intent,reviewed,recorded,effective,effective.atStartOfDay().atOffset(ZoneOffset.UTC));
        execute(db,"""
            insert into school_withdrawal_approval_evidence(school_id,student_id,intent_id,id,scope,scope_key,intent_revision,
                author_subject,reviewed_on,reviewed_timezone,intent_recorded_at,reviewer_subject,approved_at)
            values (?,?,?,?,?,?,1,'synthetic-author',?,'UTC',?,'synthetic-reviewer',?)
            """,school,student,intent,UUID.randomUUID(),kind,key,reviewed,recorded,reviewed.atTime(12,0).atOffset(ZoneOffset.UTC));
    }
    private static List<String> snapshot(Connection db,UUID school)throws Exception{
        var state=new ArrayList<String>();
        for(String table:List.of("student_placement","student_promotion","audit_event"))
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
            for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);
            try(var rows=p.executeQuery()){rows.next();return rows.getLong(1);}
        }
    }
    private static void execute(Connection db,String sql,Object...args)throws Exception{
        try(var p=db.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static UUID id(int n){return UUID.fromString("a127f00b-8f27-4018-8000-%012d".formatted(n));}
}
