package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.util.UUID;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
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
import static org.hamcrest.Matchers.nullValue;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(ReportHistoricalDraftReproofTest.FixtureJwt.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class ReportHistoricalDraftReproofTest {
    private static final String AUTHOR="report-history-fixture-author", READER="report-history-fixture-assigned-reader",
        REVIEWER="report-history-fixture-approver", PUBLISHER="report-history-fixture-publisher";
    private static final String FIRST="Original synthetic note", SECOND="Replacement synthetic note", PEER="Other section synthetic note";
    private static final String PRINCIPAL_AUTHOR="report-history-fixture-principal-author", GUARDIAN="report-history-fixture-note-guardian";
    private static final String PRINCIPAL_NOTE="Original synthetic principal note\nअच्छा काम";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;

    @TestConfiguration(proxyBeanMethods=false)
    static class FixtureJwt {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic injected principals only");};}
    }

    @Test
    void exactHistoricalStaffDraftNeverSubstitutesAndReprovesDraftGrantAfterAssignmentLockWait()throws Exception{
        var fixture=seed();
        var report=fixture.path(fixture.learner());
        String initialCard=draft(fixture,report,FIRST,0);
        assertReview(report,REVIEWER,initialCard,1,0,null,null);
        assertReviewResponse(transition(report,REVIEWER,"APPROVE",0,1),initialCard,1,1,1,null);
        assertReview(report,PUBLISHER,initialCard,1,1,1,null);
        assertReviewResponse(transition(report,PUBLISHER,"RELEASE",1,1),initialCard,1,2,1,1);
        assertReview(report,REVIEWER,initialCard,1,2,1,1);
        draft(fixture,report,SECOND,1);
        assertReview(report,REVIEWER,initialCard,2,2,1,1);
        transition(report,REVIEWER,"APPROVE",2,2);
        assertReview(report,PUBLISHER,initialCard,2,3,2,1);
        transition(report,PUBLISHER,"RELEASE",3,2);
        assertReview(report,REVIEWER,initialCard,2,4,2,2);
        var v1=request(get(report).param("version","1"),READER,null).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.version").value(1))
            .andExpect(jsonPath("$.cardRevision").value(2)).andExpect(jsonPath("$.content.teacherRemarks").value(FIRST))
            .andReturn().getResponse().getContentAsString();
        String cardId=UUID.fromString(json.readTree(v1).get("id").asText()).toString();
        assertThat(cardId).isEqualTo(initialCard);
        assertExact(report,cardId,2,SECOND);
        transition(report,PUBLISHER,"WITHDRAW",4,2);
        assertReview(report,REVIEWER,initialCard,2,5,2,null);
        assertExact(report,cardId,1,FIRST);
        assertExact(report,cardId,2,SECOND);
        request(get(report).param("version","3"),READER,null).andExpect(status().isNotFound());
        String peer=fixture.path(fixture.peer());
        draft(fixture,peer,PEER,0);
        request(get(peer).param("version","1"),AUTHOR,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.content.teacherRemarks").value(PEER));
        request(get(peer).param("version","1"),READER,null).andExpect(status().isNotFound());

        var before=reportsAndAudit(fixture);
        denialAfterRealWait(fixture,report,"1");
        denialAfterRealWait(fixture,report,"3");
        assertExact(report,cardId,1,FIRST);
        assertExact(report,cardId,2,SECOND);
        request(get(report).param("version","3"),READER,null).andExpect(status().isNotFound());
        assertThat(reportsAndAudit(fixture)).isEqualTo(before);
    }

    @Test
    void teacherDraftPreservesPrincipalNoteWithoutChangingReleasedSnapshotUntilIndependentRelease()throws Exception{
        var fixture=seed();
        var firstTemplate=id();
        var secondTemplate=id();
        seedPrincipalNoteWorkflow(fixture,firstTemplate,secondTemplate);

        String report=fixture.path(fixture.learner());
        String family="/api/v1/schools/"+fixture.school()+"/academic-years/"+fixture.year()+"/terms/"+fixture.term()
            +"/my-report-card/children/"+fixture.learner()+"/exact";
        var initial=request(put(report),PRINCIPAL_AUTHOR,noteDraft(firstTemplate,0,FIRST,PRINCIPAL_NOTE))
            .andExpect(status().isOk()).andExpect(jsonPath("$.version").value(1))
            .andExpect(jsonPath("$.content.teacherRemarks").value(FIRST))
            .andExpect(jsonPath("$.content.principalRemarks").value(PRINCIPAL_NOTE));
        String card=UUID.fromString(json.readTree(initial.andReturn().getResponse().getContentAsString()).path("id").asText())
            .toString();
        assertReviewResponse(transition(report,REVIEWER,"APPROVE",0,1),card,1,1,1,null);
        assertReviewResponse(transition(report,PUBLISHER,"RELEASE",1,1),card,1,2,1,1);
        var original=familyNote(family,card,1,FIRST);
        var before=reportsAndAudit(fixture);

        // Only a principal-capable drafter can change the note; a teacher cannot drop its section either.
        request(put(report),AUTHOR,noteDraft(secondTemplate,1,SECOND,"Not an authorized principal note"))
            .andExpect(status().isForbidden());
        request(put(report),AUTHOR,noteDraft(fixture.template(),1,SECOND,null))
            .andExpect(status().isForbidden());
        assertThat(reportsAndAudit(fixture)).isEqualTo(before);
        assertReview(report,REVIEWER,card,1,2,1,1);

        request(put(report),AUTHOR,noteDraft(secondTemplate,1,SECOND,null)).andExpect(status().isOk())
            .andExpect(jsonPath("$.id").value(card)).andExpect(jsonPath("$.version").value(2))
            .andExpect(jsonPath("$.templateId").value(secondTemplate.toString()))
            .andExpect(jsonPath("$.content.teacherRemarks").value(SECOND))
            .andExpect(jsonPath("$.content.principalRemarks").value(PRINCIPAL_NOTE));
        assertThat(familyNote(family,card,1,FIRST)).isEqualTo(original);
        request(familyNoteRequest(family,card,2),GUARDIAN,null).andExpect(status().isNotFound());
        assertReviewResponse(transition(report,REVIEWER,"APPROVE",2,2),card,2,3,2,1);
        assertThat(familyNote(family,card,1,FIRST)).isEqualTo(original);
        request(familyNoteRequest(family,card,2),GUARDIAN,null).andExpect(status().isNotFound());

        assertReviewResponse(transition(report,PUBLISHER,"RELEASE",3,2),card,2,4,2,2);
        familyNote(family,card,2,SECOND);
        request(familyNoteRequest(family,card,1),GUARDIAN,null).andExpect(status().isNotFound());
        request(get(report).param("version","1"),READER,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.id").value(card)).andExpect(jsonPath("$.version").value(1))
            .andExpect(jsonPath("$.templateId").value(firstTemplate.toString()))
            .andExpect(jsonPath("$.content.teacherRemarks").value(FIRST))
            .andExpect(jsonPath("$.content.principalRemarks").value(PRINCIPAL_NOTE));
    }

    private String noteDraft(UUID template,int before,String teacher,String principal)throws Exception{
        var body=json.createObjectNode().put("templateId",template.toString()).put("expectedRevision",before)
            .put("teacherRemarks",teacher);
        if(principal!=null)body.put("principalRemarks",principal);
        return json.writeValueAsString(body);
    }

    private static MockHttpServletRequestBuilder familyNoteRequest(String path,String card,int version){
        return get(path).header("X-Eduverse-Report-Cursor",card)
            .header("X-Eduverse-Report-Version",Integer.toString(version));
    }

    private JsonNode familyNote(String path,String card,int version,String teacher)throws Exception{
        return json.readTree(request(familyNoteRequest(path,card,version),GUARDIAN,null)
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.version").value(version)).andExpect(jsonPath("$.teacherRemarks").value(teacher))
            .andExpect(jsonPath("$.principalRemarks").value(PRINCIPAL_NOTE))
            .andReturn().getResponse().getContentAsString());
    }

    private static void seedPrincipalNoteWorkflow(Fixture f,UUID first,UUID second)throws Exception{
        try(var c=db();var s=c.createStatement()){
            grant(s,f.school(),PRINCIPAL_AUTHOR,id(),"academics.manage","reports.cards.draft","reports.cards.approve");
            s.execute("""
                insert into school_membership(school_id,subject) values('%1$s','%5$s');
                insert into guardian_relationship(school_id,student_id,subject) values('%1$s','%2$s','%5$s');
                insert into report_card_template(school_id,id,template_key,label,version) values
                    ('%1$s','%3$s','note-lineage','Synthetic principal note template',1),
                    ('%1$s','%4$s','note-lineage','Synthetic revised principal note template',2);
                insert into report_card_template_section(school_id,template_id,position,section_key,heading) values
                    ('%1$s','%3$s',1,'TEACHER_REMARKS','Teacher note'),
                    ('%1$s','%3$s',2,'PRINCIPAL_REMARKS','Principal note'),
                    ('%1$s','%4$s',1,'TEACHER_REMARKS','Teacher note'),
                    ('%1$s','%4$s',2,'PRINCIPAL_REMARKS','Principal note');
                """.formatted(f.school(),f.learner(),first,second,GUARDIAN));
        }
    }

    private void denialAfterRealWait(Fixture f,String report,String version)throws Exception{
        var worker=Executors.newSingleThreadExecutor();
        boolean revoked=false;
        try(var holder=db();var observer=db()){
            holder.setAutoCommit(false);
            int pid;
            try(var hold=holder.prepareStatement("""
                select pg_backend_pid() from
                    (select pg_advisory_xact_lock(hashtextextended(?,0))) as fixture_lock
                """)){
                hold.setString(1,"eduverse:class-staff:"+f.school()+":"+f.year()+":"+f.cls()+":"+READER);
                try(var row=hold.executeQuery()){
                    assertThat(row.next()).isTrue();
                    pid=row.getInt(1);
                }
            }
            var pending=worker.submit(()->request(get(report).param("version",version),READER,null).andReturn().getResponse());
            try{
                awaitClassroomWait(observer,pid,pending);
                changeReadGrant(f,false);
                revoked=true;
                assertThat(pending.isDone()).isFalse();
            }finally{
                holder.rollback();
            }
            var denied=pending.get(10,TimeUnit.SECONDS);
            assertThat(denied.getStatus()).isEqualTo(403);
            assertThat(denied.getContentAsString()).doesNotContain(FIRST,SECOND,PEER,"teacherRemarks","templateId");
        }finally{
            worker.shutdownNow();
            if(revoked)changeReadGrant(f,true);
        }
    }

    private static void awaitClassroomWait(Connection db,int pid,Future<?> pending)throws Exception{
        try(var q=db.prepareStatement("""
            select exists(select 1 from pg_stat_activity
                where datname=current_database() and usename='edu_app' and wait_event_type='Lock'
                  and query ilike '%pg_advisory_xact_lock_shared%' and query ilike '%as classroom_lock%'
                  and ?=any(pg_blocking_pids(pid)))
            """)){
            q.setInt(1,pid);
            long start=System.nanoTime();
            while(System.nanoTime()-start<TimeUnit.SECONDS.toNanos(7)&&!pending.isDone()){
                try(var r=q.executeQuery()){
                    if(r.next()&&r.getBoolean(1))return;
                }
                Thread.onSpinWait();
            }
            throw new AssertionError("Expected the exact native staff reader to wait on this assigned-class fixture lock");
        }
    }

    private static void changeReadGrant(Fixture f,boolean on)throws Exception{
        try(var c=db()){
            c.setAutoCommit(false);
            try(var bounds=c.createStatement();var q=c.prepareStatement(on
                ?"insert into role_permission(school_id,role_id,permission) values (?,?,'reports.cards.draft')"
                :"delete from role_permission where school_id=? and role_id=? and permission='reports.cards.draft'")){
                bounds.execute("set local lock_timeout='2s'");
                q.setObject(1,f.school());q.setObject(2,f.readerRole());
                assertThat(q.executeUpdate()).isEqualTo(1);
                c.commit();
            }
        }
    }

    private void assertExact(String report,String card,int v,String remark)throws Exception{
        request(get(report).param("version",Integer.toString(v)),READER,null).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.id").value(card)).andExpect(jsonPath("$.version").value(v))
            .andExpect(jsonPath("$.cardRevision").value(2)).andExpect(jsonPath("$.content.teacherRemarks").value(remark));
    }

    private String draft(Fixture f,String report,String remark,int previous)throws Exception{
        var body=request(put(report),AUTHOR,"""
            {"templateId":"%s","expectedRevision":%d,"teacherRemarks":"%s"}
            """.formatted(f.template(),previous,remark)).andExpect(status().isOk())
            .andExpect(jsonPath("$.version").value(previous+1)).andReturn().getResponse().getContentAsString();
        return UUID.fromString(json.readTree(body).path("id").asText()).toString();
    }

    private void assertReview(String report,String actor,String card,int current,int revision,
            Integer approved,Integer released)throws Exception{
        assertReviewResponse(request(get(report+"/review"),actor,null).andExpect(status().isOk()),
            card,current,revision,approved,released);
    }

    private static void assertReviewResponse(ResultActions result,String card,int current,int revision,
            Integer approved,Integer released)throws Exception{
        result.andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_JSON))
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.current.id").value(card)).andExpect(jsonPath("$.current.version").value(current))
            .andExpect(jsonPath("$.current.cardRevision").value(current))
            .andExpect(jsonPath("$.review.reviewRevision").value(revision));
        // For nullable fields, absence is an incomplete response, not evidence of a null pointer.
        assertReviewPointer(result,"$.review.approvedVersion",approved);
        assertReviewPointer(result,"$.review.releasedVersion",released);
    }

    private static void assertReviewPointer(ResultActions result,String path,Integer expected)throws Exception{
        result.andExpect(jsonPath(path).hasJsonPath());
        if(expected==null) result.andExpect(jsonPath(path).value(nullValue()));
        else result.andExpect(jsonPath(path).value(expected));
    }

    private ResultActions transition(String report,String actor,String action,int expected,int version)throws Exception{
        return request(put(report+"/review"),actor,"""
            {"action":"%s","expectedReviewRevision":%d,"version":%d}
            """.formatted(action,expected,version)).andExpect(status().isOk())
            .andExpect(jsonPath("$.review.reviewRevision").value(expected+1));
    }

    private ResultActions request(MockHttpServletRequestBuilder q,String actor,String body)throws Exception{
        if(body!=null)q.contentType(MediaType.APPLICATION_JSON).content(body);
        return mvc.perform(q.with(jwt().jwt(j->j.subject(actor))));
    }

    private static Fixture seed()throws Exception{
        var f=new Fixture(id(),id(),id(),id(),id(),id(),id(),id(),id());
        try(var c=db();var s=c.createStatement()){
            s.execute("""
                insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                    values ('%1$s','report-history-%1$s','Synthetic report history','#164E63','UTC','en-IN',false);
                insert into academic_year(school_id,id,label,starts_on,ends_on)
                    values('%1$s','%2$s','Synthetic year','2026-01-01','2026-12-31');
                insert into academic_term(school_id,year_id,id,label,starts_on,ends_on)
                    values('%1$s','%2$s','%3$s','Synthetic term','2026-01-01','2026-06-30');
                insert into academic_class(school_id,year_id,id,label,section)
                    values('%1$s','%2$s','%4$s','Synthetic class','A'),('%1$s','%2$s','%5$s','Synthetic class','B');
                insert into student(school_id,id,student_number,display_name)
                    values('%1$s','%6$s','HIST-01','Synthetic learner one'),('%1$s','%7$s','HIST-02','Synthetic learner two');
                insert into student_placement(school_id,year_id,class_id,student_id)
                    values('%1$s','%2$s','%4$s','%6$s'),('%1$s','%2$s','%5$s','%7$s');
                insert into report_card_template(school_id,id,template_key,label,version)
                    values('%1$s','%8$s','historical-reproof','Synthetic template',1);
                insert into report_card_template_section(school_id,template_id,position,section_key,heading)
                    values('%1$s','%8$s',1,'TEACHER_REMARKS','Teacher note');
                """.formatted(f.school(),f.year(),f.term(),f.cls(),f.peerClass(),f.learner(),f.peer(),f.template()));
            grant(s,f.school(),READER,f.readerRole(),"reports.cards.draft");
            grant(s,f.school(),AUTHOR,id(),"reports.cards.draft","academics.manage");
            grant(s,f.school(),REVIEWER,id(),"reports.cards.approve","academics.manage");
            grant(s,f.school(),PUBLISHER,id(),"reports.cards.publish","academics.manage");
            s.execute("""
                insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance)
                    values('%s','%s','%s','%s',false)
                """.formatted(f.school(),f.year(),f.cls(),READER));
        }
        return f;
    }

    private static void grant(java.sql.Statement s,UUID school,String actor,UUID role,String... grants)throws Exception{
        s.execute("insert into school_membership(school_id,subject) values ('"+school+"','"+actor+"')");
        s.execute("insert into school_role(school_id,id,label) values ('"+school+"','"+role+"','"+actor+"')");
        s.execute("insert into membership_role values ('"+school+"','"+actor+"','"+role+"')");
        for(String grant:grants)s.execute("insert into role_permission values ('"+school+"','"+role+"','"+grant+"')");
    }

    private static String reportsAndAudit(Fixture f)throws Exception{
        try(var c=db();var q=c.prepareStatement("""
            select concat_ws(':',
                (select count(*) from school_report_card_revision where school_id=?),
                (select count(*) from school_report_card_review where school_id=? and released_version is null),
                (select count(*) from audit_event where school_id=?))
            """)){
            for(int i=1;i<=3;i++)q.setObject(i,f.school());
            try(var row=q.executeQuery()){
                if(!row.next())throw new AssertionError("Expected the exact synthetic school's report summary");
                return row.getString(1);
            }
        }
    }

    private static UUID id(){return UUID.randomUUID();}
    private static Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private record Fixture(UUID school,UUID year,UUID term,UUID cls,UUID peerClass,UUID learner,UUID peer,UUID template,UUID readerRole){
        String path(UUID student){
            return "/api/v1/schools/"+school+"/academic-years/"+year+"/terms/"+term+"/students/"+student+"/report-card";
        }
    }
}
