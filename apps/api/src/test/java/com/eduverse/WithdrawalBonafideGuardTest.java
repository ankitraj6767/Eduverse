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
@Import(WithdrawalBonafideGuardTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class WithdrawalBonafideGuardTest {
    private static final UUID A=id(1),B=id(2),RACE=id(3),YEAR=id(4),CLASS=id(5),OTHER_YEAR=id(6),OTHER_CLASS=id(7),
        SCHOOL_EXIT=id(8),PLACEMENT_EXIT=id(9),SIBLING=id(10),FUTURE=id(11),DRAFT_ROLE=id(12),REVIEW_ROLE=id(13),PUBLISH_ROLE=id(14);
    private static final String AUTHOR="synthetic-withdrawal-bonafide-author",REVIEWER="synthetic-withdrawal-bonafide-reviewer",
        PUBLISHER="synthetic-withdrawal-bonafide-publisher",GUARDIAN="synthetic-withdrawal-bonafide-guardian";
    private static final String TABLES="school_withdrawal_intent,school_withdrawal_intent_revision,school_withdrawal_approval_evidence";
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic only");};}
    }

    @Test void onlyNewCurrentBonafideDraftAndReleaseStopAtCutoff()throws Exception{
        fixture((owner,service,today)->{
            seed(owner,A,today);seed(owner,B,today);
            role(owner,true);
            // The old certificate is genuine released evidence, not a
            // replacement enrollment assertion. Keep exact read/withdrawal.
            var historical=release(service,A,SCHOOL_EXIT,create(YEAR,"OLD-1"));
            var family=service.memberDetail(GUARDIAN,A,SCHOOL_EXIT,historical.id());
            var pending=service.draft(AUTHOR,A,SCHOOL_EXIT,create(YEAR,"PENDING-1"));
            var awaiting=service.draft(AUTHOR,A,PLACEMENT_EXIT,create(YEAR,"PENDING-2"));
            service.transition(REVIEWER,A,PLACEMENT_EXIT,awaiting.id(),0,CertificateAction.APPROVE);
            role(owner,false);
            approved(owner,A,SCHOOL_EXIT,id(30),"SCHOOL",today.minusDays(1),today.minusDays(3));
            approved(owner,A,PLACEMENT_EXIT,id(31),"PLACEMENT",today.minusDays(1),today.minusDays(3));
            approved(owner,A,FUTURE,id(32),"SCHOOL",today.plusDays(2),today.minusDays(1));
            role(owner,true);
            // Flags default off, legacy behavior does not need V127 ACL.
            assertThat(service.draft(AUTHOR,A,SCHOOL_EXIT,create(OTHER_YEAR,"LEGACY-1")).state()).isEqualTo("DRAFT");
            flags(service,true,false);
            expect(503,()->service.draft(AUTHOR,A,SIBLING,create(YEAR,"BLOCK-1")));
            flags(service,true,true);
            expect(503,()->service.draft(AUTHOR,A,SIBLING,create(YEAR,"BLOCK-2")));
            expect(503,()->service.transition(PUBLISHER,A,PLACEMENT_EXIT,awaiting.id(),1,CertificateAction.RELEASE));
            assertThat(service.staffCapability(AUTHOR,A,SIBLING).eligibleYears()).isEmpty();
            assertThat(service.actions(PUBLISHER,A,PLACEMENT_EXIT,awaiting.id()).canRelease()).isFalse();
            // Private review and previously released access are not a new
            // current-enrollment certificate, even with no evidence ACL.
            assertThat(service.actions(REVIEWER,A,SCHOOL_EXIT,pending.id()).canApprove()).isTrue();
            assertThat(service.transition(REVIEWER,A,SCHOOL_EXIT,pending.id(),0,CertificateAction.APPROVE).state()).isEqualTo("APPROVED");
            assertThat(service.memberDetail(GUARDIAN,A,SCHOOL_EXIT,historical.id())).isEqualTo(family);
            role(owner,false);
            execute(owner,"grant select on "+TABLES+" to edu_app");
            var before=snapshot(owner,A);
            role(owner,true);
            assertThat(service.staffCapability(AUTHOR,A,SCHOOL_EXIT).eligibleYears()).isEmpty();
            assertThat(service.staffCapability(AUTHOR,A,PLACEMENT_EXIT).eligibleYears())
                .extracting(EligibleCertificateYear::academicYearId).containsExactly(OTHER_YEAR);
            expect(409,()->service.draft(AUTHOR,A,SCHOOL_EXIT,create(YEAR,"DENIED-1")));
            expect(409,()->service.draft(AUTHOR,A,SCHOOL_EXIT,create(OTHER_YEAR,"DENIED-2")));
            expect(409,()->service.draft(AUTHOR,A,PLACEMENT_EXIT,create(YEAR,"DENIED-3")));
            expect(409,()->service.transition(PUBLISHER,A,SCHOOL_EXIT,pending.id(),1,CertificateAction.RELEASE));
            expect(409,()->service.transition(PUBLISHER,A,PLACEMENT_EXIT,awaiting.id(),1,CertificateAction.RELEASE));
            expect(409,()->service.transition(PUBLISHER,A,SCHOOL_EXIT,historical.id(),2,CertificateAction.RELEASE));
            assertThat(service.memberDetail(GUARDIAN,A,SCHOOL_EXIT,historical.id())).isEqualTo(family);
            assertThat(service.detail(PUBLISHER,A,SCHOOL_EXIT,historical.id())).isEqualTo(historical);
            role(owner,false);assertThat(snapshot(owner,A)).isEqualTo(before);role(owner,true);
            // Independent other year, future cutoff, sibling and peer tenant
            // same IDs remain available through ordinary exact authorization.
            assertThat(release(service,A,PLACEMENT_EXIT,create(OTHER_YEAR,"OTHER-YEAR")).state()).isEqualTo("RELEASED");
            assertThat(release(service,A,FUTURE,create(YEAR,"FUTURE")).state()).isEqualTo("RELEASED");
            assertThat(release(service,A,SIBLING,create(YEAR,"SIBLING")).state()).isEqualTo("RELEASED");
            assertThat(release(service,B,SCHOOL_EXIT,create(YEAR,"PEER")).state()).isEqualTo("RELEASED");
            assertThat(service.actions(PUBLISHER,A,SCHOOL_EXIT,historical.id()).canWithdraw()).isTrue();
            assertThat(service.transition(PUBLISHER,A,SCHOOL_EXIT,historical.id(),2,CertificateAction.WITHDRAW).state()).isEqualTo("WITHDRAWN");
            expect(404,()->service.memberDetail(GUARDIAN,A,SCHOOL_EXIT,historical.id()));
            role(owner,false);
            assertThat(count(owner,"select count(*) from school_certificate where school_id=? and state='APPROVED'",A)).isEqualTo(2);
            assertThat(count(owner,"select count(*) from audit_event where school_id=? and action='certificates.released'",A)).isEqualTo(4);
            assertThat(count(owner,"select count(*) from audit_event where school_id=? and action='certificates.withdrawn'",A)).isEqualTo(1);
            assertThat(count(owner,"select count(*) from guardian_relationship where school_id=? and student_id=? and revoked_at is null",A,SCHOOL_EXIT)).isEqualTo(1);
        });
    }

    @Test void currentStatusUsesFrozenOnsetNotAdvancedCurrentSchoolCalendar()throws Exception{
        fixture((owner,service,today)->{
            seed(owner,A,today);
            execute(owner,"update school set timezone='Pacific/Kiritimati' where id=?",A);
            LocalDate current;
            try(var stmt=owner.prepareStatement("select (clock_timestamp() at time zone 'Pacific/Kiritimati')::date");
                var rows=stmt.executeQuery()){rows.next();current=rows.getObject(1,LocalDate.class);}
            role(owner,true);
            var pending=service.draft(AUTHOR,A,SCHOOL_EXIT,create(YEAR,"ONSET-PENDING"));
            service.transition(REVIEWER,A,SCHOOL_EXIT,pending.id(),0,CertificateAction.APPROVE);
            role(owner,false);
            // Same effective local calendar label, but the immutable
            // reviewed-zone onsets lie on opposite sides of the DB clock.
            // Kiritimati UTC+14 is 26 hours ahead of Etc/GMT+12 UTC-12.
            approved(owner,A,FUTURE,id(34),"SCHOOL",current,current.minusDays(1),"Etc/GMT+12");
            approved(owner,A,SCHOOL_EXIT,id(35),"SCHOOL",current,current.minusDays(1),"Pacific/Kiritimati");
            assertThat(count(owner,"select count(*) from school_withdrawal_intent_revision where school_id=? and student_id=? and effective_on=(clock_timestamp() at time zone 'Pacific/Kiritimati')::date and effective_onset>clock_timestamp()",A,FUTURE)).isEqualTo(1);
            assertThat(count(owner,"select count(*) from school_withdrawal_intent_revision where school_id=? and student_id=? and effective_on=(clock_timestamp() at time zone 'Pacific/Kiritimati')::date and effective_onset<=clock_timestamp()",A,SCHOOL_EXIT)).isEqualTo(1);
            execute(owner,"grant select on "+TABLES+" to edu_app");
            role(owner,true);flags(service,true,true);
            assertThat(service.staffCapability(AUTHOR,A,FUTURE).eligibleYears())
                .extracting(EligibleCertificateYear::academicYearId).contains(YEAR);
            var released=release(service,A,FUTURE,create(YEAR,"BEFORE-FIXED-ONSET"));
            assertThat(released.state()).isEqualTo("RELEASED");
            assertThat(released.issuedOn()).isEqualTo(current);
            assertThat(service.staffCapability(AUTHOR,A,SCHOOL_EXIT).eligibleYears()).isEmpty();
            assertThat(service.actions(PUBLISHER,A,SCHOOL_EXIT,pending.id()).canRelease()).isFalse();
            expect(409,()->service.draft(AUTHOR,A,SCHOOL_EXIT,create(YEAR,"AFTER-FIXED-ONSET")));
            expect(409,()->service.transition(PUBLISHER,A,SCHOOL_EXIT,pending.id(),1,CertificateAction.RELEASE));
            role(owner,false);
            assertThat(count(owner,"select count(*) from school_certificate where school_id=? and student_id=? and state='RELEASED'",A,FUTURE)).isEqualTo(1);
            assertThat(count(owner,"select count(*) from school_certificate where school_id=? and student_id=? and state='APPROVED'",A,SCHOOL_EXIT)).isEqualTo(1);
        });
    }

    @Test void realExclusiveGatePrecedesModuleAndLateDraftFkRevocationRollsBack()throws Exception{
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
                                var service=new SchoolCertificateService(db,new SchoolService(db));
                                flags(service,true,true);
                                service.draft(AUTHOR,RACE,SIBLING,create(YEAR,"RACE"));
                            }finally{status.setRollbackOnly();}
                        }));
                        return denied.getStatusCode().value();
                    }
                });
                try{
                    await(gate,"enrollment_cutover_lock");
                    assertThat(count(gate,"select case when pg_try_advisory_xact_lock(hashtextextended(?,0)) then 1 else 0 end",
                        "eduverse:school-module:"+RACE+":certificates")).isEqualTo(1);
                    gate.rollback();
                    // The FK wait occurs in actual INSERT after guarded
                    // authorization and exact participation proof.
                    await(student,"insert into school_certificate");
                    try(var admin=owner()){
                        execute(admin,"delete from role_permission where school_id=? and role_id=? and permission='certificates.draft'",RACE,DRAFT_ROLE);
                    }
                }finally{gate.rollback();student.rollback();}
                assertThat(pending.get(15,TimeUnit.SECONDS)).isEqualTo(403);
            }
            try(var owner=owner()){
                assertNoSelect(owner);assertThat(snapshot(owner,RACE)).isEqualTo(before);
                assertThat(count(owner,"select count(*) from school_certificate where school_id=?",RACE)).isZero();
                assertThat(count(owner,"select count(*) from audit_event where school_id=?",RACE)).isZero();
            }
        }finally{
            try(var owner=owner()){
                owner.setAutoCommit(false);
                for(String table:List.of("guardian_relationship","school_certificate","membership_role","role_permission",
                    "school_role","school_membership","student_placement","student","academic_class","academic_year","school_module_setting"))
                    execute(owner,"delete from "+table+" where school_id=?",RACE);
                execute(owner,"delete from school where id=?",RACE);owner.commit();
            }
        }
    }

    private static CreateCertificate create(UUID year,String reference){return new CreateCertificate(year,reference);}
    private static StaffCertificate release(SchoolCertificateService service,UUID school,UUID student,CreateCertificate input){
        var draft=service.draft(AUTHOR,school,student,input);
        service.transition(REVIEWER,school,student,draft.id(),0,CertificateAction.APPROVE);
        return service.transition(PUBLISHER,school,student,draft.id(),1,CertificateAction.RELEASE);
    }
    @FunctionalInterface interface Work{void run(Connection owner,SchoolCertificateService service,LocalDate day)throws Exception;}
    private void fixture(Work work)throws Exception{
        try(var owner=owner()){
            assertNoSelect(owner);
            var ds=new SingleConnectionDataSource(owner,true);
            transaction(ds).executeWithoutResult(status->{
                try{
                    var db=JdbcClient.create(ds);var service=new SchoolCertificateService(db,new SchoolService(db));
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
    private static void flags(SchoolCertificateService service,boolean local,boolean cross){
        ReflectionTestUtils.setField(service,"withdrawalBonafideGuardEnabled",local);
        ReflectionTestUtils.setField(service,"withdrawalCrossDomainGatesApproved",cross);
    }
    private static void expect(int status,Runnable action){
        var denied=assertThrows(ResponseStatusException.class,action::run);assertThat(denied.getStatusCode().value()).isEqualTo(status);
    }
    private static void role(Connection db,boolean app)throws Exception{execute(db,app?"set local role edu_app":"reset role");}
    private static void seed(Connection db,UUID school,LocalDate today)throws Exception{
        execute(db,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic Bonafide cutoff','#164E63','UTC','en-IN',false)",
            school,"synthetic-bonafide-"+school.toString().substring(34));
        execute(db,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'certificates',true,1)",school);
        execute(db,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',?,?),(?,?,'Synthetic other year',?,?)",
            school,YEAR,today.minusDays(30),today.plusDays(30),school,OTHER_YEAR,today.minusDays(15),today.plusDays(15));
        execute(db,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A'),(?,?,?,'Other class','B')",
            school,YEAR,CLASS,school,OTHER_YEAR,OTHER_CLASS);
        for(UUID student:List.of(SCHOOL_EXIT,PLACEMENT_EXIT,SIBLING,FUTURE)){
            execute(db,"insert into student(school_id,id,student_number,display_name) values (?,?,?,'Synthetic learner')",school,student,"SYNTH-"+student.toString().substring(34));
            execute(db,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,YEAR,student,CLASS);
        }
        for(UUID student:List.of(SCHOOL_EXIT,PLACEMENT_EXIT))
            execute(db,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,OTHER_YEAR,student,OTHER_CLASS);
        for(String actor:List.of(AUTHOR,REVIEWER,PUBLISHER,GUARDIAN)){
            execute(db,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
            if(actor.equals(GUARDIAN))continue;
            UUID role=actor.equals(AUTHOR)?DRAFT_ROLE:actor.equals(REVIEWER)?REVIEW_ROLE:PUBLISH_ROLE;
            String grant=actor.equals(AUTHOR)?"certificates.draft":actor.equals(REVIEWER)?"certificates.review":"certificates.publish";
            execute(db,"insert into school_role(school_id,id,label) values (?,?,?)",school,role,actor);
            execute(db,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,grant);
            execute(db,"insert into membership_role values (?,?,?)",school,actor,role);
        }
        execute(db,"insert into guardian_relationship(school_id,student_id,subject,verified_at) values (?,?,?,clock_timestamp()-interval '1 minute')",
            school,SCHOOL_EXIT,GUARDIAN);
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
        for(String table:List.of("school_certificate","audit_event","student_placement","guardian_relationship"))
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
    private static UUID id(int n){return UUID.fromString("a127f018-8f27-4018-8000-%012d".formatted(n));}
}
