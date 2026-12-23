package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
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
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.web.server.ResponseStatusException;
import static org.assertj.core.api.Assertions.*;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(LessonPlansTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class LessonPlansTest {
    private static final UUID CEDAR=id(1),OFF=id(2),COVERED=id(3),CLOSED=id(4),RACE=id(5),REVOKE=id(6),FOREIGN=id(7),DUAL=id(8),
        YEAR=id(10),CLASS=id(11),OTHER_CLASS=id(12),TERM=id(13),SUBJECT=id(14),PERIOD=id(15),TEACHERLESS=id(16),
        ORIGINAL_WRITE=id(41),ORIGINAL_AUDIT_FIRST=id(42),ORIGINAL_AUDIT_REVISE=id(43);
    private static final String ORIGINAL="lesson-synth-original", PEER="lesson-synth-peer", COVER="lesson-synth-cover",
        READER="lesson-synth-reader", AUTHOR="lesson-synth-author", COVER_DRAFT="lesson-synth-cover-draft",
        COVER_RELEASE="lesson-synth-cover-release", CALENDAR="lesson-synth-calendar", NO_ACADEMICS="lesson-synth-no-academics",
        DUAL_PEER="lesson-synth-dual-peer";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    LocalDate occurrence;
    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt { @Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic identities");};} }

    @BeforeAll
    void seed()throws Exception{
        for(var school:List.of(CEDAR,OFF,COVERED,CLOSED,RACE,REVOKE,FOREIGN,DUAL,ORIGINAL_WRITE,ORIGINAL_AUDIT_FIRST,ORIGINAL_AUDIT_REVISE)){
            execute("insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values('%s','lesson-%s','Synthetic school','#123456','Asia/Kolkata','en-IN',false)"
                .formatted(school,school.toString().substring(32)));
            if(!school.equals(OFF))enable(school,"lesson_plans");
            if(school.equals(COVERED))enable(school,"timetable_substitutions");
            grant(school,id(31),ORIGINAL,"lesson_plans.assigned");
            grant(school,id(32),PEER,"lesson_plans.assigned");
            grant(school,id(33),COVER,"lesson_plans.assigned","timetable_substitutions.cover");
            grant(school,id(34),READER,"academics.read","lesson_plans.read");
            grant(school,id(35),AUTHOR,"academics.read","lesson_plans.draft");
            grant(school,id(36),COVER_DRAFT,"timetable_substitutions.draft");
            grant(school,id(37),COVER_RELEASE,"timetable_substitutions.publish");
            grant(school,id(38),CALENDAR,"calendar.manage");
            grant(school,id(39),NO_ACADEMICS,"lesson_plans.read","lesson_plans.draft");
            grant(school,id(40),DUAL_PEER,"academics.read","lesson_plans.read","lesson_plans.assigned");
            if(school.equals(DUAL))for(String permission:List.of("academics.read","lesson_plans.read"))
                execute("insert into role_permission values('%s','%s','%s')".formatted(school,id(31),permission));
            if(List.of(ORIGINAL_WRITE,ORIGINAL_AUDIT_FIRST,ORIGINAL_AUDIT_REVISE).contains(school)){
                for(String permission:List.of("academics.read","lesson_plans.draft"))
                    execute("insert into role_permission values('%s','%s','%s')".formatted(school,id(31),permission));
                execute("insert into role_permission values('%s','%s','lesson_plans.draft')".formatted(school,id(40)));
            }
            LocalDate day=today(school);
            if(occurrence==null)occurrence=day.plusDays(7);
            execute("insert into academic_year(school_id,id,label,starts_on,ends_on) values('%s','%s','Synthetic year','%s','%s')"
                .formatted(school,YEAR,day.minusDays(80),day.plusDays(100)));
            execute("insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values('%s','%s','%s','Synthetic term','%s','%s')"
                .formatted(school,YEAR,TERM,day.minusDays(50),day.plusDays(65)));
            execute("""
                insert into academic_class(school_id,year_id,id,label,section) values
                ('%s','%s','%s','Synthetic class','A'),('%s','%s','%s','Synthetic unrelated class','B')
                """.formatted(school,YEAR,CLASS,school,YEAR,OTHER_CLASS));
            execute("insert into academic_subject(school_id,year_id,id,code,label) values('%s','%s','%s','TEXT','Synthetic subject')"
                .formatted(school,YEAR,SUBJECT));
            for(var actor:List.of(ORIGINAL,PEER,COVER,DUAL_PEER))execute("insert into class_staff values('%s','%s','%s','%s',false)"
                .formatted(school,YEAR,CLASS,actor));
            int weekday=occurrence.getDayOfWeek().getValue();
            if(!school.equals(FOREIGN))execute("""
                insert into class_timetable_period(school_id,year_id,class_id,term_id,id,subject_id,teacher_subject,weekday,starts_minute,ends_minute)
                values('%s','%s','%s','%s','%s','%s','%s',%s,600,645),
                      ('%s','%s','%s','%s','%s','%s',null,%s,700,745)
                """.formatted(school,YEAR,CLASS,TERM,PERIOD,SUBJECT,ORIGINAL,weekday,
                    school,YEAR,CLASS,TERM,TEACHERLESS,SUBJECT,weekday));
        }
    }

    @Test
    void onlyExactOriginalTeacherOrAcademicRolesCanUseTheKnownOccurrence()throws Exception{
        String exact=route(CEDAR,occurrence);
        act(get(route(OFF,occurrence)+"/context"),ORIGINAL).andExpect(status().isForbidden());
        act(get(exact+"/context"),NO_ACADEMICS).andExpect(status().isForbidden());
        act(get(exact+"/context"),PEER).andExpect(status().isNotFound());
        act(get(exact),PEER).andExpect(status().isNotFound());
        draft(exact,PEER,0,"Explain a fictional landscape").andExpect(status().isNotFound());
        act(get(route(FOREIGN,occurrence)+"/context"),READER).andExpect(status().isNotFound());
        act(get(route(CEDAR,OTHER_CLASS,PERIOD,occurrence)+"/context"),AUTHOR).andExpect(status().isNotFound());
        act(get(route(CEDAR,occurrence.plusDays(1))+"/context"),AUTHOR).andExpect(status().isNotFound());
        act(get(route(CEDAR,CLASS,TEACHERLESS,occurrence)+"/context"),ORIGINAL).andExpect(status().isNotFound());
        act(get(route(CEDAR,CLASS,TEACHERLESS,occurrence)+"/context"),AUTHOR).andExpect(status().isOk())
            .andExpect(jsonPath("$.canDraft").value(true));
        act(get(exact+"/context"),READER).andExpect(status().isOk()).andExpect(jsonPath("$.canDraft").value(false));
        draft(exact,READER,0,"Explain a fictional landscape").andExpect(status().isForbidden());
        act(get(exact+"/context"),ORIGINAL).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.canDraft").value(true)).andExpect(jsonPath("$.startsAt").value("10:00"))
            .andExpect(jsonPath("$.endsAt").value("10:45")).andExpect(jsonPath("$.teacherSubject").doesNotExist())
            .andExpect(jsonPath("$.subjectLabel").value("Synthetic subject"));
        act(get(exact),ORIGINAL).andExpect(status().isNotFound());
        assertThat(audits(CEDAR)).isZero();
    }

    @Test
    void originalOnlyReadCannotPassWithBroadRolesForSomeoneElsesOccurrence()throws Exception{
        String exact=route(DUAL,occurrence);
        draft(exact,ORIGINAL,0,"Outline a fictional activity").andExpect(status().isOk());
        act(get(exact+"/context"),DUAL_PEER).andExpect(status().isOk()).andExpect(jsonPath("$.canDraft").value(false));
        act(get(exact),DUAL_PEER).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1));
        for(String path:List.of(exact,exact+"/context")){
            act(get(path).param("originalAssignmentOnly","true"),DUAL_PEER).andExpect(status().isNotFound());
            act(get(path).param("originalAssignmentOnly","true"),READER).andExpect(status().isNotFound());
            act(get(path).param("originalAssignmentOnly","true"),ORIGINAL).andExpect(status().isOk());
            act(get(path).param("originalAssignmentOnly","false"),ORIGINAL).andExpect(status().isBadRequest());
            act(get(path).param("originalAssignmentOnly","TRUE"),ORIGINAL).andExpect(status().isBadRequest());
            act(get(path).param("originalAssignmentOnly","true","true"),ORIGINAL).andExpect(status().isBadRequest());
        }
        assertThat(audits(DUAL)).isOne();
    }

    @Test
    void originalOnlyWriteRequiresExactBaseTeacherEvenWithBroadDraftAuthority()throws Exception{
        String exact=route(ORIGINAL_WRITE,occurrence);
        for(var actor:List.of(AUTHOR,DUAL_PEER,PEER,READER)){
            act(originalWrite(exact,0,today(ORIGINAL_WRITE),"Asia/Kolkata","Neutral teaching outline")
                .param("originalAssignmentOnly","true"),actor).andExpect(status().isNotFound());
        }
        for(String[] invalid:List.of(new String[]{"false"},new String[]{"TRUE"},new String[]{"true","true"})){
            act(originalWrite(exact,0,today(ORIGINAL_WRITE),"Asia/Kolkata","Neutral teaching outline")
                .param("originalAssignmentOnly",invalid),ORIGINAL).andExpect(status().isBadRequest());
        }
        act(originalWrite(exact,0,today(ORIGINAL_WRITE),"Asia/Kolkata","Neutral teaching outline")
            .param("originalAssignmentOnly","true").param("extra","value"),ORIGINAL).andExpect(status().isBadRequest());
        act(originalWrite(exact,0,today(ORIGINAL_WRITE),"Asia/Kolkata","Neutral teaching outline")
            .param("extra","value"),ORIGINAL).andExpect(status().isBadRequest());
        act(originalWrite(route(FOREIGN,occurrence),0,today(FOREIGN),"Asia/Kolkata","Neutral teaching outline")
            .param("originalAssignmentOnly","true"),ORIGINAL).andExpect(status().isNotFound());
        act(originalWrite(route(ORIGINAL_WRITE,CLASS,TEACHERLESS,occurrence),0,today(ORIGINAL_WRITE),"Asia/Kolkata","Neutral teaching outline")
            .param("originalAssignmentOnly","true"),ORIGINAL).andExpect(status().isNotFound());
        act(originalWrite(exact,0,today(ORIGINAL_WRITE).minusDays(1),"Asia/Kolkata","Stale school day")
            .param("originalAssignmentOnly","true"),ORIGINAL).andExpect(status().isConflict());
        act(originalWrite(exact,0,today(ORIGINAL_WRITE),"Asia/Calcutta","Stale school zone")
            .param("originalAssignmentOnly","true"),ORIGINAL).andExpect(status().isConflict());
        assertThat(audits(ORIGINAL_WRITE)).isZero();
        act(get(exact+"/context"),AUTHOR).andExpect(status().isOk())
            .andExpect(header().doesNotExist("X-Eduverse-Lesson-Write-Scope"));
        act(get(exact+"/context").param("originalAssignmentOnly","true"),ORIGINAL).andExpect(status().isOk())
            .andExpect(header().string("X-Eduverse-Lesson-Write-Scope","original-v1"))
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.canDraft").value(true));
        var first=body(exactDraft(ORIGINAL_WRITE,0,"Neutral teaching outline").andExpect(status().isOk())
            .andExpect(header().string("X-Eduverse-Lesson-Write-Scope","original-v1"))
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.revision").value(1)));
        exactDraft(ORIGINAL_WRITE,0,"Stale revision").andExpect(status().isConflict());
        var second=body(exactDraft(ORIGINAL_WRITE,1,"Revised neutral teaching outline").andExpect(status().isOk())
            .andExpect(jsonPath("$.revision").value(2)));
        assertThat(second.get("snapshotId")).isNotEqualTo(first.get("snapshotId"));
        act(get(exact).param("originalAssignmentOnly","true"),ORIGINAL).andExpect(status().isOk())
            .andExpect(header().doesNotExist("X-Eduverse-Lesson-Write-Scope"))
            .andExpect(jsonPath("$.snapshotId").value(second.get("snapshotId").asText()))
            .andExpect(jsonPath("$.objective").value("Revised neutral teaching outline"));
        assertThat(audits(ORIGINAL_WRITE)).isEqualTo(2);
        assertThat(scalar("select count(*) from school_lesson_plan_snapshot where school_id='"+ORIGINAL_WRITE+"'")).isEqualTo(2);
        // The original broad staff route remains usable; opt-in did not
        // reconfigure roles or change the underlying pointer semantics.
        draft(exact,AUTHOR,2,"Existing broad editor").andExpect(status().isOk())
            .andExpect(header().doesNotExist("X-Eduverse-Lesson-Write-Scope")).andExpect(jsonPath("$.revision").value(3));
        assertThat(audits(ORIGINAL_WRITE)).isEqualTo(3);
    }

    @Test
    void originalOnlyWriteRoleLossWhileAuditWaitRollsBackFirstAndRevisedSnapshotsWithoutBroadFallback()throws Exception{
        for(var school:List.of(ORIGINAL_AUDIT_FIRST,ORIGINAL_AUDIT_REVISE)){
            int prior=school.equals(ORIGINAL_AUDIT_FIRST)?0:1;
            String exact=route(school,occurrence);
            if(prior==1)exactDraft(school,0,"Original neutral plan").andExpect(status().isOk());
            try(var blocker=db(); var worker=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);
                long pid;
                try(var s=blocker.createStatement();var r=s.executeQuery("select pg_backend_pid()")){
                    r.next();pid=r.getLong(1);
                }
                try(var s=blocker.createStatement()){s.execute("lock table audit_event in access exclusive mode");}
                var pending=worker.submit(()->exactDraft(school,prior,"Must not survive revoked authority")
                    .andReturn().getResponse().getStatus());
                boolean changed=false;
                try{
                    var deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
                    boolean waiting=false;
                    while(System.nanoTime()<deadline&&!waiting){
                        waiting=scalar("""
                            select count(*) from pg_stat_activity
                            where %s=any(pg_blocking_pids(pid)) and wait_event_type='Lock'
                                and query ilike '%%insert into audit_event%%'
                            """.formatted(pid))>0;
                        if(!waiting)Thread.sleep(20);
                    }
                    assertThat(waiting).isTrue();
                    try(var s=blocker.createStatement()){
                        assertThat(s.executeUpdate("delete from role_permission where school_id='%s' and role_id='%s' and permission='lesson_plans.assigned'"
                            .formatted(school,id(31)))).isOne();
                    }
                    changed=true;
                }finally{
                    if(changed)blocker.commit();else blocker.rollback();
                }
                assertThat(pending.get(30,TimeUnit.SECONDS)).isEqualTo(404);
            }
            // The actor retained academics.read + lesson_plans.draft, so an
            // accidental legacy fallback could have committed after the wait.
            act(get(exact).param("originalAssignmentOnly","true"),ORIGINAL).andExpect(status().isNotFound());
            if(prior==0)act(get(exact),ORIGINAL).andExpect(status().isNotFound());
            else act(get(exact),ORIGINAL).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1))
                .andExpect(jsonPath("$.objective").value("Original neutral plan"));
            assertThat(audits(school)).isEqualTo(prior);
            assertThat(scalar("select count(*) from school_lesson_plan_snapshot where school_id='"+school+"'")).isEqualTo(prior);
            assertThat(scalar("select count(*) from school_lesson_plan_pointer where school_id='"+school+"'")).isEqualTo(prior);
        }
    }

    @Test
    void realV73CoverageAssignAndCancelCannotChangeThePlanOrGrantCoverStaffAccess()throws Exception{
        String exact=route(COVERED,occurrence);
        var first=body(draft(exact,ORIGINAL,0,"Plan a fictional reading exercise").andExpect(status().isOk()));
        String old=act(get(exact),ORIGINAL).andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        var coverProfile=body(act(put(base(COVERED)+"/my-timetable-substitutions/profile")
            .contentType(MediaType.APPLICATION_JSON).content("{\"enabled\":true}"),COVER).andExpect(status().isOk()));
        var path=base(COVERED)+"/academic-years/"+YEAR+"/classes/"+CLASS+"/terms/"+TERM+"/timetable/"+PERIOD+"/substitutions/"+occurrence;
        var saved=body(act(post(path).contentType(MediaType.APPLICATION_JSON)
            .content("{\"candidateId\":\""+coverProfile.get("id").asText()+"\"}"),COVER_DRAFT).andExpect(status().isCreated()));
        var state=path+"/"+saved.get("id").asText()+"/state";
        act(put(state).contentType(MediaType.APPLICATION_JSON).content("{\"state\":\"ASSIGNED\",\"expectedRevision\":0}"),COVER_RELEASE)
            .andExpect(status().isOk()).andExpect(jsonPath("$.state").value("ASSIGNED"));
        act(get(exact+"/context"),COVER).andExpect(status().isNotFound());
        act(get(exact),COVER).andExpect(status().isNotFound());
        act(get(exact).param("originalAssignmentOnly","true"),COVER).andExpect(status().isNotFound());
        act(get(exact+"/context").param("originalAssignmentOnly","true"),COVER).andExpect(status().isNotFound());
        draft(exact,COVER,1,"No access from cover").andExpect(status().isNotFound());
        var during=body(act(get(exact),ORIGINAL).andExpect(status().isOk()));
        assertThat(during).isEqualTo(json.readTree(old));
        act(put(state).contentType(MediaType.APPLICATION_JSON).content("{\"state\":\"CANCELLED\",\"expectedRevision\":1}"),COVER_RELEASE)
            .andExpect(status().isOk()).andExpect(jsonPath("$.state").value("CANCELLED"));
        assertThat(body(act(get(exact),ORIGINAL).andExpect(status().isOk()))).isEqualTo(during);
        act(get(route(COVERED,occurrence.plusDays(7))),ORIGINAL).andExpect(status().isNotFound());
        var edited=body(draft(exact,ORIGINAL,1,"Plan a fictional discussion").andExpect(status().isOk()));
        assertThat(edited.get("snapshotId")).isNotEqualTo(first.get("snapshotId"));
        var next=body(draft(route(COVERED,occurrence.plusDays(7)),ORIGINAL,0,"Plan a separate fictional exercise").andExpect(status().isOk()));
        assertThat(next.get("revision").asInt()).isOne();
        assertThat(scalar("select count(*) from school_lesson_plan_snapshot where school_id='"+COVERED+"'")).isEqualTo(3);
        assertThat(scalar("select count(*) where has_table_privilege('edu_app','school_lesson_plan_snapshot','UPDATE,DELETE')")).isZero();
        assertThat(audits(COVERED)).isEqualTo(3);
    }

    @Test
    void realPublishedCalendarClosureBlocksOnlyItsDatedPlanningAndLeavesExistingSnapshot()throws Exception{
        String exact=route(CLOSED,occurrence);
        publishClosure(CLOSED,OTHER_CLASS,occurrence);
        act(get(exact+"/context"),AUTHOR).andExpect(status().isOk()).andExpect(jsonPath("$.closed").value(false));
        var saved=body(draft(exact,AUTHOR,0,"Outline a fictional math example").andExpect(status().isOk()));
        publishClosure(CLOSED,null,occurrence);
        act(get(exact+"/context"),AUTHOR).andExpect(status().isOk()).andExpect(jsonPath("$.closed").value(true))
            .andExpect(jsonPath("$.canDraft").value(false));
        draft(exact,AUTHOR,1,"Outline a second example").andExpect(status().isLocked());
        act(get(exact),READER).andExpect(status().isOk()).andExpect(jsonPath("$.snapshotId").value(saved.get("snapshotId").asText()));
        act(get(route(CLOSED,occurrence.plusDays(7))+"/context"),AUTHOR).andExpect(status().isOk())
            .andExpect(jsonPath("$.closed").value(false));
        assertThat(audits(CLOSED)).isOne();
    }

    @Test
    void rejectsStaleDayAndSameDateZoneAliasAndSerializesConcurrentFirstWrites()throws Exception{
        String exact=route(RACE,occurrence);
        var date=today(RACE);
        var context=body(act(get(exact+"/context"),ORIGINAL).andExpect(status().isOk()));
        assertThat(context.get("schoolToday").asText()).isEqualTo(date.toString());
        draftRaw(exact,ORIGINAL,0,date.minusDays(1),"Asia/Kolkata","Explain gravity").andExpect(status().isConflict());
        draftRaw(exact,ORIGINAL,0,date,"Asia/Calcutta","Explain gravity").andExpect(status().isConflict());
        draftRaw(exact,ORIGINAL,0,date,"not-a-zone","Explain gravity").andExpect(status().isBadRequest());
        draft(exact,ORIGINAL,0,"Show <b>markup</b>").andExpect(status().isBadRequest());
        draft(route(RACE,occurrence.plusDays(28)),ORIGINAL,0,"Describe a sequence").andExpect(status().isConflict());
        draft(route(RACE,occurrence.minusDays(14)),ORIGINAL,0,"Describe a sequence").andExpect(status().isConflict());
        assertThat(audits(RACE)).isZero();
        try(var workers=Executors.newFixedThreadPool(2)){
            var go=new CountDownLatch(1);
            var first=workers.submit(()->{gate(go);return draft(exact,ORIGINAL,0,"Outline an exercise").andReturn().getResponse().getStatus();});
            var second=workers.submit(()->{gate(go);return draft(exact,AUTHOR,0,"Outline another exercise").andReturn().getResponse().getStatus();});
            go.countDown();
            assertThat(List.of(first.get(10,TimeUnit.SECONDS),second.get(10,TimeUnit.SECONDS))).containsExactlyInAnyOrder(200,409);
        }
        act(get(exact),ORIGINAL).andExpect(status().isOk()).andExpect(jsonPath("$.wrapUp").value(org.hamcrest.Matchers.nullValue()));
        assertThat(audits(RACE)).isOne();
    }

    @Test
    void actualAssignmentLockReproofPreventsRevokedOriginalTeacherFromReadingOrWriting()throws Exception{
        String exact=route(REVOKE,occurrence);
        draft(exact,ORIGINAL,0,"Plan a fictional example").andExpect(status().isOk());
        try(var worker=Executors.newSingleThreadExecutor();var blocker=db()){
            blocker.setAutoCommit(false);
            try(var lock=blocker.prepareStatement("select pg_advisory_xact_lock(hashtextextended(?,0))")){
                lock.setString(1,"eduverse:class-staff:"+REVOKE+":"+YEAR+":"+CLASS+":"+ORIGINAL);lock.executeQuery().close();
            }
            var task=worker.submit(()->draft(exact,ORIGINAL,1,"Revoked edit").andReturn().getResponse().getStatus());
            try{
                var deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(7);
                boolean waiting=false;
                while(System.nanoTime()<deadline&&!waiting){
                    waiting=scalar("""
                        select count(*) from pg_stat_activity where datname=current_database() and usename='edu_app'
                         and wait_event_type='Lock' and query ilike '%classroom_lock%'
                        """)>0;
                    if(!waiting)Thread.sleep(15);
                }
                assertThat(waiting).isTrue();
                try(var s=blocker.createStatement()){
                    s.executeUpdate("delete from class_staff where school_id='%s' and year_id='%s' and class_id='%s' and subject='%s'"
                        .formatted(REVOKE,YEAR,CLASS,ORIGINAL));
                }
            }finally{blocker.commit();}
            assertThat(task.get(10,TimeUnit.SECONDS)).isEqualTo(404);
        }
        act(get(exact),ORIGINAL).andExpect(status().isNotFound());
        act(get(exact+"/context"),ORIGINAL).andExpect(status().isNotFound());
        act(get(exact),READER).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1));
        assertThat(audits(REVOKE)).isOne();
    }

    @Test
    void deterministicSpringGapRepeatedHourAndInteriorTransitionAreNotActionable(){
        var zone=ZoneId.of("America/New_York");
        var spring=LocalDate.of(2026,3,8);
        var fall=LocalDate.of(2026,11,1);
        assertInvalidDst(zone,spring,135,195);
        assertInvalidDst(zone,fall,75,135);
        assertInvalidDst(zone,fall,30,150);
        var path=new LessonPlanPath(CEDAR,YEAR,CLASS,TERM,PERIOD,fall);
        var basis=new LessonPlanOccurrence(7,180,240,fall.minusDays(10),fall.plusDays(10),"Synthetic class","Synthetic subject",ORIGINAL);
        var valid=LessonPlanService.expectedWindow(path,basis,zone,clock(zone,fall));
        assertThat(valid.end()).isAfter(valid.start());
    }

    private static void assertInvalidDst(ZoneId zone,LocalDate date,int start,int end){
        var path=new LessonPlanPath(CEDAR,YEAR,CLASS,TERM,PERIOD,date);
        var basis=new LessonPlanOccurrence(7,start,end,date.minusDays(10),date.plusDays(10),"Synthetic class","Synthetic subject",ORIGINAL);
        assertThatThrownBy(()->LessonPlanService.expectedWindow(path,basis,zone,clock(zone,date)))
            .isInstanceOfSatisfying(ResponseStatusException.class,e->assertThat(e.getStatusCode()).isEqualTo(HttpStatus.BAD_REQUEST));
    }
    private static LessonPlanClock clock(ZoneId zone,LocalDate date){
        var prior=date.minusDays(1);
        return new LessonPlanClock(prior,prior.atTime(12,0).atZone(zone).toOffsetDateTime());
    }
    private void publishClosure(UUID school,UUID cls,LocalDate date)throws Exception{
        String root=base(school)+"/calendar-events";
        var data=json.createObjectNode().put("yearId",YEAR.toString()).put("title","Synthetic closure")
            .put("kind","CLOSURE").put("startsOn",date.toString()).put("endsOn",date.toString());
        if(cls!=null)data.put("classId",cls.toString());
        var draft=body(act(post(root).contentType(MediaType.APPLICATION_JSON).content(data.toString()),CALENDAR)
            .andExpect(status().isCreated()));
        act(put(root+"/"+draft.get("id").asText()+"/state").contentType(MediaType.APPLICATION_JSON)
            .content("{\"state\":\"PUBLISHED\",\"expectedRevision\":0}"),CALENDAR).andExpect(status().isOk());
    }
    private MockHttpServletRequestBuilder originalWrite(String route,int rev,LocalDate day,String zone,String objective){
        var node=json.createObjectNode().put("expectedRevision",rev).put("expectedSchoolDay",day.toString())
            .put("expectedTimezone",zone).put("objective",objective);
        node.putArray("activities").add("Review a fictional chart").add("Compare two examples");
        return put(route).contentType(MediaType.APPLICATION_JSON).content(node.toString());
    }
    private ResultActions exactDraft(UUID school,int revision,String objective)throws Exception{
        return act(originalWrite(route(school,occurrence),revision,today(school),"Asia/Kolkata",objective)
            .param("originalAssignmentOnly","true"),ORIGINAL);
    }
    private ResultActions draft(String route,String actor,int rev,String objective)throws Exception{
        return draftRaw(route,actor,rev,today(UUID.fromString(route.split("/")[4])),"Asia/Kolkata",objective);
    }
    private ResultActions draftRaw(String route,String actor,int rev,LocalDate day,String zone,String objective)throws Exception{
        var node=json.createObjectNode().put("expectedRevision",rev).put("expectedSchoolDay",day.toString())
            .put("expectedTimezone",zone).put("objective",objective);
        node.putArray("activities").add("Review a fictional chart").add("Compare two examples");
        return act(put(route).contentType(MediaType.APPLICATION_JSON).content(node.toString()),actor);
    }
    private ResultActions act(MockHttpServletRequestBuilder request,String actor)throws Exception{
        return mvc.perform(request.with(jwt().jwt(j->j.subject(actor))));
    }
    private JsonNode body(ResultActions actions)throws Exception{return json.readTree(actions.andReturn().getResponse().getContentAsString());}
    private static void gate(CountDownLatch gate)throws Exception{if(!gate.await(5,TimeUnit.SECONDS))throw new AssertionError("Synthetic gate not released");}
    private static String base(UUID school){return "/api/v1/schools/"+school;}
    private static String route(UUID school,LocalDate day){return route(school,CLASS,PERIOD,day);}
    private static String route(UUID school,UUID cls,UUID period,LocalDate day){
        return base(school)+"/academic-years/"+YEAR+"/classes/"+cls+"/terms/"+TERM+"/timetable/"+period+"/lesson-plans/"+day;
    }
    private static UUID id(int tail){return UUID.fromString("aa830000-0000-0000-0000-%012x".formatted(tail));}
    private static LocalDate today(UUID school)throws Exception{
        try(var c=db();var s=c.createStatement();var r=s.executeQuery("select (clock_timestamp() at time zone timezone)::date from school where id='"+school+"'")){
            if(!r.next())throw new AssertionError("Missing synthetic school");return r.getObject(1,LocalDate.class);
        }
    }
    private static long audits(UUID school)throws Exception{
        return scalar("select count(*) from audit_event where school_id='%s' and action='curriculum.lesson-plan.drafted'".formatted(school));
    }
    private static long scalar(String sql)throws Exception{
        try(var c=db();var s=c.createStatement();var r=s.executeQuery(sql)){r.next();return r.getLong(1);}
    }
    private static void execute(String sql)throws Exception{try(var c=db();var s=c.createStatement()){s.execute(sql);}}
    private static java.sql.Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static void enable(UUID school,String module)throws Exception{
        execute("insert into school_module_setting(school_id,module_key,enabled,revision) values('%s','%s',true,1)".formatted(school,module));
    }
    private static void grant(UUID school,UUID role,String actor,String... permissions)throws Exception{
        execute("insert into school_membership(school_id,subject) values('%s','%s')".formatted(school,actor));
        execute("insert into school_role(school_id,id,label) values('%s','%s','Synthetic lesson %s')".formatted(school,role,actor));
        execute("insert into membership_role values('%s','%s','%s')".formatted(school,actor,role));
        for(String permission:permissions)execute("insert into role_permission values('%s','%s','%s')".formatted(school,role,permission));
    }
}
