package com.eduverse;

import java.sql.Connection;
import java.sql.DriverManager;
import java.util.UUID;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.junit.jupiter.api.parallel.Isolated;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.test.web.servlet.MockMvc;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(HomeworkOwnReceiptScopeReproofTest.FixtureJwt.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@Isolated("Own receipt reproof holds a bounded relation lock in the ordinary disposable integration database")
class HomeworkOwnReceiptScopeReproofTest {
    private static final String LEARNER="synthetic-own-homework-receipt-learner", ANSWER="Private synthetic answer fixture";
    @Autowired MockMvc mvc;

    @TestConfiguration(proxyBeanMethods=false)
    static class FixtureJwt {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic injected principals only");};}
    }

    @Test
    void ownSavedAnswerDiscardsProjectionAfterLinkRevocationOrAssignmentWithdrawal()throws Exception{
        requireDisposableDb();
        var revoked=seed();
        var unpublished=seed();
        submit(revoked);
        submit(unpublished);
        exact(revoked);
        exact(unpublished);
        var beforeRevocation=receiptAndAudit(revoked);
        var beforeWithdrawal=receiptAndAudit(unpublished);

        denyWhileAnswerWaits(revoked,true,403);
        exact(unpublished);  // Same subject, another explicit school is unaffected.
        denyWhileAnswerWaits(unpublished,false,404);
        mvc.perform(get(revoked.path()).with(jwt().jwt(j->j.subject(LEARNER)))).andExpect(status().isForbidden());
        mvc.perform(get(unpublished.path()).with(jwt().jwt(j->j.subject(LEARNER)))).andExpect(status().isNotFound());
        assertThat(receiptAndAudit(revoked)).isEqualTo(beforeRevocation);
        assertThat(receiptAndAudit(unpublished)).isEqualTo(beforeWithdrawal);
    }

    private void denyWhileAnswerWaits(Fixture f,boolean revokeLink,int expectedStatus)throws Exception{
        var worker=Executors.newSingleThreadExecutor();
        try(var holder=db();var observer=db()){
            holder.setAutoCommit(false);
            int pid;
            try(var sql=holder.createStatement()){
                sql.execute("set local lock_timeout='2s'");
                sql.execute("lock table only homework_submission in access exclusive mode");
                try(var r=sql.executeQuery("select pg_backend_pid()")){
                    assertThat(r.next()).isTrue();
                    pid=r.getInt(1);
                }
            }
            var pending=worker.submit(()->mvc.perform(get(f.path()).with(jwt().jwt(j->j.subject(LEARNER))))
                .andReturn().getResponse());
            try{
                awaitAnswerSelect(observer,pid,pending);
                closeOwnScope(f,revokeLink);
                assertThat(pending.isDone()).isFalse();
            }finally{
                holder.rollback();
            }
            var denied=pending.get(10,TimeUnit.SECONDS);
            assertThat(denied.getStatus()).isEqualTo(expectedStatus);
            assertThat(denied.getContentAsString()).doesNotContain(ANSWER,"\"answer\"","\"revision\"","\"submittedAt\"");
        }finally{
            worker.shutdownNow();
        }
    }

    private static void awaitAnswerSelect(Connection observer,int pid,Future<?> pending)throws Exception{
        try(var q=observer.prepareStatement("""
            select exists(select 1 from pg_stat_activity
                where datname=current_database() and usename='edu_app' and wait_event_type='Lock' and wait_event='relation'
                  and query ilike '%select answer,revision,submitted_at from homework_submission%'
                  and ?=any(pg_blocking_pids(pid)))
            """)){
            q.setInt(1,pid);
            long started=System.nanoTime();
            while(System.nanoTime()-started<TimeUnit.SECONDS.toNanos(7)&&!pending.isDone()){
                try(var r=q.executeQuery()){
                    if(r.next()&&r.getBoolean(1))return;
                }
                Thread.onSpinWait();
            }
            throw new AssertionError("Expected the authorized exact answer SELECT to wait on the isolated fixture relation lock");
        }
    }

    private static void closeOwnScope(Fixture f,boolean revokeLink)throws Exception{
        try(var c=db()){
            c.setAutoCommit(false);
            try(var bounds=c.createStatement();var change=c.prepareStatement(revokeLink
                ?"update student_account set revoked_at=clock_timestamp() where school_id=? and student_id=? and subject=? and revoked_at is null"
                :"update class_homework set published=false,revision=revision+1 where school_id=? and id=? and published")){
                bounds.execute("set local lock_timeout='2s'");
                change.setObject(1,f.school());
                change.setObject(2,revokeLink?f.student():f.homework());
                if(revokeLink)change.setString(3,LEARNER);
                assertThat(change.executeUpdate()).isEqualTo(1);
                c.commit();
            }
        }
    }

    private void submit(Fixture f)throws Exception{
        mvc.perform(put(f.path()).with(jwt().jwt(j->j.subject(LEARNER))).contentType(MediaType.APPLICATION_JSON)
            .content("{\"answer\":\""+ANSWER+"\",\"expectedRevision\":0}"))
            .andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1));
    }

    private void exact(Fixture f)throws Exception{
        mvc.perform(get(f.path()).with(jwt().jwt(j->j.subject(LEARNER)))).andExpect(status().isOk())
            .andExpect(jsonPath("$.answer").value(ANSWER)).andExpect(jsonPath("$.revision").value(1));
    }

    private static Fixture seed()throws Exception{
        var f=new Fixture(id(),id(),id(),id(),id(),id(),id());
        try(var c=db();var s=c.createStatement()){
            s.execute("""
                insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                    values ('%1$s','hw-own-receipt-%1$s','Synthetic homework receipt','#164E63','UTC','en-IN',false);
                insert into academic_year(school_id,id,label,starts_on,ends_on)
                    values('%1$s','%2$s','Receipt year',current_date-30,current_date+30);
                insert into academic_term(school_id,year_id,id,label,starts_on,ends_on)
                    values('%1$s','%2$s','%3$s','Receipt term',current_date-20,current_date+20);
                insert into academic_class(school_id,year_id,id,label,section)
                    values('%1$s','%2$s','%4$s','Receipt class','A');
                insert into academic_subject(school_id,year_id,id,code,label)
                    values('%1$s','%2$s','%5$s','MATH','Synthetic receipt subject');
                insert into student(school_id,id,student_number,display_name)
                    values('%1$s','%6$s','HW-OWN-1','Synthetic homework learner');
                insert into student_placement(school_id,year_id,class_id,student_id)
                    values('%1$s','%2$s','%4$s','%6$s');
                insert into school_membership(school_id,subject) values('%1$s','%8$s');
                insert into student_account(school_id,student_id,subject) values('%1$s','%6$s','%8$s');
                insert into class_homework(school_id,year_id,class_id,term_id,subject_id,id,title,instructions,due_on,published,revision)
                    values('%1$s','%2$s','%4$s','%3$s','%5$s','%7$s','Synthetic task','Synthetic instructions',current_date+2,true,1);
                """.formatted(f.school(),f.year(),f.term(),f.cls(),f.subject(),f.student(),f.homework(),LEARNER));
        }
        return f;
    }

    private static String receiptAndAudit(Fixture f)throws Exception{
        try(var c=db();var q=c.prepareStatement("""
            select jsonb_build_array(answer,revision,submitted_at,
                (select count(*) from audit_event where school_id=?))::text
            from homework_submission where school_id=? and homework_id=? and student_id=?
            """)){
            q.setObject(1,f.school());q.setObject(2,f.school());q.setObject(3,f.homework());q.setObject(4,f.student());
            try(var r=q.executeQuery()){
                if(!r.next())throw new AssertionError("Expected this exact synthetic receipt");
                return r.getString(1);
            }
        }
    }

    private static void requireDisposableDb()throws Exception{
        try(var c=db();var s=c.createStatement();var r=s.executeQuery("""
            select current_database()='eduverse_test' and current_user='edu_migrate' and session_user='edu_migrate'
            """)){
            assertThat(r.next()&&r.getBoolean(1)).as("ordinary disposable PostgreSQL fixture is required").isTrue();
        }
    }

    private static UUID id(){return UUID.randomUUID();}
    private static Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private record Fixture(UUID school,UUID year,UUID term,UUID cls,UUID subject,UUID student,UUID homework){
        String path(){return "/api/v1/schools/"+school+"/my-student-homework/"+homework+"/submission";}
    }
}
