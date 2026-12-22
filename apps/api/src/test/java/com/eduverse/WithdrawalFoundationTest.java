package com.eduverse;

import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.SQLException;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Import;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;

import static org.assertj.core.api.Assertions.assertThat;
import static org.junit.jupiter.api.Assertions.assertThrows;

@SpringBootTest
@Import(WithdrawalFoundationTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class WithdrawalFoundationTest {
    private static final UUID A=id(1),B=id(2),LEARNER=id(3),SIBLING=id(4),YEAR=id(5),OTHER_YEAR=id(6),
        CLASS=id(7),OTHER_CLASS=id(8),PLACEMENT=id(9),REPLACEMENT=id(10),SCHOOL=id(11),PEER=id(12);
    private static final String[] TABLES={"school_withdrawal_intent","school_withdrawal_intent_revision",
        "school_withdrawal_approval_evidence"};
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic database fixture only");};}
    }

    @Test void inertEvidenceBindsExactScopeRevisionAndReviewerWithoutRuntimePrivileges()throws Exception{
        try(var db=connect("EDU_MIGRATION_USER","EDU_MIGRATION_PASSWORD")){
            db.setAutoCommit(false);
            try{
                for(String table:TABLES){
                    assertThat(count(db,"select count(*) from pg_class where oid=cast(? as regclass) and relrowsecurity and relforcerowsecurity",table)).isEqualTo(1);
                    for(String grant:new String[]{"SELECT","INSERT","UPDATE","DELETE","TRUNCATE"})
                        assertThat(count(db,"select count(*) where has_table_privilege('edu_app',?,?)",table,grant)).isZero();
                }
                assertThat(count(db,"select count(*) from school_module_catalog where module_key='withdrawal'")).isZero();
                assertThat(count(db,"select count(*) from permission_catalog where permission like 'withdrawal.%'")).isZero();
                seed(db,A,YEAR,CLASS);
                seed(db,B,OTHER_YEAR,OTHER_CLASS);
                execute(db,"insert into student(school_id,id,student_number,display_name) values (?,?,'SYNTH-SIBLING','Synthetic sibling')",A,SIBLING);
                long history=count(db,"select count(*) from student_placement where school_id in (?,?)",A,B);
                long audits=count(db,"select count(*) from audit_event where school_id in (?,?)",A,B);

                intent(db,A,LEARNER,PLACEMENT,"PLACEMENT",YEAR,YEAR,CLASS);
                intent(db,A,LEARNER,REPLACEMENT,"PLACEMENT",YEAR,YEAR,CLASS);
                intent(db,A,LEARNER,SCHOOL,"SCHOOL",LEARNER,null,null);
                intent(db,B,LEARNER,PEER,"SCHOOL",LEARNER,null,null);
                reject(db,"23503",()->intent(db,A,SIBLING,id(13),"PLACEMENT",YEAR,YEAR,CLASS));
                reject(db,"23503",()->intent(db,A,LEARNER,id(14),"PLACEMENT",OTHER_YEAR,OTHER_YEAR,OTHER_CLASS));
                reject(db,"23514",()->intent(db,A,LEARNER,id(15),"SCHOOL",LEARNER,YEAR,CLASS));
                reject(db,"23514",()->intent(db,A,LEARNER,id(16),"PLACEMENT",YEAR,YEAR,null));

                revision(db,A,PLACEMENT,1,null,"2031-03-10","2031-03-10 04:00:00+00");
                revision(db,A,PLACEMENT,2,1L,"2031-03-11","2031-03-11 04:00:00+00");
                revision(db,A,REPLACEMENT,1,null,"2031-03-10","2031-03-10 04:00:00+00");
                revision(db,A,SCHOOL,1,null,"2031-03-10","2031-03-10 04:00:00+00");
                revision(db,B,PEER,1,null,"2031-03-10","2031-03-10 04:00:00+00");
                reject(db,"23503",()->revision(db,A,PLACEMENT,4,3L,"2031-03-10","2031-03-10 04:00:00+00"));
                reject(db,"23514",()->revision(db,A,PLACEMENT,3,null,"2031-03-10","2031-03-10 04:00:00+00"));
                reject(db,"23514",()->revision(db,A,PLACEMENT,3,2L,"2031-03-08","2031-03-08 05:00:00+00"));
                reject(db,"23514",()->revision(db,A,PLACEMENT,3,2L,"2031-03-10","2031-03-08 05:00:00+00"));
                reject(db,"23503",()->approval(db,A,PLACEMENT,id(20),"PLACEMENT",YEAR,9,"author","reviewer","2031-03-08 18:00:00+00"));
                reject(db,"23503",()->approval(db,A,PLACEMENT,id(21),"SCHOOL",LEARNER,2,"author","reviewer","2031-03-08 18:00:00+00"));
                reject(db,"23514",()->approval(db,A,PLACEMENT,id(22),"PLACEMENT",YEAR,2,"author","author","2031-03-08 18:00:00+00"));
                reject(db,"23503",()->approval(db,A,PLACEMENT,id(23),"PLACEMENT",YEAR,2,"other-author","reviewer","2031-03-08 18:00:00+00"));
                reject(db,"23514",()->approval(db,A,PLACEMENT,id(24),"PLACEMENT",YEAR,2,"author","reviewer","2031-03-09 18:00:00+00"));
                approval(db,A,PLACEMENT,id(25),"PLACEMENT",YEAR,2,"author","reviewer","2031-03-08 18:00:00+00");
                reject(db,"23505",()->approval(db,A,REPLACEMENT,id(26),"PLACEMENT",YEAR,1,"author","reviewer","2031-03-08 18:00:00+00"));
                approval(db,A,SCHOOL,id(27),"SCHOOL",LEARNER,1,"author","reviewer","2031-03-08 18:00:00+00");
                approval(db,B,PEER,id(28),"SCHOOL",LEARNER,1,"author","reviewer","2031-03-08 18:00:00+00");

                // The proposed date and instant are distinct from the later school timezone.
                execute(db,"update school set timezone='Asia/Kolkata' where id=?",A);
                assertThat(count(db,"select count(*) from school_withdrawal_intent_revision where school_id=? and intent_id=? and revision=2 and effective_on=date '2031-03-11' and effective_onset=timestamptz '2031-03-11 04:00:00+00'",A,PLACEMENT)).isEqualTo(1);
                assertThat(count(db,"select count(*) from student_placement where school_id in (?,?)",A,B)).isEqualTo(history);
                assertThat(count(db,"select count(*) from audit_event where school_id in (?,?)",A,B)).isEqualTo(audits);

                // Test-only privileges stay inside this uncommitted fixture transaction.
                // The canonical synthetic migration owner can SET LOCAL ROLE edu_app.
                execute(db,"grant select on "+String.join(",",TABLES)+" to edu_app");
                execute(db,"grant insert on school_withdrawal_intent to edu_app");
                execute(db,"set local role edu_app");
                scope(db,"");
                for(String table:TABLES)assertThat(count(db,"select count(*) from "+table)).isZero();
                scope(db,A.toString());
                assertThat(count(db,"select count(*) from school_withdrawal_intent")).isEqualTo(3);
                assertThat(count(db,"select count(*) from school_withdrawal_intent_revision")).isEqualTo(4);
                assertThat(count(db,"select count(*) from school_withdrawal_approval_evidence")).isEqualTo(2);
                reject(db,"42501",()->intent(db,B,LEARNER,id(29),"SCHOOL",LEARNER,null,null));
                scope(db,B.toString());
                for(String table:TABLES)assertThat(count(db,"select count(*) from "+table)).isEqualTo(1);
            } finally {db.rollback();}
        }
        try(var app=connect("EDU_DB_USER","EDU_DB_PASSWORD")){
            app.setAutoCommit(false);
            try{
                scope(app,A.toString());
                for(String table:TABLES){
                    reject(app,"42501",()->count(app,"select count(*) from "+table));
                    reject(app,"42501",()->execute(app,"delete from "+table));
                    reject(app,"42501",()->execute(app,"update "+table+" set school_id=school_id"));
                }
                reject(app,"42501",()->intent(app,A,LEARNER,id(30),"SCHOOL",LEARNER,null,null));
            }finally{app.rollback();}
        }
    }

    private static void seed(Connection db,UUID school,UUID year,UUID clazz)throws Exception{
        execute(db,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic withdrawal school','#164E63','America/New_York','en-US',false)",school,"synthetic-withdrawal-"+school.toString().substring(34));
        execute(db,"insert into student(school_id,id,student_number,display_name) values (?,?,'SYNTH-LEARNER','Synthetic learner')",school,LEARNER);
        execute(db,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic 2031',date '2031-01-01',date '2031-12-31')",school,year);
        execute(db,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','SYNTH')",school,year,clazz);
        execute(db,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,year,LEARNER,clazz);
    }
    private static void intent(Connection db,UUID school,UUID student,UUID intent,String scope,UUID key,UUID year,UUID clazz)throws Exception{
        execute(db,"insert into school_withdrawal_intent(school_id,student_id,id,scope,scope_key,year_id,class_id) values (?,?,?,?,?,?,?)",school,student,intent,scope,key,year,clazz);
    }
    private static void revision(Connection db,UUID school,UUID intent,long revision,Long prior,String date,String onset)throws Exception{
        execute(db,"""
            insert into school_withdrawal_intent_revision(school_id,student_id,intent_id,revision,prior_revision,
                author_subject,reviewed_on,reviewed_timezone,recorded_at,effective_on,effective_onset)
            values (?,?,?,?,?,'author',date '2031-03-08','America/New_York',timestamptz '2031-03-08 15:00:00+00',cast(? as date),cast(? as timestamptz))
            """,school,LEARNER,intent,revision,prior,date,onset);
    }
    private static void approval(Connection db,UUID school,UUID intent,UUID event,String scope,UUID key,long revision,String author,String reviewer,String instant)throws Exception{
        execute(db,"""
            insert into school_withdrawal_approval_evidence(school_id,student_id,intent_id,id,scope,scope_key,intent_revision,
                author_subject,reviewed_on,reviewed_timezone,intent_recorded_at,reviewer_subject,approved_at)
            values (?,?,?,?,?,?,?,?,date '2031-03-08','America/New_York',timestamptz '2031-03-08 15:00:00+00',?,cast(? as timestamptz))
            """,school,LEARNER,intent,event,scope,key,revision,author,reviewer,instant);
    }
    private static void scope(Connection db,String school)throws Exception{
        try(var p=db.prepareStatement("select set_config('eduverse.school_id',?,true)")){p.setString(1,school);p.executeQuery().close();}
    }
    @FunctionalInterface private interface SqlOperation {void run()throws Exception;}
    private static void reject(Connection db,String state,SqlOperation operation)throws Exception{
        var point=db.setSavepoint();
        try{assertThat(assertThrows(SQLException.class,operation::run).getSQLState()).isEqualTo(state);}
        finally{db.rollback(point);db.releaseSavepoint(point);}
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
    private static UUID id(int n){return UUID.fromString("a127f001-8f27-4018-8000-%012d".formatted(n));}
}
