package com.eduverse;

import java.sql.Connection;
import java.sql.DriverManager;
import java.time.Instant;
import java.util.List;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Import;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.dao.DataAccessException;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.jdbc.datasource.SingleConnectionDataSource;
import static com.eduverse.WithdrawalPlacementTargetEvidence.Observation.*;
import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

@SpringBootTest
@Import(WithdrawalPlacementTargetEvidenceTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class WithdrawalPlacementTargetEvidenceTest {
    private static final UUID A=id(1),B=id(2),LEARNER=id(3),SIBLING=id(4),BAD=id(5),SOURCE=id(6),TARGET=id(7),
        SOURCE_CLASS=id(8),SOURCE_PEER=id(9),TARGET_CLASS=id(10),PLACEMENT=id(11),SCHOOL=id(12),DRAFT=id(13),BAD_INTENT=id(14);
    private static final String TABLES="school_withdrawal_intent,school_withdrawal_intent_revision,school_withdrawal_approval_evidence";

    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic target observation only");};}
    }

    @Test void noPlacementRequiredForSchoolEvidenceAndExistingPlacementRemainsExact()throws Exception{
        try(var owner=connect("EDU_MIGRATION_USER","EDU_MIGRATION_PASSWORD")){
            owner.setAutoCommit(false);
            try{
                assertNoRuntimeSelect(owner);
                seed(owner,A);seed(owner,B);
                intent(owner,A,LEARNER,PLACEMENT,"PLACEMENT",SOURCE,SOURCE,SOURCE_CLASS);
                revision(owner,A,LEARNER,PLACEMENT,1,null,"2031-03-10","2031-03-10 04:00:00+00");
                approve(owner,A,LEARNER,PLACEMENT,id(21),"PLACEMENT",SOURCE);
                intent(owner,A,LEARNER,SCHOOL,"SCHOOL",LEARNER,null,null);
                revision(owner,A,LEARNER,SCHOOL,1,null,"2031-05-01","2031-05-01 04:00:00+00");
                approve(owner,A,LEARNER,SCHOOL,id(22),"SCHOOL",LEARNER);
                intent(owner,A,SIBLING,DRAFT,"SCHOOL",SIBLING,null,null);
                revision(owner,A,SIBLING,DRAFT,1,null,"2031-03-10","2031-03-10 04:00:00+00");
                intent(owner,A,BAD,BAD_INTENT,"SCHOOL",BAD,null,null);
                revision(owner,A,BAD,BAD_INTENT,1,null,"2031-03-10","2031-03-10 16:00:00+00");
                approve(owner,A,BAD,BAD_INTENT,id(23),"SCHOOL",BAD);
                var history=snapshot(owner);
                assertThat(count(owner,"select count(*) from student_placement where school_id in (?,?) and year_id=?",A,B,TARGET)).isZero();

                execute(owner,"grant select on "+TABLES+" to edu_app");
                execute(owner,"set local role edu_app");
                var db=JdbcClient.create(new SingleConnectionDataSource(owner,true));
                assertThat(db.sql("select current_user").query(String.class).single()).isEqualTo("edu_app");
                var target=scope(A,LEARNER,TARGET,TARGET_CLASS);
                var source=scope(A,LEARNER,SOURCE,SOURCE_CLASS);
                var peer=scope(B,LEARNER,TARGET,TARGET_CLASS);
                tenant(owner,"");
                assertThat(at(db,target,"2031-05-01T04:00:00Z")).isEqualTo(SCOPE_ABSENT);
                tenant(owner,A.toString());
                assertThat(at(db,peer,"2031-05-01T04:00:00Z")).isEqualTo(SCOPE_ABSENT);
                assertThat(at(db,scope(A,id(99),TARGET,TARGET_CLASS),"2031-05-01T04:00:00Z")).isEqualTo(SCOPE_ABSENT);
                assertThat(at(db,scope(A,LEARNER,TARGET,SOURCE_CLASS),"2031-05-01T04:00:00Z")).isEqualTo(SCOPE_ABSENT);
                assertThat(at(db,scope(A,LEARNER,SOURCE,SOURCE_PEER),"2031-05-01T04:00:00Z")).isEqualTo(INCOMPATIBLE_EXISTING_PLACEMENT);
                assertThat(at(db,source,"2031-03-10T03:59:59.999999Z")).isEqualTo(BEFORE_RECORDED_CUTOFF);
                assertThat(at(db,source,"2031-03-10T04:00:00Z")).isEqualTo(EXCLUDED_BY_CUTOFF);
                // Placement-specific March cutoff does not poison a different
                // target year with no actual placement. Only school evidence
                // applies to that learner's yet-unplaced target.
                assertThat(at(db,target,"2031-03-10T04:00:00Z")).isEqualTo(BEFORE_RECORDED_CUTOFF);
                assertThat(at(db,target,"2031-05-01T03:59:59.999999Z")).isEqualTo(BEFORE_RECORDED_CUTOFF);
                assertThat(at(db,target,"2031-05-01T04:00:00Z")).isEqualTo(EXCLUDED_BY_CUTOFF);
                assertThat(at(db,scope(A,SIBLING,TARGET,TARGET_CLASS),"2032-01-01T00:00:00Z")).isEqualTo(NO_RECORDED_CUTOFF);
                assertThat(at(db,scope(A,BAD,TARGET,TARGET_CLASS),"2031-03-10T03:59:59Z")).isEqualTo(UNVERIFIED_RECORDED_EVIDENCE);
                assertThat(at(db,scope(A,BAD,TARGET,TARGET_CLASS),"2031-03-10T16:00:00Z")).isEqualTo(UNVERIFIED_RECORDED_EVIDENCE);
                tenant(owner,B.toString());
                assertThat(at(db,target,"2031-05-01T04:00:00Z")).isEqualTo(SCOPE_ABSENT);
                assertThat(at(db,peer,"2031-05-01T04:00:00Z")).isEqualTo(NO_RECORDED_CUTOFF);

                execute(owner,"reset role");
                execute(owner,"update school set timezone='Asia/Kolkata' where id=?",A);
                execute(owner,"set local role edu_app");tenant(owner,A.toString());
                assertThat(at(db,target,"2031-04-30T18:30:00Z")).isEqualTo(BEFORE_RECORDED_CUTOFF);
                assertThat(at(db,target,"2031-05-01T04:00:00Z")).isEqualTo(EXCLUDED_BY_CUTOFF);
                execute(owner,"reset role");
                // Current revision must remain bound; a stale approval never
                // becomes a no-cutoff observation on a yet-unplaced target.
                revision(owner,A,LEARNER,SCHOOL,2,1L,"2031-05-02","2031-05-02 04:00:00+00");
                execute(owner,"set local role edu_app");tenant(owner,A.toString());
                assertThat(at(db,target,"2031-05-01T04:00:00Z")).isEqualTo(UNVERIFIED_RECORDED_EVIDENCE);
                execute(owner,"reset role");
                assertThat(snapshot(owner)).isEqualTo(history);
                assertThat(count(owner,"select count(*) from student_placement where school_id in (?,?) and year_id=?",A,B,TARGET)).isZero();
            }finally{owner.rollback();}
        }
        try(var owner=connect("EDU_MIGRATION_USER","EDU_MIGRATION_PASSWORD")){
            assertNoRuntimeSelect(owner);
            assertThat(count(owner,"select count(*) from school where id in (?,?)",A,B)).isZero();
        }
        try(var app=connect("EDU_DB_USER","EDU_DB_PASSWORD")){
            app.setAutoCommit(false);
            try{
                tenant(app,A.toString());
                var db=JdbcClient.create(new SingleConnectionDataSource(app,true));
                assertThatThrownBy(()->at(db,scope(A,LEARNER,TARGET,TARGET_CLASS),"2031-05-01T04:00:00Z"))
                    .isInstanceOf(DataAccessException.class);
            }finally{app.rollback();}
        }
    }

    private static WithdrawalParticipationEvidence.Scope scope(UUID school,UUID student,UUID year,UUID clazz){
        return new WithdrawalParticipationEvidence.Scope(school,student,year,clazz);
    }
    private static WithdrawalPlacementTargetEvidence.Observation at(JdbcClient db,WithdrawalParticipationEvidence.Scope target,String value){
        return WithdrawalPlacementTargetEvidence.atInstant(db,target,Instant.parse(value));
    }
    private static void seed(Connection db,UUID school)throws Exception{
        execute(db,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic target evidence school','#164E63','America/New_York','en-US',false)",
            school,"synthetic-target-cutoff-"+school.toString().substring(34));
        for(UUID learner:List.of(LEARNER,SIBLING,BAD))
            execute(db,"insert into student(school_id,id,student_number,display_name) values (?,?,?,'Synthetic learner')",
                school,learner,"SYNTH-"+learner.toString().substring(34));
        execute(db,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic 2031',date '2031-01-01',date '2031-12-31'),(?,?,'Synthetic 2032',date '2032-01-01',date '2032-12-31')",
            school,SOURCE,school,TARGET);
        execute(db,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Source class','A'),(?,?,?,'Source class','B'),(?,?,?,'Target class','A')",
            school,SOURCE,SOURCE_CLASS,school,SOURCE,SOURCE_PEER,school,TARGET,TARGET_CLASS);
        execute(db,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,SOURCE,LEARNER,SOURCE_CLASS);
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
    private static void approve(Connection db,UUID school,UUID student,UUID intent,UUID event,String scope,UUID key)throws Exception{
        execute(db,"""
            insert into school_withdrawal_approval_evidence(school_id,student_id,intent_id,id,scope,scope_key,intent_revision,
                author_subject,reviewed_on,reviewed_timezone,intent_recorded_at,reviewer_subject,approved_at)
            values (?,?,?,?,?,?,1,'synthetic-author',date '2031-03-08','America/New_York',
                timestamptz '2031-03-08 15:00:00+00','synthetic-reviewer',timestamptz '2031-03-08 18:00:00+00')
            """,school,student,intent,event,scope,key);
    }
    private static List<String> snapshot(Connection db)throws Exception{
        return List.of(fingerprint(db,"student_placement"),fingerprint(db,"student_promotion"),fingerprint(db,"audit_event"));
    }
    private static String fingerprint(Connection db,String table)throws Exception{
        try(var p=db.prepareStatement("select coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id in (?,?)")){
            p.setObject(1,A);p.setObject(2,B);
            try(var rows=p.executeQuery()){rows.next();return rows.getString(1);}
        }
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
    private static UUID id(int n){return UUID.fromString("a127f004-8f27-4018-8000-%012d".formatted(n));}
}
