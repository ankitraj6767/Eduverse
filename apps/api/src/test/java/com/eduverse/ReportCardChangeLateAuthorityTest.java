package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.autoconfigure.web.servlet.MockMvcPrint;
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

/** Immediate report review state only; no scheduled or external delivery. */
@SpringBootTest
@AutoConfigureMockMvc(print=MockMvcPrint.NONE,printOnlyOnFailure=false)
@Import(ReportCardChangeLateAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class ReportCardChangeLateAuthorityTest {
    private static final UUID YEAR=id(1), CLASS=id(2), TERM=id(3), STUDENT=id(4), TEMPLATE=id(5);
    private static final String ACTOR="synthetic-report-late-reviewer", DRAFTER="synthetic-report-late-drafter",
        PREPARER="synthetic-report-late-preparer", GUARDIAN="synthetic-report-late-guardian";
    private static final String APPROVE="reports.cards.approve", PUBLISH="reports.cards.publish", MANAGE="academics.manage";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic report late authority");};}}
    enum Action {
        APPROVAL("APPROVE",APPROVE,0,false),
        RELEASE("RELEASE",PUBLISH,1,false),
        WITHDRAW("WITHDRAW",PUBLISH,2,true);
        final String name,permission;final int expected;final boolean wasReleased;
        Action(String name,String permission,int expected,boolean wasReleased){
            this.name=name;this.permission=permission;this.expected=expected;this.wasReleased=wasReleased;
        }
    }
    record Fixture(UUID school,UUID role,UUID card) {
        String root(){return "/api/v1/schools/"+school;}
        String term(){return root()+"/academic-years/"+YEAR+"/terms/"+TERM;}
        String cardPath(){return term()+"/students/"+STUDENT+"/report-card";}
        String family(){return term()+"/my-report-card/children/"+STUDENT;}
        String availability(){return root()+"/my-report-card-availability/children/"+STUDENT;}
    }

    @Test void lateApprovalRollsBackExactReviewAndAuditAfterCurrentAuthorityLoss()throws Exception{
        verifyLoss(Action.APPROVAL);
    }
    @Test void lateFirstReleaseRollsBackReviewSignalRecipientsAuditAndPrivateFamilyVisibility()throws Exception{
        verifyLoss(Action.RELEASE);
    }
    @Test void lateWithdrawalPreservesExistingReleaseSignalAuditAndExactLinkedFamilyView()throws Exception{
        verifyLoss(Action.WITHDRAW);
    }

    @Test void lateManagerLossStillAllowsExactCurrentlyAssignedPublisher()throws Exception{
        // The existing access rule is manager OR exact current class staff, not both.
        var f=fixture(Action.RELEASE,true,true);
        assertThat(family(f,false)).isNull();
        assertThat(availability(f).size()).isZero();
        try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            exec(blocker,"lock table audit_event in access exclusive mode");
            var pending=pool.submit(()->change(f,ACTOR,Action.RELEASE).andReturn().getResponse());
            try{
                await(blocker,"insert into audit_event");
                lose(f,MANAGE);
            }finally{blocker.rollback();}
            var response=pending.get(30,TimeUnit.SECONDS);
            assertThat(response.getStatus()).isEqualTo(200);
            var review=json.readTree(response.getContentAsString()).path("review");
            assertThat(review.path("reviewRevision").asInt()).isEqualTo(2);
            assertThat(review.path("releasedVersion").asInt()).isEqualTo(1);
        }
        assertThat(family(f,true).path("studentName").asText()).isEqualTo("Synthetic report learner");
        assertThat(availability(f).size()).isEqualTo(1);
        try(var c=db()){
            assertThat(count(c,"select count(*) from audit_event where school_id=? and action='reports.cards.release' and actor_subject=? and resource_id=? and target_resource_id=?",
                f.school(),ACTOR,f.card(),STUDENT)).isEqualTo(1);
            assertThat(count(c,"select count(*) from school_report_release_signal where school_id=? and card_id=? and report_version=1 and opt_in_revision=1",f.school(),f.card())).isEqualTo(1);
            assertThat(count(c,"select count(*) from school_report_signal_recipient where school_id=? and card_id=? and report_version=1 and recipient_kind='GUARDIAN' and recipient_subject=?",f.school(),f.card(),GUARDIAN)).isEqualTo(1);
        }
    }

    private void verifyLoss(Action action)throws Exception{
        // Exact same resource IDs are used in the peer school; its own
        // independently released report and notice must stay visible.
        var peer=fixture(Action.WITHDRAW,false,true);
        var peerCard=family(peer,true);
        var peerNotice=availability(peer);
        var peerBefore=snapshot(peer);
        for(String lost:List.of(action.permission,"membership",MANAGE)){
            boolean managerOnly=lost.equals(MANAGE);
            var f=fixture(action,managerOnly,!managerOnly);
            var previousFamily=family(f,action.wasReleased);
            var previousNotice=availability(f);
            assertThat(previousNotice.size()).isEqualTo(action.wasReleased?1:0);
            var before=snapshot(f);
            try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);
                // The exact review mutation, and first-release signal/recipient
                // capture when applicable, precede this blocked audit INSERT.
                exec(blocker,"lock table audit_event in access exclusive mode");
                var pending=pool.submit(()->change(f,ACTOR,action).andReturn().getResponse());
                try{
                    await(blocker,"insert into audit_event");
                    lose(f,lost);
                }finally{blocker.rollback();}
                var response=pending.get(30,TimeUnit.SECONDS);
                assertThat(response.getStatus()).isEqualTo(managerOnly?404:403);
                assertThat(response.getContentAsString()).doesNotContain("Synthetic report learner","recordedDays","releasedVersion");
            }
            assertThat(snapshot(f)).isEqualTo(before);
            assertThat(family(f,action.wasReleased)).isEqualTo(previousFamily);
            assertThat(availability(f)).isEqualTo(previousNotice);
            assertThat(snapshot(peer)).isEqualTo(peerBefore);
            assertThat(family(peer,true)).isEqualTo(peerCard);
            assertThat(availability(peer)).isEqualTo(peerNotice);
        }
    }

    private ResultActions change(Fixture f,String actor,Action action)throws Exception{
        return mvc.perform(put(f.cardPath()+"/review").with(jwt().jwt(j->j.subject(actor)))
            .contentType(MediaType.APPLICATION_JSON).content(json.writeValueAsBytes(Map.of("action",action.name,
                "version",1,"expectedReviewRevision",action.expected))));
    }
    private JsonNode family(Fixture f,boolean visible)throws Exception{
        var result=mvc.perform(get(f.family()).with(jwt().jwt(j->j.subject(GUARDIAN))))
            .andExpect(status().is(visible?200:404)).andExpect(header().string("Cache-Control","no-store"));
        if(!visible)return null;
        return json.readTree(result.andReturn().getResponse().getContentAsString());
    }
    private JsonNode availability(Fixture f)throws Exception{
        return json.readTree(mvc.perform(get(f.availability()).with(jwt().jwt(j->j.subject(GUARDIAN))))
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store")).andReturn().getResponse().getContentAsString());
    }
    private Fixture fixture(Action action,boolean manager,boolean assigned)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            LocalDate today;
            try(var p=c.prepareStatement("select (clock_timestamp() at time zone 'UTC')::date");var rows=p.executeQuery()){
                rows.next();today=rows.getObject(1,LocalDate.class);
            }
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic report late scope','#164E63','UTC','en-IN',false)",school,"synthetic-report-late-"+school);
            exec(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',?,?)",school,YEAR,today.minusDays(90),today.plusDays(90));
            exec(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A')",school,YEAR,CLASS);
            exec(c,"insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values (?,?,?,'Synthetic term',?,?)",school,YEAR,TERM,today.minusDays(60),today.plusDays(60));
            exec(c,"insert into student(school_id,id,student_number,display_name) values (?,?,'SYN-REPORT-LATE','Synthetic report learner')",school,STUDENT);
            exec(c,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,YEAR,STUDENT,CLASS);
            exec(c,"insert into class_attendance(school_id,year_id,class_id,session_date,student_id,status,revision) values (?,?,?,?,?,'PRESENT',1)",
                school,YEAR,CLASS,today.minusDays(2),STUDENT);
            exec(c,"insert into report_card_template(school_id,id,template_key,label,version) values (?,?,'synthetic-report-late','Synthetic report',1)",school,TEMPLATE);
            exec(c,"insert into report_card_template_section(school_id,template_id,position,section_key,heading) values (?,?,1,'ATTENDANCE_SUMMARY','Attendance')",school,TEMPLATE);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'report_availability',true,1)",school);
            grant(c,school,DRAFTER,UUID.randomUUID(),true,"reports.cards.draft");
            grant(c,school,PREPARER,UUID.randomUUID(),false,APPROVE,PUBLISH,MANAGE);
            if(manager)grant(c,school,ACTOR,role,assigned,action.permission,MANAGE);
            else grant(c,school,ACTOR,role,assigned,action.permission);
            exec(c,"insert into school_membership(school_id,subject) values (?,?)",school,GUARDIAN);
            exec(c,"insert into guardian_relationship(school_id,student_id,subject,verified_at) values (?,?,?,clock_timestamp())",school,STUDENT,GUARDIAN);
            c.commit();
        }
        var provisional=new Fixture(school,role,null);
        var draft=json.readTree(mvc.perform(put(provisional.cardPath()).with(jwt().jwt(j->j.subject(DRAFTER)))
            .contentType(MediaType.APPLICATION_JSON).content(json.writeValueAsBytes(Map.of("templateId",TEMPLATE,"expectedRevision",0))))
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andReturn().getResponse().getContentAsString());
        var f=new Fixture(school,role,UUID.fromString(draft.path("id").asText()));
        assertThat(draft.path("version").asInt()).isEqualTo(1);
        assertThat(draft.path("content").path("attendance").get(0).path("status").asText()).isEqualTo("PRESENT");
        if(action!=Action.APPROVAL)change(f,PREPARER,Action.APPROVAL).andExpect(status().isOk());
        if(action==Action.WITHDRAW)change(f,PREPARER,Action.RELEASE).andExpect(status().isOk());
        return f;
    }
    private static void grant(Connection c,UUID school,String actor,UUID role,boolean assigned,String...permissions)throws Exception{
        exec(c,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
        exec(c,"insert into school_role(school_id,id,label) values (?,?,?)",school,role,actor);
        exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,actor,role);
        for(String permission:permissions)exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,permission);
        if(assigned)exec(c,"insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values (?,?,?,?,false)",school,YEAR,CLASS,actor);
    }
    private static void lose(Fixture f,String lost)throws Exception{
        try(var c=db()){
            if(lost.equals("membership"))exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),ACTOR);
            else exec(c,"delete from role_permission where school_id=? and role_id=? and permission=?",f.school(),f.role(),lost);
        }
    }
    private static List<String> snapshot(Fixture f)throws Exception{
        try(var c=db()){
            List<String> result=new ArrayList<>();
            for(String table:List.of("school_report_card","school_report_card_revision","school_report_card_review","school_report_attendance_evidence",
                "school_report_release_signal","school_report_signal_recipient","class_attendance","student_placement","audit_event")){
                try(var p=c.prepareStatement("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                    p.setObject(1,f.school());
                    try(var rows=p.executeQuery()){rows.next();result.add(rows.getString(1));}
                }
            }
            return List.copyOf(result);
        }
    }
    private static void await(Connection blocker,String marker)throws Exception{
        long pid=count(blocker,"select pg_backend_pid()"),deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(blocker,"select count(*) from pg_stat_activity where ?=any(pg_blocking_pids(pid)) and wait_event_type='Lock' and query ilike ?",pid,"%"+marker+"%")==0){
            if(System.nanoTime()>=deadline)throw new AssertionError("No exact blocked report review audit");
            Thread.sleep(25);exec(blocker,"select pg_stat_clear_snapshot()");
        }
    }
    private static Connection db()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static long count(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var rows=p.executeQuery()){rows.next();return rows.getLong(1);}}
    }
    private static void exec(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static UUID id(int n){return UUID.fromString("a1500000-0000-4000-8000-%012d".formatted(n));}
}
