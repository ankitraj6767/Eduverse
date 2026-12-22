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
@Import(WithdrawalOwnHomeworkFeedGuardTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class WithdrawalOwnHomeworkFeedGuardTest{
    private static final UUID A=id(1),B=id(2),RACE=id(3),YEAR=id(4),OTHER_YEAR=id(5),CLASS=id(6),OTHER_CLASS=id(7),
        TERM=id(8),SUBJECT=id(9),HIDDEN=id(10),SAVED=id(11),PAST=id(12),OTHER_YEAR_ITEM=id(13),UNPUBLISHED=id(14),
        EXIT=id(15),SIBLING=id(16),EARLY=id(17),SCHOOL_EXIT=id(18),MALFORMED=id(19);
    private static final String GUARDIAN="synthetic-withdrawal-own-homework-guardian";
    private static final String TABLES="school_withdrawal_intent,school_withdrawal_intent_revision,school_withdrawal_approval_evidence";
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{ @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic only");};} }

    @Test void ownPendingDeadlineFeedFiltersBeforeCursorButPreservesHistory()throws Exception{
        try(var owner=owner()){
            assertNoSelect(owner);
            var ds=new SingleConnectionDataSource(owner,true);
            transaction(ds).executeWithoutResult(status->{
                try{
                    var db=JdbcClient.create(ds);
                    LocalDate today=db.sql("select (clock_timestamp() at time zone 'UTC')::date").query(LocalDate.class).single();
                    seed(owner,A,today);seed(owner,B,today);
                    approved(owner,A,EXIT,id(30),false,today.minusDays(1),today.minusDays(3),false);
                    approved(owner,A,SCHOOL_EXIT,id(31),true,today.minusDays(1),today.minusDays(3),false);
                    approved(owner,A,EARLY,id(32),false,today.plusDays(2),today.minusDays(1),false);
                    approved(owner,A,MALFORMED,id(33),true,today.plusDays(2),today.minusDays(1),true);
                    role(owner,true);
                    var schools=new SchoolService(db);
                    var homework=new HomeworkService(db,schools,new ClassStaffService(db,schools));
                    var service=new HomeworkSubmissionService(db,schools,homework);
                    assertThat(ids(service.own(actor(EXIT),A,1,null))).containsExactly(HIDDEN);
                    var recorded=service.answer(actor(EXIT),A,SAVED);
                    assertThat(recorded.answer()).isEqualTo("Historical synthetic answer");
                    var guardian=homework.family(GUARDIAN,A,100,null);
                    flags(service,true,false);
                    expect(503,()->service.own(actor(EXIT),A,1,null));
                    assertThat(service.answer(actor(EXIT),A,SAVED)).isEqualTo(recorded);
                    flags(service,true,true);
                    expect(503,()->service.own(actor(EXIT),A,1,null));
                    role(owner,false);
                    execute(owner,"grant select on "+TABLES+" to edu_app");
                    var before=snapshot(owner,A);
                    role(owner,true);
                    // The first low UUID is an unsubmitted future-deadline
                    // instruction; it cannot use the historical placement after
                    // onset, yet it does not consume the first visible page.
                    assertThat(ids(service.own(actor(EXIT),A,1,null))).containsExactly(SAVED);
                    assertThat(ids(service.own(actor(EXIT),A,1,SAVED))).containsExactly(PAST);
                    assertThat(ids(service.own(actor(EXIT),A,1,PAST))).containsExactly(OTHER_YEAR_ITEM);
                    assertThat(service.own(actor(EXIT),A,1,OTHER_YEAR_ITEM)).isEmpty();
                    assertThat(service.answer(actor(EXIT),A,SAVED)).isEqualTo(recorded);
                    assertThat(ids(service.own(actor(SCHOOL_EXIT),A,100,null))).containsExactly(SAVED,PAST);
                    assertThat(ids(service.own(actor(SIBLING),A,1,null))).containsExactly(HIDDEN);
                    assertThat(ids(service.own(actor(EARLY),A,1,null))).containsExactly(HIDDEN);
                    assertThat(ids(service.own(actor(EXIT),B,1,null))).containsExactly(HIDDEN);
                    expect(503,()->service.own(actor(MALFORMED),A,1,null));
                    expect(403,()->service.own(GUARDIAN,A,1,null));
                    assertThat(homework.family(GUARDIAN,A,100,null)).isEqualTo(guardian);
                    role(owner,false);
                    assertThat(snapshot(owner,A)).isEqualTo(before);
                    assertThat(count(owner,"select count(*) from audit_event where school_id=?",A)).isZero();
                    // Once every current/future published assignment has a
                    // saved answer or is unpublished, history-only requires no
                    // new evidence ACL and never loses the saved receipt.
                    execute(owner,"update class_homework set published=false where school_id=? and id in (?,?)",A,HIDDEN,OTHER_YEAR_ITEM);
                    execute(owner,"revoke select on "+TABLES+" from edu_app");
                    role(owner,true);
                    assertThat(ids(service.own(actor(EXIT),A,100,null))).containsExactly(SAVED,PAST);
                    assertThat(service.answer(actor(EXIT),A,SAVED)).isEqualTo(recorded);
                }catch(Exception e){throw new IllegalStateException(e);}
                finally{status.setRollbackOnly();}
            });
        }
        try(var owner=owner()){assertNoSelect(owner);assertThat(count(owner,"select count(*) from school where id in (?,?)",A,B)).isZero();}
    }

    @Test void boundedProspectiveScopeCannotReturnPartialPageOrBypassWithLaterCursor()throws Exception{
        try(var owner=owner()){
            assertNoSelect(owner);
            var ds=new SingleConnectionDataSource(owner,true);
            transaction(ds).executeWithoutResult(status->{
                try{
                    var db=JdbcClient.create(ds);
                    LocalDate today=db.sql("select (clock_timestamp() at time zone 'UTC')::date").query(LocalDate.class).single();
                    seed(owner,A,today);
                    // SIBLING has the initial YEAR placement. Add 128
                    // independent recorded academic scopes and one published
                    // still-unsubmitted future-deadline assignment in each.
                    // No arbitrary leading subset or later cursor is allowed.
                    for(int n=0;n<128;n++){
                        UUID year=id(1000+n),clazz=id(1300+n),term=id(1600+n),subject=id(1900+n),item=id(2200+n);
                        execute(owner,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,?,?,?)",A,year,"Synthetic bound year "+n,today.minusDays(5),today.plusDays(10));
                        execute(owner,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic bound class','A')",A,year,clazz);
                        execute(owner,"insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values (?,?,?,'Synthetic bound term',?,?)",A,year,term,today,today.plusDays(7));
                        execute(owner,"insert into academic_subject(school_id,year_id,id,code,label) values (?,?,?,'BOUND','Synthetic bound subject')",A,year,subject);
                        execute(owner,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",A,year,SIBLING,clazz);
                        execute(owner,"insert into class_homework(school_id,year_id,class_id,term_id,subject_id,id,title,instructions,due_on,published) values (?,?,?,?,?,?,'Synthetic bound homework','Synthetic instructions',?,true)",A,year,clazz,term,subject,item,today.plusDays(1));
                    }
                    assertThat(count(owner,"select count(*) from student_placement where school_id=? and student_id=?",A,SIBLING)).isEqualTo(129);
                    execute(owner,"grant select on "+TABLES+" to edu_app");
                    var before=snapshot(owner,A);
                    role(owner,true);
                    var schools=new SchoolService(db);
                    var service=new HomeworkSubmissionService(db,schools,new HomeworkService(db,schools,new ClassStaffService(db,schools)));
                    flags(service,true,true);
                    expect(503,()->service.own(actor(SIBLING),A,1,null));
                    expect(503,()->service.own(actor(SIBLING),A,1,id(999999)));
                    role(owner,false);
                    assertThat(snapshot(owner,A)).isEqualTo(before);
                }catch(Exception e){throw new IllegalStateException(e);}
                finally{status.setRollbackOnly();}
            });
        }
        try(var owner=owner()){assertNoSelect(owner);assertThat(count(owner,"select count(*) from school where id=?",A)).isZero();}
    }

    @Test void realGateThenPageRelationWaitRechecksOwnLinkAndReturnsNoRows()throws Exception{
        try(var setup=owner()){
            setup.setAutoCommit(false);seed(setup,RACE,LocalDate.now(ZoneOffset.UTC));setup.commit();
        }
        try{
            try(var gate=owner();var subjects=owner();var worker=Executors.newSingleThreadExecutor()){
                gate.setAutoCommit(false);subjects.setAutoCommit(false);
                execute(gate,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:enrollment-cutover:"+RACE);
                // academic_subject is needed for actual projection, not the
                // earlier candidate-scope/evidence query.
                execute(subjects,"lock table academic_subject in access exclusive mode");
                var pending=worker.submit(()->{
                    try(var own=owner()){
                        var ds=new SingleConnectionDataSource(own,true);
                        var denied=assertThrows(ResponseStatusException.class,()->transaction(ds).executeWithoutResult(status->{
                            try{
                                try{execute(own,"grant select on "+TABLES+" to edu_app");role(own,true);}
                                catch(Exception failure){throw new IllegalStateException(failure);}
                                var db=JdbcClient.create(ds);var schools=new SchoolService(db);
                                var service=new HomeworkSubmissionService(db,schools,new HomeworkService(db,schools,new ClassStaffService(db,schools)));
                                flags(service,true,true);service.own(actor(SIBLING),RACE,1,null);
                            }finally{status.setRollbackOnly();}
                        }));
                        return denied.getStatusCode().value();
                    }
                });
                try{
                    awaitGate(gate);gate.rollback();
                    awaitProjection(subjects);
                    execute(subjects,"update student_account set revoked_at=clock_timestamp() where school_id=? and subject=?",RACE,actor(SIBLING));
                    subjects.commit();
                }finally{gate.rollback();subjects.rollback();}
                assertThat(pending.get(15,TimeUnit.SECONDS)).isEqualTo(403);
            }
            try(var own=owner()){
                assertNoSelect(own);
                assertThat(count(own,"select count(*) from audit_event where school_id=?",RACE)).isZero();
                assertThat(count(own,"select count(*) from homework_submission where school_id=?",RACE)).isEqualTo(2);
            }
        }finally{
            try(var own=owner()){
                own.setAutoCommit(false);
                for(String table:List.of("homework_submission","class_homework","guardian_relationship","student_account","school_membership",
                    "student_placement","student","academic_subject","academic_term","academic_class","academic_year"))
                    execute(own,"delete from "+table+" where school_id=?",RACE);
                execute(own,"delete from school where id=?",RACE);own.commit();
            }
        }
    }

    private static void seed(Connection db,UUID school,LocalDate today)throws Exception{
        execute(db,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic own homework','#164E63','UTC','en-IN',false)",school,"synthetic-own-homework-"+school.toString().substring(34));
        for(UUID year:List.of(YEAR,OTHER_YEAR)){
            UUID clazz=year.equals(YEAR)?CLASS:OTHER_CLASS;
            execute(db,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,?, ?,?)",school,year,"Synthetic year "+year,today.minusDays(30),today.plusDays(30));
            execute(db,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A')",school,year,clazz);
            execute(db,"insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values (?,?,?,'Synthetic term',?,?)",school,year,TERM,today.minusDays(20),today.plusDays(20));
            execute(db,"insert into academic_subject(school_id,year_id,id,code,label) values (?,?,?,'SYNTH','Synthetic subject')",school,year,SUBJECT);
        }
        for(UUID student:List.of(EXIT,SIBLING,EARLY,SCHOOL_EXIT,MALFORMED)){
            execute(db,"insert into student(school_id,id,student_number,display_name) values (?,?,?,'Synthetic learner')",school,student,"SYNTH-"+student.toString().substring(34));
            execute(db,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,YEAR,student,CLASS);
            if(student.equals(EXIT)||student.equals(SCHOOL_EXIT))
                execute(db,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,OTHER_YEAR,student,OTHER_CLASS);
            execute(db,"insert into school_membership(school_id,subject) values (?,?)",school,actor(student));
            execute(db,"insert into student_account(school_id,student_id,subject) values (?,?,?)",school,student,actor(student));
        }
        execute(db,"insert into school_membership(school_id,subject) values (?,?)",school,GUARDIAN);
        execute(db,"insert into guardian_relationship(school_id,student_id,subject) values (?,?,?)",school,EXIT,GUARDIAN);
        for(UUID item:List.of(HIDDEN,SAVED,PAST,OTHER_YEAR_ITEM,UNPUBLISHED)){
            UUID year=item.equals(OTHER_YEAR_ITEM)?OTHER_YEAR:YEAR,clazz=year.equals(YEAR)?CLASS:OTHER_CLASS;
            execute(db,"insert into class_homework(school_id,year_id,class_id,term_id,subject_id,id,title,instructions,due_on,published) values (?,?,?,?,?,?,'Synthetic homework','Synthetic instructions',?,?)",
                school,year,clazz,TERM,SUBJECT,item,item.equals(PAST)?today.minusDays(2):today.plusDays(5),!item.equals(UNPUBLISHED));
        }
        for(UUID student:List.of(EXIT,SCHOOL_EXIT))execute(db,"insert into homework_submission(school_id,homework_id,student_id,answer) values (?,?,?,'Historical synthetic answer')",school,SAVED,student);
    }
    private static void approved(Connection db,UUID school,UUID student,UUID intent,boolean schoolwide,LocalDate effective,LocalDate reviewed,boolean malformed)throws Exception{
        String kind=schoolwide?"SCHOOL":"PLACEMENT";UUID key=schoolwide?student:YEAR;
        execute(db,"insert into school_withdrawal_intent(school_id,student_id,id,scope,scope_key,year_id,class_id) values (?,?,?,?,?,?,?)",school,student,intent,kind,key,schoolwide?null:YEAR,schoolwide?null:CLASS);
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
        for(String table:List.of("class_homework","homework_submission","student_placement","guardian_relationship","audit_event"))
            try(var p=db.prepareStatement("select coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                p.setObject(1,school);try(var rows=p.executeQuery()){rows.next();state.add(rows.getString(1));}
            }
        return List.copyOf(state);
    }
    private static void awaitGate(Connection blocker)throws Exception{
        long pid=count(blocker,"select pg_backend_pid()"),deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(blocker,"select count(*) from pg_stat_activity where ?=any(pg_blocking_pids(pid)) and query ilike '%enrollment_cutover_lock%'",pid)==0){
            if(System.nanoTime()>=deadline)throw new AssertionError("No expected shared gate wait");
            Thread.sleep(25);execute(blocker,"select pg_stat_clear_snapshot()");
        }
    }
    private static void awaitProjection(Connection blocker)throws Exception{
        long pid=count(blocker,"select pg_backend_pid()"),deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(blocker,"""
            select count(*) from pg_locks l join pg_stat_activity a on a.pid=l.pid
            where l.locktype='relation' and l.relation=to_regclass('public.academic_subject')
                and l.mode='AccessShareLock' and not l.granted
                and ?=any(pg_blocking_pids(a.pid)) and a.query ilike 'with allowed%'
            """,pid)==0){
            if(System.nanoTime()>=deadline)throw new AssertionError("No expected actual homework page relation wait");
            Thread.sleep(25);execute(blocker,"select pg_stat_clear_snapshot()");
        }
    }
    private static List<UUID> ids(List<StudentHomework> rows){return rows.stream().map(StudentHomework::id).toList();}
    private static String actor(UUID student){return "synthetic-withdrawal-own-homework-"+student.toString().substring(34);}
    private static void flags(HomeworkSubmissionService service,boolean local,boolean cross){
        ReflectionTestUtils.setField(service,"withdrawalOwnHomeworkFeedGuardEnabled",local);
        ReflectionTestUtils.setField(service,"withdrawalCrossDomainGatesApproved",cross);
    }
    private static void expect(int code,Runnable action){
        assertThat(assertThrows(ResponseStatusException.class,action::run).getStatusCode().value()).isEqualTo(code);
    }
    private static void role(Connection db,boolean app)throws Exception{execute(db,app?"set local role edu_app":"reset role");}
    private static TransactionTemplate transaction(SingleConnectionDataSource ds){
        var tx=new TransactionTemplate(new DataSourceTransactionManager(ds));
        tx.setIsolationLevel(TransactionDefinition.ISOLATION_READ_COMMITTED);return tx;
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
    private static UUID id(int n){return UUID.fromString("a127f025-8f27-4018-8000-%012d".formatted(n));}
}
