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
@Import(WithdrawalRecognitionGuardTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class WithdrawalRecognitionGuardTest {
    private static final UUID A=id(1),B=id(2),RACE=id(3),YEAR=id(4),CLASS=id(5),OTHER_YEAR=id(6),OTHER_CLASS=id(7),
        SCHOOL_EXIT=id(8),PLACEMENT_EXIT=id(9),SIBLING=id(10),FUTURE=id(11),DRAFT_ROLE=id(12),REVIEW_ROLE=id(13),PUBLISH_ROLE=id(14),HISTORICAL=id(15),PENDING=id(16);
    private static final String AUTHOR="synthetic-withdrawal-recognition-author",REVIEWER="synthetic-withdrawal-recognition-reviewer",
        PUBLISHER="synthetic-withdrawal-recognition-publisher",GUARDIAN="synthetic-withdrawal-recognition-guardian";
    private static final String TABLES="school_withdrawal_intent,school_withdrawal_intent_revision,school_withdrawal_approval_evidence";
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic only");};}
    }

    @Test void separateScopesAndMissingEvidenceBlockOnlyNewAssertionsNotReviewAndHistory()throws Exception{
        fixture((owner,service,today)->{
            seed(owner,A,today);seed(owner,B,today);
            role(owner,true);
            var historical=release(service,A,HISTORICAL,YEAR,"Historical title");
            var beforeFamily=service.familyOne(GUARDIAN,A,HISTORICAL,historical.id());
            var schoolPending=draft(service,A,SCHOOL_EXIT,YEAR,"School pending");
            var placementPending=draft(service,A,PLACEMENT_EXIT,YEAR,"Placement pending");
            service.change(REVIEWER,A,PLACEMENT_EXIT,placementPending.id(),"APPROVED",0);
            var declinePending=draft(service,A,SCHOOL_EXIT,YEAR,"Independent private review");
            role(owner,false);
            approved(owner,A,SCHOOL_EXIT,id(30),"SCHOOL",today.minusDays(1),today.minusDays(3));
            approved(owner,A,PLACEMENT_EXIT,id(31),"PLACEMENT",today.minusDays(1),today.minusDays(3));
            approved(owner,A,FUTURE,id(32),"SCHOOL",today.plusDays(2),today.minusDays(1));
            approved(owner,A,HISTORICAL,id(33),"SCHOOL",today.minusDays(1),today.minusDays(3));
            role(owner,true);
            assertThat(service.draftContext(AUTHOR,A,SCHOOL_EXIT).placements()).hasSize(2);
            flags(service,true,false);
            expect(503,()->service.draftContext(AUTHOR,A,SIBLING));
            flags(service,true,true);
            expect(503,()->draft(service,A,SIBLING,YEAR,"No evidence access"));
            expect(503,()->service.change(PUBLISHER,A,PLACEMENT_EXIT,placementPending.id(),"RELEASED",1));
            assertThat(service.actions(PUBLISHER,A,PLACEMENT_EXIT,placementPending.id()).canRelease()).isFalse();
            assertThat(service.actions(REVIEWER,A,SCHOOL_EXIT,schoolPending.id()).canApprove()).isTrue();
            assertThat(service.change(REVIEWER,A,SCHOOL_EXIT,schoolPending.id(),"APPROVED",0).state()).isEqualTo("APPROVED");
            assertThat(service.change(REVIEWER,A,SCHOOL_EXIT,declinePending.id(),"DECLINED",0).state()).isEqualTo("DECLINED");
            assertThat(service.familyOne(GUARDIAN,A,HISTORICAL,historical.id())).isEqualTo(beforeFamily);
            role(owner,false);
            execute(owner,"grant select on "+TABLES+" to edu_app");
            var before=snapshot(owner,A);var peerBefore=snapshot(owner,B);
            role(owner,true);
            assertThat(service.draftContext(AUTHOR,A,SCHOOL_EXIT).placements()).isEmpty();
            assertThat(service.draftContext(AUTHOR,A,PLACEMENT_EXIT).placements())
                .extracting(RecognitionDraftPlacement::academicYearId).containsExactly(OTHER_YEAR);
            expect(409,()->draft(service,A,SCHOOL_EXIT,YEAR,"Denied school current"));
            expect(409,()->draft(service,A,SCHOOL_EXIT,OTHER_YEAR,"Denied other year"));
            expect(409,()->draft(service,A,PLACEMENT_EXIT,YEAR,"Denied exact placement"));
            expect(409,()->service.change(PUBLISHER,A,SCHOOL_EXIT,schoolPending.id(),"RELEASED",1));
            expect(409,()->service.change(PUBLISHER,A,PLACEMENT_EXIT,placementPending.id(),"RELEASED",1));
            assertThat(service.actions(PUBLISHER,A,SCHOOL_EXIT,schoolPending.id()).canRelease()).isFalse();
            assertThat(service.actions(PUBLISHER,A,HISTORICAL,historical.id()).canWithdraw()).isTrue();
            assertThat(service.familyOne(GUARDIAN,A,HISTORICAL,historical.id())).isEqualTo(beforeFamily);
            role(owner,false);assertThat(snapshot(owner,A)).isEqualTo(before);assertThat(snapshot(owner,B)).isEqualTo(peerBefore);role(owner,true);
            assertThat(release(service,A,PLACEMENT_EXIT,OTHER_YEAR,"Independent placement").state()).isEqualTo("RELEASED");
            assertThat(release(service,A,FUTURE,YEAR,"Before onset").state()).isEqualTo("RELEASED");
            assertThat(release(service,A,SIBLING,YEAR,"Linked sibling").state()).isEqualTo("RELEASED");
            assertThat(release(service,B,SCHOOL_EXIT,YEAR,"Peer").state()).isEqualTo("RELEASED");
            // Existing explicit withdrawal is still allowed even without rollout approval.
            flags(service,true,false);
            assertThat(service.change(PUBLISHER,A,HISTORICAL,historical.id(),"WITHDRAWN",2).state()).isEqualTo("WITHDRAWN");
            expect(404,()->service.familyOne(GUARDIAN,A,HISTORICAL,historical.id()));
            role(owner,false);
            assertThat(count(owner,"select count(*) from student_placement where school_id=?",A)).isEqualTo(8);
            assertThat(count(owner,"select count(*) from guardian_relationship where school_id=? and student_id=? and revoked_at is null",A,HISTORICAL)).isOne();
            assertThat(count(owner,"select count(*) from school_student_honour where school_id=? and state='APPROVED'",A)).isEqualTo(2);
        });
    }

    @Test void absentCurrentPlacementCannotSupplyContextDraftOrReleaseAction()throws Exception{
        fixture((owner,service,today)->{
            seed(owner,A,today);
            role(owner,true);
            var pending=draft(service,A,PENDING,YEAR,"Pending exact placement");
            service.change(REVIEWER,A,PENDING,pending.id(),"APPROVED",0);
            role(owner,false);
            execute(owner,"grant select on "+TABLES+" to edu_app");
            // Synthetic owner-only removal: recognition holds immutable student
            // and class FKs, not permission to write or restore placement.
            execute(owner,"delete from student_placement where school_id=? and student_id=? and year_id=?",A,PENDING,YEAR);
            var before=snapshot(owner,A);
            role(owner,true);flags(service,true,true);
            assertThat(service.draftContext(AUTHOR,A,SIBLING).placements())
                .extracting(RecognitionDraftPlacement::academicYearId).containsExactly(YEAR);
            expect(404,()->draft(service,A,SIBLING,OTHER_YEAR,"Absent exact year"));
            assertThat(service.draftContext(AUTHOR,A,PENDING).placements()).isEmpty();
            expect(404,()->draft(service,A,PENDING,YEAR,"Absent exact placement"));
            assertThat(service.actions(PUBLISHER,A,PENDING,pending.id()).canRelease()).isFalse();
            expect(409,()->service.change(PUBLISHER,A,PENDING,pending.id(),"RELEASED",1));
            role(owner,false);
            assertThat(snapshot(owner,A)).isEqualTo(before);
        });
    }

    @Test void frozenOnsetNotAdvancedCurrentSchoolCalendarControlsNewAssertion()throws Exception{
        fixture((owner,service,today)->{
            seed(owner,A,today);
            execute(owner,"update school set timezone='Pacific/Kiritimati' where id=?",A);
            LocalDate current;
            try(var stmt=owner.prepareStatement("select (clock_timestamp() at time zone 'Pacific/Kiritimati')::date");
                var rows=stmt.executeQuery()){rows.next();current=rows.getObject(1,LocalDate.class);}
            role(owner,true);
            var pending=draft(service,A,SCHOOL_EXIT,YEAR,"Pending current assertion");
            service.change(REVIEWER,A,SCHOOL_EXIT,pending.id(),"APPROVED",0);
            role(owner,false);
            approved(owner,A,FUTURE,id(34),"SCHOOL",current,current.minusDays(1),"Etc/GMT+12");
            approved(owner,A,SCHOOL_EXIT,id(35),"SCHOOL",current,current.minusDays(1),"Pacific/Kiritimati");
            assertThat(count(owner,"select count(*) from school_withdrawal_intent_revision where school_id=? and student_id=? and effective_onset>clock_timestamp()",A,FUTURE)).isOne();
            assertThat(count(owner,"select count(*) from school_withdrawal_intent_revision where school_id=? and student_id=? and effective_onset<=clock_timestamp()",A,SCHOOL_EXIT)).isOne();
            execute(owner,"grant select on "+TABLES+" to edu_app");
            role(owner,true);flags(service,true,true);
            assertThat(service.draftContext(AUTHOR,A,FUTURE).placements()).extracting(RecognitionDraftPlacement::academicYearId).containsExactly(YEAR);
            assertThat(release(service,A,FUTURE,YEAR,"Before fixed onset").state()).isEqualTo("RELEASED");
            assertThat(service.draftContext(AUTHOR,A,SCHOOL_EXIT).placements()).isEmpty();
            expect(409,()->draft(service,A,SCHOOL_EXIT,YEAR,"After fixed onset"));
            expect(409,()->service.change(PUBLISHER,A,SCHOOL_EXIT,pending.id(),"RELEASED",1));
            role(owner,false);
            assertThat(count(owner,"select count(*) from school_student_honour where school_id=? and student_id=? and state='APPROVED'",A,SCHOOL_EXIT)).isOne();
        });
    }

    @Test void outerGateSeesCommittedApprovalAndLateAuditAuthorityLossRollsBack()throws Exception{
        for(String mode:List.of("approval","audit")){
            try(var setup=owner()){
                setup.setAutoCommit(false);seed(setup,RACE,LocalDate.now(ZoneOffset.UTC));setup.commit();
            }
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
                                    var db=JdbcClient.create(ds);var service=new SchoolStudentRecognitionService(db,new SchoolService(db));
                                    flags(service,true,true);
                                    draft(service,RACE,SCHOOL_EXIT,YEAR,"Synthetic race");
                                }finally{status.setRollbackOnly();}
                            }));
                            return denied.getStatusCode().value();
                        }
                    });
                    try{
                        await(blocker,mode.equals("approval")?"enrollment_cutover_lock":"insert into audit_event");
                        if(mode.equals("approval")){
                            assertThat(count(blocker,"select case when pg_try_advisory_xact_lock(hashtextextended(?,0)) then 1 else 0 end",
                                "eduverse:school-module:"+RACE+":recognition")).isOne();
                            var day=LocalDate.now(ZoneOffset.UTC);
                            approved(blocker,RACE,SCHOOL_EXIT,id(36),"SCHOOL",day.minusDays(1),day.minusDays(3));
                            blocker.commit();
                        }else{
                            try(var other=owner()){
                                execute(other,"delete from role_permission where school_id=? and role_id=? and permission='recognition.draft'",RACE,DRAFT_ROLE);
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
                "guardian_relationship","school_student_honour","audit_event","membership_role","role_permission",
                "school_role","school_membership","student_placement","student","academic_class","academic_year","school_module_setting"))
                execute(owner,"delete from "+table+" where school_id=?",school);
            execute(owner,"delete from school where id=?",school);owner.commit();
        }
    }
    private static StudentHonourReceipt draft(SchoolStudentRecognitionService service,UUID school,UUID student,UUID year,String title){
        return service.draft(AUTHOR,school,student,year,"ACADEMIC",title);
    }
    private static StudentHonourReceipt release(SchoolStudentRecognitionService service,UUID school,UUID student,UUID year,String title){
        var draft=draft(service,school,student,year,title);
        service.change(REVIEWER,school,student,draft.id(),"APPROVED",0);
        return service.change(PUBLISHER,school,student,draft.id(),"RELEASED",1);
    }
    @FunctionalInterface interface Work{void run(Connection owner,SchoolStudentRecognitionService service,LocalDate day)throws Exception;}
    private void fixture(Work work)throws Exception{
        try(var owner=owner()){
            assertNoSelect(owner);
            var ds=new SingleConnectionDataSource(owner,true);
            transaction(ds).executeWithoutResult(status->{
                try{
                    var db=JdbcClient.create(ds);var service=new SchoolStudentRecognitionService(db,new SchoolService(db));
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
    private static void flags(SchoolStudentRecognitionService service,boolean local,boolean cross){
        ReflectionTestUtils.setField(service,"withdrawalRecognitionGuardEnabled",local);
        ReflectionTestUtils.setField(service,"withdrawalCrossDomainGatesApproved",cross);
    }
    private static void expect(int status,Runnable action){
        var denied=assertThrows(ResponseStatusException.class,action::run);assertThat(denied.getStatusCode().value()).isEqualTo(status);
    }
    private static void role(Connection db,boolean app)throws Exception{execute(db,app?"set local role edu_app":"reset role");}
    private static void seed(Connection db,UUID school,LocalDate today)throws Exception{
        execute(db,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic recognition cutoff','#164E63','UTC','en-IN',false)",
            school,"synthetic-recognition-cutoff-"+school.toString().substring(34));
        execute(db,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'recognition',true,1)",school);
        execute(db,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',?,?),(?,?,'Synthetic other year',?,?)",
            school,YEAR,today.minusDays(30),today.plusDays(30),school,OTHER_YEAR,today.minusDays(15),today.plusDays(15));
        execute(db,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A'),(?,?,?,'Other class','B')",
            school,YEAR,CLASS,school,OTHER_YEAR,OTHER_CLASS);
        for(UUID student:List.of(SCHOOL_EXIT,PLACEMENT_EXIT,SIBLING,FUTURE,HISTORICAL,PENDING)){
            execute(db,"insert into student(school_id,id,student_number,display_name) values (?,?,?,'Synthetic learner')",school,student,"SYNTH-"+student.toString().substring(34));
            execute(db,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,YEAR,student,CLASS);
        }
        for(UUID student:List.of(SCHOOL_EXIT,PLACEMENT_EXIT))
            execute(db,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,OTHER_YEAR,student,OTHER_CLASS);
        for(String actor:List.of(AUTHOR,REVIEWER,PUBLISHER,GUARDIAN)){
            execute(db,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
            if(actor.equals(GUARDIAN))continue;
            UUID role=actor.equals(AUTHOR)?DRAFT_ROLE:actor.equals(REVIEWER)?REVIEW_ROLE:PUBLISH_ROLE;
            String grant=actor.equals(AUTHOR)?"recognition.draft":actor.equals(REVIEWER)?"recognition.review":"recognition.publish";
            execute(db,"insert into school_role(school_id,id,label) values (?,?,?)",school,role,actor);
            execute(db,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,grant);
            for(String extra:List.of("recognition.records.read"))
                if(!extra.equals(grant))execute(db,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,extra);
            execute(db,"insert into membership_role values (?,?,?)",school,actor,role);
        }
        execute(db,"insert into guardian_relationship(school_id,student_id,subject,verified_at) values (?,?,?,clock_timestamp()-interval '1 minute')",
            school,SCHOOL_EXIT,GUARDIAN);
        execute(db,"insert into guardian_relationship(school_id,student_id,subject,verified_at) values (?,?,?,clock_timestamp()-interval '1 minute')",school,HISTORICAL,GUARDIAN);
        execute(db,"insert into guardian_relationship(school_id,student_id,subject,verified_at) values (?,?,?,clock_timestamp()-interval '1 minute')",school,SIBLING,GUARDIAN);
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
        for(String table:List.of("school_student_honour","audit_event","student_placement","guardian_relationship"))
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
    private static UUID id(int n){return UUID.fromString("a127f020-8f27-4018-8000-%012d".formatted(n));}
}
