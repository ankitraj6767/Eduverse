package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Import;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(ReportCohortCurrentAuthorityTest.SyntheticJwt.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class ReportCohortCurrentAuthorityTest {
    private static final String ACTOR="synthetic-report-cohort-author";
    private static final UUID YEAR=id(1),TERM=id(2),FIRST=id(3),SECOND=id(4),THIRD=id(5),
        A=id(6),B=id(7),C=id(8),D=id(9),TEMPLATE=id(10),ROLE=id(11),CARD=id(12);
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic injected principals only");};}
    }

    @Test void listRepagesExactCursorAfterDraftAndWideAuthorityNarrow() throws Exception {
        UUID school=fixture(true,true,true);
        // FIRST is deliberately before the cursor; SECOND is authorized only with wide/draft and THIRD has an existing draft.
        var initial=list(school,FIRST,1).andExpect(status().isOk()).andReturn().getResponse();
        assertThat(json.readTree(initial.getContentAsString()).get(0).path("classId").asText()).isEqualTo(SECOND.toString());
        var response=waitThen(school,"academic_year",()->list(school,FIRST,1),
            "delete from role_permission where school_id='%s' and role_id='%s' and permission in ('academics.manage','reports.cards.draft')".formatted(school,ROLE));
        assertThat(response.getStatus()).isEqualTo(200);
        assertThat(response.getHeader("Cache-Control")).isEqualTo("no-store");
        var rows=json.readTree(response.getContentAsString());
        assertThat(rows.size()).isOne();
        assertThat(rows.get(0).path("classId").asText()).isEqualTo(THIRD.toString());
        unchanged(school);
    }

    @Test void rosterRepagesExactCursorAndNoLateDraftUpgrade() throws Exception {
        UUID school=fixture(true,false,true);
        // Third class has B before cursor, C without a draft and D with a draft.
        var narrowed=waitThen(school,"student",()->roster(school,THIRD,B,1),
            "delete from role_permission where school_id='%s' and role_id='%s' and permission='reports.cards.draft'".formatted(school,ROLE));
        assertThat(narrowed.getStatus()).isEqualTo(200);
        assertThat(narrowed.getHeader("Cache-Control")).isEqualTo("no-store");
        assertThat(json.readTree(narrowed.getContentAsString()).get(0).path("studentId").asText()).isEqualTo(D.toString());
        var restored=waitThen(school,"student",()->roster(school,THIRD,B,1),
            "insert into role_permission values('%s','%s','reports.cards.draft')".formatted(school,ROLE));
        assertThat(restored.getStatus()).isEqualTo(200);
        assertThat(json.readTree(restored.getContentAsString()).get(0).path("studentId").asText()).isEqualTo(D.toString());
        roster(school,THIRD,B,1).andExpect(status().isOk()).andExpect(jsonPath("$[0].studentId").value(C.toString()));
        unchanged(school);
    }

    @Test void classKeyWaitCannotExpandExistingReviewOnlySelection() throws Exception {
        UUID school=fixture(false,false,true);
        try(var pool=Executors.newSingleThreadExecutor();var blocker=db()){
            blocker.setAutoCommit(false);
            long pid;
            try(var sql=blocker.createStatement()){
                sql.execute("select pg_advisory_xact_lock(hashtextextended('eduverse:class-staff:"+school+":"+YEAR+":"+THIRD+":"+ACTOR+"',0))");
                try(var row=sql.executeQuery("select pg_backend_pid()")){row.next();pid=row.getLong(1);}
                var pending=pool.submit(()->roster(school,THIRD,B,1).andReturn().getResponse());
                try{
                    long until=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
                    boolean found=false;
                    while(System.nanoTime()<until){
                        found=scalar("""
                            select count(*) from pg_stat_activity where datname=current_database() and usename='edu_app'
                                and %d=any(pg_blocking_pids(pid)) and wait_event_type='Lock'
                                and query like 'select 1 from (select pg_advisory_xact_lock_shared%%'
                            """.formatted(pid))>0;
                        if(found)break;
                        Thread.sleep(20);
                    }
                    assertThat(found).as("exact current report roster class-key wait").isTrue();
                    grant(school,"reports.cards.draft");
                }finally{blocker.rollback();}
                var response=pending.get(15,TimeUnit.SECONDS);
                assertThat(response.getStatus()).isEqualTo(200);
                assertThat(json.readTree(response.getContentAsString()).get(0).path("studentId").asText()).isEqualTo(D.toString());
            }
        }
        roster(school,THIRD,B,1).andExpect(status().isOk()).andExpect(jsonPath("$[0].studentId").value(C.toString()));
        unchanged(school);
    }

    @Test void actualListAndRosterWaitDenyLostCurrentRoleMembershipOrAssignment() throws Exception {
        UUID role=fixture(true,false,false),member=fixture(true,false,false),assigned=fixture(true,false,false),peer=fixture(true,false,false);
        var lostRole=waitThen(role,"academic_year",()->list(role,null,50),
            "delete from role_permission where school_id='%s' and role_id='%s' and permission='reports.cards.draft'".formatted(role,ROLE));
        assertThat(lostRole.getStatus()).isEqualTo(403);assertThat(lostRole.getContentAsString()).doesNotContain("Synthetic third");
        var lostMember=waitThen(member,"student",()->roster(member,THIRD,null,50),
            "update school_membership set active=false where school_id='%s' and subject='%s'".formatted(member,ACTOR));
        assertThat(lostMember.getStatus()).isEqualTo(403);
        assertThat(lostMember.getContentAsString()).doesNotContain("Synthetic student D");
        var lostAssignment=waitThen(assigned,"student",()->roster(assigned,THIRD,null,50),
            "delete from class_staff where school_id='%s' and subject='%s'".formatted(assigned,ACTOR));
        assertThat(lostAssignment.getStatus()).isEqualTo(404);
        assertThat(lostAssignment.getContentAsString()).doesNotContain("Synthetic student D");
        roster(peer,THIRD,null,50).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(3));
        roster(peer,SECOND,null,50).andExpect(status().isNotFound());
        for(UUID school:List.of(role,member,assigned,peer))unchanged(school);
    }
    private ResultActions list(UUID school,UUID after,int limit)throws Exception{
        var r=get("/api/v1/schools/"+school+"/report-card-cohorts").queryParam("limit",Integer.toString(limit))
            .with(jwt().jwt(j->j.subject(ACTOR)));
        if(after!=null)r.queryParam("after",TERM+"~"+after);
        return mvc.perform(r);
    }
    private ResultActions roster(UUID school,UUID cls,UUID after,int limit)throws Exception{
        var r=get("/api/v1/schools/"+school+"/academic-years/"+YEAR+"/terms/"+TERM+"/classes/"+cls+"/report-card-roster")
            .queryParam("limit",Integer.toString(limit)).with(jwt().jwt(j->j.subject(ACTOR)));
        if(after!=null)r.queryParam("after",after.toString());
        return mvc.perform(r);
    }
    private static org.springframework.mock.web.MockHttpServletResponse waitThen(UUID school,String relation,
            java.util.concurrent.Callable<ResultActions> request,String change)throws Exception{
        try(var pool=Executors.newSingleThreadExecutor();var blocker=db()){
            blocker.setAutoCommit(false);
            try(var sql=blocker.createStatement()){
                sql.execute("lock table "+relation+" in access exclusive mode");
                long pid;
                try(var r=sql.executeQuery("select pg_backend_pid()")){r.next();pid=r.getLong(1);}
                var pending=pool.submit(()->request.call().andReturn().getResponse());
                try{
                    long until=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
                    boolean seen=false;
                    while(System.nanoTime()<until){
                        seen=scalar("""
                            select count(*) from pg_stat_activity a join pg_locks l on l.pid=a.pid
                            where a.datname=current_database() and a.usename='edu_app' and %d=any(pg_blocking_pids(a.pid))
                              and not l.granted and l.locktype='relation' and l.relation='public.%s'::regclass
                              and l.mode='AccessShareLock'
                            """.formatted(pid,relation))>0;
                        if(seen)break;
                        Thread.sleep(20);
                    }
                    assertThat(seen).as("exact current report discovery wait on "+relation+" in "+school).isTrue();
                    execute(change);
                }finally{blocker.rollback();}
                return pending.get(15,TimeUnit.SECONDS);
            }
        }
    }
    private static UUID fixture(boolean draft,boolean manager,boolean review)throws Exception{
        UUID school=UUID.randomUUID();
        execute("""
            insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
              values('%1$s','synth-report-cohort-%1$s','Synthetic school','#164E63','UTC','en-IN',false);
            insert into academic_year(school_id,id,label,starts_on,ends_on) values('%1$s','%2$s','Synthetic year','2025-01-01','2026-12-31');
            insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values('%1$s','%2$s','%3$s','Synthetic term','2025-01-01','2025-06-30');
            insert into academic_class(school_id,year_id,id,label,section) values
              ('%1$s','%2$s','%4$s','Synthetic first','A'),('%1$s','%2$s','%5$s','Synthetic second','A'),
              ('%1$s','%2$s','%6$s','Synthetic third','A');
            insert into student(school_id,id,student_number,display_name) values
              ('%1$s','%7$s','SYN-A','Synthetic student A'),('%1$s','%8$s','SYN-B','Synthetic student B'),
              ('%1$s','%9$s','SYN-C','Synthetic student C'),('%1$s','%10$s','SYN-D','Synthetic student D');
            insert into student_placement(school_id,year_id,class_id,student_id) values
              ('%1$s','%2$s','%5$s','%7$s'),('%1$s','%2$s','%6$s','%8$s'),
              ('%1$s','%2$s','%6$s','%9$s'),('%1$s','%2$s','%6$s','%10$s');
            insert into school_membership(school_id,subject) values('%1$s','%11$s');
            insert into school_role(school_id,id,label) values('%1$s','%12$s','Synthetic report author');
            insert into membership_role values('%1$s','%11$s','%12$s');
            insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance)
              values('%1$s','%2$s','%6$s','%11$s',false);
            insert into report_card_template(school_id,id,template_key,label,version) values('%1$s','%13$s','cohort','Synthetic template',1);
            insert into report_card_template_section values('%1$s','%13$s',1,'TEACHER_REMARKS','Teacher');
            insert into school_report_card(school_id,id,year_id,term_id,class_id,student_id,revision)
              values('%1$s','%14$s','%2$s','%3$s','%6$s','%10$s',1);
            insert into school_report_card_revision(school_id,card_id,version,template_id,snapshot)
              values('%1$s','%14$s',1,'%13$s','{"studentName":"Synthetic student D","classLabel":"Synthetic third","section":"A",
                "termLabel":"Synthetic term","templateLabel":"Synthetic template","sections":[{"kind":"TEACHER_REMARKS","heading":"Teacher"}],
                "exams":[],"attendance":[],"teacherRemarks":null,"principalRemarks":null}');
            """.formatted(school,YEAR,TERM,FIRST,SECOND,THIRD,A,B,C,D,ACTOR,ROLE,TEMPLATE,CARD));
        if(draft)grant(school,"reports.cards.draft");
        if(manager)grant(school,"academics.manage");
        if(review)grant(school,"reports.cards.approve");
        return school;
    }
    private static void grant(UUID school,String permission)throws Exception{
        execute("insert into role_permission values('%s','%s','%s')".formatted(school,ROLE,permission));
    }
    private static void unchanged(UUID school)throws Exception{
        assertThat(scalar("select count(*) from school_report_card where school_id='"+school+"' and revision=1")).isOne();
        assertThat(scalar("select count(*) from school_report_card_revision where school_id='"+school+"'")).isOne();
        assertThat(scalar("select count(*) from student_placement where school_id='"+school+"'")).isEqualTo(4);
        assertThat(scalar("select count(*) from audit_event where school_id='"+school+"'")).isZero();
    }
    private static UUID id(int n){return UUID.fromString("a1780000-0000-4000-8000-%012x".formatted(n));}
    private static Connection db()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),
        System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static void execute(String sql)throws Exception{try(var c=db();var s=c.createStatement()){s.execute(sql);}}
    private static long scalar(String sql)throws Exception{try(var c=db();var s=c.createStatement();var r=s.executeQuery(sql)){r.next();return r.getLong(1);}}
}
