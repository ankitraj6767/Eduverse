package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.nio.charset.StandardCharsets;
import java.sql.Connection;
import java.sql.DriverManager;
import java.time.OffsetDateTime;
import java.util.ArrayList;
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
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest(properties={"eduverse.scheduled-report-release=true","eduverse.scheduled-report-release-delay-ms=600000"})
@AutoConfigureMockMvc
@Import(ReportCardAvailabilityTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class ReportCardAvailabilityTest {
    private static final UUID MAIN=id(1),OFF=id(2),LEGACY=id(3),RACE=id(4),OVERFLOW=id(5),SCHEDULED=id(6),EXAMS=id(7),OTHER=id(8);
    private static final UUID DETAIL_WITHDRAW=id(9),DETAIL_REVOKE=id(19);
    private static final UUID YEAR=id(10),TERM=id(11),CLS=id(12),STUDENT=id(13),PEER_LEARNER=id(14),TEMPLATE=id(15),ROLE=id(16),
        EXAM=id(17),SUBJECT=id(18);
    private static final String OP="synthetic-signal-operator",GUARD="synthetic-signal-guardian",LATE="synthetic-signal-late",
        SIDE="synthetic-signal-sibling-control",LEARN="synthetic-signal-learner";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @Autowired ReportCardScheduleService scheduler;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder decoder(){return bearer->{throw new JwtException("Synthetic injected principals only");};}
    }

    @BeforeAll
    void seed()throws Exception{
        for(var school:List.of(MAIN,OFF,LEGACY,RACE,OVERFLOW,SCHEDULED,EXAMS,OTHER,DETAIL_WITHDRAW,DETAIL_REVOKE)){
            execute("""
                insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                    values('%1$s','report-signal-%2$s','Synthetic signal school','#164E63','UTC','en-IN',false);
                insert into school_module_setting(school_id,module_key,enabled,revision) values
                    ('%1$s','attendance',true,1),('%1$s','exams',true,1);
                insert into academic_year(school_id,id,label,starts_on,ends_on)
                    values('%1$s','%3$s','Synthetic year','2025-01-01','2025-12-31');
                insert into academic_term(school_id,year_id,id,label,starts_on,ends_on)
                    values('%1$s','%3$s','%4$s','Synthetic term','2025-01-01','2025-06-30');
                insert into academic_class(school_id,year_id,id,label,section)
                    values('%1$s','%3$s','%5$s','Synthetic class','A');
                insert into student(school_id,id,student_number,display_name)
                    values('%1$s','%6$s','SYN-SIGNAL','Synthetic private learner'),('%1$s','%7$s','SYN-PEER','Synthetic peer');
                insert into student_placement(school_id,year_id,student_id,class_id)
                    values('%1$s','%3$s','%6$s','%5$s'),('%1$s','%3$s','%7$s','%5$s');
                insert into report_card_template(school_id,id,template_key,label,version)
                    values('%1$s','%8$s','availability','Synthetic report',1);
                insert into report_card_template_section values('%1$s','%8$s',1,'%9$s','Synthetic section');
                """.formatted(school,school.toString().substring(34),YEAR,TERM,CLS,STUDENT,PEER_LEARNER,TEMPLATE,
                    school.equals(EXAMS)?"EXAM_RESULTS":"ATTENDANCE_SUMMARY"));
            if(!school.equals(OFF)) enable(school,true,1);
            for(String actor:List.of(OP,GUARD,LATE,SIDE,LEARN))
                execute("insert into school_membership(school_id,subject) values('%s','%s')".formatted(school,actor));
            grant(school);
            if(school.equals(DETAIL_REVOKE))
                for(var permission:List.of("students.guardians.manage","students.read"))
                    execute("insert into role_permission values ('%s','%s','%s')".formatted(school,ROLE,permission));
            guardian(school,STUDENT,GUARD);
            guardian(school,PEER_LEARNER,SIDE);
            execute("insert into student_account(school_id,student_id,subject) values('%s','%s','%s')".formatted(school,STUDENT,LEARN));
        }
        execute("""
            insert into academic_subject(school_id,year_id,id,code,label) values('%1$s','%2$s','%3$s','MATH','Synthetic subject');
            insert into exam_session(school_id,year_id,term_id,class_id,subject_id,id,title,exam_on,starts_minute,ends_minute,state)
                values('%1$s','%2$s','%4$s','%5$s','%3$s','%6$s','Synthetic exam','2025-04-01',540,600,'PUBLISHED');
            insert into exam_mark_policy(school_id,exam_id,maximum_points) values('%1$s','%6$s',100);
            """.formatted(EXAMS,YEAR,SUBJECT,TERM,CLS,EXAM));
    }

    @Test
    void learnerAndExactAtReleaseGuardianSeeOnePrivateSignalOnly()throws Exception{
        mvc.perform(get(availability(MAIN))).andExpect(status().isUnauthorized());
        req(get(availability(MAIN)),OP,null).andExpect(status().isNotFound());
        req(get(childRoute(MAIN,STUDENT)),SIDE,null).andExpect(status().isNotFound());
        signals(MAIN,GUARD,STUDENT,0,0);
        draft(MAIN,0);
        transition(MAIN,"APPROVE",0,1);
        assertThat(events(MAIN)).isZero();
        signals(MAIN,LEARN,null,0,0);
        transition(MAIN,"RELEASE",1,1);
        assertThat(events(MAIN)).isOne();
        assertThat(recipients(MAIN)).isEqualTo(2);
        long auditBefore=audits(MAIN);
        signals(MAIN,LEARN,null,1,1);
        signals(MAIN,GUARD,STUDENT,1,1);
        signals(MAIN,GUARD,STUDENT,1,1);
        signals(OTHER,GUARD,STUDENT,0,0);
        signals(MAIN,SIDE,PEER_LEARNER,0,0);
        assertThat(audits(MAIN)).isEqualTo(auditBefore);
        guardian(MAIN,STUDENT,LATE);
        signals(MAIN,LATE,STUDENT,0,0);
        req(get(family(MAIN)+"/children/"+STUDENT),LATE,null).andExpect(status().isOk()).andExpect(jsonPath("$.version").value(1));
        req(get(school(MAIN)+"/my-report-cards/children/"+STUDENT),GUARD,null).andExpect(status().isOk())
            .andExpect(jsonPath("$[0].version").value(1));
        execute("update guardian_relationship set revoked_at=now() where school_id='%s' and student_id='%s' and subject='%s'"
            .formatted(MAIN,STUDENT,GUARD));
        req(get(childRoute(MAIN,STUDENT)),GUARD,null).andExpect(status().isNotFound());
        signals(MAIN,LEARN,null,1,1);

        // Legacy report delivery still works on the same version; a repeated signal does not.
        transition(MAIN,"WITHDRAW",2,1);
        signals(MAIN,LEARN,null,0,0);
        transition(MAIN,"RELEASE",3,1);
        signals(MAIN,LEARN,null,0,0);
        req(get(family(MAIN)),LEARN,null).andExpect(status().isOk()).andExpect(jsonPath("$.version").value(1));
        assertThat(events(MAIN)).isOne();
        draft(MAIN,1);
        transition(MAIN,"APPROVE",4,2);
        signals(MAIN,LEARN,null,0,0);
        transition(MAIN,"RELEASE",5,2);
        signals(MAIN,LATE,STUDENT,1,2);
        signals(MAIN,LEARN,null,1,2);
        assertThat(events(MAIN)).isEqualTo(2);
    }

    @Test
    void toggleAndLegacyNeverBackfillOrRepeatSuppressedFirstRelease()throws Exception {
        releaseFirst(OFF);
        signals(OFF,LEARN,null,0,0);
        assertThat(events(OFF)).isOne();
        assertThat(recipients(OFF)).isZero();
        enable(OFF,true,1);
        signals(OFF,LEARN,null,0,0);
        transition(OFF,"WITHDRAW",2,1);
        transition(OFF,"RELEASE",3,1);
        signals(OFF,LEARN,null,0,0);
        draft(OFF,1);
        transition(OFF,"APPROVE",4,2);
        transition(OFF,"RELEASE",5,2);
        signals(OFF,LEARN,null,1,2);
        enable(OFF,false,2);
        signals(OFF,LEARN,null,0,0);
        enable(OFF,true,3);
        signals(OFF,LEARN,null,0,0);
        req(get(family(OFF)),LEARN,null).andExpect(status().isOk()).andExpect(jsonPath("$.version").value(2));

        // The migration marks genuine pre-installation revisions ineligible; emulate that exact persisted row in the fixture.
        draft(LEGACY,0);
        execute("update school_report_card_revision set signal_eligible=false where school_id='"+LEGACY+"'");
        transition(LEGACY,"APPROVE",0,1);transition(LEGACY,"RELEASE",1,1);
        signals(LEGACY,GUARD,STUDENT,0,0);
        assertThat(events(LEGACY)).isZero();
        req(get(family(LEGACY)),LEARN,null).andExpect(status().isOk());
    }

    @Test
    void notYetCommittedGuardianDoesNotGainHistoricalSignalEvenWithOldTimestamp()throws Exception {
        draft(RACE,0);transition(RACE,"APPROVE",0,1);
        try(var blocker=db();var pool=Executors.newFixedThreadPool(2)){
            blocker.setAutoCommit(false);
            try(var s=blocker.createStatement()){
                s.execute(guardianSql(RACE,STUDENT,LATE));
            }
            try{
                var go=new CountDownLatch(1);
                var a=pool.submit(()->{gate(go);return statusOf(act(RACE,"RELEASE",1,1));});
                var b=pool.submit(()->{gate(go);return statusOf(act(RACE,"RELEASE",1,1));});
                go.countDown();
                assertThat(List.of(a.get(10,TimeUnit.SECONDS),b.get(10,TimeUnit.SECONDS))).containsExactlyInAnyOrder(200,409);
            }finally{blocker.commit();}
        }
        signals(RACE,LATE,STUDENT,0,0);
        signals(RACE,GUARD,STUDENT,1,1);
        assertThat(events(RACE)).isOne();
        assertThat(recipients(RACE)).isEqualTo(2);
        // A future trusted relink/generation change would not regain a captured signal.
        execute("update guardian_relationship set verified_at=verified_at+interval '1 minute' where school_id='%s' and subject='%s'"
            .formatted(RACE,GUARD));
        signals(RACE,GUARD,STUDENT,0,0);
    }

    @Test
    void recipientOverflowDoesNotBlockValidReleaseOrPickPartialAudience()throws Exception{
        for(int i=0;i<16;i++){
            var actor="synthetic-overflow-guardian-"+i;
            execute("insert into school_membership(school_id,subject) values('%s','%s')".formatted(OVERFLOW,actor));
            guardian(OVERFLOW,STUDENT,actor);
        }
        releaseFirst(OVERFLOW);
        assertThat(events(OVERFLOW)).isOne();
        assertThat(recipients(OVERFLOW)).isZero();
        signals(OVERFLOW,LEARN,null,0,0);
        signals(OVERFLOW,GUARD,STUDENT,0,0);
        req(get(family(OVERFLOW)),LEARN,null).andExpect(status().isOk());
    }

    @Test
    void scheduledReleaseAndSourceAvailabilityUseExistingGates()throws Exception{
        draft(SCHEDULED,0);transition(SCHEDULED,"APPROVE",0,1);
        String plan="""
            {"version":1,"expectedReviewRevision":1,"expectedScheduleRevision":0,"publishAt":"%s"}
            """.formatted(OffsetDateTime.now().plusHours(1).truncatedTo(java.time.temporal.ChronoUnit.MICROS));
        req(put(report(SCHEDULED)+"/schedule"),OP,plan).andExpect(status().isOk());
        signals(SCHEDULED,LEARN,null,0,0);
        execute("update school_report_card_schedule set publish_at=now()-interval '1 minute' where school_id='"+SCHEDULED+"'");
        assertThat(scheduler.next(SCHEDULED)).isTrue();
        assertThat(scheduler.next(SCHEDULED)).isFalse();
        signals(SCHEDULED,LEARN,null,1,1);

        var mark=school(EXAMS)+"/exam-sessions/"+EXAM+"/students/"+STUDENT+"/mark";
        req(put(mark),OP,"{\"status\":\"SCORED\",\"points\":71,\"expectedRevision\":0}").andExpect(status().isOk());
        req(put(mark+"/state"),OP,"{\"action\":\"APPROVE\",\"expectedRevision\":1,\"version\":1}").andExpect(status().isOk());
        req(put(mark+"/state"),OP,"{\"action\":\"RELEASE\",\"expectedRevision\":2,\"version\":1}").andExpect(status().isOk());
        releaseFirst(EXAMS);
        signals(EXAMS,LEARN,null,1,1);
        execute("update school_module_setting set enabled=false,revision=2 where school_id='"+EXAMS+"' and module_key='exams'");
        signals(EXAMS,LEARN,null,0,0);
        execute("update school_module_setting set enabled=true,revision=3 where school_id='"+EXAMS+"' and module_key='exams'");
        signals(EXAMS,LEARN,null,1,1);
        req(put(mark+"/state"),OP,"{\"action\":\"WITHDRAW\",\"expectedRevision\":3,\"version\":1}").andExpect(status().isOk());
        signals(EXAMS,LEARN,null,0,0);
        req(get(family(EXAMS)),LEARN,null).andExpect(status().isNotFound());
    }

    @Test
    void guardianJsonRechecksCurrentReleaseAndRelationshipAfterSelectingSnapshot()throws Exception{
        for(var school:List.of(DETAIL_WITHDRAW,DETAIL_REVOKE)){
            releaseFirst(school);
            long before=audits(school);
            var path=family(school)+"/children/"+STUDENT;
            req(get(path),GUARD,null).andExpect(status().isOk()).andExpect(jsonPath("$.version").value(1));
            String listedCursor=null;
            if(school.equals(DETAIL_REVOKE)){
                // Retain the originally deliverable exact selector, not a wrong or freshly minted one.
                var rows=json.readTree(req(get(school(school)+"/my-report-cards/children/"+STUDENT),GUARD,null)
                    .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                    .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].version").value(1))
                    .andExpect(jsonPath("$[0].yearId").value(YEAR.toString()))
                    .andExpect(jsonPath("$[0].termId").value(TERM.toString()))
                    .andReturn().getResponse().getContentAsString());
                listedCursor=UUID.fromString(rows.get(0).path("cursor").asText()).toString();
                req(exactGuardianReport(path,listedCursor),GUARD,null).andExpect(status().isOk())
                    .andExpect(header().string("Cache-Control","no-store"))
                    .andExpect(jsonPath("$.version").value(1))
                    .andExpect(jsonPath("$.studentName").value("Synthetic private learner"));
                assertGuardianPdfBeforeRevoke(path,listedCursor);
            }
            try(var workers=Executors.newFixedThreadPool(2);var blocker=db()){
                blocker.setAutoCommit(false);
                int blockerPid;
                try(var id=blocker.createStatement();var row=id.executeQuery("select pg_backend_pid()")){
                    assertThat(row.next()).isTrue();
                    blockerPid=row.getInt(1);
                }
                try(var lock=blocker.prepareStatement("select pg_advisory_xact_lock(hashtextextended(?,0))")){
                    lock.setString(1,"eduverse:school-module:"+school+":attendance");
                    lock.executeQuery().close();
                }
                var pending=workers.submit(()->req(get(path),GUARD,null).andReturn().getResponse());
                try{
                    // Exact waited-for PID, not elapsed time: this GET selected v1 and reached source validation.
                    awaitBlockedDetail(blockerPid);
                    assertThat(pending.isDone()).isFalse();
                    workers.submit(()->{
                        if(school.equals(DETAIL_WITHDRAW))transition(school,"WITHDRAW",2,1);
                        else req(delete(school(school)+"/students/"+STUDENT+"/guardians"),OP,
                                "{\"subject\":\""+GUARD+"\"}").andExpect(status().isNoContent());
                        return null;
                    }).get(10,TimeUnit.SECONDS);
                }finally{blocker.rollback();}
                var refusal=pending.get(10,TimeUnit.SECONDS);
                assertThat(refusal.getStatus()).isEqualTo(404);
                assertThat(refusal.getHeader("Cache-Control")).isEqualTo("no-store");
                var denied=json.readTree(refusal.getContentAsString());
                assertThat(denied.has("studentName")).isFalse();
                assertThat(denied.has("version")).isFalse();
            }
            req(get(path),GUARD,null).andExpect(status().isNotFound());
            if(school.equals(DETAIL_REVOKE)){
                req(exactGuardianReport(path,listedCursor),GUARD,null).andExpect(status().isNotFound())
                    .andExpect(header().string("Cache-Control","no-store"))
                    .andExpect(jsonPath("$.version").doesNotExist())
                    .andExpect(jsonPath("$.studentName").doesNotExist())
                    .andExpect(jsonPath("$.attendance").doesNotExist())
                    .andExpect(jsonPath("$.teacherRemarks").doesNotExist());
                var refusedPdf=req(exactGuardianPdf(path,listedCursor),GUARD,null)
                    .andExpect(status().isNotFound())
                    .andExpect(header().doesNotExist("Content-Disposition"))
                    .andExpect(header().doesNotExist("X-Eduverse-Report-Selection"))
                    .andReturn().getResponse();
                var refusedType=refusedPdf.getContentType();
                if(refusedType!=null)
                    assertThat(MediaType.parseMediaType(refusedType).isCompatibleWith(MediaType.APPLICATION_PDF)).isFalse();
                assertThat(new String(refusedPdf.getContentAsByteArray(),StandardCharsets.ISO_8859_1))
                    .doesNotContain("%PDF-","Synthetic private learner");
                req(get(family(school)),LEARN,null).andExpect(status().isOk()).andExpect(jsonPath("$.version").value(1));
                assertThat(exactRevocationAudits(school)).isOne();
            }
            assertThat(audits(school)).isEqualTo(before+1); // only the independent transition wrote audit
        }
    }

    private static MockHttpServletRequestBuilder exactGuardianReport(String path,String cursor){
        return get(path+"/exact").header("X-Eduverse-Report-Cursor",cursor).header("X-Eduverse-Report-Version","1");
    }

    private static MockHttpServletRequestBuilder exactGuardianPdf(String path,String cursor){
        return get(path+"/pdf").param("version","1")
            .header("X-Eduverse-Report-Cursor",cursor).header("X-Eduverse-Report-Version","1");
    }

    private void assertGuardianPdfBeforeRevoke(String path,String cursor)throws Exception{
        var response=req(exactGuardianPdf(path,cursor),GUARD,null);
        String fonts=System.getenv("EDU_REPORT_PDF_FONT_DIR");
        if(fonts==null||fonts.isBlank()){
            // The exact selection is eligible, but this local environment cannot render it.
            response.andExpect(status().isServiceUnavailable())
                .andExpect(header().doesNotExist("Content-Disposition"))
                .andExpect(header().doesNotExist("X-Eduverse-Report-Selection"));
            return;
        }
        var pdf=response.andExpect(status().isOk()).andExpect(content().contentType(MediaType.APPLICATION_PDF))
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(header().string("X-Content-Type-Options","nosniff"))
            .andExpect(header().string("X-Eduverse-Report-Selection","exact-v1"))
            .andReturn().getResponse();
        assertThat(pdf.getHeader("Content-Disposition")).startsWith("attachment;");
        assertThat(new String(pdf.getContentAsByteArray(),StandardCharsets.ISO_8859_1)).startsWith("%PDF-");
    }

    private static long exactRevocationAudits(UUID school)throws Exception{
        try(var observer=db();var q=observer.prepareStatement("""
            select count(*) from audit_event where school_id=? and actor_subject=?
                and action='school.guardian.revoked' and resource_id=? and target_subject=?
            """)){
            q.setObject(1,school);
            q.setString(2,OP);
            q.setObject(3,STUDENT);
            q.setString(4,GUARD);
            try(var rows=q.executeQuery()){
                assertThat(rows.next()).isTrue();
                return rows.getLong(1);
            }
        }
    }

    private static void awaitBlockedDetail(int blockerPid)throws Exception{
        var deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(7);
        try(var observer=db();var q=observer.prepareStatement("""
            select exists(select 1 from pg_stat_activity
                where datname=current_database() and usename='edu_app' and wait_event_type='Lock'
                  and query ilike '%as module_lock%' and ?=any(pg_blocking_pids(pid)))
            """)){
            q.setInt(1,blockerPid);
            while(System.nanoTime()<deadline){
                try(var rows=q.executeQuery()){
                    if(rows.next()&&rows.getBoolean(1))return;
                }
                Thread.sleep(15);
            }
        }
        throw new AssertionError("Synthetic guardian read never reached the configured source lock.");
    }

    private void signals(UUID school,String actor,UUID child,int count,long knownVersion)throws Exception{
        var data=json.readTree(req(get(child==null?availability(school):childRoute(school,child)),actor,null)
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andReturn().getResponse().getContentAsString());
        assertThat(data.isArray()).isTrue();
        assertThat(data.size()).isEqualTo(count);
        if(count==0)return;
        JsonNode one=data.get(0);
        var names=new ArrayList<String>();one.fieldNames().forEachRemaining(names::add);
        assertThat(names).containsExactlyInAnyOrder("yearId","termId","version");
        assertThat(one.get("yearId").asText()).isEqualTo(YEAR.toString());
        assertThat(one.get("termId").asText()).isEqualTo(TERM.toString());
        assertThat(one.get("version").asLong()).isEqualTo(knownVersion);
    }
    private void releaseFirst(UUID school)throws Exception{draft(school,0);transition(school,"APPROVE",0,1);transition(school,"RELEASE",1,1);}
    private void draft(UUID school,long rev)throws Exception{
        req(put(report(school)),OP,"{\"templateId\":\"%s\",\"expectedRevision\":%d}".formatted(TEMPLATE,rev)).andExpect(status().isOk());
    }
    private void transition(UUID school,String state,long rev,long version)throws Exception{act(school,state,rev,version).andExpect(status().isOk());}
    private ResultActions act(UUID school,String state,long rev,long version)throws Exception{
        return req(put(report(school)+"/review"),OP,"{\"action\":\"%s\",\"expectedReviewRevision\":%d,\"version\":%d}"
            .formatted(state,rev,version));
    }
    private ResultActions req(MockHttpServletRequestBuilder req,String actor,String body)throws Exception{
        if(body!=null)req.contentType(MediaType.APPLICATION_JSON).content(body);
        return mvc.perform(req.with(jwt().jwt(j->j.subject(actor))));
    }
    private static long events(UUID school)throws Exception{return scalar("select count(*) from school_report_release_signal where school_id='"+school+"'");}
    private static long recipients(UUID school)throws Exception{return scalar("select count(*) from school_report_signal_recipient where school_id='"+school+"'");}
    private static long audits(UUID school)throws Exception{return scalar("select count(*) from audit_event where school_id='"+school+"'");}
    private static String school(UUID s){return "/api/v1/schools/"+s;}
    private static String root(UUID s){return school(s)+"/academic-years/"+YEAR+"/terms/"+TERM;}
    private static String report(UUID s){return root(s)+"/students/"+STUDENT+"/report-card";}
    private static String family(UUID s){return root(s)+"/my-report-card";}
    private static String availability(UUID s){return school(s)+"/my-report-card-availability";}
    private static String childRoute(UUID school,UUID child){return availability(school)+"/children/"+child;}
    private static UUID id(int n){return UUID.fromString("aa060000-0000-0000-0000-%012x".formatted(n));}
    private static int statusOf(ResultActions result)throws Exception{return result.andReturn().getResponse().getStatus();}
    private static void gate(CountDownLatch start)throws Exception{
        if(!start.await(5,TimeUnit.SECONDS))throw new AssertionError("Synthetic race start missing");
    }
    private static Connection db()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),
        System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static void execute(String sql)throws Exception{try(var c=db();var s=c.createStatement()){s.execute(sql);}}
    private static long scalar(String sql)throws Exception{try(var c=db();var s=c.createStatement();var r=s.executeQuery(sql)){r.next();return r.getLong(1);}}
    private static void guardian(UUID school,UUID child,String actor)throws Exception{execute(guardianSql(school,child,actor));}
    private static String guardianSql(UUID school,UUID child,String actor){
        return "insert into guardian_relationship(school_id,student_id,subject,verified_at) values('%s','%s','%s','2025-01-01T00:00:00Z')"
            .formatted(school,child,actor);
    }
    private static void enable(UUID school,boolean enabled,long revision)throws Exception{
        execute("""
            insert into school_module_setting(school_id,module_key,enabled,revision) values('%s','report_availability',%s,%d)
            on conflict(school_id,module_key) do update set enabled=excluded.enabled,revision=excluded.revision
            """.formatted(school,enabled,revision));
    }
    private static void grant(UUID school)throws Exception{
        execute("insert into school_role(school_id,id,label) values('%s','%s','Synthetic signal operator')".formatted(school,ROLE));
        execute("insert into membership_role values('%s','%s','%s')".formatted(school,OP,ROLE));
        for(String p:List.of("academics.manage","reports.cards.draft","reports.cards.approve","reports.cards.publish",
            "exams.manage","exams.marks.enter","exams.marks.approve","exams.marks.publish"))
            execute("insert into role_permission values('%s','%s','%s')".formatted(school,ROLE,p));
    }
}
