package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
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
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(ReportAttendanceComparisonTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class ReportAttendanceComparisonTest {
    private static final UUID MAIN=id(1),AUTHORIZED=id(2),EMPTY=id(3),UNCAPTURED=id(4),SKIP=id(5),WAIT=id(6),WITHDRAW=id(7),OTHER=id(8);
    private static final UUID YEAR=id(10),TERM=id(11),CLS=id(12),STUDENT=id(13),PEER=id(14),TEMPLATE=id(15),REPORT=id(16),ATTEND=id(17);
    private static final String OP="synthetic-comparison-operator", REPORT_ONLY="synthetic-comparison-report-only", FAMILY="synthetic-comparison-family";
    private static final String MATCH="CAPTURED_ROWS_MATCH", DIFFER="CAPTURED_ROWS_DIFFER", UNAVAILABLE="UNAVAILABLE";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Only injected synthetic principals");};}
    }

    @BeforeAll
    void seedPublishedCards()throws Exception{
        for(var school:List.of(MAIN,AUTHORIZED,EMPTY,UNCAPTURED,SKIP,WAIT,WITHDRAW,OTHER)){
            execute("""
                insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                   values('%1$s','compare-evidence-%2$s','Synthetic school','#164E63','Asia/Kolkata','en-IN',false);
                insert into school_module_setting(school_id,module_key,enabled,revision) values
                   ('%1$s','attendance',true,1),('%1$s','exams',true,1);
                insert into academic_year(school_id,id,label,starts_on,ends_on)
                   values('%1$s','%3$s','Synthetic year','2025-01-01','2026-12-31');
                insert into academic_term(school_id,year_id,id,label,starts_on,ends_on)
                   values('%1$s','%3$s','%4$s','Synthetic term','2025-01-01','%5$s');
                insert into academic_class(school_id,year_id,id,label,section) values('%1$s','%3$s','%6$s','Synthetic class','A');
                insert into student(school_id,id,student_number,display_name)
                   values('%1$s','%7$s','SYN-FIRST','Synthetic learner'),('%1$s','%8$s','SYN-PEER','Synthetic peer');
                insert into student_placement(school_id,year_id,class_id,student_id)
                   values('%1$s','%3$s','%6$s','%7$s'),('%1$s','%3$s','%6$s','%8$s');
                insert into report_card_template(school_id,id,template_key,label,version)
                   values('%1$s','%9$s','source-comparison','Synthetic card',1);
                insert into report_card_template_section values('%1$s','%9$s',1,'%10$s','Synthetic report section');
                """.formatted(school,school.toString().substring(34),YEAR,TERM,school.equals(UNCAPTURED)?"2026-12-31":"2025-06-30",
                   CLS,STUDENT,PEER,TEMPLATE,school.equals(SKIP)?"TEACHER_REMARKS":"ATTENDANCE_SUMMARY"));
            if(school.equals(WAIT))execute("insert into report_card_template_section values('%s','%s',2,'EXAM_RESULTS','Exam results')"
                .formatted(school,TEMPLATE));
            execute("""
                insert into school_membership(school_id,subject) values('%1$s','%2$s'),('%1$s','%3$s'),('%1$s','%4$s');
                insert into school_role(school_id,id,label) values
                    ('%1$s','%5$s','Synthetic report authority'),('%1$s','%6$s','Synthetic attendance authority');
                insert into membership_role values('%1$s','%2$s','%5$s'),('%1$s','%2$s','%6$s'),('%1$s','%3$s','%5$s');
                insert into role_permission values('%1$s','%5$s','academics.manage'),('%1$s','%5$s','reports.cards.draft'),
                   ('%1$s','%5$s','reports.cards.approve'),('%1$s','%5$s','reports.cards.publish'),('%1$s','%6$s','attendance.read');
                insert into student_account(school_id,student_id,subject) values('%1$s','%7$s','%4$s');
                """.formatted(school,OP,REPORT_ONLY,FAMILY,REPORT,ATTEND,STUDENT));
            if(!school.equals(EMPTY)){
                attendance(school,STUDENT,"2025-02-01","PRESENT",1);
                attendance(school,STUDENT,"2025-02-02","ABSENT",1);
            }
            if(!school.equals(OTHER)){
                draft(school,0);review(school,"APPROVE",0,1);review(school,"RELEASE",1,1);
            }
        }
    }

    @Test
    void sameCountSwapMatchesOnlyOriginalRowsAndNeverChangesFamilyRelease()throws Exception {
        assertMarker(MAIN,OP,"true",MATCH);
        attendance(MAIN,PEER,"2025-02-01","LATE",1);
        attendance(MAIN,STUDENT,"2025-12-01","LATE",1);
        assertMarker(MAIN,OP,"true",MATCH);
        var original=req(get(family(MAIN)),FAMILY,null).andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        var before=audits(MAIN);
        execute("""
            update class_attendance set status=case status when 'PRESENT' then 'ABSENT' else 'PRESENT' end,revision=revision+1
              where school_id='%s' and student_id='%s' and session_date between '2025-02-01' and '2025-02-02'
            """.formatted(MAIN,STUDENT));
        assertMarker(MAIN,OP,"true",DIFFER);
        assertMarker(MAIN,OP,"true",DIFFER); // repeat is a read, no audit
        assertMarker(MAIN,OP,null,"NOT_VERSIONED");
        req(get(family(MAIN)),FAMILY,null).andExpect(status().isOk()).andExpect(content().json(original));
        assertThat(audits(MAIN)).isEqualTo(before);
        draft(MAIN,1);
        req(get(source(MAIN)).param("version","2").param("compareAttendance","true"),OP,null).andExpect(status().isNotFound());
        assertMarker(MAIN,OP,"true",DIFFER);
    }

    @Test
    void exactPermissionsAndOldClientsNeverTouchForbiddenRows()throws Exception {
        var route=source(AUTHORIZED);
        req(get(route).param("version","1").param("compareAttendance","true"),FAMILY,null).andExpect(status().isForbidden());
        req(get(source(OTHER)).param("version","1").param("compareAttendance","true"),OP,null).andExpect(status().isNotFound());
        for(var selector:List.of("TRUE","0","yes","","true,false"," true"))
            req(get(route).param("version","1").param("compareAttendance",selector),OP,null).andExpect(status().isBadRequest());
        req(get(route).param("version","1").param("compareAttendance","true","false"),OP,null).andExpect(status().isBadRequest());
        try(var pool=Executors.newSingleThreadExecutor();var blocker=db()){
            blocker.setAutoCommit(false);
            try(var sql=blocker.createStatement()){
                sql.execute("lock table class_attendance,school_report_attendance_evidence in access exclusive mode");
            }
            try{
                pool.submit(()->assertMarker(AUTHORIZED,OP,null,"NOT_VERSIONED")).get(5,TimeUnit.SECONDS);
                pool.submit(()->assertMarker(AUTHORIZED,OP,"false","NOT_VERSIONED")).get(5,TimeUnit.SECONDS);
            }finally{blocker.rollback();}
        }
        try(var pool=Executors.newSingleThreadExecutor();var blocker=db()){
            blocker.setAutoCommit(false);
            try(var sql=blocker.createStatement()){sql.execute("lock table class_attendance in access exclusive mode");}
            try{
                pool.submit(()->assertMarker(AUTHORIZED,REPORT_ONLY,"true",UNAVAILABLE)).get(5,TimeUnit.SECONDS);
                execute("update school_module_setting set enabled=false where school_id='%s' and module_key='attendance'".formatted(AUTHORIZED));
                pool.submit(()->assertMarker(AUTHORIZED,OP,"true",UNAVAILABLE)).get(5,TimeUnit.SECONDS);
            }finally{blocker.rollback();}
        }
        assertThat(audits(AUTHORIZED)).isEqualTo(3);
    }

    @Test
    void actualEmptyCaptureDetectsLateRowsAndMissingEvidenceRemainsHonest()throws Exception {
        assertMarker(UNCAPTURED,OP,"true","NOT_VERSIONED");
        assertMarker(SKIP,OP,"true","NOT_INCLUDED");
        assertMarker(EMPTY,OP,"true",MATCH);
        attendance(EMPTY,STUDENT,"2025-06-30","PRESENT",1);
        assertMarker(EMPTY,OP,"true",DIFFER);
        assertThat(audits(EMPTY)).isEqualTo(3);
    }

    @Test
    void lockOrderAndAttendanceRevocationBeforeReadAreEnforced()throws Exception {
        try(var pool=Executors.newSingleThreadExecutor();var blocker=db()){
            blocker.setAutoCommit(false);
            lockModule(blocker,WAIT,"exams");
            var pending=pool.submit(()->assertMarker(WAIT,OP,"true",UNAVAILABLE));
            try{
                awaitModuleWait();
                // While V94 waits on exams, it must already hold the attendance shared lock.
                try(var sql=blocker.prepareStatement("select pg_try_advisory_xact_lock(hashtextextended(?,0))")){
                    sql.setString(1,key(WAIT,"attendance"));
                    try(var rows=sql.executeQuery()){assertThat(rows.next()).isTrue();assertThat(rows.getBoolean(1)).isFalse();}
                }
                execute("delete from membership_role where school_id='%s' and subject='%s' and role_id='%s'".formatted(WAIT,OP,ATTEND));
            }finally{blocker.rollback();}
            pending.get(10,TimeUnit.SECONDS);
        }
        assertThat(audits(WAIT)).isEqualTo(3);
    }

    @Test
    void exactReportWithdrawnWhileAttendanceSettingsWaitReturnsNoMarker()throws Exception {
        try(var pool=Executors.newSingleThreadExecutor();var blocker=db()){
            blocker.setAutoCommit(false);
            lockModule(blocker,WITHDRAW,"attendance");
            var pending=pool.submit(()->req(get(source(WITHDRAW)).param("version","1").param("compareAttendance","true"),OP,null)
                 .andReturn().getResponse().getStatus());
            try{
                awaitModuleWait();
                review(WITHDRAW,"WITHDRAW",2,1);
            }finally{blocker.rollback();}
            assertThat(pending.get(10,TimeUnit.SECONDS)).isEqualTo(404);
        }
        assertThat(audits(WITHDRAW)).isEqualTo(4);
    }

    private static void lockModule(Connection c,UUID school,String module)throws Exception{
        try(var p=c.prepareStatement("select pg_advisory_xact_lock(hashtextextended(?,0))")){
            p.setString(1,key(school,module));p.executeQuery().close();
        }
    }
    private static String key(UUID school,String module){return "eduverse:school-module:"+school+":"+module;}
    private static void awaitModuleWait()throws Exception{
        var end=System.nanoTime()+TimeUnit.SECONDS.toNanos(7);
        while(System.nanoTime()<end){
            if(scalar("""
                select count(*) from pg_stat_activity where datname=current_database() and usename='edu_app'
                 and wait_event_type='Lock' and query ilike '%module_lock%'
                """)>0)return;
            Thread.sleep(15);
        }
        throw new AssertionError("Expected existing exact module lock wait");
    }
    private Void assertMarker(UUID school,String actor,String compare,String marker)throws Exception{
        var request=get(source(school)).param("version","1");
        if(compare!=null) request.param("compareAttendance",compare);
        var result=json.readTree(req(request,actor,null).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.version").value(1)).andExpect(jsonPath("$.attendanceSources").value(marker))
            .andReturn().getResponse().getContentAsString());
        var names=new ArrayList<String>();result.fieldNames().forEachRemaining(names::add);
        assertThat(names).containsExactlyInAnyOrder("version","examSources","attendanceSources");
        return null;
    }
    private void draft(UUID school,long expected)throws Exception{
        req(put(report(school)),OP,"{\"templateId\":\"%s\",\"expectedRevision\":%d}".formatted(TEMPLATE,expected))
            .andExpect(status().isOk());
    }
    private void review(UUID school,String action,long expected,long version)throws Exception{
        req(put(report(school)+"/review"),OP,"{\"action\":\"%s\",\"expectedReviewRevision\":%d,\"version\":%d}"
            .formatted(action,expected,version)).andExpect(status().isOk());
    }
    private ResultActions req(MockHttpServletRequestBuilder r,String actor,String body)throws Exception{
        if(body!=null)r.contentType(MediaType.APPLICATION_JSON).content(body);
        return mvc.perform(r.with(jwt().jwt(j->j.subject(actor))));
    }
    private static void attendance(UUID school,UUID student,String date,String status,int rev)throws Exception{
        execute("""
            insert into class_attendance(school_id,year_id,class_id,student_id,session_date,status,revision)
            values('%s','%s','%s','%s','%s','%s',%d)
            """.formatted(school,YEAR,CLS,student,date,status,rev));
    }
    private static String report(UUID s){return "/api/v1/schools/"+s+"/academic-years/"+YEAR+"/terms/"+TERM+"/students/"+STUDENT+"/report-card";}
    private static String source(UUID school){return report(school)+"/source-review";}
    private static String family(UUID s){return "/api/v1/schools/"+s+"/academic-years/"+YEAR+"/terms/"+TERM+"/my-report-card";}
    private static UUID id(int n){return UUID.fromString("aa940000-0000-0000-0000-%012x".formatted(n));}
    private static Connection db()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),
        System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static void execute(String sql)throws Exception{try(var c=db();var s=c.createStatement()){s.execute(sql);}}
    private static long scalar(String sql)throws Exception{try(var c=db();var s=c.createStatement();var r=s.executeQuery(sql)){r.next();return r.getLong(1);}}
    private static long audits(UUID school)throws Exception{
        return scalar("select count(*) from audit_event where school_id='%s'".formatted(school));
    }
}
