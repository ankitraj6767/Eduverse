package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.DriverManager;
import java.time.LocalDate;
import java.time.ZoneId;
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
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(ReviewedAttendanceTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class ReviewedAttendanceTest {
    private static final UUID CEDAR=id(1),WILLOW=id(2),YEAR=id(3),CLASS=id(4),OTHER=id(5),A=id(6),B=id(7),MODULE_SWITCH=id(8);
    private static final String OWNER="reviewed-attendance-synthetic-owner", ALTERNATE="reviewed-attendance-synthetic-alternate",
        ASSIGNED="reviewed-attendance-synthetic-assigned", REVOKED="reviewed-attendance-synthetic-revoked";
    private static final String MODULE="attendance_reviewed_batches";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    private LocalDate today;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt { @Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic identities");};} }

    @BeforeAll
    void seed()throws Exception {
        today=LocalDate.now(ZoneId.of("Asia/Kolkata"));
        for(UUID school:List.of(CEDAR,WILLOW,MODULE_SWITCH)){
            execute("""
                insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                values('%s','reviewed-synthetic-%s','Synthetic school','#123456','Asia/Kolkata','en-IN',false)
                """.formatted(school,school.equals(CEDAR)?"cedar":school.equals(WILLOW)?"willow":"module-switch"));
            execute("insert into academic_year(school_id,id,label,starts_on,ends_on) values('%s','%s','Synthetic year','%s','%s')"
                .formatted(school,YEAR,today.minusDays(60),today.plusDays(50)));
            for(UUID cls:List.of(CLASS,OTHER))
                execute("insert into academic_class(school_id,year_id,id,label,section) values('%s','%s','%s','Synthetic %s','A')"
                    .formatted(school,YEAR,cls,cls.equals(CLASS)?"first":"other"));
            for(UUID student:List.of(A,B)){
                execute("insert into student(school_id,id,student_number,display_name) values('%s','%s','SYN-%s','Fictional learner')"
                    .formatted(school,student,student.toString().substring(32)));
                execute("insert into student_placement(school_id,year_id,class_id,student_id) values('%s','%s','%s','%s')"
                    .formatted(school,YEAR,CLASS,student));
            }
            execute("insert into school_role(school_id,id,label) values('%s','%s','Synthetic attendance writer')".formatted(school,id(10)));
            execute("insert into role_permission(school_id,role_id,permission) values('%s','%s','attendance.manage')".formatted(school,id(10)));
            for(String actor:List.of(OWNER,ALTERNATE,ASSIGNED,REVOKED)){
                execute("insert into school_membership(school_id,subject) values('%s','%s')".formatted(school,actor));
                if(!actor.equals(ASSIGNED)) execute("insert into membership_role values('%s','%s','%s')".formatted(school,actor,id(10)));
            }
        }
        execute("insert into class_staff values('%s','%s','%s','%s',true)".formatted(CEDAR,YEAR,CLASS,ASSIGNED));
        setModule(CEDAR,MODULE,true);
        setModule(MODULE_SWITCH,MODULE,true);
    }

    @Test
    void legacyShapeIsUnchangedAndDefaultOffDoesNotBlockIt()throws Exception{
        var date=today.minusDays(1);
        reviewed(WILLOW,CLASS,date,OWNER,id(21),item(A,"PRESENT",0)).andExpect(status().isNotFound());
        assertThat(count("reviewed_attendance_receipt",WILLOW,date)).isZero();
        legacy(WILLOW,date,OWNER,item(B,"ABSENT",0),item(A,"PRESENT",0))
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(content().json("""
                {"marks":[{"studentId":"%s","status":"ABSENT","revision":1},
                          {"studentId":"%s","status":"PRESENT","revision":1}]}
                """.formatted(B,A),org.springframework.test.json.JsonCompareMode.STRICT));
        assertThat(count("reviewed_attendance_receipt",WILLOW,date)).isZero();
        assertThat(audits(WILLOW,date)).isEqualTo(2);
    }

    @Test
    void exactRetryReturnsOnlyHistoricalReceiptAndCannotChangeReviewOrCrossScope()throws Exception{
        var date=today.minusDays(2);
        UUID operation=id(22);
        reviewed(CEDAR,CLASS,date,OWNER,operation,item(A,"PRESENT",0),item(B,"ABSENT",0))
            .andExpect(status().isCreated()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(content().json(receipt(operation,2),org.springframework.test.json.JsonCompareMode.STRICT));
        reviewed(CEDAR,CLASS,date,OWNER,operation,item(B,"ABSENT",0),item(A,"PRESENT",0))
            .andExpect(status().isOk())
            .andExpect(content().json(receipt(operation,2),org.springframework.test.json.JsonCompareMode.STRICT));
        reviewed(CEDAR,CLASS,date,OWNER,operation,item(A,"LATE",0),item(B,"ABSENT",0)).andExpect(status().isConflict());
        reviewed(CEDAR,CLASS,date.minusDays(20),OWNER,operation,item(A,"PRESENT",0),item(B,"ABSENT",0)).andExpect(status().isConflict());
        reviewed(CEDAR,OTHER,date,OWNER,operation,item(A,"PRESENT",0),item(B,"ABSENT",0)).andExpect(status().isNotFound());
        reviewed(CEDAR,CLASS,date,ALTERNATE,operation,item(A,"PRESENT",0),item(B,"ABSENT",0)).andExpect(status().isConflict());
        reviewed(WILLOW,CLASS,date,OWNER,operation,item(A,"PRESENT",0),item(B,"ABSENT",0)).andExpect(status().isNotFound());
        reviewed(CEDAR,CLASS,date,OWNER,id(23),item(A,"PRESENT",1),item(A,"PRESENT",1)).andExpect(status().isBadRequest());
        assertThat(count("reviewed_attendance_receipt",CEDAR,date)).isOne();
        assertThat(audits(CEDAR,date)).isEqualTo(2);
        assertThat(scalar("select count(*) from reviewed_attendance_receipt where review_digest ~ '^[a-f0-9]{64}$' and operation_id='"+operation+"'")).isOne();
    }

    @Test
    void staleLaterMarkRollsBackEarlierMarkAndAuditAndAssignedScopeIsExact()throws Exception{
        var date=today.minusDays(3);
        UUID operation=id(24);
        legacy(CEDAR,date,OWNER,item(B,"ABSENT",0)).andExpect(status().isOk());
        reviewed(CEDAR,CLASS,date,ASSIGNED,operation,item(A,"PRESENT",0),item(B,"LATE",0)).andExpect(status().isConflict());
        assertThat(count("class_attendance",CEDAR,date)).isOne();
        assertThat(audits(CEDAR,date)).isOne();
        assertThat(count("reviewed_attendance_receipt",CEDAR,date)).isZero();
        reviewed(CEDAR,OTHER,date,ASSIGNED,operation,item(A,"PRESENT",0),item(B,"LATE",1)).andExpect(status().isForbidden());
        reviewed(CEDAR,CLASS,date,ASSIGNED,operation,item(A,"PRESENT",0),item(B,"LATE",1)).andExpect(status().isCreated());
        execute("update class_staff set can_mark_attendance=false where school_id='%s' and subject='%s'".formatted(CEDAR,ASSIGNED));
        try{
            reviewed(CEDAR,CLASS,date,ASSIGNED,operation,item(A,"PRESENT",0),item(B,"LATE",1)).andExpect(status().isForbidden());
        }finally{
            execute("update class_staff set can_mark_attendance=true where school_id='%s' and subject='%s'".formatted(CEDAR,ASSIGNED));
        }
        assertThat(audits(CEDAR,date)).isEqualTo(3);
        assertThat(count("reviewed_attendance_receipt",CEDAR,date)).isOne();
    }

    @Test
    void simultaneousIdenticalSavesCommitOnceAndThenReturnOneReceipt()throws Exception{
        var date=today.minusDays(4);
        UUID operation=id(25);
        CountDownLatch ready=new CountDownLatch(2),go=new CountDownLatch(1);
        try(var workers=Executors.newFixedThreadPool(2)){
            java.util.concurrent.Callable<Integer> request=()->{
                ready.countDown();
                if(!go.await(10,TimeUnit.SECONDS))throw new AssertionError("Concurrent test gate timed out");
                var response=reviewed(CEDAR,CLASS,date,OWNER,operation,item(A,"LATE",0)).andReturn().getResponse();
                assertThat(json.readTree(response.getContentAsString())).isEqualTo(json.readTree(receipt(operation,1)));
                return response.getStatus();
            };
            var first=workers.submit(request);var second=workers.submit(request);
            assertThat(ready.await(10,TimeUnit.SECONDS)).isTrue();go.countDown();
            assertThat(List.of(first.get(10,TimeUnit.SECONDS),second.get(10,TimeUnit.SECONDS))).containsExactlyInAnyOrder(201,200);
        }
        assertThat(audits(CEDAR,date)).isOne();
        assertThat(count("reviewed_attendance_receipt",CEDAR,date)).isOne();
    }

    @Test
    void closureCorrectionAndMembershipRevocationRevokeReplayWithoutExtraAudits()throws Exception{
        var date=today.minusDays(5);
        UUID operation=id(26);
        legacy(CEDAR,date,OWNER,item(A,"PRESENT",0)).andExpect(status().isOk());
        reviewed(CEDAR,CLASS,date,OWNER,operation,item(A,"EXCUSED",1)).andExpect(status().isCreated());
        setModule(CEDAR,"attendance-corrections-required",true);
        try{
            reviewed(CEDAR,CLASS,date,OWNER,operation,item(A,"EXCUSED",1)).andExpect(status().isUnprocessableEntity());
            reviewed(CEDAR,CLASS,date,OWNER,id(27),item(A,"EXCUSED",2)).andExpect(status().isUnprocessableEntity());
        }finally{setModule(CEDAR,"attendance-corrections-required",false);}
        execute("""
            insert into school_calendar_event(school_id,id,year_id,class_id,title,event_kind,starts_on,ends_on,state,revision)
            values('%s','%s','%s','%s','Synthetic closure','CLOSURE','%s','%s','PUBLISHED',1)
            """.formatted(CEDAR,id(28),YEAR,CLASS,date,date));
        reviewed(CEDAR,CLASS,date,OWNER,operation,item(A,"EXCUSED",1)).andExpect(status().isLocked());
        reviewed(CEDAR,CLASS,date,OWNER,id(27),item(B,"PRESENT",0)).andExpect(status().isLocked());
        execute("update school_calendar_event set state='CANCELLED' where school_id='%s' and id='%s'".formatted(CEDAR,id(28)));
        execute("update school_membership set active=false where school_id='%s' and subject='%s'".formatted(CEDAR,OWNER));
        try{
            reviewed(CEDAR,CLASS,date,OWNER,operation,item(A,"EXCUSED",1)).andExpect(status().isForbidden());
        }finally{execute("update school_membership set active=true where school_id='%s' and subject='%s'".formatted(CEDAR,OWNER));}
        assertThat(audits(CEDAR,date)).isEqualTo(2);
        assertThat(count("reviewed_attendance_receipt",CEDAR,date)).isOne();
    }

    @Test
    void roleRevokedWhileWaitingOnLaterMarkRollsBackWholeReviewedTransaction()throws Exception{
        var date=today.minusDays(6);
        UUID operation=id(29);
        legacy(CEDAR,date,OWNER,item(B,"ABSENT",0)).andExpect(status().isOk());
        try(var worker=Executors.newSingleThreadExecutor();var blocker=db()){
            blocker.setAutoCommit(false);
            try(var lock=blocker.createStatement()){
                lock.executeQuery("select 1 from class_attendance where school_id='%s' and student_id='%s' and session_date='%s' for update"
                    .formatted(CEDAR,B,date)).close();
            }
            var result=worker.submit(()->reviewed(CEDAR,CLASS,date,REVOKED,operation,item(A,"PRESENT",0),item(B,"EXCUSED",1))
                .andReturn().getResponse().getStatus());
            try{
                awaitAttendanceRow();
                execute("delete from membership_role where school_id='%s' and subject='%s'".formatted(CEDAR,REVOKED));
            }finally{blocker.commit();}
            assertThat(result.get(10,TimeUnit.SECONDS)).isEqualTo(403);
        }
        assertThat(count("class_attendance",CEDAR,date)).isOne();
        assertThat(audits(CEDAR,date)).isOne();
        assertThat(count("reviewed_attendance_receipt",CEDAR,date)).isZero();
    }

    @Test
    void verificationDoesNotWriteAndExactDiscoveryNeverProbesRosterOrPolicy()throws Exception{
        var date=today.minusDays(7);
        var operation=id(30);
        var strict=org.springframework.test.json.JsonCompareMode.STRICT;
        capabilities(CEDAR,CLASS,date,ASSIGNED).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(content().json("{\"enabled\":true}",strict));
        capabilities(CEDAR,OTHER,date,ASSIGNED).andExpect(status().isForbidden());
        capabilities(WILLOW,CLASS,date,OWNER).andExpect(status().isNotFound());
        verify(WILLOW,CLASS,date,OWNER,operation,item(A,"PRESENT",0)).andExpect(status().isNotFound());
        verify(CEDAR,CLASS,date,OWNER,operation,item(A,"PRESENT",0)).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(content().json(unconfirmed(),strict));
        assertThat(audits(CEDAR,date)).isZero();
        assertThat(count("class_attendance",CEDAR,date)).isZero();
        assertThat(count("reviewed_attendance_receipt",CEDAR,date)).isZero();
        reviewed(CEDAR,CLASS,date,OWNER,operation,item(A,"PRESENT",0),item(B,"ABSENT",0)).andExpect(status().isCreated());
        legacy(CEDAR,date,OWNER,item(A,"LATE",1)).andExpect(status().isOk());
        verify(CEDAR,CLASS,date,OWNER,operation,item(B,"ABSENT",0),item(A,"PRESENT",0)).andExpect(status().isOk())
            .andExpect(content().json("{\"receipt\":"+receipt(operation,2)+"}",strict));
        verify(CEDAR,CLASS,date,OWNER,operation,item(A,"LATE",0),item(B,"ABSENT",0)).andExpect(status().isOk())
            .andExpect(content().json(unconfirmed(),strict));
        verify(CEDAR,CLASS,date,OWNER,operation,item(A,"PRESENT",1),item(B,"ABSENT",0)).andExpect(status().isOk())
            .andExpect(content().json(unconfirmed(),strict));
        verify(CEDAR,CLASS,date.minusDays(10),OWNER,operation,item(A,"PRESENT",0),item(B,"ABSENT",0)).andExpect(status().isOk())
            .andExpect(content().json(unconfirmed(),strict));
        verify(CEDAR,CLASS,date,ALTERNATE,operation,item(A,"PRESENT",0),item(B,"ABSENT",0)).andExpect(status().isOk())
            .andExpect(content().json(unconfirmed(),strict));
        verify(CEDAR,OTHER,date,OWNER,operation,item(A,"PRESENT",0)).andExpect(status().isNotFound());
        setModule(WILLOW,MODULE,true);
        try{
            verify(WILLOW,CLASS,date,OWNER,operation,item(A,"PRESENT",0),item(B,"ABSENT",0)).andExpect(status().isOk())
                .andExpect(content().json(unconfirmed(),strict));
            assertThat(audits(WILLOW,date)).isZero();
        }finally{
            execute("delete from school_module_setting where school_id='%s' and module_key='%s'".formatted(WILLOW,MODULE));
        }
        assertThat(audits(CEDAR,date)).isEqualTo(3);
        assertThat(count("class_attendance",CEDAR,date)).isEqualTo(2);
        assertThat(count("reviewed_attendance_receipt",CEDAR,date)).isOne();
    }

    @Test
    void verificationStillRequiresCurrentRosterPolicyAndScopeWithoutAuditingDenials()throws Exception{
        var date=today.minusDays(8);
        var operation=id(31);
        var learner=id(32);
        execute("insert into student(school_id,id,student_number,display_name) values('%s','%s','SYN-VERIFY','Fictional learner')"
            .formatted(CEDAR,learner));
        execute("insert into student_placement(school_id,year_id,class_id,student_id) values('%s','%s','%s','%s')"
            .formatted(CEDAR,YEAR,CLASS,learner));
        legacy(CEDAR,date,OWNER,item(learner,"PRESENT",0)).andExpect(status().isOk());
        var review=item(learner,"ABSENT",1);
        reviewed(CEDAR,CLASS,date,OWNER,operation,review).andExpect(status().isCreated());
        setModule(CEDAR,"attendance-corrections-required",true);
        try{
            verify(CEDAR,CLASS,date,OWNER,operation,review).andExpect(status().isUnprocessableEntity());
            capabilities(CEDAR,CLASS,date,OWNER).andExpect(status().isOk());
        }finally{setModule(CEDAR,"attendance-corrections-required",false);}
        execute("""
            insert into school_calendar_event(school_id,id,year_id,class_id,title,event_kind,starts_on,ends_on,state,revision)
            values('%s','%s','%s','%s','Synthetic verification closure','CLOSURE','%s','%s','PUBLISHED',1)
            """.formatted(CEDAR,id(33),YEAR,CLASS,date,date));
        verify(CEDAR,CLASS,date,OWNER,operation,review).andExpect(status().isLocked());
        capabilities(CEDAR,CLASS,date,OWNER).andExpect(status().isOk());
        execute("update school_calendar_event set state='CANCELLED' where school_id='%s' and id='%s'".formatted(CEDAR,id(33)));
        execute("update school_membership set active=false where school_id='%s' and subject='%s'".formatted(CEDAR,OWNER));
        try{
            verify(CEDAR,CLASS,date,OWNER,operation,review).andExpect(status().isForbidden());
            capabilities(CEDAR,CLASS,date,OWNER).andExpect(status().isForbidden());
        }finally{execute("update school_membership set active=true where school_id='%s' and subject='%s'".formatted(CEDAR,OWNER));}
        // Fixture-only admin cleanup simulates a future roster withdrawal without keeping learner IDs in receipts.
        execute("delete from class_attendance where school_id='%s' and student_id='%s'".formatted(CEDAR,learner));
        execute("delete from student_placement where school_id='%s' and student_id='%s'".formatted(CEDAR,learner));
        verify(CEDAR,CLASS,date,OWNER,operation,review).andExpect(status().isNotFound());
        assertThat(audits(CEDAR,date)).isEqualTo(2);
        assertThat(count("reviewed_attendance_receipt",CEDAR,date)).isOne();
    }

    @Test
    void verificationWaitsForAlreadyRunningExactWriteAndObservesCommitOrRollback()throws Exception{
        for(boolean stale:List.of(false,true)){
            var date=today.minusDays(stale?10:9);
            var operation=id(stale?35:34);
            var selection=item(B,"EXCUSED",1);
            legacy(CEDAR,date,OWNER,item(B,"ABSENT",0)).andExpect(status().isOk());
            try(var workers=Executors.newFixedThreadPool(2);var blocker=db()){
                blocker.setAutoCommit(false);
                try(var row=blocker.createStatement()){
                    row.executeQuery("select 1 from class_attendance where school_id='%s' and student_id='%s' and session_date='%s' for update"
                        .formatted(CEDAR,B,date)).close();
                }
                var write=workers.submit(()->reviewed(CEDAR,CLASS,date,OWNER,operation,selection).andReturn().getResponse().getStatus());
                try{
                    awaitAttendanceRow();
                    var check=workers.submit(()->verify(CEDAR,CLASS,date,OWNER,operation,selection).andReturn().getResponse());
                    awaitLock("reviewed_batch_lock");
                    assertThat(check.isDone()).isFalse();
                    if(stale){
                        try(var row=blocker.createStatement()){
                            row.executeUpdate("update class_attendance set revision=2 where school_id='%s' and student_id='%s' and session_date='%s'"
                                .formatted(CEDAR,B,date));
                        }
                    }
                    blocker.commit();
                    assertThat(write.get(10,TimeUnit.SECONDS)).isEqualTo(stale?409:201);
                    var response=check.get(10,TimeUnit.SECONDS);
                    assertThat(response.getStatus()).isEqualTo(200);
                    var expected=stale?unconfirmed():"{\"receipt\":"+receipt(operation,1)+"}";
                    assertThat(json.readTree(response.getContentAsString())).isEqualTo(json.readTree(expected));
                }finally{blocker.rollback();}
            }
            assertThat(audits(CEDAR,date)).isEqualTo(stale?1:2);
            assertThat(count("reviewed_attendance_receipt",CEDAR,date)).isEqualTo(stale?0:1);
        }
    }

    @Test
    void verificationReprovesCurrentScopeAfterItsOperationLockWait()throws Exception{
        var date=today.minusDays(11);
        var operation=id(36);
        var selection=item(A,"PRESENT",0);
        reviewed(CEDAR,CLASS,date,OWNER,operation,selection).andExpect(status().isCreated());
        try(var worker=Executors.newSingleThreadExecutor();var blocker=db()){
            blocker.setAutoCommit(false);
            try(var advisory=blocker.prepareStatement("select pg_advisory_xact_lock(hashtextextended(?,0))")){
                advisory.setString(1,"eduverse:attendance-reviewed:"+CEDAR+":"+operation+":"+OWNER);
                advisory.executeQuery().close();
            }
            var check=worker.submit(()->verify(CEDAR,CLASS,date,OWNER,operation,selection).andReturn().getResponse().getStatus());
            try{
                awaitLock("reviewed_batch_lock");
                execute("update school_membership set active=false where school_id='%s' and subject='%s'".formatted(CEDAR,OWNER));
                blocker.commit();
                assertThat(check.get(10,TimeUnit.SECONDS)).isEqualTo(403);
            }finally{
                blocker.rollback();
                execute("update school_membership set active=true where school_id='%s' and subject='%s'".formatted(CEDAR,OWNER));
            }
        }
        assertThat(audits(CEDAR,date)).isOne();
        assertThat(count("reviewed_attendance_receipt",CEDAR,date)).isOne();
    }

    @Test
    void disablingOnlineReviewedReceiptsWithholdsStoredReceiptUntilCurrentOptInReturns()throws Exception {
        var date=today.minusDays(12);
        var operation=id(39);
        var selected=item(A,"PRESENT",0);
        var manager="reviewed-attendance-synthetic-module-manager";
        execute("""
            insert into school_membership(school_id,subject) values('%1$s','%2$s');
            insert into school_role(school_id,id,label) values('%1$s','%3$s','Synthetic module authority');
            insert into membership_role values('%1$s','%2$s','%3$s');
            insert into role_permission values('%1$s','%3$s','schools.modules.manage');
            """.formatted(MODULE_SWITCH,manager,id(11)));
        String setting="/api/v1/schools/"+MODULE_SWITCH+"/modules/"+MODULE;
        var strict=org.springframework.test.json.JsonCompareMode.STRICT;

        // A single ordinary online save stands in for the committed side of a lost response.
        reviewed(MODULE_SWITCH,CLASS,date,OWNER,operation,selected).andExpect(status().isCreated());
        capabilities(MODULE_SWITCH,CLASS,date,OWNER).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(content().json("{\"enabled\":true}",strict));
        String exact="{\"receipt\":"+receipt(operation,1)+"}";
        verify(MODULE_SWITCH,CLASS,date,OWNER,operation,selected).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(content().json(exact,strict));

        request(setting,manager,"{\"enabled\":false,\"expectedRevision\":1}").andExpect(status().isOk())
            .andExpect(jsonPath("$.enabled").value(false)).andExpect(jsonPath("$.revision").value(2));
        capabilities(MODULE_SWITCH,CLASS,date,OWNER).andExpect(status().isNotFound());
        var hidden=verify(MODULE_SWITCH,CLASS,date,OWNER,operation,selected).andExpect(status().isNotFound())
            .andReturn().getResponse();
        assertThat(hidden.getContentAsString()).doesNotContain(operation.toString(),"\"receipt\"","appliedCount");

        request(setting,manager,"{\"enabled\":true,\"expectedRevision\":2}").andExpect(status().isOk())
            .andExpect(jsonPath("$.enabled").value(true)).andExpect(jsonPath("$.revision").value(3));
        capabilities(MODULE_SWITCH,CLASS,date,OWNER).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(content().json("{\"enabled\":true}",strict));
        verify(MODULE_SWITCH,CLASS,date,OWNER,operation,selected).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(content().json(exact,strict));
        verify(MODULE_SWITCH,CLASS,date,OWNER,id(40),selected).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(content().json(unconfirmed(),strict));
        assertThat(audits(MODULE_SWITCH,date)).isOne();
        assertThat(count("reviewed_attendance_receipt",MODULE_SWITCH,date)).isOne();
        assertThat(count("class_attendance",MODULE_SWITCH,date)).isOne();
        assertThat(scalar("""
            select count(*) from class_attendance where school_id='%s' and student_id='%s'
                and session_date='%s' and status='PRESENT' and revision=1
            """.formatted(MODULE_SWITCH,A,date))).isOne();
    }

    private ResultActions verify(UUID school,UUID cls,LocalDate date,String actor,UUID operation,String... marks)throws Exception{
        return mvc.perform(post(path(school,cls,date)+"/reviewed/verify").with(jwt().jwt(j->j.subject(actor)))
            .contentType(MediaType.APPLICATION_JSON).content(review(operation,marks)));
    }
    private ResultActions capabilities(UUID school,UUID cls,LocalDate date,String actor)throws Exception{
        return mvc.perform(get(path(school,cls,date)+"/reviewed/capabilities").with(jwt().jwt(j->j.subject(actor))));
    }
    private static String unconfirmed(){return "{\"receipt\":null}";}
    private ResultActions reviewed(UUID school,UUID cls,LocalDate date,String actor,UUID operation,String... marks)throws Exception{
        return request(path(school,cls,date)+"/reviewed",actor,review(operation,marks));
    }
    private static String review(UUID operation,String[] marks){
        return "{\"operationId\":\""+operation+"\",\"marks\":["+String.join(",",marks)+"]}";
    }
    private ResultActions legacy(UUID school,LocalDate date,String actor,String... marks)throws Exception{
        return request(path(school,CLASS,date),actor,"{\"marks\":["+String.join(",",marks)+"]}");
    }
    private ResultActions request(String path,String actor,String body)throws Exception{
        return mvc.perform(put(path).with(jwt().jwt(j->j.subject(actor))).contentType(MediaType.APPLICATION_JSON).content(body));
    }
    private static String path(UUID school,UUID cls,LocalDate date){
        return "/api/v1/schools/"+school+"/academic-years/"+YEAR+"/classes/"+cls+"/attendance/"+date+"/batch";
    }
    private static String item(UUID student,String status,int expected){
        return "{\"studentId\":\""+student+"\",\"status\":\""+status+"\",\"expectedRevision\":"+expected+"}";
    }
    private static String receipt(UUID operation,int count){
        return "{\"operationId\":\""+operation+"\",\"appliedCount\":"+count+"}";
    }
    private static long count(String table,UUID school,LocalDate date)throws Exception{
        return scalar("select count(*) from "+table+" where school_id='%s' and session_date='%s'".formatted(school,date));
    }
    private static long audits(UUID school,LocalDate date)throws Exception{
        return scalar("select count(*) from audit_event where school_id='%s' and attendance_session_date='%s' and action='academic.attendance.marked'"
            .formatted(school,date));
    }
    private static void setModule(UUID school,String module,boolean enabled)throws Exception{
        execute("""
            insert into school_module_setting(school_id,module_key,enabled,revision) values('%s','%s',%s,1)
            on conflict(school_id,module_key) do update set enabled=excluded.enabled,revision=school_module_setting.revision+1
            """.formatted(school,module,enabled));
    }
    private static void awaitAttendanceRow()throws Exception{awaitLock("update class_attendance set status");}
    private static void awaitLock(String queryPart)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(8);
        while(System.nanoTime()<deadline){
            try(var c=db();var s=c.prepareStatement("""
                select count(*) from pg_stat_activity where datname=current_database() and usename='edu_app'
                    and wait_event_type='Lock' and query ilike ?
                """)){
                s.setString(1,"%"+queryPart+"%");
                try(var r=s.executeQuery()){if(r.next()&&r.getLong(1)>0)return;}
            }
            Thread.sleep(15);
        }
        throw new AssertionError("Synthetic request did not reach expected lock: "+queryPart);
    }
    private static long scalar(String sql)throws Exception{
        try(var c=db();var s=c.createStatement();var r=s.executeQuery(sql)){r.next();return r.getLong(1);}
    }
    private static void execute(String sql)throws Exception{try(var c=db();var s=c.createStatement()){s.execute(sql);}}
    private static java.sql.Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static UUID id(int tail){return UUID.fromString("5aa00000-0000-0000-0000-%012x".formatted(tail));}
}
