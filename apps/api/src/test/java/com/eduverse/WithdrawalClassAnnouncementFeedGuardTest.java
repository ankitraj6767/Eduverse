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
@Import(WithdrawalClassAnnouncementFeedGuardTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class WithdrawalClassAnnouncementFeedGuardTest {
    private static final UUID A=id(1),B=id(2),RACE=id(3),LATE=id(33),YEAR=id(4),CLASS=id(5),OTHER_CLASS=id(6),EXIT=id(7),SIBLING=id(8),FUTURE=id(9),SCHOOL_EXIT=id(10),
        HIDDEN=id(20),SCHOOLWIDE=id(21),OTHER_NOTICE=id(22),DRAFT=id(23),STAFF_ROLE=id(24);
    private static final String GUARDIAN="synthetic-class-notice-guardian",STAFF="synthetic-class-notice-staff";
    private static final String TABLES="school_withdrawal_intent,school_withdrawal_intent_revision,school_withdrawal_approval_evidence";
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic only");};}
    }

    @Test void currentClassFeedExcludesExactScopeBeforeCursorAndKeepsSchoolWideAndStaffHistory()throws Exception{
        fixture((owner,db,service,today)->{
            seed(owner,A,today);seed(owner,B,today);
            approved(owner,A,EXIT,id(30),CLASS,today.minusDays(1),today.minusDays(3));
            approved(owner,A,SCHOOL_EXIT,id(31),null,today.minusDays(1),today.minusDays(3));
            approved(owner,A,FUTURE,id(32),OTHER_CLASS,today.plusDays(2),today.minusDays(1));
            role(owner,true);
            assertThat(service.member(actor(EXIT),A,null,100,null)).extracting(MemberAnnouncement::cursor).containsExactly(HIDDEN,SCHOOLWIDE);
            var staffBefore=service.exact(STAFF,A,YEAR,CLASS,HIDDEN);
            flags(service,true,false);
            expect(503,()->service.member(actor(EXIT),A,null,100,null));
            // No class scope: independent school-wide visibility stays.
            assertThat(service.member(GUARDIAN,A,null,100,null)).extracting(MemberAnnouncement::cursor).containsExactly(SCHOOLWIDE);
            flags(service,true,true);
            expect(503,()->service.member(actor(EXIT),A,null,100,null));
            role(owner,false);execute(owner,"grant select on "+TABLES+" to edu_app");role(owner,true);
            // Leading omitted class row must never consume the page slot.
            assertThat(service.member(actor(EXIT),A,null,1,null)).extracting(MemberAnnouncement::cursor).containsExactly(SCHOOLWIDE);
            assertThat(service.member(actor(EXIT),A,null,1,SCHOOLWIDE)).isEmpty();
            assertThat(service.member(GUARDIAN,A,EXIT,100,null)).extracting(MemberAnnouncement::cursor).containsExactly(SCHOOLWIDE);
            assertThat(service.member(GUARDIAN,A,SIBLING,100,null)).extracting(MemberAnnouncement::cursor).containsExactly(HIDDEN,SCHOOLWIDE);
            assertThat(service.member(actor(SIBLING),A,null,100,null)).extracting(MemberAnnouncement::cursor).containsExactly(HIDDEN,SCHOOLWIDE);
            assertThat(service.member(actor(FUTURE),A,null,100,null)).extracting(MemberAnnouncement::cursor).containsExactly(SCHOOLWIDE,OTHER_NOTICE);
            assertThat(service.member(actor(SCHOOL_EXIT),A,null,100,null)).extracting(MemberAnnouncement::cursor).containsExactly(SCHOOLWIDE);
            assertThat(service.member(actor(EXIT),B,null,100,null)).extracting(MemberAnnouncement::cursor).containsExactly(HIDDEN,SCHOOLWIDE);
            expect(404,()->service.member(GUARDIAN,A,FUTURE,100,null));
            expect(404,()->service.member(actor(EXIT),A,SIBLING,100,null));
            assertThat(service.exact(STAFF,A,YEAR,CLASS,HIDDEN)).isEqualTo(staffBefore);
            role(owner,false);
            assertThat(count(owner,"select count(*) from school_announcement where school_id=? and state='PUBLISHED' and revision=1",A)).isEqualTo(3);
            assertThat(count(owner,"select count(*) from school_announcement where school_id=? and state='DRAFT' and revision=0",A)).isOne();
            assertThat(count(owner,"select count(*) from audit_event where school_id=?",A)).isZero();
        });
    }
    @Test void actualCutoverWaitBeforeModuleAndRevokedExplicitChildNeverDisclosesNotice()throws Exception{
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
                        var denial=assertThrows(ResponseStatusException.class,()->transaction(ds).executeWithoutResult(status->{
                            try{
                                try{role(owner,true);}catch(Exception failure){throw new IllegalStateException(failure);}
                                var service=service(JdbcClient.create(ds));flags(service,true,true);
                                service.member(GUARDIAN,RACE,EXIT,100,null);
                            }finally{status.setRollbackOnly();}
                        }));
                        return denial.getStatusCode().value();
                    }
                });
                try{
                    await(gate,"enrollment_cutover_lock");
                    assertThat(count(gate,"select case when pg_try_advisory_xact_lock(hashtextextended(?,0)) then 1 else 0 end","eduverse:school-module:"+RACE+":announcements")).isOne();
                    try(var admin=owner()){
                        execute(admin,"update guardian_relationship set revoked_at=clock_timestamp() where school_id=? and subject=? and student_id=?",RACE,GUARDIAN,EXIT);
                    }
                }finally{gate.rollback();}
                assertThat(pending.get(15,TimeUnit.SECONDS)).isEqualTo(404);
            }
            try(var owner=owner()){
                assertNoSelect(owner);
                assertThat(count(owner,"select count(*) from school_announcement where school_id=?",RACE)).isEqualTo(4);
                assertThat(count(owner,"select count(*) from audit_event where school_id=?",RACE)).isZero();
            }
        }finally{
            try(var owner=owner()){
                owner.setAutoCommit(false);
                for(String table:List.of("school_announcement","membership_role","role_permission","school_role","guardian_relationship",
                    "student_account","school_membership","student_placement","student","academic_class","academic_year","school_module_setting"))
                    execute(owner,"delete from "+table+" where school_id=?",RACE);
                execute(owner,"delete from school where id=?",RACE);owner.commit();
            }
        }
    }
    @Test void heldNoticeScopeReadReprovesExplicitChildAfterRelationWait()throws Exception{
        try(var setup=owner()){
            setup.setAutoCommit(false);seed(setup,LATE,LocalDate.now(ZoneOffset.UTC));setup.commit();
        }
        try{
            try(var blocker=owner();var worker=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);
                execute(blocker,"lock table school_announcement in access exclusive mode");
                var pending=worker.submit(()->{
                    try(var owner=owner()){
                        var ds=new SingleConnectionDataSource(owner,true);
                        var denial=assertThrows(ResponseStatusException.class,()->transaction(ds).executeWithoutResult(status->{
                            try{
                                try{execute(owner,"grant select on "+TABLES+" to edu_app");role(owner,true);}
                                catch(Exception failure){throw new IllegalStateException(failure);}
                                var service=service(JdbcClient.create(ds));flags(service,true,true);
                                service.member(GUARDIAN,LATE,EXIT,100,null);
                            }finally{status.setRollbackOnly();}
                        }));
                        return denial.getStatusCode().value();
                    }
                });
                try{
                    await(blocker,"from school_announcement");
                    try(var admin=owner()){
                        execute(admin,"update guardian_relationship set revoked_at=clock_timestamp() where school_id=? and subject=? and student_id=?",LATE,GUARDIAN,EXIT);
                    }
                }finally{blocker.rollback();}
                assertThat(pending.get(15,TimeUnit.SECONDS)).isEqualTo(404);
            }
            try(var owner=owner()){
                assertNoSelect(owner);
                assertThat(count(owner,"select count(*) from school_announcement where school_id=?",LATE)).isEqualTo(4);
                assertThat(count(owner,"select count(*) from audit_event where school_id=?",LATE)).isZero();
            }
        }finally{
            try(var owner=owner()){
                owner.setAutoCommit(false);
                for(String table:List.of("school_announcement","membership_role","role_permission","school_role","guardian_relationship",
                    "student_account","school_membership","student_placement","student","academic_class","academic_year","school_module_setting"))
                    execute(owner,"delete from "+table+" where school_id=?",LATE);
                execute(owner,"delete from school where id=?",LATE);owner.commit();
            }
        }
    }
    private static SchoolAnnouncementService service(JdbcClient db){
        var schools=new SchoolService(db);
        return new SchoolAnnouncementService(db,schools,new ClassStaffService(db,schools));
    }
    @FunctionalInterface interface Work{void run(Connection owner,JdbcClient db,SchoolAnnouncementService service,LocalDate today)throws Exception;}
    private void fixture(Work work)throws Exception{
        try(var owner=owner()){
            assertNoSelect(owner);
            var ds=new SingleConnectionDataSource(owner,true);
            transaction(ds).executeWithoutResult(status->{
                try{
                    var db=JdbcClient.create(ds);var service=service(db);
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
    private static void flags(SchoolAnnouncementService service,boolean local,boolean cross){
        ReflectionTestUtils.setField(service,"withdrawalClassAnnouncementFeedGuardEnabled",local);
        ReflectionTestUtils.setField(service,"withdrawalCrossDomainGatesApproved",cross);
    }
    private static void expect(int status,Runnable action){
        var denied=assertThrows(ResponseStatusException.class,action::run);assertThat(denied.getStatusCode().value()).isEqualTo(status);
    }
    private static String actor(UUID student){return "synthetic-class-notice-"+student.toString().substring(34);}
    private static void role(Connection db,boolean app)throws Exception{execute(db,app?"set local role edu_app":"reset role");}
    private static void seed(Connection db,UUID school,LocalDate today)throws Exception{
        execute(db,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic class notice cutoff','#164E63','UTC','en-IN',false)",
            school,"synthetic-class-notice-"+school.toString().substring(34));
        execute(db,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'announcements',true,1)",school);
        execute(db,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',?,?)",school,YEAR,today.minusDays(30),today.plusDays(30));
        execute(db,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A'),(?,?,?,'Other class','B')",school,YEAR,CLASS,school,YEAR,OTHER_CLASS);
        for(UUID student:List.of(EXIT,SIBLING,FUTURE,SCHOOL_EXIT)){
            execute(db,"insert into student(school_id,id,student_number,display_name) values (?,?,?,'Synthetic learner')",school,student,"SYNTH-"+student.toString().substring(34));
            execute(db,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,YEAR,student,student.equals(FUTURE)||student.equals(SCHOOL_EXIT)?OTHER_CLASS:CLASS);
            execute(db,"insert into school_membership(school_id,subject) values (?,?)",school,actor(student));
            execute(db,"insert into student_account(school_id,student_id,subject,linked_at) values (?,?,?,clock_timestamp()-interval '1 minute')",school,student,actor(student));
        }
        for(String actor:List.of(GUARDIAN,STAFF))execute(db,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
        for(UUID student:List.of(EXIT,SIBLING))
            execute(db,"insert into guardian_relationship(school_id,student_id,subject,verified_at) values (?,?,?,clock_timestamp()-interval '1 minute')",school,student,GUARDIAN);
        execute(db,"insert into school_role(school_id,id,label) values (?,?,'Synthetic notice read')",school,STAFF_ROLE);
        execute(db,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,STAFF,STAFF_ROLE);
        for(String permission:List.of("announcements.read","academics.read"))
            execute(db,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,STAFF_ROLE,permission);
        for(UUID notice:List.of(HIDDEN,SCHOOLWIDE,OTHER_NOTICE,DRAFT)){
            boolean global=notice.equals(SCHOOLWIDE),draft=notice.equals(DRAFT);
            execute(db,"insert into school_announcement(school_id,id,year_id,class_id,title,body,state,revision,published_at) values (?,?,?,?,'Synthetic notice','Synthetic body',?,?,?)",
                school,notice,global?null:YEAR,global?null:notice.equals(OTHER_NOTICE)?OTHER_CLASS:CLASS,
                draft?"DRAFT":"PUBLISHED",draft?0:1,draft?null:today.minusDays(5).atTime(9,0).atOffset(ZoneOffset.UTC));
        }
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
    private static UUID id(int n){return UUID.fromString("a127f031-8f27-4018-8000-%012d".formatted(n));}
}
