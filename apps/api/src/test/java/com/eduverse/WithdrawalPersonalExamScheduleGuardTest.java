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
@Import(WithdrawalPersonalExamScheduleGuardTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class WithdrawalPersonalExamScheduleGuardTest {
    private static final UUID A=id(1),B=id(2),RACE=id(3),YEAR=id(4),LATER_YEAR=id(5),CLASS_A=id(6),CLASS_B=id(7),CLASS_C=id(8),CLASS_D=id(9),
        TERM=id(10),SUBJECT=id(11),EXIT=id(12),PLACEMENT_EXIT=id(13),SIBLING=id(14),FUTURE=id(15),BAD=id(16),
        HIDDEN=id(20),SHARED=id(21),EARLY=id(22),LATE=id(23),FUTURE_YEAR_EXAM=id(24),PAST=id(90);
    private static final String GUARDIAN="synthetic-withdrawal-personal-exam-guardian",OVERFLOW="synthetic-withdrawal-personal-exam-overflow";
    private static final String TABLES="school_withdrawal_intent,school_withdrawal_intent_revision,school_withdrawal_approval_evidence";
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic only");};}
    }

    @Test void filtersExactFutureScopeBeforeKeysetAndKeepsSiblingPastAndReleasedResult()throws Exception{
        fixture((owner,db,service,today)->{
            seed(owner,A,today);seed(owner,B,today);
            seedReleased(owner,A);
            approved(owner,A,EXIT,id(30),"SCHOOL",today.minusDays(1),today.minusDays(3),false);
            approved(owner,A,PLACEMENT_EXIT,id(31),"PLACEMENT",today.minusDays(1),today.minusDays(3),false);
            approved(owner,A,FUTURE,id(32),"SCHOOL",today.plusDays(3),today.minusDays(1),false);
            approved(owner,A,BAD,id(33),"SCHOOL",today.plusDays(2),today.minusDays(1),true);
            role(owner,true);
            // Default-off unchanged, including exact hidden-first UUID and
            // future year. No V127 runtime ACL is needed for legacy route.
            assertThat(service.mine(GUARDIAN,A,100,null)).extracting(PersonalExam::id)
                .containsExactly(HIDDEN,SHARED,EARLY,LATE,FUTURE_YEAR_EXAM,PAST);
            flags(service,true,false);
            expect(503,()->service.mine(GUARDIAN,A,1,null));
            flags(service,true,true);
            expect(503,()->service.mine(GUARDIAN,A,1,null));
            // Existing independent released historical result path is
            // unchanged even with the prospective route unavailable.
            var marks=new ExamMarkService(db,new SchoolService(db),null);
            var historical=marks.released(actor(EXIT),A,PAST,null);
            assertThat(historical.status()).isEqualTo("SCORED");
            assertThat(marks.released(GUARDIAN,A,PAST,EXIT)).isEqualTo(historical);
            role(owner,false);
            execute(owner,"grant select on "+TABLES+" to edu_app");
            var before=snapshot(owner,A);
            role(owner,true);
            // First raw UUID is hidden, but keyset page one is still full.
            assertThat(service.mine(GUARDIAN,A,1,null)).extracting(PersonalExam::id).containsExactly(SHARED);
            assertThat(service.mine(GUARDIAN,A,1,SHARED)).extracting(PersonalExam::id).containsExactly(EARLY);
            assertThat(service.mine(GUARDIAN,A,1,EARLY)).extracting(PersonalExam::id).containsExactly(PAST);
            assertThat(service.mine(GUARDIAN,A,1,PAST)).isEmpty();
            assertThat(service.mine(actor(EXIT),A,100,null)).extracting(PersonalExam::id).containsExactly(PAST);
            assertThat(service.mine(actor(PLACEMENT_EXIT),A,100,null)).isEmpty();
            assertThat(service.mine(actor(SIBLING),A,100,null)).extracting(PersonalExam::id).containsExactly(SHARED);
            assertThat(service.mine(actor(FUTURE),A,100,null)).extracting(PersonalExam::id).containsExactly(EARLY);
            assertThat(service.mine(actor(EXIT),B,100,null)).extracting(PersonalExam::id).containsExactly(HIDDEN,FUTURE_YEAR_EXAM,PAST);
            assertThat(marks.released(actor(EXIT),A,PAST,null)).isEqualTo(historical);
            assertThat(marks.released(GUARDIAN,A,PAST,EXIT)).isEqualTo(historical);
            expect(503,()->service.mine(actor(BAD),A,100,null));
            role(owner,false);assertThat(snapshot(owner,A)).isEqualTo(before);
            // Same class visible while one eligible linked sibling remains.
            // Revoking that distinct link no longer authorizes this exam;
            // exact released history for the other child remains separate.
            execute(owner,"update guardian_relationship set revoked_at=clock_timestamp() where school_id=? and student_id=? and subject=?",A,SIBLING,GUARDIAN);
            role(owner,true);
            assertThat(service.mine(GUARDIAN,A,1,null)).extracting(PersonalExam::id).containsExactly(EARLY);
            assertThat(marks.released(GUARDIAN,A,PAST,EXIT)).isEqualTo(historical);
            role(owner,false);
            execute(owner,"update school_membership set active=false where school_id=? and subject=?",A,actor(FUTURE));
            role(owner,true);expect(403,()->service.mine(actor(FUTURE),A,100,null));role(owner,false);
            execute(owner,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'exams',false,1)",A);
            role(owner,true);expect(403,()->service.mine(GUARDIAN,A,100,null));role(owner,false);
        });
    }

    @Test void overBoundNeverReturnsPartialProspectivePage()throws Exception{
        fixture((owner,db,service,today)->{
            seed(owner,A,today);
            execute(owner,"insert into school_membership(school_id,subject) values (?,?)",A,OVERFLOW);
            for(int n=100;n<229;n++){
                UUID student=id(n);
                execute(owner,"insert into student(school_id,id,student_number,display_name) values (?,?,?,'Synthetic learner')",A,student,"BOUND-"+n);
                execute(owner,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",A,YEAR,student,CLASS_B);
                execute(owner,"insert into guardian_relationship(school_id,student_id,subject) values (?,?,?)",A,student,OVERFLOW);
            }
            execute(owner,"grant select on "+TABLES+" to edu_app");
            role(owner,true);
            assertThat(service.mine(OVERFLOW,A,1,null)).extracting(PersonalExam::id).containsExactly(SHARED);
            flags(service,true,true);
            expect(503,()->service.mine(OVERFLOW,A,1,null));
            role(owner,false);
            assertThat(count(owner,"select count(*) from audit_event where school_id=?",A)).isZero();
        });
    }

    @Test void actualCutoverBeforeModuleWaitUsesFreshLinkAndSchoolDay()throws Exception{
        try(var setup=owner()){
            setup.setAutoCommit(false);
            var today=LocalDate.now(ZoneOffset.UTC);
            seed(setup,RACE,today);
            approved(setup,RACE,PLACEMENT_EXIT,id(31),"PLACEMENT",today.minusDays(1),today.minusDays(3),false);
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
                                var service=new ExamCalendarService(db,new SchoolService(db));flags(service,true,true);
                                return service.mine(GUARDIAN,RACE,100,null);
                            }finally{status.setRollbackOnly();}
                        });
                    }
                });
                try{
                    await(gate,"enrollment_cutover_lock");
                    assertThat(count(gate,"select case when pg_try_advisory_xact_lock(hashtextextended(?,0)) then 1 else 0 end",
                        "eduverse:school-module:"+RACE+":exams")).isEqualTo(1);
                    // Independent trusted fixture changes day and current
                    // link while the reader is genuinely blocked.
                    try(var admin=owner()){
                        execute(admin,"update guardian_relationship set revoked_at=clock_timestamp() where school_id=? and student_id=? and subject=?",RACE,SIBLING,GUARDIAN);
                        execute(admin,"update school set timezone=case when (clock_timestamp() at time zone 'Pacific/Kiritimati')::date > (clock_timestamp() at time zone 'UTC')::date then 'Pacific/Kiritimati' else 'Etc/GMT+12' end where id=?",RACE);
                    }
                }finally{gate.rollback();}
                assertThat(pending.get(15,TimeUnit.SECONDS)).extracting(PersonalExam::id).doesNotContain(SHARED);
            }
            try(var owner=owner()){assertNoSelect(owner);assertThat(count(owner,"select count(*) from audit_event where school_id=?",RACE)).isZero();}
        }finally{
            try(var owner=owner()){
                owner.setAutoCommit(false);
                for(String table:List.of("school_withdrawal_approval_evidence","school_withdrawal_intent_revision","school_withdrawal_intent",
                    "exam_session","guardian_relationship","student_account","school_membership","student_placement","student",
                    "academic_term","academic_subject","academic_class","academic_year","school_module_setting"))
                    execute(owner,"delete from "+table+" where school_id=?",RACE);
                execute(owner,"delete from school where id=?",RACE);owner.commit();
            }
        }
    }

    @FunctionalInterface interface Work{void run(Connection owner,JdbcClient db,ExamCalendarService service,LocalDate today)throws Exception;}
    private void fixture(Work work)throws Exception{
        try(var owner=owner()){
            assertNoSelect(owner);
            var ds=new SingleConnectionDataSource(owner,true);
            transaction(ds).executeWithoutResult(status->{
                try{
                    var db=JdbcClient.create(ds);var service=new ExamCalendarService(db,new SchoolService(db));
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
    private static void flags(ExamCalendarService service,boolean local,boolean cross){
        ReflectionTestUtils.setField(service,"withdrawalPersonalExamScheduleGuardEnabled",local);
        ReflectionTestUtils.setField(service,"withdrawalCrossDomainGatesApproved",cross);
    }
    private static void expect(int status,Runnable action){
        var denied=assertThrows(ResponseStatusException.class,action::run);assertThat(denied.getStatusCode().value()).isEqualTo(status);
    }
    private static String actor(UUID student){return "synthetic-personal-exam-"+student.toString().substring(34);}
    private static void role(Connection db,boolean app)throws Exception{execute(db,app?"set local role edu_app":"reset role");}
    private static void seed(Connection db,UUID school,LocalDate today)throws Exception{
        execute(db,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic personal exam cutoff','#164E63','UTC','en-IN',false)",
            school,"synthetic-personal-exam-"+school.toString().substring(34));
        for(UUID year:List.of(YEAR,LATER_YEAR)){
            LocalDate start=year.equals(YEAR)?today.minusDays(30):today.plusDays(10),end=year.equals(YEAR)?today.plusDays(9):today.plusDays(70);
            execute(db,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,?, ?,?)",school,year,"Synthetic year "+year,start,end);
            execute(db,"insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values (?,?,?,'Synthetic term',?,?)",school,year,TERM,start,end);
            execute(db,"insert into academic_subject(school_id,year_id,id,code,label) values (?,?,?,'SYNTH','Synthetic subject')",school,year,SUBJECT);
        }
        for(UUID clazz:List.of(CLASS_A,CLASS_B,CLASS_C,CLASS_D))
            execute(db,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,?,'A')",
                school,clazz.equals(CLASS_D)?LATER_YEAR:YEAR,clazz,"Synthetic class "+clazz);
        for(UUID student:List.of(EXIT,PLACEMENT_EXIT,SIBLING,FUTURE,BAD)){
            UUID clazz=student.equals(EXIT)?CLASS_A:student.equals(FUTURE)||student.equals(BAD)?CLASS_C:CLASS_B;
            execute(db,"insert into student(school_id,id,student_number,display_name) values (?,?,?,'Synthetic learner')",school,student,"SYNTH-"+student.toString().substring(34));
            execute(db,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,YEAR,student,clazz);
            execute(db,"insert into school_membership(school_id,subject) values (?,?)",school,actor(student));
            execute(db,"insert into student_account(school_id,student_id,subject) values (?,?,?)",school,student,actor(student));
        }
        execute(db,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,LATER_YEAR,EXIT,CLASS_D);
        execute(db,"insert into school_membership(school_id,subject) values (?,?)",school,GUARDIAN);
        for(UUID student:List.of(EXIT,PLACEMENT_EXIT,SIBLING,FUTURE))
            execute(db,"insert into guardian_relationship(school_id,student_id,subject) values (?,?,?)",school,student,GUARDIAN);
        exam(db,school,HIDDEN,YEAR,CLASS_A,today.plusDays(4));
        exam(db,school,SHARED,YEAR,CLASS_B,today.plusDays(3));
        exam(db,school,EARLY,YEAR,CLASS_C,today.plusDays(1));
        exam(db,school,LATE,YEAR,CLASS_C,today.plusDays(4));
        exam(db,school,FUTURE_YEAR_EXAM,LATER_YEAR,CLASS_D,today.plusDays(12));
        exam(db,school,PAST,YEAR,CLASS_A,today.minusDays(2));
    }
    private static void exam(Connection db,UUID school,UUID id,UUID year,UUID clazz,LocalDate day)throws Exception{
        execute(db,"insert into exam_session(school_id,year_id,term_id,class_id,subject_id,id,title,exam_on,starts_minute,ends_minute,state,revision) values (?,?,?,?,?,?,'Synthetic exam',?,540,600,'PUBLISHED',1)",
            school,year,TERM,clazz,SUBJECT,id,day);
    }
    private static void seedReleased(Connection db,UUID school)throws Exception{
        execute(db,"insert into exam_mark_policy(school_id,exam_id,maximum_points) values (?,?,100)",school,PAST);
        execute(db,"insert into exam_mark(school_id,exam_id,year_id,class_id,student_id,revision) values (?,?,?,?,?,1)",school,PAST,YEAR,CLASS_A,EXIT);
        execute(db,"insert into exam_mark_version(school_id,exam_id,student_id,version,mark_status,points) values (?,?,?,1,'SCORED',90)",school,PAST,EXIT);
        execute(db,"update exam_mark set current_version=1,released_version=1 where school_id=? and exam_id=? and student_id=?",school,PAST,EXIT);
        execute(db,"insert into exam_mark_delivery(school_id,exam_id,student_id,mark_version) values (?,?,?,1)",school,PAST,EXIT);
    }
    private static void approved(Connection db,UUID school,UUID student,UUID intent,String kind,LocalDate effective,LocalDate reviewed,boolean malformed)throws Exception{
        boolean placement=kind.equals("PLACEMENT");UUID key=placement?YEAR:student;
        execute(db,"insert into school_withdrawal_intent(school_id,student_id,id,scope,scope_key,year_id,class_id) values (?,?,?,?,?,?,?)",
            school,student,intent,kind,key,placement?YEAR:null,placement?CLASS_B:null);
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
        for(String table:List.of("exam_session","exam_mark","exam_mark_version","exam_mark_delivery","audit_event","student_placement","guardian_relationship"))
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
