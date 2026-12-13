package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.nio.charset.StandardCharsets;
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
@Import(ReportSourceReviewTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class ReportSourceReviewTest {
    private static final UUID MAIN=id(1), WILLOW=id(2), GATES=id(3), EMPTY=id(4), ATTEND=id(5), RACE=id(6), INTEGRITY=id(7),
        STALE_CAPTURE=id(18), DUAL_SOURCE=id(19), DUAL_PEER=id(21), DUAL_SIBLING=id(22);
    private static final UUID YEAR=id(8), TERM=id(9), CLASS=id(10), STUDENT=id(11), SUBJECT=id(12), EXAM=id(13), TEMPLATE=id(14);
    private static final UUID REPORT_ROLE=id(15), EXAM_ROLE=id(16), APPROVAL_ROLE=id(17), ATTENDANCE_READER=id(20);
    private static final String OP="synthetic-source-review-operator", REPORT_ONLY="synthetic-source-report-only",
        APPROVER="synthetic-source-approver", FAMILY="synthetic-source-learner",
        DUAL_GUARDIAN="synthetic-dual-source-guardian", DUAL_WRONG_GUARDIAN="synthetic-dual-source-sibling-guardian";
    private static final String READY="CAPTURED_REFERENCES_DELIVERABLE", NEWER="NEWER_RELEASED_REFERENCE",
        WITHDRAWN="WITHDRAWN_REFERENCE", UNAVAILABLE="UNAVAILABLE";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic injected principals only");};}
    }

    @BeforeAll
    void seed()throws Exception{
        for(var school:List.of(MAIN,WILLOW,GATES,EMPTY,ATTEND,RACE,INTEGRITY,STALE_CAPTURE,DUAL_SOURCE,DUAL_PEER)){
            execute("""
                insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                values('%1$s','report-source-%2$s','Synthetic release school','#164E63','UTC','en-IN',false);
                insert into school_module_setting(school_id,module_key,enabled,revision)
                    values('%1$s','attendance',true,1),('%1$s','exams',true,1);
                insert into academic_year(school_id,id,label,starts_on,ends_on)
                    values('%1$s','%3$s','Synthetic year','2025-01-01','2025-12-31');
                insert into academic_term(school_id,year_id,id,label,starts_on,ends_on)
                    values('%1$s','%3$s','%4$s','Synthetic term','2025-01-01','2025-06-30');
                insert into academic_class(school_id,year_id,id,label,section)
                    values('%1$s','%3$s','%5$s','Synthetic class','A');
                insert into student(school_id,id,student_number,display_name)
                    values('%1$s','%6$s','SYN-TEST','Synthetic private learner');
                insert into student_placement(school_id,year_id,student_id,class_id)
                    values('%1$s','%3$s','%6$s','%5$s');
                insert into academic_subject(school_id,year_id,id,code,label)
                    values('%1$s','%3$s','%7$s','MATH','Synthetic subject');
                insert into exam_session(school_id,year_id,term_id,class_id,subject_id,id,title,exam_on,starts_minute,ends_minute,state)
                    values('%1$s','%3$s','%4$s','%5$s','%7$s','%8$s','Synthetic private exam','2025-03-02',540,600,'PUBLISHED');
                insert into exam_mark_policy(school_id,exam_id,maximum_points) values('%1$s','%8$s',100);
                insert into report_card_template(school_id,id,template_key,label,version)
                    values('%1$s','%9$s','source-review','Synthetic card',1);
                insert into report_card_template_section values('%1$s','%9$s',1,'ATTENDANCE_SUMMARY','Attendance');
                insert into class_attendance(school_id,year_id,class_id,student_id,session_date,status,revision)
                    values('%1$s','%3$s','%5$s','%6$s','2025-02-01','PRESENT',1);
                """.formatted(school,school.toString().substring(34),YEAR,TERM,CLASS,STUDENT,SUBJECT,EXAM,TEMPLATE));
            if(!school.equals(ATTEND))execute("""
                insert into report_card_template_section values('%s','%s',2,'EXAM_RESULTS','Examinations')
                """.formatted(school,TEMPLATE));
            for(String actor:List.of(OP,REPORT_ONLY,APPROVER,FAMILY))execute("""
                insert into school_membership(school_id,subject) values('%s','%s')
                """.formatted(school,actor));
            grant(school,REPORT_ROLE,"academics.manage","reports.cards.draft","reports.cards.approve","reports.cards.publish");
            grant(school,EXAM_ROLE,"exams.manage","exams.marks.enter","exams.marks.approve","exams.marks.publish");
            grant(school,APPROVAL_ROLE,"reports.cards.approve","academics.manage");
            assign(school,OP,REPORT_ROLE);assign(school,OP,EXAM_ROLE);
            assign(school,REPORT_ONLY,REPORT_ROLE);assign(school,APPROVER,APPROVAL_ROLE);
            if(school.equals(DUAL_SOURCE)){
                grant(school,ATTENDANCE_READER,"attendance.read");
                assign(school,OP,ATTENDANCE_READER);
            }
            if(school.equals(DUAL_SOURCE)||school.equals(DUAL_PEER)){
                execute("""
                    insert into school_membership(school_id,subject)
                        values('%1$s','%4$s'),('%1$s','%5$s');
                    insert into student(school_id,id,student_number,display_name)
                        values('%1$s','%3$s','SYN-OTHER','Synthetic sibling');
                    insert into guardian_relationship(school_id,student_id,subject,verified_at)
                        values('%1$s','%2$s','%4$s','2025-01-01T00:00:00Z'),
                              ('%1$s','%3$s','%5$s','2025-01-01T00:00:00Z');
                    """.formatted(school,STUDENT,DUAL_SIBLING,DUAL_GUARDIAN,DUAL_WRONG_GUARDIAN));
            }
            execute("insert into student_account(school_id,student_id,subject) values('%s','%s','%s')".formatted(school,STUDENT,FAMILY));
        }
    }

    @Test
    void newerReleasedMarkDoesNotReplaceCardAndDraftDoesNotCount()throws Exception{
        releaseMarkOne(MAIN);
        draftReport(MAIN,0);
        review(MAIN,"APPROVE",0,1);
        review(MAIN,"RELEASE",1,1);
        markers(MAIN,OP,1,READY,"NOT_VERSIONED");
        req(get(family(MAIN)),FAMILY,null).andExpect(status().isOk()).andExpect(jsonPath("$.version").value(1))
            .andExpect(jsonPath("$.exams[0].points").value(71));
        pdf(MAIN,1);
        req(put(mark(MAIN)),OP,"{\"status\":\"SCORED\",\"points\":88,\"expectedRevision\":3}")
            .andExpect(status().isOk()).andExpect(jsonPath("$.version").value(2));
        markers(MAIN,OP,1,READY,"NOT_VERSIONED");
        markState(MAIN,"APPROVE",4,2);
        markers(MAIN,OP,1,READY,"NOT_VERSIONED");
        markState(MAIN,"RELEASE",5,2);
        var priorAudit=auditCount(MAIN);
        markers(MAIN,OP,1,NEWER,"NOT_VERSIONED");
        req(get(family(MAIN)),FAMILY,null).andExpect(status().isOk()).andExpect(jsonPath("$.version").value(1))
            .andExpect(jsonPath("$.exams[0].points").value(71));
        pdf(MAIN,1);
        assertThat(auditCount(MAIN)).isEqualTo(priorAudit);
        draftReport(MAIN,1);
        req(get(source(MAIN)).param("version","2"),OP,null).andExpect(status().isNotFound());
        markers(MAIN,OP,1,NEWER,"NOT_VERSIONED");
        markState(MAIN,"WITHDRAW",6,1);
        markers(MAIN,OP,1,WITHDRAWN,"NOT_VERSIONED");
        req(get(family(MAIN)),FAMILY,null).andExpect(status().isNotFound());
        req(get(family(MAIN)+"/pdf").param("version","1"),FAMILY,null).andExpect(status().isNotFound());
        review(MAIN,"WITHDRAW",2,1);
        req(get(source(MAIN)).param("version","1"),OP,null).andExpect(status().isNotFound());
        req(get(source(MAIN)).param("version","2"),OP,null).andExpect(status().isNotFound());
    }

    @Test
    void bothSourceUpdatesLeaveTheSameExactLinkedGuardianReleaseUnchanged()throws Exception{
        var school=DUAL_SOURCE;
        releaseMarkOne(school);
        releaseFirstReport(school);
        // A second school has the same year, term, learner, guardian and version,
        // but a distinct independently visible pointer and released score.
        req(put(mark(DUAL_PEER)),OP,"{\"status\":\"SCORED\",\"points\":63,\"expectedRevision\":0}")
            .andExpect(status().isOk());
        markState(DUAL_PEER,"APPROVE",1,1);
        markState(DUAL_PEER,"RELEASE",2,1);
        releaseFirstReport(DUAL_PEER);
        long before=auditCount(school), peerBefore=auditCount(DUAL_PEER);
        var selected=linkedReleaseOne(school);
        var peer=linkedReleaseOne(DUAL_PEER);
        assertThat(peer).isNotEqualTo(selected);
        exactGuardian(DUAL_PEER,DUAL_GUARDIAN,peer)
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.version").value(1)).andExpect(jsonPath("$.exams[0].points").value(63));
        markers(school,OP,1,READY,"CAPTURED_ROWS_MATCH",true);
        var released=json.readTree(exactGuardian(school,DUAL_GUARDIAN,selected)
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.version").value(1))
            .andExpect(jsonPath("$.exams[0].points").value(71))
            .andExpect(jsonPath("$.attendance[0].status").value("PRESENT"))
            .andExpect(jsonPath("$.attendance[0].recordedDays").value(1))
            .andReturn().getResponse().getContentAsString());
        assertThat(auditCount(school)).isEqualTo(before);

        // Change one existing fictional source row without recapturing the report.
        try(var connection=db(); var update=connection.prepareStatement("""
            update class_attendance set status='ABSENT',revision=2
            where school_id=? and year_id=? and class_id=? and student_id=?
                and session_date=date '2025-02-01' and status='PRESENT' and revision=1
            """)){
            update.setObject(1,school);update.setObject(2,YEAR);
            update.setObject(3,CLASS);update.setObject(4,STUDENT);
            assertThat(update.executeUpdate()).isOne();
        }
        before=auditCount(school);
        markers(school,OP,1,READY,"CAPTURED_ROWS_DIFFER",true);
        assertThat(exactGuardianBody(school,selected)).isEqualTo(released);
        assertThat(auditCount(school)).isEqualTo(before);

        req(put(mark(school)),OP,"{\"status\":\"SCORED\",\"points\":88,\"expectedRevision\":3}")
            .andExpect(status().isOk()).andExpect(jsonPath("$.version").value(2));
        markState(school,"APPROVE",4,2);
        markState(school,"RELEASE",5,2);
        // One exact read must report both independent changes, with no resave or report release.
        before=auditCount(school);
        markers(school,OP,1,NEWER,"CAPTURED_ROWS_DIFFER",true);
        markers(school,OP,1,NEWER,"NOT_VERSIONED");
        assertThat(exactGuardianBody(school,selected)).isEqualTo(released);
        assertThat(auditCount(school)).isEqualTo(before);

        // A private new capture is not a new release, and cannot be used in this reader.
        draftReport(school,1);
        before=auditCount(school);
        req(get(source(school)).param("version","2").param("compareAttendance","true"),OP,null)
            .andExpect(status().isNotFound());
        markers(school,OP,1,NEWER,"CAPTURED_ROWS_DIFFER",true);
        assertThat(linkedReleaseOne(school)).isEqualTo(selected);
        assertThat(exactGuardianBody(school,selected)).isEqualTo(released);
        assertGuardianRefusal(exactGuardian(school,DUAL_WRONG_GUARDIAN,selected));
        assertGuardianRefusal(exactGuardian(DUAL_PEER,DUAL_GUARDIAN,selected));
        assertThat(auditCount(school)).isEqualTo(before);
        assertThat(auditCount(DUAL_PEER)).isEqualTo(peerBefore);
    }

    @Test
    void approvedReportCannotReleaseAfterItsCapturedMarkIsSuperseded()throws Exception{
        var school=STALE_CAPTURE;
        var reviewPath=report(school)+"/review";
        var listPath=school(school)+"/my-report-cards";
        var exactPath=family(school)+"/exact";
        releaseMarkOne(school);
        req(get(mark(school)),OP,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.revision").value(3))
            .andExpect(jsonPath("$.releasedVersion").value(1));

        draftReport(school,0);
        var original=req(get(report(school)).param("version","1"),OP,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.cardRevision").value(1)).andExpect(jsonPath("$.version").value(1))
            .andExpect(jsonPath("$.content.exams.length()").value(1))
            .andExpect(jsonPath("$.content.exams[0].examId").value(EXAM.toString()))
            .andExpect(jsonPath("$.content.exams[0].markVersion").value(1))
            .andExpect(jsonPath("$.content.exams[0].points").value(71))
            .andReturn().getResponse().getContentAsString();
        String card=json.readTree(original).path("id").asText();
        assertThat(UUID.fromString(card).toString()).isEqualTo(card);
        review(school,"APPROVE",0,1);

        req(put(mark(school)),OP,"{\"status\":\"SCORED\",\"points\":88,\"expectedRevision\":3}")
            .andExpect(status().isOk()).andExpect(jsonPath("$.version").value(2))
            .andExpect(jsonPath("$.revision").value(4)).andExpect(jsonPath("$.releasedVersion").value(1));
        markState(school,"APPROVE",4,2);
        markState(school,"RELEASE",5,2);
        req(get(mark(school)),OP,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.revision").value(6))
            .andExpect(jsonPath("$.releasedVersion").value(2));
        // V1 is superseded, not withdrawn: stale source selection alone must block publication.
        long beforeRefusal=auditCount(school);
        req(put(reviewPath),OP,"{\"action\":\"RELEASE\",\"expectedReviewRevision\":1,\"version\":1}")
            .andExpect(status().isConflict());
        req(get(reviewPath),OP,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.review.reviewRevision").value(1))
            .andExpect(jsonPath("$.review.approvedVersion").value(1))
            .andExpect(jsonPath("$.review.releasedVersion").doesNotExist());
        req(get(listPath),FAMILY,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        req(get(exactPath).header("X-Eduverse-Report-Cursor",card)
            .header("X-Eduverse-Report-Version","1"),FAMILY,null)
            .andExpect(status().isNotFound()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.exams").doesNotExist());
        assertThat(auditCount(school)).isEqualTo(beforeRefusal);

        draftReport(school,1);
        req(get(report(school)).param("version","2"),OP,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.id").value(card)).andExpect(jsonPath("$.cardRevision").value(2))
            .andExpect(jsonPath("$.version").value(2)).andExpect(jsonPath("$.content.exams.length()").value(1))
            .andExpect(jsonPath("$.content.exams[0].examId").value(EXAM.toString()))
            .andExpect(jsonPath("$.content.exams[0].markVersion").value(2))
            .andExpect(jsonPath("$.content.exams[0].points").value(88));
        review(school,"APPROVE",1,2);
        review(school,"RELEASE",2,2);
        req(get(listPath),FAMILY,null).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.length()").value(1))
            .andExpect(jsonPath("$[0].cursor").value(card)).andExpect(jsonPath("$[0].yearId").value(YEAR.toString()))
            .andExpect(jsonPath("$[0].termId").value(TERM.toString())).andExpect(jsonPath("$[0].version").value(2));
        req(get(exactPath).header("X-Eduverse-Report-Cursor",card)
            .header("X-Eduverse-Report-Version","2"),FAMILY,null)
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.version").value(2)).andExpect(jsonPath("$.exams.length()").value(1))
            .andExpect(jsonPath("$.exams[0].points").value(88))
            .andExpect(jsonPath("$.exams[0].examId").doesNotExist())
            .andExpect(jsonPath("$.exams[0].markVersion").doesNotExist())
            .andExpect(jsonPath("$.studentId").doesNotExist()).andExpect(jsonPath("$.cardId").doesNotExist());
        req(get(exactPath).header("X-Eduverse-Report-Cursor",card)
            .header("X-Eduverse-Report-Version","1"),FAMILY,null)
            .andExpect(status().isNotFound()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.exams").doesNotExist());
    }

    @Test
    void exactAuthorityAndSourceModuleDenialsDoNotReadAnyMarks()throws Exception{
        releaseMarkOne(GATES);releaseFirstReport(GATES);
        mvc.perform(get(source(GATES)).param("version","1")).andExpect(status().isUnauthorized());
        req(get(source(GATES)).param("version","1"),FAMILY,null).andExpect(status().isForbidden());
        req(get(source(GATES)).param("version","1"),APPROVER,null).andExpect(status().isForbidden());
        for(var v:List.of("0","1.25","9007199254740992","invalid"))
            req(get(source(GATES)).param("version",v),OP,null).andExpect(status().isBadRequest());
        req(get(source(GATES)),OP,null).andExpect(status().isBadRequest());
        req(get(source(WILLOW)).param("version","1"),OP,null).andExpect(status().isNotFound());
        req(get(source(GATES).replace(TERM.toString(),id(99).toString())).param("version","1"),OP,null)
            .andExpect(status().isNotFound());
        try(var pool=Executors.newSingleThreadExecutor();var blocker=db()){
            blocker.setAutoCommit(false);
            try(var s=blocker.createStatement()){s.execute("lock table exam_mark,exam_mark_delivery,exam_session in access exclusive mode");}
            try{
                pool.submit(()->markers(GATES,REPORT_ONLY,1,UNAVAILABLE,"NOT_VERSIONED")).get(5,TimeUnit.SECONDS);
                execute("update school_module_setting set enabled=false where school_id='"+GATES+"' and module_key='exams'");
                pool.submit(()->markers(GATES,OP,1,UNAVAILABLE,"NOT_VERSIONED")).get(5,TimeUnit.SECONDS);
            }finally{blocker.rollback();}
        }
        assertThat(auditCount(GATES)).isEqualTo(6);
    }

    @Test
    void emptyExamDoesNotClaimCoverageAndAttendanceRowsAreNeverRead()throws Exception{
        releaseFirstReport(EMPTY);
        releaseFirstReport(ATTEND);
        markers(EMPTY,OP,1,"NO_CAPTURED_REFERENCES","NOT_VERSIONED");
        releaseMarkOne(EMPTY); // newly released but not a captured exam reference
        markers(EMPTY,OP,1,"NO_CAPTURED_REFERENCES","NOT_VERSIONED");
        execute("""
            update class_attendance set status='LATE',revision=2 where school_id='%s'
            """.formatted(ATTEND));
        try(var pool=Executors.newSingleThreadExecutor();var blocker=db()){
            blocker.setAutoCommit(false);
            try(var s=blocker.createStatement()){s.execute("lock table class_attendance in access exclusive mode");}
            try{
                pool.submit(()->markers(ATTEND,OP,1,"NOT_INCLUDED","NOT_VERSIONED")).get(5,TimeUnit.SECONDS);
            }finally{blocker.rollback();}
        }
        assertThat(auditCount(ATTEND)).isEqualTo(3);
    }

    @Test
    void unpublishedExamUnavailabilityIsNotWithdrawal()throws Exception{
        releaseMarkOne(INTEGRITY);releaseFirstReport(INTEGRITY);
        markers(INTEGRITY,OP,1,READY,"NOT_VERSIONED");
        execute("update exam_session set state='CANCELLED' where school_id='"+INTEGRITY+"' and id='"+EXAM+"'");
        markers(INTEGRITY,OP,1,UNAVAILABLE,"NOT_VERSIONED");
        req(get(family(INTEGRITY)),FAMILY,null).andExpect(status().isNotFound());
    }

    @Test
    void reportStaffGrantLostWhileWaitingIsNotUsed()throws Exception{
        releaseMarkOne(RACE);releaseFirstReport(RACE);
        try(var pool=Executors.newSingleThreadExecutor();var blocker=db()){
            blocker.setAutoCommit(false);
            try(var s=blocker.prepareStatement("select pg_advisory_xact_lock(hashtextextended(?,0))")){
                s.setString(1,"eduverse:school-module:"+RACE+":exams");s.executeQuery().close();
            }
            var pending=pool.submit(()->req(get(source(RACE)).param("version","1"),OP,null).andReturn().getResponse().getStatus());
            try{
                var end=System.nanoTime()+TimeUnit.SECONDS.toNanos(7);
                boolean waiting=false;
                while(!waiting&&System.nanoTime()<end){
                    waiting=scalar("""
                        select count(*) from pg_stat_activity where datname=current_database() and usename='edu_app'
                          and wait_event_type='Lock' and query ilike '%module_lock%'
                        """)>0;
                    if(!waiting)Thread.sleep(15);
                }
                assertThat(waiting).isTrue();
                execute("delete from membership_role where school_id='%s' and subject='%s' and role_id='%s'".formatted(RACE,OP,REPORT_ROLE));
            }finally{blocker.rollback();}
            assertThat(pending.get(10,TimeUnit.SECONDS)).isEqualTo(403);
        }
        assertThat(auditCount(RACE)).isEqualTo(6);
    }

    private Void markers(UUID school,String actor,long version,String exam,String attendance)throws Exception{
        return markers(school,actor,version,exam,attendance,false);
    }

    private Void markers(UUID school,String actor,long version,String exam,String attendance,boolean compareAttendance)throws Exception{
        var request=get(source(school)).param("version",""+version);
        if(compareAttendance)request.param("compareAttendance","true");
        JsonNode body=json.readTree(req(request,actor,null).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.version").value(version))
            .andExpect(jsonPath("$.examSources").value(exam)).andExpect(jsonPath("$.attendanceSources").value(attendance))
            .andReturn().getResponse().getContentAsString());
        var names=new ArrayList<String>();body.fieldNames().forEachRemaining(names::add);
        assertThat(names).containsExactlyInAnyOrder("version","examSources","attendanceSources");
        return null;
    }
    private UUID linkedReleaseOne(UUID school)throws Exception{
        var listed=json.readTree(req(get(school(school)+"/my-report-cards/children/"+STUDENT),DUAL_GUARDIAN,null)
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.length()").value(1))
            .andExpect(jsonPath("$[0].yearId").value(YEAR.toString()))
            .andExpect(jsonPath("$[0].termId").value(TERM.toString()))
            .andExpect(jsonPath("$[0].version").value(1))
            .andReturn().getResponse().getContentAsString());
        return UUID.fromString(listed.get(0).path("cursor").asText());
    }
    private ResultActions exactGuardian(UUID school,String actor,UUID cursor)throws Exception{
        return req(get(family(school)+"/children/"+STUDENT+"/exact")
            .header("X-Eduverse-Report-Cursor",cursor.toString()).header("X-Eduverse-Report-Version","1"),actor,null);
    }
    private JsonNode exactGuardianBody(UUID school,UUID cursor)throws Exception{
        return json.readTree(exactGuardian(school,DUAL_GUARDIAN,cursor)
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andReturn().getResponse().getContentAsString());
    }
    private void assertGuardianRefusal(ResultActions response)throws Exception{
        response.andExpect(status().isNotFound()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.version").doesNotExist())
            .andExpect(jsonPath("$.studentName").doesNotExist())
            .andExpect(jsonPath("$.attendance").doesNotExist())
            .andExpect(jsonPath("$.exams").doesNotExist());
    }
    private void pdf(UUID school,long version)throws Exception{
        var result=req(get(family(school)+"/pdf").param("version",""+version),FAMILY,null);
        if(System.getenv("EDU_REPORT_PDF_FONT_DIR")==null)result.andExpect(status().isServiceUnavailable());
        else{
            byte[] bytes=result.andExpect(status().isOk()).andExpect(content().contentType(MediaType.APPLICATION_PDF))
                .andExpect(header().string("Cache-Control","no-store")).andReturn().getResponse().getContentAsByteArray();
            assertThat(new String(bytes,StandardCharsets.ISO_8859_1)).startsWith("%PDF-");
        }
    }
    private void releaseMarkOne(UUID school)throws Exception{
        req(put(mark(school)),OP,"{\"status\":\"SCORED\",\"points\":71,\"expectedRevision\":0}").andExpect(status().isOk());
        markState(school,"APPROVE",1,1);markState(school,"RELEASE",2,1);
    }
    private void releaseFirstReport(UUID school)throws Exception{
        draftReport(school,0);review(school,"APPROVE",0,1);review(school,"RELEASE",1,1);
    }
    private void markState(UUID school,String action,long expected,long version)throws Exception{
        req(put(mark(school)+"/state"),OP,"{\"action\":\"%s\",\"expectedRevision\":%d,\"version\":%d}"
            .formatted(action,expected,version)).andExpect(status().isOk());
    }
    private void review(UUID school,String action,long expected,long version)throws Exception{
        req(put(report(school)+"/review"),OP,"{\"action\":\"%s\",\"expectedReviewRevision\":%d,\"version\":%d}"
            .formatted(action,expected,version)).andExpect(status().isOk());
    }
    private void draftReport(UUID school,long expected)throws Exception{
        req(put(report(school)),OP,"{\"templateId\":\"%s\",\"expectedRevision\":%d}".formatted(TEMPLATE,expected))
            .andExpect(status().isOk());
    }
    private ResultActions req(MockHttpServletRequestBuilder r,String who,String body)throws Exception{
        if(body!=null)r.contentType(MediaType.APPLICATION_JSON).content(body);
        return mvc.perform(r.with(jwt().jwt(j->j.subject(who))));
    }
    private static String school(UUID s){return "/api/v1/schools/"+s;}
    private static String report(UUID s){return school(s)+"/academic-years/"+YEAR+"/terms/"+TERM+"/students/"+STUDENT+"/report-card";}
    private static String family(UUID s){return school(s)+"/academic-years/"+YEAR+"/terms/"+TERM+"/my-report-card";}
    private static String source(UUID s){return report(s)+"/source-review";}
    private static String mark(UUID s){return school(s)+"/exam-sessions/"+EXAM+"/students/"+STUDENT+"/mark";}
    private static UUID id(int n){return UUID.fromString("aa920000-0000-0000-0000-%012x".formatted(n));}
    private static Connection db()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),
        System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static void execute(String sql)throws Exception{try(var c=db();var s=c.createStatement()){s.execute(sql);}}
    private static long scalar(String sql)throws Exception{try(var c=db();var s=c.createStatement();var r=s.executeQuery(sql)){r.next();return r.getLong(1);}}
    private static long auditCount(UUID school)throws Exception{
        return scalar("select count(*) from audit_event where school_id='%s'".formatted(school));
    }
    private static void grant(UUID school,UUID role,String... permissions)throws Exception{
        execute("insert into school_role(school_id,id,label) values('%s','%s','Synthetic %s')".formatted(school,role,role));
        for(String perm:permissions)execute("insert into role_permission values('%s','%s','%s')".formatted(school,role,perm));
    }
    private static void assign(UUID school,String actor,UUID role)throws Exception{
        execute("insert into membership_role values('%s','%s','%s')".formatted(school,actor,role));
    }
}
