package com.eduverse;

import java.sql.Connection;
import java.sql.DriverManager;
import java.time.Instant;
import java.time.LocalDate;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Import;
import org.springframework.dao.DataAccessException;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.jdbc.datasource.SingleConnectionDataSource;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;

import static com.eduverse.WithdrawalParticipationEvidence.Observation.*;
import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

@SpringBootTest
@Import(WithdrawalParticipationEvidenceTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class WithdrawalParticipationEvidenceTest {
    private static final UUID A=id(1),B=id(2),LEARNER=id(3),SIBLING=id(4),YEAR=id(5),FUTURE_YEAR=id(6),
        CLASS=id(7),PEER_CLASS=id(8),FUTURE_CLASS=id(9),PLACEMENT=id(10),SCHOOL=id(11),DRAFT=id(12),
        SIBLING_DRAFT=id(13),B_SCHOOL=id(14),SIBLING_OUTSIDE=id(15),MIDDAY=id(16),MIDDAY_INTENT=id(17);
    private static final String TABLES="school_withdrawal_intent,school_withdrawal_intent_revision,school_withdrawal_approval_evidence";
    private static final String TZ="America/New_York";

    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic database observation only");};}
    }

    @Test void exactApprovedDateAndFixedInstantStayIndependentOfOtherScopesAndDrafts()throws Exception{
        try(var owner=connect("EDU_MIGRATION_USER","EDU_MIGRATION_PASSWORD")){
            owner.setAutoCommit(false);
            try{
                assertNoRuntimeSelect(owner);
                seed(owner,A,true);
                // Reuse the same learner, year and class IDs in another tenant.
                seed(owner,B,false);
                long placements=count(owner,"select count(*) from student_placement where school_id in (?,?)",A,B);
                long audits=count(owner,"select count(*) from audit_event where school_id in (?,?)",A,B);

                // New York reviews take place before the March daylight-saving
                // shift. A March 10 midnight cutoff is 04:00 UTC, not 05:00.
                intent(owner,A,LEARNER,PLACEMENT,"PLACEMENT",YEAR,YEAR,CLASS);
                revision(owner,A,LEARNER,PLACEMENT,1,null,"2031-03-10","2031-03-10 04:00:00+00");
                approve(owner,A,LEARNER,PLACEMENT,id(20),"PLACEMENT",YEAR,1);
                intent(owner,A,LEARNER,DRAFT,"PLACEMENT",YEAR,YEAR,CLASS);
                revision(owner,A,LEARNER,DRAFT,1,null,"2031-03-09","2031-03-09 05:00:00+00");
                intent(owner,A,LEARNER,SCHOOL,"SCHOOL",LEARNER,null,null);
                revision(owner,A,LEARNER,SCHOOL,1,null,"2031-05-01","2031-05-01 04:00:00+00");
                approve(owner,A,LEARNER,SCHOOL,id(21),"SCHOOL",LEARNER,1);
                intent(owner,A,SIBLING,SIBLING_DRAFT,"SCHOOL",SIBLING,null,null);
                revision(owner,A,SIBLING,SIBLING_DRAFT,1,null,"2031-03-09","2031-03-09 05:00:00+00");
                intent(owner,B,LEARNER,B_SCHOOL,"SCHOOL",LEARNER,null,null);
                revision(owner,B,LEARNER,B_SCHOOL,1,null,"2031-07-01","2031-07-01 04:00:00+00");
                approve(owner,B,LEARNER,B_SCHOOL,id(22),"SCHOOL",LEARNER,1);
                // V127 allows an onset later on the reviewed local day, but
                // policy requires the first possible instant of that day.
                intent(owner,A,MIDDAY,MIDDAY_INTENT,"PLACEMENT",YEAR,YEAR,CLASS);
                revision(owner,A,MIDDAY,MIDDAY_INTENT,1,null,"2031-03-10","2031-03-10 16:00:00+00");
                approve(owner,A,MIDDAY,MIDDAY_INTENT,id(24),"PLACEMENT",YEAR,1);

                // Privileges and all evidence stay inside the same uncommitted
                // synthetic fixture transaction; the actual restricted role
                // exercises the production helper on this connection.
                execute(owner,"grant select on "+TABLES+" to edu_app");
                execute(owner,"set local role edu_app");
                var db=JdbcClient.create(new SingleConnectionDataSource(owner,true));
                assertThat(db.sql("select current_user").query(String.class).single()).isEqualTo("edu_app");
                var source=scope(A,LEARNER,YEAR,CLASS);
                var future=scope(A,LEARNER,FUTURE_YEAR,FUTURE_CLASS);
                var sibling=scope(A,SIBLING,YEAR,CLASS);
                var peer=scope(B,LEARNER,YEAR,CLASS);
                tenant(owner,"");
                assertThat(day(db,source,"2031-03-10")).isEqualTo(SCOPE_ABSENT);
                tenant(owner,A.toString());
                assertThat(day(db,peer,"2031-07-01")).isEqualTo(SCOPE_ABSENT);
                assertThat(day(db,scope(A,LEARNER,YEAR,PEER_CLASS),"2031-03-10")).isEqualTo(SCOPE_ABSENT);
                assertThat(day(db,scope(A,LEARNER,FUTURE_YEAR,CLASS),"2031-03-10")).isEqualTo(SCOPE_ABSENT);
                assertThat(day(db,scope(A,id(99),YEAR,CLASS),"2031-03-10")).isEqualTo(SCOPE_ABSENT);
                assertThat(day(db,source,"2031-03-09")).isEqualTo(BEFORE_RECORDED_CUTOFF);
                assertThat(day(db,source,"2031-03-10")).isEqualTo(EXCLUDED_BY_CUTOFF);
                assertThat(instant(db,source,"2031-03-10T03:59:59.999999Z")).isEqualTo(BEFORE_RECORDED_CUTOFF);
                assertThat(instant(db,source,"2031-03-10T04:00:00Z")).isEqualTo(EXCLUDED_BY_CUTOFF);
                assertThat(day(db,future,"2031-03-10")).isEqualTo(BEFORE_RECORDED_CUTOFF);
                assertThat(day(db,future,"2031-05-01")).isEqualTo(EXCLUDED_BY_CUTOFF);
                assertThat(instant(db,future,"2031-05-01T03:59:59.999999Z")).isEqualTo(BEFORE_RECORDED_CUTOFF);
                assertThat(instant(db,future,"2031-05-01T04:00:00Z")).isEqualTo(EXCLUDED_BY_CUTOFF);
                assertThat(day(db,sibling,"2031-07-02")).isEqualTo(NO_RECORDED_CUTOFF);
                var midday=scope(A,MIDDAY,YEAR,CLASS);
                assertThat(day(db,midday,"2031-03-09")).isEqualTo(UNVERIFIED_RECORDED_EVIDENCE);
                assertThat(day(db,midday,"2031-03-10")).isEqualTo(UNVERIFIED_RECORDED_EVIDENCE);
                assertThat(instant(db,midday,"2031-03-10T04:00:00Z")).isEqualTo(UNVERIFIED_RECORDED_EVIDENCE);
                assertThat(instant(db,midday,"2031-03-10T16:00:00Z")).isEqualTo(UNVERIFIED_RECORDED_EVIDENCE);
                tenant(owner,B.toString());
                assertThat(day(db,source,"2031-03-10")).isEqualTo(SCOPE_ABSENT);
                assertThat(day(db,peer,"2031-05-01")).isEqualTo(BEFORE_RECORDED_CUTOFF);
                assertThat(day(db,peer,"2031-07-01")).isEqualTo(EXCLUDED_BY_CUTOFF);

                // The stored onset remains fixed when the school's current
                // timezone changes. No policy is inferred from that new zone.
                execute(owner,"reset role");
                execute(owner,"update school set timezone='Asia/Kolkata' where id=?",A);
                execute(owner,"set local role edu_app");
                tenant(owner,A.toString());
                assertThat(day(db,source,"2031-03-09")).isEqualTo(BEFORE_RECORDED_CUTOFF);
                assertThat(day(db,source,"2031-03-10")).isEqualTo(EXCLUDED_BY_CUTOFF);
                assertThat(instant(db,source,"2031-03-09T18:30:00Z")).isEqualTo(BEFORE_RECORDED_CUTOFF);
                assertThat(instant(db,source,"2031-03-10T04:00:00Z")).isEqualTo(EXCLUDED_BY_CUTOFF);

                // V127 intentionally cannot enforce current-version approval
                // or configured-year boundaries until a future writer exists.
                // Never treat those malformed approved facts as no cutoff.
                execute(owner,"reset role");
                revision(owner,A,LEARNER,PLACEMENT,2,1L,"2031-03-11","2031-03-11 04:00:00+00");
                intent(owner,A,SIBLING,SIBLING_OUTSIDE,"PLACEMENT",YEAR,YEAR,CLASS);
                revision(owner,A,SIBLING,SIBLING_OUTSIDE,1,null,"2032-01-01","2032-01-01 05:00:00+00");
                approve(owner,A,SIBLING,SIBLING_OUTSIDE,id(23),"PLACEMENT",YEAR,1);
                execute(owner,"set local role edu_app");
                tenant(owner,A.toString());
                assertThat(day(db,source,"2031-03-08")).isEqualTo(UNVERIFIED_RECORDED_EVIDENCE);
                assertThat(day(db,source,"2031-06-01")).isEqualTo(UNVERIFIED_RECORDED_EVIDENCE);
                assertThat(day(db,sibling,"2032-01-01")).isEqualTo(UNVERIFIED_RECORDED_EVIDENCE);
                assertThat(instant(db,sibling,"2032-01-01T05:00:00Z")).isEqualTo(UNVERIFIED_RECORDED_EVIDENCE);
                assertThat(day(db,future,"2031-05-01")).isEqualTo(EXCLUDED_BY_CUTOFF);
                execute(owner,"reset role");
                assertThat(count(owner,"select count(*) from student_placement where school_id in (?,?)",A,B)).isEqualTo(placements);
                assertThat(count(owner,"select count(*) from audit_event where school_id in (?,?)",A,B)).isEqualTo(audits);
                assertThat(count(owner,"select count(*) from school_withdrawal_approval_evidence where school_id in (?,?)",A,B)).isEqualTo(5);
            } finally {owner.rollback();}
        }
        // No privilege escapes the fixture; the inactive helper cannot even
        // produce a no-cutoff observation under the normal restricted role.
        try(var owner=connect("EDU_MIGRATION_USER","EDU_MIGRATION_PASSWORD")){
            assertNoRuntimeSelect(owner);
            assertThat(count(owner,"select count(*) from school where id in (?,?)",A,B)).isZero();
        }
        try(var app=connect("EDU_DB_USER","EDU_DB_PASSWORD")){
            app.setAutoCommit(false);
            try{
                tenant(app,A.toString());
                var db=JdbcClient.create(new SingleConnectionDataSource(app,true));
                assertThatThrownBy(()->day(db,scope(A,LEARNER,YEAR,CLASS),"2031-03-10")).isInstanceOf(DataAccessException.class);
            }finally{app.rollback();}
        }
    }

    private static WithdrawalParticipationEvidence.Scope scope(UUID school,UUID student,UUID year,UUID clazz){
        return new WithdrawalParticipationEvidence.Scope(school,student,year,clazz);
    }
    private static WithdrawalParticipationEvidence.Observation day(JdbcClient db,WithdrawalParticipationEvidence.Scope scope,String value){
        return WithdrawalParticipationEvidence.onSchoolDate(db,scope,LocalDate.parse(value));
    }
    private static WithdrawalParticipationEvidence.Observation instant(JdbcClient db,WithdrawalParticipationEvidence.Scope scope,String value){
        return WithdrawalParticipationEvidence.atInstant(db,scope,Instant.parse(value));
    }

    private static void seed(Connection db,UUID school,boolean extra)throws Exception{
        execute(db,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic evidence school','#164E63',?,'en-US',false)",
            school,"synthetic-cutoff-"+school.toString().substring(34),TZ);
        execute(db,"insert into student(school_id,id,student_number,display_name) values (?,?,'SYNTH-LEARNER','Synthetic learner')",school,LEARNER);
        execute(db,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic 2031',date '2031-01-01',date '2031-12-31')",school,YEAR);
        execute(db,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A'),(?,?,?,'Synthetic class','B')",
            school,YEAR,CLASS,school,YEAR,PEER_CLASS);
        execute(db,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,YEAR,LEARNER,CLASS);
        if(extra){
            execute(db,"insert into student(school_id,id,student_number,display_name) values (?,?,'SYNTH-SIBLING','Synthetic sibling')",school,SIBLING);
            execute(db,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,YEAR,SIBLING,CLASS);
            execute(db,"insert into student(school_id,id,student_number,display_name) values (?,?,'SYNTH-MIDDAY','Synthetic midday learner')",school,MIDDAY);
            execute(db,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,YEAR,MIDDAY,CLASS);
            execute(db,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic 2032',date '2032-01-01',date '2032-12-31')",school,FUTURE_YEAR);
            execute(db,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic future class','A')",school,FUTURE_YEAR,FUTURE_CLASS);
            execute(db,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,FUTURE_YEAR,LEARNER,FUTURE_CLASS);
        }
    }
    private static void intent(Connection db,UUID school,UUID student,UUID intent,String scope,UUID key,UUID year,UUID clazz)throws Exception{
        execute(db,"insert into school_withdrawal_intent(school_id,student_id,id,scope,scope_key,year_id,class_id) values (?,?,?,?,?,?,?)",
            school,student,intent,scope,key,year,clazz);
    }
    private static void revision(Connection db,UUID school,UUID student,UUID intent,long revision,Long prior,String date,String onset)throws Exception{
        execute(db,"""
            insert into school_withdrawal_intent_revision(school_id,student_id,intent_id,revision,prior_revision,
                author_subject,reviewed_on,reviewed_timezone,recorded_at,effective_on,effective_onset)
            values (?,?,?,?,?,'synthetic-author',date '2031-03-08','America/New_York',timestamptz '2031-03-08 15:00:00+00',cast(? as date),cast(? as timestamptz))
            """,school,student,intent,revision,prior,date,onset);
    }
    private static void approve(Connection db,UUID school,UUID student,UUID intent,UUID event,String scope,UUID key,long revision)throws Exception{
        execute(db,"""
            insert into school_withdrawal_approval_evidence(school_id,student_id,intent_id,id,scope,scope_key,intent_revision,
                author_subject,reviewed_on,reviewed_timezone,intent_recorded_at,reviewer_subject,approved_at)
            values (?,?,?,?,?,?,?,'synthetic-author',date '2031-03-08','America/New_York',
                timestamptz '2031-03-08 15:00:00+00','synthetic-reviewer',timestamptz '2031-03-08 18:00:00+00')
            """,school,student,intent,event,scope,key,revision);
    }
    private static void assertNoRuntimeSelect(Connection db)throws Exception{
        for(String table:TABLES.split(","))
            assertThat(count(db,"select count(*) where has_table_privilege('edu_app',?,'SELECT')",table)).isZero();
    }
    private static void tenant(Connection db,String school)throws Exception{
        execute(db,"select set_config('eduverse.school_id',?,true)",school);
    }
    private static Connection connect(String username,String password)throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv(username),System.getenv(password));
    }
    private static long count(Connection db,String sql,Object...args)throws Exception{
        try(var p=db.prepareStatement(sql)){
            for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);
            try(var rows=p.executeQuery()){rows.next();return rows.getLong(1);}
        }
    }
    private static void execute(Connection db,String sql,Object...args)throws Exception{
        try(var p=db.prepareStatement(sql)){
            for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);
            p.execute();
        }
    }
    private static UUID id(int n){return UUID.fromString("a127f002-8f27-4018-8000-%012d".formatted(n));}
}
