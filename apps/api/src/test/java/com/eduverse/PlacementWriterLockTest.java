package com.eduverse;

import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.SQLException;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.TestInstance;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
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
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(PlacementWriterLockTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class PlacementWriterLockTest {
    private static final UUID MAIN=id(1),OTHER=id(2),RACE=id(3),GRANT=id(4),SOURCE_WAIT=id(5),ROLLBACK=id(6),YEARS=id(7),
        CATALOGUE=id(18),DIRECT_FK=id(19),PROMOTE_FK=id(20),PROMOTE_SOURCE_FK=id(21);
    private static final UUID S1=id(8),S2=id(9),NEXT=id(10),C1=id(11),C2=id(12),A=id(13),B=id(14),LEARNER=id(15),SIBLING=id(16),ROLE=id(17);
    private static final String WRITER="synthetic-placement-writer", DENIED="synthetic-placement-read-only";
    @Autowired MockMvc mvc;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Only injected fixture principals");};}
    }

    @BeforeAll
    void seed()throws Exception{
        for(var school:List.of(MAIN,OTHER,RACE,GRANT,SOURCE_WAIT,ROLLBACK,YEARS,CATALOGUE,DIRECT_FK,PROMOTE_FK,PROMOTE_SOURCE_FK)) {
            execute("""
                insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                   values('%1$s','placement-key-%2$s','Synthetic placement school','#164E63','UTC','en-IN',false);
                insert into academic_year(school_id,id,label,starts_on,ends_on) values
                   ('%1$s','%3$s','Source A','2024-01-01','2024-12-31'),
                   ('%1$s','%4$s','Source B','2024-02-01','2024-12-31'),
                   ('%1$s','%5$s','Next','2025-01-02','2025-12-31');
                insert into academic_class(school_id,year_id,id,label,section) values
                   ('%1$s','%3$s','%6$s','Source A','A'), ('%1$s','%4$s','%7$s','Source B','A'),
                   ('%1$s','%5$s','%8$s','Next A','A'), ('%1$s','%5$s','%9$s','Next B','B');
                insert into student(school_id,id,student_number,display_name) values
                   ('%1$s','%10$s','SYN-LEARNER','Synthetic learner'),('%1$s','%11$s','SYN-SIBLING','Synthetic sibling');
                insert into student_placement(school_id,year_id,student_id,class_id) values
                   ('%1$s','%3$s','%10$s','%6$s'),('%1$s','%4$s','%10$s','%7$s');
                insert into school_membership(school_id,subject) values ('%1$s','%12$s'),('%1$s','%13$s');
                insert into school_role(school_id,id,label) values('%1$s','%14$s','Synthetic writer');
                insert into membership_role values('%1$s','%12$s','%14$s');
                insert into role_permission values('%1$s','%14$s','academics.manage'),('%1$s','%14$s','students.read');
                """.formatted(school,school.toString().substring(34),S1,S2,NEXT,C1,C2,A,B,LEARNER,SIBLING,WRITER,DENIED,ROLE));
        }
    }

    @Test
    void exactCommonKeyWaitsForBothSameClassWritersButNotSiblingTenantOrDenied()throws Exception{
        try(var pool=Executors.newFixedThreadPool(3);var blocker=db()){
            blocker.setAutoCommit(false);
            lock(blocker,common(MAIN,LEARNER));
            var direct=pool.submit(()->statusOf(place(MAIN,LEARNER,A,WRITER)));
            var promotion=pool.submit(()->statusOf(promote(MAIN,S1,LEARNER,A,WRITER)));
            try{
                awaitWait("placement_writer_lock",2);
                assertThat(pool.submit(()->statusOf(place(MAIN,LEARNER,A,DENIED))).get(5,TimeUnit.SECONDS)).isEqualTo(403);
                assertThat(pool.submit(()->statusOf(place(MAIN,SIBLING,A,WRITER))).get(5,TimeUnit.SECONDS)).isEqualTo(200);
                assertThat(pool.submit(()->statusOf(place(OTHER,LEARNER,A,WRITER))).get(5,TimeUnit.SECONDS)).isEqualTo(200);
            }finally{blocker.rollback();}
            assertThat(List.of(direct.get(10,TimeUnit.SECONDS),promotion.get(10,TimeUnit.SECONDS))).containsExactly(200,200);
        }
        assertThat(placements(MAIN,LEARNER)).isOne();
        assertThat(audits(MAIN,LEARNER,"academic.student.placed")).isOne();
        assertThat(audits(MAIN,LEARNER,"academic.student.promoted")).isOne();
        place(MAIN,LEARNER,A,WRITER).andExpect(status().isOk());
        promote(MAIN,S1,LEARNER,A,WRITER).andExpect(status().isOk());
        assertThat(audits(MAIN,LEARNER,"academic.student.placed")).isOne();
        assertThat(audits(MAIN,LEARNER,"academic.student.promoted")).isOne();
    }

    @Test
    void competingTargetClassesHaveOnePlacementAndNoPartialPromotion()throws Exception{
        try(var pool=Executors.newFixedThreadPool(2)){
            var go=new CountDownLatch(1);
            var direct=pool.submit(()->{await(go);return statusOf(place(RACE,LEARNER,A,WRITER));});
            var promotion=pool.submit(()->{await(go);return statusOf(promote(RACE,S1,LEARNER,B,WRITER));});
            go.countDown();
            int placementResult=direct.get(10,TimeUnit.SECONDS), promotionResult=promotion.get(10,TimeUnit.SECONDS);
            assertThat(List.of(placementResult,promotionResult)).containsExactlyInAnyOrder(200,409);
            assertThat(placements(RACE,LEARNER)).isOne();
            assertThat(scalar("""
                select count(*) from student_placement where school_id='%s' and student_id='%s' and year_id='%s' and class_id='%s'
                """.formatted(RACE,LEARNER,NEXT,placementResult==200?A:B))).isOne();
            assertThat(promotions(RACE)).isEqualTo(promotionResult==200?1:0);
            assertThat(audits(RACE,LEARNER,"academic.student.placed")).isOne();
            assertThat(audits(RACE,LEARNER,"academic.student.promoted")).isEqualTo(promotionResult==200?1:0);
        }
    }

    @Test
    void differentSourceYearsShareCommonKeyWithNoNewEligibilityRule()throws Exception{
        try(var pool=Executors.newFixedThreadPool(2);var blocker=db()){
            blocker.setAutoCommit(false);
            lock(blocker,common(YEARS,LEARNER));
            var one=pool.submit(()->statusOf(promote(YEARS,S1,LEARNER,A,WRITER)));
            var two=pool.submit(()->statusOf(promote(YEARS,S2,LEARNER,A,WRITER)));
            try{awaitWait("placement_writer_lock",2);}finally{blocker.rollback();}
            assertThat(List.of(one.get(10,TimeUnit.SECONDS),two.get(10,TimeUnit.SECONDS))).containsExactly(200,200);
        }
        assertThat(placements(YEARS,LEARNER)).isOne();
        assertThat(promotions(YEARS)).isEqualTo(2);
        assertThat(audits(YEARS,LEARNER,"academic.student.placed")).isOne();
        assertThat(audits(YEARS,LEARNER,"academic.student.promoted")).isEqualTo(2);
        // Reviewed V24 exact replay stays before the changing view of next-year eligibility.
        execute("""
            insert into academic_year(school_id,id,label,starts_on,ends_on)
            values('%s','%s','Earlier next candidate','2025-01-01','2025-12-31')
            """.formatted(YEARS,id(98)));
        promote(YEARS,S1,LEARNER,A,WRITER).andExpect(status().isOk());
        promote(YEARS,S2,LEARNER,A,WRITER).andExpect(status().isOk());
        assertThat(audits(YEARS,LEARNER,"academic.student.promoted")).isEqualTo(2);
    }

    @Test
    void currentGrantsAreReprovedAfterCommonAndExistingSourceWait()throws Exception{
        try(var pool=Executors.newFixedThreadPool(2);var blocker=db()){
            blocker.setAutoCommit(false);
            lock(blocker,common(GRANT,LEARNER));
            var place=pool.submit(()->statusOf(place(GRANT,LEARNER,A,WRITER)));
            var promote=pool.submit(()->statusOf(promote(GRANT,S1,LEARNER,A,WRITER)));
            try{
                awaitWait("placement_writer_lock",2);
                revoke(GRANT);
            }finally{blocker.rollback();}
            assertThat(List.of(place.get(10,TimeUnit.SECONDS),promote.get(10,TimeUnit.SECONDS))).containsExactly(403,403);
        }
        assertNoPlacementMutation(GRANT);
        try(var pool=Executors.newSingleThreadExecutor();var blocker=db()){
            blocker.setAutoCommit(false);
            lock(blocker,"eduverse:promotion:"+SOURCE_WAIT+":"+S1+":"+LEARNER);
            var promote=pool.submit(()->statusOf(promote(SOURCE_WAIT,S1,LEARNER,A,WRITER)));
            try{
                awaitWait("as promotion_lock",1);
                revoke(SOURCE_WAIT);
            }finally{blocker.rollback();}
            assertThat(promote.get(10,TimeUnit.SECONDS)).isEqualTo(403);
        }
        assertNoPlacementMutation(SOURCE_WAIT);
    }


    @Test
    void catalogueWaitUsesFreshNextYearBeforeAnyPlacementOrPromotion()throws Exception{
        try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            lock(blocker,"eduverse:academic-catalogue:"+CATALOGUE);
            var pending=pool.submit(()->statusOf(promote(CATALOGUE,S1,LEARNER,A,WRITER)));
            try{
                awaitBlockedBy(blocker,"academic_catalogue_lock");
                try(var sql=blocker.createStatement()){
                    sql.execute("""
                        insert into academic_year(school_id,id,label,starts_on,ends_on)
                        values('%s','%s','Earlier next candidate','2025-01-01','2025-12-31')
                        """.formatted(CATALOGUE,id(99)));
                }
                blocker.commit();
                assertThat(pending.get(10,TimeUnit.SECONDS)).isEqualTo(422);
            }finally{blocker.rollback();}
        }
        assertNoPlacementMutation(CATALOGUE);
    }

    @Test
    void lateTargetClassFkWaitReprovesJointGrantForDirectAndPromotion()throws Exception{
        for(var school:List.of(DIRECT_FK,PROMOTE_FK)){
            try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);
                try(var sql=blocker.prepareStatement("select id from academic_class where school_id=? and year_id=? and id=? for update")){
                    sql.setObject(1,school);sql.setObject(2,NEXT);sql.setObject(3,A);
                    try(var row=sql.executeQuery()){assertThat(row.next()).isTrue();}
                }
                var pending=pool.submit(()->statusOf(school.equals(DIRECT_FK)
                    ?place(school,LEARNER,A,WRITER):promote(school,S1,LEARNER,A,WRITER)));
                try{
                    awaitBlockedBy(blocker,"insert into student_placement");
                    // Remove the exact current actor's role while the native
                    // FK INSERT waits. This is not the earlier advisory wait.
                    revoke(school);
                }finally{blocker.rollback();}
                assertThat(pending.get(10,TimeUnit.SECONDS)).isEqualTo(403);
            }
            assertNoPlacementMutation(school);
        }
    }

    @Test
    void sourceFkWaitAfterNestedPlacementReprovesPromotionAndRollsBackBoth()throws Exception{
        try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            try(var sql=blocker.prepareStatement("select student_id from student_placement where school_id=? and year_id=? and student_id=? for update")){
                sql.setObject(1,PROMOTE_SOURCE_FK);sql.setObject(2,S1);sql.setObject(3,LEARNER);
                try(var row=sql.executeQuery()){assertThat(row.next()).isTrue();}
            }
            var pending=pool.submit(()->statusOf(promote(PROMOTE_SOURCE_FK,S1,LEARNER,A,WRITER)));
            try{
                awaitBlockedBy(blocker,"insert into student_promotion");
                revoke(PROMOTE_SOURCE_FK);
            }finally{blocker.rollback();}
            assertThat(pending.get(10,TimeUnit.SECONDS)).isEqualTo(403);
        }
        assertNoPlacementMutation(PROMOTE_SOURCE_FK);
    }

    private static void awaitBlockedBy(Connection blocker,String marker)throws Exception{
        long pid;
        try(var stmt=blocker.createStatement();var rows=stmt.executeQuery("select pg_backend_pid()")){
            rows.next();pid=rows.getLong(1);
        }
        var deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(10);
        while(System.nanoTime()<deadline){
            if(scalar("""
               select count(*) from pg_stat_activity where usename='edu_app'
                and %s=any(pg_blocking_pids(pid)) and query ilike '%%%s%%'
               """.formatted(pid,marker))>0)return;
            Thread.sleep(20);
        }
        throw new AssertionError("Expected exact blocking transaction: "+marker);
    }

    @Test
    void nestedPlacementAndPromotionRollBackTogetherAndReleaseTransactionKey()throws Exception{
        execute("""
            create function synthetic_block_promotion_audit() returns trigger language plpgsql as $$
            begin raise exception 'synthetic rollback' using errcode='23514'; end $$;
            create trigger synthetic_block_promotion_audit before insert on audit_event for each row
              when(new.school_id='%s' and new.action='academic.student.promoted') execute function synthetic_block_promotion_audit();
            """.formatted(ROLLBACK));
        try{
            assertThatThrownBy(()->promote(ROLLBACK,S1,LEARNER,A,WRITER)).hasRootCauseInstanceOf(SQLException.class);
            assertNoPlacementMutation(ROLLBACK);
            try(var c=db();var sql=c.prepareStatement("select pg_try_advisory_xact_lock(hashtextextended(?,0))")){
                c.setAutoCommit(false);
                sql.setString(1,common(ROLLBACK,LEARNER));
                try(var r=sql.executeQuery()){assertThat(r.next()).isTrue();assertThat(r.getBoolean(1)).isTrue();}
                c.rollback();
            }
        }finally{execute("drop trigger synthetic_block_promotion_audit on audit_event; drop function synthetic_block_promotion_audit()");}
        promote(ROLLBACK,S1,LEARNER,A,WRITER).andExpect(status().isOk());
        assertThat(placements(ROLLBACK,LEARNER)).isOne();
        assertThat(promotions(ROLLBACK)).isOne();
        assertThat(audits(ROLLBACK,LEARNER,"academic.student.placed")).isOne();
    }

    private static void assertNoPlacementMutation(UUID school)throws Exception{
        assertThat(placements(school,LEARNER)).isZero();assertThat(promotions(school)).isZero();
        assertThat(audits(school,LEARNER,"academic.student.placed")).isZero();
        assertThat(audits(school,LEARNER,"academic.student.promoted")).isZero();
    }
    private ResultActions place(UUID school,UUID student,UUID cls,String actor)throws Exception{
        return request(put(path(school,NEXT,student)+"/placement"),actor,"{\"classId\":\"%s\"}".formatted(cls));
    }
    private ResultActions promote(UUID school,UUID src,UUID student,UUID cls,String actor)throws Exception{
        return request(put(path(school,src,student)+"/promotion"),actor,
            "{\"targetYearId\":\"%s\",\"targetClassId\":\"%s\"}".formatted(NEXT,cls));
    }
    private ResultActions request(MockHttpServletRequestBuilder r,String actor,String body)throws Exception{
        return mvc.perform(r.with(jwt().jwt(j->j.subject(actor))).contentType(MediaType.APPLICATION_JSON).content(body));
    }
    private static String path(UUID school,UUID year,UUID student){
        return "/api/v1/schools/"+school+"/academic-years/"+year+"/students/"+student;
    }
    private static int statusOf(ResultActions a)throws Exception{return a.andReturn().getResponse().getStatus();}
    private static UUID id(int n){return UUID.fromString("aa990000-0000-0000-0000-%012x".formatted(n));}
    private static String common(UUID school,UUID learner){return "eduverse:placement-writer:"+school+":"+learner;}
    private static void lock(Connection c,String key)throws Exception{
        try(var sql=c.prepareStatement("select pg_advisory_xact_lock(hashtextextended(?,0))")){
            sql.setString(1,key);sql.executeQuery().close();
        }
    }
    private static void await(CountDownLatch go)throws Exception{if(!go.await(6,TimeUnit.SECONDS))throw new AssertionError("fixture barrier");}
    private static void awaitWait(String marker,int count)throws Exception{
        var end=System.nanoTime()+TimeUnit.SECONDS.toNanos(8);
        while(System.nanoTime()<end){
            if(scalar("""
                select count(*) from pg_stat_activity where datname=current_database() and usename='edu_app'
                 and wait_event_type='Lock' and query ilike '%%%s%%'
                """.formatted(marker))>=count)return;
            Thread.sleep(15);
        }
        throw new AssertionError("Expected fixture database wait: "+marker);
    }
    private static void revoke(UUID school)throws Exception{
        execute("delete from membership_role where school_id='%s' and subject='%s' and role_id='%s'".formatted(school,WRITER,ROLE));
    }
    private static Connection db()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),
        System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static void execute(String sql)throws Exception{try(var c=db();var s=c.createStatement()){s.execute(sql);}}
    private static long scalar(String sql)throws Exception{try(var c=db();var s=c.createStatement();var r=s.executeQuery(sql)){r.next();return r.getLong(1);}}
    private static long placements(UUID school,UUID student)throws Exception{
        return scalar("select count(*) from student_placement where school_id='%s' and student_id='%s' and year_id='%s'"
            .formatted(school,student,NEXT));
    }
    private static long promotions(UUID school)throws Exception{
        return scalar("select count(*) from student_promotion where school_id='"+school+"'");
    }
    private static long audits(UUID school,UUID student,String action)throws Exception{
        return scalar("select count(*) from audit_event where school_id='%s' and resource_id='%s' and action='%s'".formatted(school,student,action));
    }
}
