package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.nio.charset.StandardCharsets;
import java.sql.DriverManager;
import java.time.OffsetDateTime;
import java.time.ZoneOffset;
import java.time.temporal.ChronoUnit;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.config.BeanFactoryPostProcessor;
import org.springframework.beans.factory.config.ConfigurableListableBeanFactory;
import org.springframework.beans.factory.support.BeanDefinitionRegistry;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.ApplicationContext;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import static org.assertj.core.api.Assertions.assertThat;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest(properties="eduverse.scheduled-report-release=true")
@AutoConfigureMockMvc
@Import(ReportScheduledExamSourceGuardianTest.SyntheticJwt.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class ReportScheduledExamSourceGuardianTest {
    private static final UUID SCHOOL=id(1), YEAR=id(2), TERM=id(3), CLASS=id(4), CHILD=id(5),
        SUBJECT=id(6), EXAM=id(7), TEMPLATE=id(8);
    private static final String EXAMINER="synthetic-scheduled-exam-source-examiner", REPORTER="synthetic-scheduled-exam-source-reporter",
        GUARDIAN="synthetic-scheduled-exam-source-guardian", OUTSIDER="synthetic-scheduled-exam-source-unlinked";
    private static final String ROOT="/api/v1/schools/"+SCHOOL, TERM_ROOT=ROOT+"/academic-years/"+YEAR+"/terms/"+TERM,
        REPORT=TERM_ROOT+"/students/"+CHILD+"/report-card", REVIEW=REPORT+"/review", SCHEDULE=REPORT+"/schedule",
        MARK=ROOT+"/exam-sessions/"+EXAM+"/students/"+CHILD+"/mark", FAMILY=TERM_ROOT+"/my-report-card/children/"+CHILD,
        LIST=ROOT+"/my-report-cards/children/"+CHILD;
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @Autowired ReportCardScheduleService scheduler;
    @Autowired ApplicationContext context;
    @Autowired FixtureWorkerControl workerControl;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic injected principal only");};}
        @Bean static FixtureWorkerControl fixtureWorkerControl(){return new FixtureWorkerControl();}
    }

    /**
     * Keep the real schedule controller and services active, but do not register a
     * background poller in these fixtures. Each test controls the exact per-school tick.
     */
    static final class FixtureWorkerControl implements BeanFactoryPostProcessor {
        private boolean workerRemoved;

        @Override public void postProcessBeanFactory(ConfigurableListableBeanFactory factory) {
            if(!(factory instanceof BeanDefinitionRegistry registry))
                throw new IllegalStateException("Fixture requires a bean definition registry");
            var workers=java.util.Arrays.stream(registry.getBeanDefinitionNames())
                .filter(name->ReportScheduleWorker.class.getName().equals(registry.getBeanDefinition(name).getBeanClassName()))
                .toList();
            if(workers.size()!=1)
                throw new IllegalStateException("Expected one exact background report worker definition in fixture");
            registry.removeBeanDefinition(workers.getFirst());
            workerRemoved=true;
        }

        void assertDeterministic(ApplicationContext context) {
            assertThat(workerRemoved).isTrue();
            assertThat(context.getBeansOfType(ReportScheduleWorker.class)).isEmpty();
            assertThat(context.getBeansOfType(ReportCardSchedules.class)).hasSize(1);
            assertThat(context.getBeansOfType(ReportCardScheduleService.class)).hasSize(1);
        }
    }

    @Test
    void dueStaleExamCaptureDoesNotPublishUntilExplicitReviewedReschedule()throws Exception{
        // The background worker must not consume the deliberately made-due fixture before the single-school tick.
        workerControl.assertDeterministic(context);
        seed();
        mark(71,0,1);
        var first=draft(0,1,1,71);
        UUID card=UUID.fromString(first.get("id").asText());
        approveReport(0,1);
        schedule(1,1,0,1);
        assertThat(scheduler.next(SCHOOL)).isFalse();

        // This is a newer deliverable source, not a withdrawal or a changed report draft.
        mark(88,3,2);
        call(get(REPORT).param("version","1"),REPORTER,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.cardRevision").value(1)).andExpect(jsonPath("$.content.exams[0].markVersion").value(1));
        call(get(REVIEW),REPORTER,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.review.reviewRevision").value(1))
            .andExpect(jsonPath("$.review.approvedVersion").value(1)).andExpect(jsonPath("$.review.releasedVersion").doesNotExist());
        call(get(MARK),EXAMINER,null).andExpect(status().isOk()).andExpect(jsonPath("$.releasedVersion").value(2));
        makeDue(card,1);
        // Same per-school service and separate failure transaction used by ReportScheduleWorker.tick.
        var rejected=assertThrows(ScheduledReleaseRejected.class,()->scheduler.next(SCHOOL));
        assertThat(rejected.target()).isEqualTo(new ReportScheduleBlock(SCHOOL,card,1));
        scheduler.blocked(rejected.target());
        assertThat(scheduler.next(SCHOOL)).isFalse();
        call(get(SCHEDULE),REPORTER,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.state").value("BLOCKED")).andExpect(jsonPath("$.cardVersion").value(1))
            .andExpect(jsonPath("$.scheduleRevision").value(2));
        call(get(LIST),GUARDIAN,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        assertNoFamilyReport(card,1,GUARDIAN);
        assertThat(auditCount(card,"reports.cards.release")).isZero();
        assertThat(auditCount(card,"reports.cards.scheduled-release-blocked")).isOne();

        assertThat(draft(1,2,2,88).get("id").asText()).isEqualTo(card.toString());
        approveReport(1,2);
        schedule(2,2,2,3);
        assertNoFamilyReport(card,2,GUARDIAN);
        makeDue(card,3);
        assertThat(scheduler.next(SCHOOL)).isTrue();
        assertThat(scheduler.next(SCHOOL)).isFalse();
        call(get(SCHEDULE),REPORTER,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.state").value("RELEASED")).andExpect(jsonPath("$.cardVersion").value(2))
            .andExpect(jsonPath("$.scheduleRevision").value(4));
        call(get(LIST),GUARDIAN,null).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].cursor").value(card.toString()))
            .andExpect(jsonPath("$[0].yearId").value(YEAR.toString())).andExpect(jsonPath("$[0].termId").value(TERM.toString()))
            .andExpect(jsonPath("$[0].version").value(2));
        call(exact(FAMILY+"/exact",card,2),GUARDIAN,null).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.version").value(2))
            .andExpect(jsonPath("$.exams.length()").value(1)).andExpect(jsonPath("$.exams[0].points").value(88))
            .andExpect(jsonPath("$.exams[0].examId").doesNotExist()).andExpect(jsonPath("$.exams[0].markVersion").doesNotExist());
        assertNoFamilyReport(card,1,GUARDIAN);
        assertNoFamilyReport(card,2,OUTSIDER);
        assertFamilyPdfDelivered(card,2);
        assertThat(auditCount(card,"reports.cards.release")).isOne();
        assertThat(auditCount(card,"reports.cards.scheduled-release-released")).isOne();
        assertThat(auditCount(card,"reports.cards.scheduled-release-blocked")).isOne();

        assertWithdrawnReplacementDoesNotDisplaceReleasedReport(card);
    }

    private void assertWithdrawnReplacementDoesNotDisplaceReleasedReport(UUID card)throws Exception{
        // Replacement V3 captures a different delivered source than the still-valid family V2.
        var previous=body(call(exact(FAMILY+"/exact",card,2),GUARDIAN,null).andExpect(status().isOk()));
        mark(94,6,3);
        assertThat(draft(2,3,3,94).get("id").asText()).isEqualTo(card.toString());
        approveReport(3,3);
        schedule(3,4,4,5);
        assertNoFamilyReport(card,3,GUARDIAN);

        call(put(MARK+"/state"),EXAMINER,"{\"action\":\"WITHDRAW\",\"expectedRevision\":9,\"version\":3}")
            .andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(10))
            .andExpect(jsonPath("$.version").value(3)).andExpect(jsonPath("$.releasedVersion").doesNotExist());
        makeDue(card,5);
        var rejected=assertThrows(ScheduledReleaseRejected.class,()->scheduler.next(SCHOOL));
        assertThat(rejected.target()).isEqualTo(new ReportScheduleBlock(SCHOOL,card,5));
        scheduler.blocked(rejected.target());
        assertThat(scheduler.next(SCHOOL)).isFalse();
        call(get(SCHEDULE),REPORTER,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.state").value("BLOCKED")).andExpect(jsonPath("$.cardVersion").value(3))
            .andExpect(jsonPath("$.scheduleRevision").value(6));
        call(get(REVIEW),REPORTER,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.review.reviewRevision").value(4))
            .andExpect(jsonPath("$.review.approvedVersion").value(3))
            .andExpect(jsonPath("$.review.releasedVersion").value(2));
        call(get(LIST),GUARDIAN,null).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].cursor").value(card.toString()))
            .andExpect(jsonPath("$[0].version").value(2));
        assertThat(body(call(exact(FAMILY+"/exact",card,2),GUARDIAN,null).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")))).isEqualTo(previous);
        // The same authorized V2 remains downloadable after the V3 schedule is blocked.
        assertFamilyPdfDelivered(card,2);
        assertNoFamilyReport(card,3,GUARDIAN);
        assertThat(auditCount(card,"reports.cards.release")).isOne();
        assertThat(auditCount(card,"reports.cards.scheduled-release-released")).isOne();
        assertThat(auditCount(card,"reports.cards.scheduled-release-blocked")).isEqualTo(2);
    }

    private void mark(int points,int revision,int version)throws Exception{
        call(put(MARK),EXAMINER,"{\"status\":\"SCORED\",\"points\":%d,\"expectedRevision\":%d}".formatted(points,revision))
            .andExpect(status().isOk()).andExpect(jsonPath("$.version").value(version));
        call(put(MARK+"/state"),EXAMINER,"{\"action\":\"APPROVE\",\"expectedRevision\":%d,\"version\":%d}".formatted(revision+1,version))
            .andExpect(status().isOk()).andExpect(jsonPath("$.approvedVersion").value(version));
        call(put(MARK+"/state"),EXAMINER,"{\"action\":\"RELEASE\",\"expectedRevision\":%d,\"version\":%d}".formatted(revision+2,version))
            .andExpect(status().isOk()).andExpect(jsonPath("$.releasedVersion").value(version));
    }
    private JsonNode draft(int revision,int version,int markVersion,int points)throws Exception{
        return body(call(put(REPORT),REPORTER,"{\"templateId\":\"%s\",\"expectedRevision\":%d}".formatted(TEMPLATE,revision))
            .andExpect(status().isOk()).andExpect(jsonPath("$.version").value(version))
            .andExpect(jsonPath("$.content.exams.length()").value(1))
            .andExpect(jsonPath("$.content.exams[0].examId").value(EXAM.toString()))
            .andExpect(jsonPath("$.content.exams[0].markVersion").value(markVersion))
            .andExpect(jsonPath("$.content.exams[0].points").value(points)));
    }
    private void approveReport(int revision,int version)throws Exception{
        call(put(REVIEW),REPORTER,"{\"action\":\"APPROVE\",\"expectedReviewRevision\":%d,\"version\":%d}".formatted(revision,version))
            .andExpect(status().isOk()).andExpect(jsonPath("$.review.approvedVersion").value(version));
    }
    private void schedule(int version,int review,int schedule,int saved)throws Exception{
        var future=OffsetDateTime.now(ZoneOffset.UTC).plusHours(1).truncatedTo(ChronoUnit.MICROS);
        call(put(SCHEDULE),REPORTER,"""
            {"publishAt":"%s","version":%d,"expectedReviewRevision":%d,"expectedScheduleRevision":%d}
            """.formatted(future,version,review,schedule)).andExpect(status().isOk())
            .andExpect(jsonPath("$.state").value("PENDING")).andExpect(jsonPath("$.cardVersion").value(version))
            .andExpect(jsonPath("$.scheduleRevision").value(saved));
    }
    private static void makeDue(UUID card,int revision)throws Exception{
        try(var c=db();var statement=c.prepareStatement("""
            update school_report_card_schedule set publish_at=now()-interval '1 minute'
            where school_id=? and card_id=? and schedule_revision=? and state='PENDING'
            """)){
            statement.setObject(1,SCHOOL);statement.setObject(2,card);statement.setInt(3,revision);
            assertThat(statement.executeUpdate()).isOne();
        }
    }
    private static long auditCount(UUID card,String action)throws Exception{
        try(var c=db();var statement=c.prepareStatement("""
            select count(*) from audit_event where school_id=? and resource_id=? and target_resource_id=? and action=?
            """)){
            statement.setObject(1,SCHOOL);statement.setObject(2,card);statement.setObject(3,CHILD);statement.setString(4,action);
            try(var rows=statement.executeQuery()){assertThat(rows.next()).isTrue();return rows.getLong(1);}
        }
    }

    private static MockHttpServletRequestBuilder exact(String path,UUID card,int version){
        return get(path).header("X-Eduverse-Report-Cursor",card.toString()).header("X-Eduverse-Report-Version",Integer.toString(version));
    }
    private static MockHttpServletRequestBuilder exactPdf(UUID card,int version){
        return exact(FAMILY+"/pdf",card,version).param("version",Integer.toString(version));
    }
    private void assertFamilyPdfDelivered(UUID card,int version)throws Exception{
        var pdf=call(exactPdf(card,version),GUARDIAN,null);
        String fonts=System.getenv("EDU_REPORT_PDF_FONT_DIR");
        if(fonts==null||fonts.isBlank()){
            assertNoPdfAttachment(pdf.andExpect(status().isServiceUnavailable()));
            return;
        }
        byte[] bytes=pdf.andExpect(status().isOk()).andExpect(content().contentType(MediaType.APPLICATION_PDF))
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(header().string("Content-Disposition","attachment; filename=\"Eduverse-Report-Card.pdf\""))
            .andExpect(header().string("X-Content-Type-Options","nosniff"))
            .andExpect(header().string("X-Eduverse-Report-Selection","exact-v1"))
            .andReturn().getResponse().getContentAsByteArray();
        // Delivery evidence only: the generated metadata is not byte-stable.
        String envelope=new String(bytes,StandardCharsets.ISO_8859_1);
        assertThat(envelope.startsWith("%PDF-")&&envelope.endsWith("%%EOF\n")).isTrue();
    }

    private static void assertNoPdfAttachment(ResultActions reply)throws Exception{
        byte[] bytes=reply.andExpect(header().doesNotExist("Content-Disposition"))
            .andExpect(header().doesNotExist("X-Eduverse-Report-Selection"))
            .andReturn().getResponse().getContentAsByteArray();
        assertThat(new String(bytes,StandardCharsets.ISO_8859_1).startsWith("%PDF-")).isFalse();
    }

    private void assertNoFamilyReport(UUID card,int version,String actor)throws Exception{
        call(exact(FAMILY+"/exact",card,version),actor,null).andExpect(status().isNotFound())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.exams").doesNotExist());
        assertNoPdfAttachment(call(exactPdf(card,version),actor,null).andExpect(status().isNotFound()));
    }

    private static void seed()throws Exception{
        execute("""
            insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                values('%1$s','synthetic-scheduled-captured-exam','Synthetic scheduled-report school','#164E63','UTC','en-IN',false);
            insert into school_module_setting(school_id,module_key,enabled,revision) values('%1$s','exams',true,1);
            insert into academic_year(school_id,id,label,starts_on,ends_on)
                values('%1$s','%2$s','Synthetic year','2025-01-01','2025-12-31');
            insert into academic_term(school_id,year_id,id,label,starts_on,ends_on)
                values('%1$s','%2$s','%3$s','Synthetic term','2025-01-01','2025-06-30');
            insert into academic_class(school_id,year_id,id,label,section)
                values('%1$s','%2$s','%4$s','Synthetic class','A');
            insert into student(school_id,id,student_number,display_name)
                values('%1$s','%5$s','SYN-SCHED-EXAM','Synthetic report learner');
            insert into student_placement(school_id,year_id,student_id,class_id) values('%1$s','%2$s','%5$s','%4$s');
            insert into academic_subject(school_id,year_id,id,code,label) values('%1$s','%2$s','%6$s','MATH','Synthetic mathematics');
            insert into exam_session(school_id,year_id,term_id,class_id,subject_id,id,title,exam_on,starts_minute,ends_minute,state)
                values('%1$s','%2$s','%3$s','%4$s','%6$s','%7$s','Synthetic exam','2025-03-02',540,600,'PUBLISHED');
            insert into exam_mark_policy(school_id,exam_id,maximum_points) values('%1$s','%7$s',100);
            insert into report_card_template(school_id,id,template_key,label,version)
                values('%1$s','%8$s','synthetic-scheduled-exams','Synthetic exact report',1);
            insert into report_card_template_section values('%1$s','%8$s',1,'EXAM_RESULTS','Synthetic results');
            insert into school_membership(school_id,subject) values('%1$s','%9$s'),('%1$s','%10$s');
            insert into guardian_relationship(school_id,student_id,subject,verified_at)
                values('%1$s','%5$s','%9$s',now()-interval '1 day');
            """.formatted(SCHOOL,YEAR,TERM,CLASS,CHILD,SUBJECT,EXAM,TEMPLATE,GUARDIAN,OUTSIDER));
        grant(EXAMINER,9,"exams.manage","exams.marks.enter","exams.marks.approve","exams.marks.publish");
        grant(REPORTER,10,"academics.manage","reports.cards.draft","reports.cards.approve","reports.cards.publish");
    }
    private static void grant(String actor,long number,String... permissions)throws Exception{
        UUID role=id(number);
        execute("""
            insert into school_membership(school_id,subject) values('%1$s','%2$s');
            insert into school_role(school_id,id,label) values('%1$s','%3$s','Synthetic role %3$s');
            insert into membership_role(school_id,subject,role_id) values('%1$s','%2$s','%3$s');
            """.formatted(SCHOOL,actor,role));
        for(String permission:permissions)execute("""
            insert into role_permission(school_id,role_id,permission) values('%s','%s','%s');
            """.formatted(SCHOOL,role,permission));
    }
    private ResultActions call(MockHttpServletRequestBuilder request,String actor,String payload)throws Exception{
        if(payload!=null)request.contentType(MediaType.APPLICATION_JSON).content(payload);
        return mvc.perform(request.with(jwt().jwt(j->j.subject(actor))));
    }
    private JsonNode body(ResultActions result)throws Exception{return json.readTree(result.andReturn().getResponse().getContentAsString());}
    private static UUID id(long n){return new UUID(0xa937000000004000L,0x8000000000000000L+n);}
    private static java.sql.Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static void execute(String statement)throws Exception{try(var c=db();var sql=c.createStatement()){sql.execute(statement);}}
}
