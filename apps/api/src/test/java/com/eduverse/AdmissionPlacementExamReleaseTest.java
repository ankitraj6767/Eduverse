package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.nio.charset.StandardCharsets;
import java.sql.DriverManager;
import java.time.OffsetDateTime;
import java.time.ZoneOffset;
import java.time.temporal.ChronoUnit;
import java.util.List;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.autoconfigure.web.servlet.MockMvcPrint;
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
import org.springframework.test.web.servlet.ResultMatcher;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest(properties="eduverse.scheduled-report-release=true")
// Never print the generated synthetic invitation capability in a hosted failure dump.
@AutoConfigureMockMvc(print=MockMvcPrint.NONE)
@Import(AdmissionPlacementExamReleaseTest.SyntheticJwt.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class AdmissionPlacementExamReleaseTest {
    private static final UUID SCHOOL=id(1), YEAR=id(2), TERM=id(3), CLASS_A=id(4), CLASS_B=id(5),
        SUBJECT=id(6), EXAM_A=id(7), EXAM_B=id(8), TEMPLATE=id(13);
    private static final String ROOT="/api/v1/schools/"+SCHOOL, REGISTRAR="admit-placement-release-registrar",
        PUBLIC_FORM="/api/v1/public/schools/synthetic-admission-placement-exam/admission-forms/source-form",
        APPLICANT="admit-placement-release-applicant",
        ENTRY_A="admit-placement-release-entry-a", ENTRY_B="admit-placement-release-entry-b",
        REVIEWER="admit-placement-release-reviewer", LEARNER="admit-placement-release-learner",
        REPORT_PUBLISHER="admit-placement-release-reporter", GUARDIAN="admit-placement-release-guardian",
        REPORT_DELEGATOR="admit-placement-release-role-manager",
        ATTENDANCE_WRITER="admit-placement-release-attendance-writer",
        ACCOUNT_MANAGER="admit-placement-release-account-manager", LEARNER_EMAIL="ordinary-enrolled-learner@example.test";
    private static final String IN_TERM="2025-03-04", OUTSIDE_TERM="2025-07-20";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @Autowired ReportCardScheduleService scheduler;
    @Autowired ApplicationContext context;
    @Autowired ReportScheduledExamSourceGuardianTest.FixtureWorkerControl workerControl;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic injected principal only");};}
        @Bean static ReportScheduledExamSourceGuardianTest.FixtureWorkerControl fixtureWorkerControl(){
            return new ReportScheduledExamSourceGuardianTest.FixtureWorkerControl();
        }
    }

    @Test
    void admittedLearnerIsReleasedOnlyFromTheExactPlacedSection()throws Exception{
        workerControl.assertDeterministic(context);
        seedSchool();
        String pipeline=opaqueId(call(post(ROOT+"/admission-pipelines"),REGISTRAR,"""
            {"label":"Synthetic native placement flow","stages":[
                {"key":"start","label":"Intake","entryPoint":true,"outcome":"OPEN"},
                {"key":"assess","label":"Review","entryPoint":false,"outcome":"OPEN"},
                {"key":"yes","label":"Admitted","entryPoint":false,"outcome":"ADMITTED"}],
                "transitions":[{"fromStage":"start","toStage":"assess"},{"fromStage":"assess","toStage":"yes"}]}
            """).andExpect(status().isCreated()));
        String admission=verifiedPublicApplication(pipeline);
        String caseRoot=ROOT+"/admission-cases/"+admission, enroll=caseRoot+"/enrollment";
        String enrollment="{\"studentNumber\":\"SYN-PLACED-EXAM\",\"expectedRevision\":2}";
        call(post(caseRoot+"/moves"),REGISTRAR,"{\"targetStage\":\"assess\",\"expectedRevision\":0}")
            .andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1));
        call(post(caseRoot+"/moves"),REGISTRAR,"{\"targetStage\":\"yes\",\"expectedRevision\":1}")
            .andExpect(status().isOk()).andExpect(jsonPath("$.outcome").value("ADMITTED")).andExpect(jsonPath("$.revision").value(2));
        var receipt=body(call(put(enroll),REGISTRAR,enrollment).andExpect(status().isOk())
            .andExpect(jsonPath("$.caseId").value(admission)).andExpect(jsonPath("$.studentId").isString()));
        String learner=UUID.fromString(receipt.get("studentId").asText()).toString();
        String a=ROOT+"/exam-sessions/"+EXAM_A, b=ROOT+"/exam-sessions/"+EXAM_B;
        String markA=a+"/students/"+learner+"/mark", markB=b+"/students/"+learner+"/mark";
        String score="{\"status\":\"SCORED\",\"points\":82.5,\"expectedRevision\":0}";
        call(get(a+"/mark-roster"),ENTRY_A,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        call(get(b+"/mark-roster"),ENTRY_B,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        call(put(markA),ENTRY_A,score).andExpect(status().isNotFound());

        String present="{\"status\":\"PRESENT\",\"expectedRevision\":0}";
        String absent="{\"status\":\"ABSENT\",\"expectedRevision\":0}";
        String exactAttendance=attendance(CLASS_A,IN_TERM,learner);
        call(put(exactAttendance),ATTENDANCE_WRITER,present).andExpect(status().isNotFound());

        String placement=ROOT+"/academic-years/"+YEAR+"/students/"+learner+"/placement";
        call(put(placement),REGISTRAR,"{\"classId\":\""+CLASS_A+"\"}").andExpect(status().isOk())
            .andExpect(jsonPath("$.studentId").value(learner)).andExpect(jsonPath("$.classId").value(CLASS_A.toString()));
        call(get(a+"/mark-roster"),ENTRY_A,null).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].studentId").value(learner))
            .andExpect(jsonPath("$[0].studentName").value("Synthetic placement learner"));
        call(get(b+"/mark-roster"),ENTRY_B,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        call(get(a+"/mark-roster"),ENTRY_B,null).andExpect(status().isNotFound());
        call(put(markA),ENTRY_B,score).andExpect(status().isNotFound());
        call(put(markB),ENTRY_B,score).andExpect(status().isNotFound());

        // Attendance is independently recorded on the same admitted learner, not seeded into the report.
        call(put(attendance(CLASS_B,IN_TERM,learner)),ATTENDANCE_WRITER,present)
            .andExpect(status().isForbidden());
        call(put(exactAttendance),ATTENDANCE_WRITER,present).andExpect(status().isOk())
            .andExpect(jsonPath("$.studentId").value(learner))
            .andExpect(jsonPath("$.status").value("PRESENT")).andExpect(jsonPath("$.revision").value(1));
        call(put(attendance(CLASS_A,OUTSIDE_TERM,learner)),ATTENDANCE_WRITER,absent).andExpect(status().isOk())
            .andExpect(jsonPath("$.studentId").value(learner))
            .andExpect(jsonPath("$.status").value("ABSENT")).andExpect(jsonPath("$.revision").value(1));

        // Prove the exact admitted learner is linked by the native account lifecycle, not by seeded SQL.
        claimAdmittedLearnerAccount(learner);
        String ownA=ROOT+"/my-exams/"+EXAM_A+"/result", ownB=ROOT+"/my-exams/"+EXAM_B+"/result";
        call(put(markA),ENTRY_A,score).andExpect(status().isOk())
            .andExpect(jsonPath("$.version").value(1)).andExpect(jsonPath("$.revision").value(1));
        call(get(ownA),LEARNER,null).andExpect(status().isNotFound());
        String approveMark="{\"action\":\"APPROVE\",\"expectedRevision\":1,\"version\":1}";
        String publishMark="{\"action\":\"RELEASE\",\"expectedRevision\":2,\"version\":1}";
        // Valid exact actions must still fail for the assigned author who recorded this learner's mark.
        call(put(markA+"/state"),ENTRY_A,approveMark).andExpect(status().isForbidden());
        call(get(markA),ENTRY_A,null).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1))
            .andExpect(jsonPath("$.approvedVersion").doesNotExist()).andExpect(jsonPath("$.releasedVersion").doesNotExist());
        call(put(markA+"/state"),REVIEWER,approveMark)
            .andExpect(status().isOk()).andExpect(jsonPath("$.approvedVersion").value(1))
            .andExpect(jsonPath("$.revision").value(2));
        call(put(markA+"/state"),ENTRY_A,publishMark).andExpect(status().isForbidden());
        call(get(markA),ENTRY_A,null).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(2))
            .andExpect(jsonPath("$.approvedVersion").value(1)).andExpect(jsonPath("$.releasedVersion").doesNotExist());
        call(get(ownA),LEARNER,null).andExpect(status().isNotFound());
        call(put(markA+"/state"),REVIEWER,publishMark)
            .andExpect(status().isOk()).andExpect(jsonPath("$.releasedVersion").value(1))
            .andExpect(jsonPath("$.revision").value(3));
        call(get(ownA),LEARNER,null).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.version").value(1)).andExpect(jsonPath("$.status").value("SCORED"))
            .andExpect(jsonPath("$.points").value(82.5)).andExpect(jsonPath("$.studentId").doesNotExist());
        call(get(ownB),LEARNER,null).andExpect(status().isNotFound());
        call(get(markB),ENTRY_B,null).andExpect(status().isNotFound());
        assertThat(body(call(get(enroll),REGISTRAR,null).andExpect(status().isOk()))).isEqualTo(receipt);
        verifyPersistence(admission,learner);
        releaseSameCaseReport(admission,learner);
    }

    private String verifiedPublicApplication(String pipeline)throws Exception{
        String form=opaqueId(call(post(ROOT+"/admission-forms"),REGISTRAR,"""
            {"pipelineId":"%s","formKey":"source-form","title":"Synthetic exact admission form","guidance":"",
                "questions":[{"key":"program","label":"Preferred program","required":true,"options":["Day","Boarding"]}]}
            """.formatted(pipeline)).andExpect(status().isCreated())
                .andExpect(jsonPath("$.enabled").value(false)).andExpect(jsonPath("$.revision").value(0)));

        // Read-only setup summary consumes private catalogues. Prove the
        // existing Spring Security default cache policy on these actual HTTP responses.
        ResultMatcher defaultCacheControl=result->{
            assertThat(result.getResponse().getHeaders("Cache-Control")).hasSize(1);
            String value=result.getResponse().getHeader("Cache-Control");
            assertThat(value).isNotNull();
            assertThat(List.of(value.split(",",-1)).stream().map(String::strip)
                .map(x->x.toLowerCase(java.util.Locale.ROOT)).toList())
                .containsExactlyInAnyOrder("no-cache","no-store","max-age=0","must-revalidate");
        };
        call(get(ROOT+"/admission-pipelines"),REGISTRAR,null).andExpect(status().isOk())
            .andExpect(defaultCacheControl)
            .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].id").value(pipeline));
        call(get(ROOT+"/admission-pipelines/"+pipeline),REGISTRAR,null).andExpect(status().isOk())
            .andExpect(defaultCacheControl)
            .andExpect(jsonPath("$.id").value(pipeline)).andExpect(jsonPath("$.stages.length()").value(3));
        call(get(ROOT+"/admission-forms"),REGISTRAR,null).andExpect(status().isOk())
            .andExpect(defaultCacheControl)
            .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].id").value(form))
            .andExpect(jsonPath("$[0].pipelineId").value(pipeline)).andExpect(jsonPath("$[0].enabled").value(false))
            .andExpect(jsonPath("$[0].revision").value(0));

        call(put(ROOT+"/admission-forms/"+form+"/publication"),REGISTRAR,
            """
            {"enabled":true,"expectedRevision":0}
            """).andExpect(status().isOk()).andExpect(jsonPath("$.enabled").value(true))
                .andExpect(jsonPath("$.revision").value(1));

        // No school membership or staff grant is created for this verified public applicant.
        var submitted=body(mvc.perform(post(PUBLIC_FORM+"/applications").contentType(MediaType.APPLICATION_JSON)
            .content("""
                {"applicantName":"Synthetic placement learner","answers":{"program":"Day"}}
                """).with(jwt().jwt(j->j.subject(APPLICANT).claim("email","ordinary-applicant@example.test")
                    .claim("email_verified",true))))
            .andExpect(status().isOk()).andExpect(jsonPath("$.outcome").value("OPEN"))
            .andExpect(jsonPath("$.submittedAt").isString()).andExpect(jsonPath("$.caseId").doesNotExist())
            .andExpect(jsonPath("$.studentId").doesNotExist()));
        String reference=submitted.path("reference").asText();
        assertThat(reference).matches("APP-[0-9A-F]{32}");

        var selected=body(call(get(ROOT+"/admission-cases"),REGISTRAR,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].reference").value(reference))
            .andExpect(jsonPath("$[0].pipelineId").value(pipeline)).andExpect(jsonPath("$[0].stageKey").value("start"))
            .andExpect(jsonPath("$[0].applicantName").value("Synthetic placement learner"))
            .andExpect(jsonPath("$[0].revision").value(0))).get(0);
        String admission=UUID.fromString(selected.path("id").asText()).toString();
        call(get(ROOT+"/admission-cases/"+admission+"/form-answers"),REGISTRAR,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].label").value("Preferred program"))
            .andExpect(jsonPath("$[0].selected").value("Day"));
        return admission;
    }

    private void claimAdmittedLearnerAccount(String learner)throws Exception{
        String account=ROOT+"/students/"+learner, own=ROOT+"/my-student";
        call(get(own),LEARNER,null).andExpect(status().isNotFound());
        call(get(account+"/account"),ACCOUNT_MANAGER,null).andExpect(status().isNotFound());
        var issued=body(call(post(account+"/account-invites"),ACCOUNT_MANAGER,"{\"email\":\""+LEARNER_EMAIL+"\"}")
            .andExpect(status().isCreated()).andExpect(header().string("Cache-Control","no-store")));
        String token=issued.path("token").asText();
        // Assert only a boolean so a failed check cannot print the synthetic capability.
        assertThat(token.matches("[A-Za-z0-9_-]{43}")).isTrue();
        call(get(own),LEARNER,null).andExpect(status().isNotFound());
        mvc.perform(post(ROOT+"/member-invites/redeem").contentType(MediaType.APPLICATION_JSON)
            .content("{\"token\":\""+token+"\"}")
            .with(jwt().jwt(j->j.subject(LEARNER).claim("email",LEARNER_EMAIL).claim("email_verified",true))))
            .andExpect(status().isNoContent());
        call(get(own),LEARNER,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.displayName").value("Synthetic placement learner"))
            .andExpect(jsonPath("$.studentId").doesNotExist());
        call(get(account+"/account"),ACCOUNT_MANAGER,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.subject").value(LEARNER)).andExpect(jsonPath("$.active").value(true));
        call(get(own),APPLICANT,null).andExpect(status().isNotFound());
    }

    private static String attendance(UUID cls,String date,String learner){
        return ROOT+"/academic-years/"+YEAR+"/classes/"+cls+"/attendance/"+date+"/"+learner;
    }

    private void releaseSameCaseReport(String admission,String learner)throws Exception{
        // Only the existing delegator is bootstrapped. The exact action roles are created and assigned by native APIs.
        grant(REPORT_DELEGATOR,14,"schools.roles.manage","reports.cards.draft","reports.cards.approve","reports.cards.publish");
        delegateReportAction("Synthetic report author","reports.cards.draft",ENTRY_A);
        delegateReportAction("Synthetic report reviewer","reports.cards.approve",REVIEWER);
        execute("""
            insert into school_membership(school_id,subject) values('%1$s','%2$s');
            insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance)
                values('%1$s','%3$s','%4$s','%2$s',false);
            """.formatted(SCHOOL,REPORT_PUBLISHER,YEAR,CLASS_A));
        delegateReportAction("Synthetic report publisher","reports.cards.publish",REPORT_PUBLISHER);
        // Synthetic guardian provisioning is explicit and uses the actual enrollment ID.
        execute("""
            insert into school_membership(school_id,subject) values('%1$s','%2$s');
            insert into guardian_relationship(school_id,student_id,subject,verified_at)
                values('%1$s','%3$s','%2$s',now()-interval '1 day');
            insert into report_card_template(school_id,id,template_key,label,version)
                values('%1$s','%4$s','synthetic-same-case-exams','Synthetic same-case report',1);
            insert into report_card_template_section values
                ('%1$s','%4$s',1,'EXAM_RESULTS','Synthetic examinations'),
                ('%1$s','%4$s',2,'ATTENDANCE_SUMMARY','Synthetic attendance');
            """.formatted(SCHOOL,GUARDIAN,learner,TEMPLATE));
        String term=ROOT+"/academic-years/"+YEAR+"/terms/"+TERM;
        String report=term+"/students/"+learner+"/report-card", schedule=report+"/schedule";
        String family=term+"/my-report-card/children/"+learner;
        String list=ROOT+"/my-report-cards/children/"+learner;
        String card=opaqueId(call(put(report),ENTRY_A,"{\"templateId\":\""+TEMPLATE+"\",\"expectedRevision\":0}")
            .andExpect(status().isOk()).andExpect(jsonPath("$.version").value(1))
            .andExpect(jsonPath("$.content.exams.length()").value(1))
            .andExpect(jsonPath("$.content.exams[0].examId").value(EXAM_A.toString()))
            .andExpect(jsonPath("$.content.exams[0].markVersion").value(1))
            .andExpect(jsonPath("$.content.exams[0].points").value(82.5))
            .andExpect(jsonPath("$.content.attendance.length()").value(1))
            .andExpect(jsonPath("$.content.attendance[0].status").value("PRESENT"))
            .andExpect(jsonPath("$.content.attendance[0].recordedDays").value(1)));
        String approve="{\"action\":\"APPROVE\",\"expectedReviewRevision\":0,\"version\":1}";
        call(put(report+"/review"),ENTRY_A,approve).andExpect(status().isForbidden());
        call(put(report+"/review"),REPORT_PUBLISHER,approve).andExpect(status().isForbidden());
        call(put(report+"/review"),REVIEWER,approve).andExpect(status().isOk())
            .andExpect(jsonPath("$.review.approvedVersion").value(1));
        var future=OffsetDateTime.now(ZoneOffset.UTC).plusHours(1).truncatedTo(ChronoUnit.MICROS);
        String scheduleBody="""
            {"publishAt":"%s","version":1,"expectedReviewRevision":1,"expectedScheduleRevision":0}
            """.formatted(future);
        call(put(schedule),REVIEWER,scheduleBody).andExpect(status().isForbidden());
        call(put(schedule),REPORT_PUBLISHER,scheduleBody).andExpect(status().isOk())
            .andExpect(jsonPath("$.state").value("PENDING")).andExpect(jsonPath("$.scheduleRevision").value(1));
        call(get(list),GUARDIAN,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        String ownList=ROOT+"/my-report-cards", ownExact=term+"/my-report-card/exact";
        call(get(ownList),LEARNER,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        call(reportSelection(ownExact,card),LEARNER,null).andExpect(status().isNotFound());
        try(var c=db();var statement=c.prepareStatement("""
            update school_report_card_schedule set publish_at=now()-interval '1 minute'
            where school_id=? and card_id=? and schedule_revision=1 and card_version=1 and state='PENDING'
            """)){
            statement.setObject(1,SCHOOL);statement.setObject(2,UUID.fromString(card));
            assertThat(statement.executeUpdate()).isOne();
        }
        // One independent school-scoped use of the actual due service, not a direct release.
        assertThat(scheduler.next(SCHOOL)).isTrue();
        call(get(schedule),REPORT_PUBLISHER,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.state").value("RELEASED")).andExpect(jsonPath("$.scheduleRevision").value(2));
        var listed=body(call(get(list),GUARDIAN,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1))
            .andExpect(jsonPath("$[0].cursor").value(card)).andExpect(jsonPath("$[0].version").value(1))
            .andExpect(jsonPath("$[0].yearId").value(YEAR.toString())).andExpect(jsonPath("$[0].termId").value(TERM.toString())));
        String selected=UUID.fromString(listed.get(0).get("cursor").asText()).toString();
        call(get(ownList),LEARNER,null).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].cursor").value(selected))
            .andExpect(jsonPath("$[0].version").value(1));
        call(reportSelection(ownExact,selected),LEARNER,null).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.version").value(1)).andExpect(jsonPath("$.studentName").value("Synthetic placement learner"))
            .andExpect(jsonPath("$.section").value("A")).andExpect(jsonPath("$.exams[0].points").value(82.5))
            .andExpect(jsonPath("$.studentId").doesNotExist());
        call(get(ownList),APPLICANT,null).andExpect(status().isNotFound());
        call(reportSelection(ownExact,selected),APPLICANT,null).andExpect(status().isNotFound());
        call(reportSelection(family+"/exact",selected),GUARDIAN,null)
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.version").value(1)).andExpect(jsonPath("$.studentName").value("Synthetic placement learner"))
            .andExpect(jsonPath("$.exams.length()").value(1))
            .andExpect(jsonPath("$.exams[0].points").value(82.5))
            .andExpect(jsonPath("$.attendance.length()").value(1))
            .andExpect(jsonPath("$.attendance[0].status").value("PRESENT"))
            .andExpect(jsonPath("$.attendance[0].recordedDays").value(1))
            .andExpect(jsonPath("$.attendance[0].sessionDate").doesNotExist())
            .andExpect(jsonPath("$.exams[0].examId").doesNotExist()).andExpect(jsonPath("$.studentId").doesNotExist());
        call(reportSelection(family+"/exact",card),ENTRY_A,null).andExpect(status().isNotFound());
        var pdf=call(reportSelection(family+"/pdf",selected).param("version","1"),GUARDIAN,null);
        String fonts=System.getenv("EDU_REPORT_PDF_FONT_DIR");
        if(fonts==null||fonts.isBlank()){
            pdf.andExpect(status().isServiceUnavailable());
        }else{
            byte[] bytes=pdf.andExpect(status().isOk()).andExpect(content().contentType(MediaType.APPLICATION_PDF))
                .andExpect(header().string("Cache-Control","no-store"))
                .andExpect(header().string("X-Eduverse-Report-Selection","exact-v1"))
                .andReturn().getResponse().getContentAsByteArray();
            assertThat(new String(bytes,StandardCharsets.ISO_8859_1)).startsWith("%PDF-");
        }
        call(reportSelection(family+"/pdf",card).param("version","1"),ENTRY_A,null)
            .andExpect(status().isNotFound()).andExpect(header().doesNotExist("X-Eduverse-Report-Selection"));
        assertThat(sameCaseReleaseCount(admission,learner,card)).isOne();
        assertIndependentReportActors(learner,card);
        assertRejectedSameYearPlacementPreservesRelease(admission,learner,selected,family);
    }

    private void delegateReportAction(String label,String permission,String subject)throws Exception{
        String role=opaqueId(call(post(ROOT+"/roles"),REPORT_DELEGATOR,"""
            {"label":"%s","permissions":["%s"]}
            """.formatted(label,permission)).andExpect(status().isCreated())
            .andExpect(jsonPath("$.permissions.length()").value(1))
            .andExpect(jsonPath("$.permissions[0]").value(permission)));
        call(put(ROOT+"/roles/"+role+"/members"),REPORT_DELEGATOR,"{\"subject\":\""+subject+"\"}")
            .andExpect(status().isNoContent());
    }

    private static void assertIndependentReportActors(String learner,String card)throws Exception{
        try(var c=db();var s=c.prepareStatement("""
            select action,actor_subject from audit_event
            where school_id=? and resource_id=? and target_resource_id=? and action in
                ('reports.cards.draft-version-created','reports.cards.approve','reports.cards.release',
                 'reports.cards.scheduled-release-released')
            order by action
            """)){
            s.setObject(1,SCHOOL);s.setObject(2,UUID.fromString(card));s.setObject(3,UUID.fromString(learner));
            var history=new java.util.ArrayList<String>();
            try(var rows=s.executeQuery()){
                while(rows.next())history.add(rows.getString(1)+":"+rows.getString(2));
            }
            assertThat(history).containsExactly("reports.cards.approve:"+REVIEWER,
                "reports.cards.draft-version-created:"+ENTRY_A,"reports.cards.release:"+REPORT_PUBLISHER,
                "reports.cards.scheduled-release-released:"+REPORT_PUBLISHER);
        }
    }

    private void assertRejectedSameYearPlacementPreservesRelease(
        String admission,String learner,String selected,String family
    )throws Exception{
        String year=ROOT+"/academic-years/"+YEAR, placement=year+"/students/"+learner+"/placement";
        String rosterA=year+"/classes/"+CLASS_A+"/students", rosterB=year+"/classes/"+CLASS_B+"/students";
        String resultA=ROOT+"/my-exams/"+EXAM_A+"/result";
        byte[] roster=wireBody(call(get(rosterA),ENTRY_A,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].id").value(learner)));
        byte[] result=wireBody(call(get(resultA),LEARNER,null).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.points").value(82.5)));
        byte[] report=wireBody(call(reportSelection(family+"/exact",selected),GUARDIAN,null)
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.section").value("A")).andExpect(jsonPath("$.version").value(1)));
        UUID placedAudit=solePlacementAudit(learner);

        // The first-placement operation is not a same-year transfer, even for the authorized registrar.
        call(put(placement),REGISTRAR,"{\"classId\":\""+CLASS_B+"\"}").andExpect(status().isConflict());

        assertThat(wireBody(call(get(rosterA),ENTRY_A,null).andExpect(status().isOk()))).containsExactly(roster);
        call(get(rosterB),ENTRY_B,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        call(get(rosterA),ENTRY_B,null).andExpect(status().isForbidden());
        assertThat(wireBody(call(get(resultA),LEARNER,null).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")))).containsExactly(result);
        call(get(ROOT+"/my-exams/"+EXAM_B+"/result"),LEARNER,null).andExpect(status().isNotFound());
        assertThat(wireBody(call(reportSelection(family+"/exact",selected),GUARDIAN,null)
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store")))).containsExactly(report);
        call(reportSelection(family+"/exact",selected),ENTRY_B,null).andExpect(status().isNotFound());
        assertThat(sameCaseReleaseCount(admission,learner,selected)).isOne();
        assertThat(solePlacementAudit(learner)).isEqualTo(placedAudit);

        // The distinct promotion operation requires the next school year, not a different section in the same year.
        var before=placementReleaseBoundary(learner,selected);
        assertThat(before).isEqualTo(new PlacementReleaseBoundary(1,0,1,1));
        String promotion=year+"/students/"+learner+"/promotion";
        call(put(promotion),REGISTRAR,"{\"targetYearId\":\""+YEAR+"\",\"targetClassId\":\""+CLASS_B+"\"}")
            .andExpect(status().isUnprocessableEntity());

        assertThat(wireBody(call(get(rosterA),ENTRY_A,null).andExpect(status().isOk()))).containsExactly(roster);
        call(get(rosterB),ENTRY_B,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        assertThat(wireBody(call(reportSelection(family+"/exact",selected),GUARDIAN,null)
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store")))).containsExactly(report);
        assertThat(sameCaseReleaseCount(admission,learner,selected)).isOne();
        assertThat(solePlacementAudit(learner)).isEqualTo(placedAudit);
        assertThat(placementReleaseBoundary(learner,selected)).isEqualTo(before);
    }

    private record PlacementReleaseBoundary(long placements,long promotions,long releaseEvents,long scheduledReleaseEvents) {}

    private static PlacementReleaseBoundary placementReleaseBoundary(String learner,String card)throws Exception{
        try(var c=db();var statement=c.prepareStatement("""
            select
                (select count(*) from student_placement where school_id=? and student_id=?),
                (select count(*) from student_promotion where school_id=? and student_id=?),
                count(*) filter (where action='reports.cards.release'),
                count(*) filter (where action='reports.cards.scheduled-release-released')
            from audit_event where school_id=? and resource_id=? and target_resource_id=?
            """)){
            UUID student=UUID.fromString(learner);
            statement.setObject(1,SCHOOL);statement.setObject(2,student);
            statement.setObject(3,SCHOOL);statement.setObject(4,student);
            statement.setObject(5,SCHOOL);statement.setObject(6,UUID.fromString(card));statement.setObject(7,student);
            try(var rows=statement.executeQuery()){
                assertThat(rows.next()).isTrue();
                return new PlacementReleaseBoundary(rows.getLong(1),rows.getLong(2),rows.getLong(3),rows.getLong(4));
            }
        }
    }

    private static byte[] wireBody(ResultActions actions){
        return actions.andReturn().getResponse().getContentAsByteArray();
    }

    private static UUID solePlacementAudit(String learner)throws Exception{
        try(var c=db();var statement=c.prepareStatement("""
            select id,actor_subject,action,target_resource_id from audit_event
            where school_id=? and resource_id=?
                and action in ('academic.student.placed','academic.student.promoted')
            """)){
            statement.setObject(1,SCHOOL);statement.setObject(2,UUID.fromString(learner));
            try(var rows=statement.executeQuery()){
                assertThat(rows.next()).isTrue();
                assertThat(rows.getString(2)).isEqualTo(REGISTRAR);
                assertThat(rows.getString(3)).isEqualTo("academic.student.placed");
                assertThat(rows.getObject(4,UUID.class)).isEqualTo(CLASS_A);
                var id=rows.getObject(1,UUID.class);
                assertThat(rows.next()).isFalse();
                return id;
            }
        }
    }

    private static MockHttpServletRequestBuilder reportSelection(String path,String card){
        return get(path).header("X-Eduverse-Report-Cursor",card).header("X-Eduverse-Report-Version","1");
    }
    private static long sameCaseReleaseCount(String admission,String learner,String card)throws Exception{
        try(var c=db();var statement=c.prepareStatement("""
            select count(*) from admission_enrollment e
            join student_placement p on p.school_id=e.school_id and p.student_id=e.student_id
            join exam_mark m on m.school_id=p.school_id and m.student_id=p.student_id
                and m.year_id=p.year_id and m.class_id=p.class_id and m.released_version=1
            join exam_mark_delivery d on d.school_id=m.school_id and d.exam_id=m.exam_id and d.student_id=m.student_id
                and d.mark_version=m.released_version and d.withdrawn_at is null
            join school_report_card c on c.school_id=e.school_id and c.student_id=e.student_id
                and c.year_id=p.year_id and c.class_id=p.class_id
            join school_report_card_review r on r.school_id=c.school_id and r.card_id=c.id and r.released_version=1
            join school_report_card_revision v on v.school_id=c.school_id and v.card_id=c.id and v.version=r.released_version
            join school_report_card_schedule s on s.school_id=c.school_id and s.card_id=c.id and s.state='RELEASED'
                and s.card_version=v.version and s.schedule_revision=2
            where e.school_id=? and e.case_id=? and e.student_id=? and p.class_id=? and m.exam_id=?
                and c.term_id=? and c.id=? and v.snapshot#>>'{exams,0,examId}'=m.exam_id::text
                and v.snapshot#>>'{exams,0,markVersion}'=d.mark_version::text
            """)){
            statement.setObject(1,SCHOOL);statement.setObject(2,UUID.fromString(admission));
            statement.setObject(3,UUID.fromString(learner));statement.setObject(4,CLASS_A);statement.setObject(5,EXAM_A);
            statement.setObject(6,TERM);statement.setObject(7,UUID.fromString(card));
            try(var rows=statement.executeQuery()){assertThat(rows.next()).isTrue();return rows.getLong(1);}
        }
    }

    private static void seedSchool()throws Exception{
        execute("""
            insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                values('%1$s','synthetic-admission-placement-exam','Synthetic admissions school','#164E63','UTC','en-IN',true);
            insert into school_module_setting(school_id,module_key,enabled,revision)
                values('%1$s','exams',true,1),('%1$s','attendance',true,1);
            insert into academic_year(school_id,id,label,starts_on,ends_on)
                values('%1$s','%2$s','Synthetic year','2025-01-01','2025-12-31');
            insert into academic_term(school_id,year_id,id,label,starts_on,ends_on)
                values('%1$s','%2$s','%3$s','Synthetic term','2025-01-01','2025-06-30');
            insert into academic_class(school_id,year_id,id,label,section)
                values('%1$s','%2$s','%4$s','Synthetic cohort','A'),('%1$s','%2$s','%5$s','Synthetic cohort','B');
            insert into academic_subject(school_id,year_id,id,code,label)
                values('%1$s','%2$s','%6$s','MATH','Synthetic mathematics');
            insert into exam_session(school_id,year_id,term_id,class_id,subject_id,id,title,exam_on,starts_minute,ends_minute,state)
                values('%1$s','%2$s','%3$s','%4$s','%6$s','%7$s','Synthetic exact exam A','2025-03-02',540,600,'PUBLISHED'),
                      ('%1$s','%2$s','%3$s','%5$s','%6$s','%8$s','Synthetic exact exam B','2025-03-02',540,600,'PUBLISHED');
            insert into exam_mark_policy(school_id,exam_id,maximum_points) values('%1$s','%7$s',100),('%1$s','%8$s',100);
            """.formatted(SCHOOL,YEAR,TERM,CLASS_A,CLASS_B,SUBJECT,EXAM_A,EXAM_B));
        grant(REGISTRAR,9,"admissions.configure","admissions.read","admissions.intake","admissions.transition",
            "admissions.decide","admissions.enroll","students.create","students.read","academics.manage");
        grant(ENTRY_A,10,"exams.marks.enter");
        grant(ENTRY_B,11,"exams.marks.enter");
        grant(REVIEWER,12,"exams.marks.approve","exams.marks.publish");
        grant(ACCOUNT_MANAGER,15,"students.read","students.accounts.manage");
        execute("""
            insert into school_membership(school_id,subject) values('%1$s','%8$s');
            insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values
                ('%1$s','%2$s','%3$s','%5$s',false),('%1$s','%2$s','%4$s','%6$s',false),
                ('%1$s','%2$s','%3$s','%7$s',false),('%1$s','%2$s','%3$s','%8$s',true);
            """.formatted(SCHOOL,YEAR,CLASS_A,CLASS_B,ENTRY_A,ENTRY_B,REVIEWER,ATTENDANCE_WRITER));
    }

    private static void verifyPersistence(String admission,String learner)throws Exception{
        try(var c=db();var s=c.createStatement();var r=s.executeQuery("""
            select (
                select count(*) from admission_enrollment e join public_admission_submission app
                    on app.school_id=e.school_id and app.case_id=e.case_id and app.applicant_subject='%8$s'
                where e.school_id='%1$s' and e.case_id='%2$s' and e.student_id='%3$s'
            ), (
                select count(*) from student_placement where school_id='%1$s' and year_id='%4$s' and student_id='%3$s' and class_id='%5$s'
            ), (
                select count(*) from exam_mark where school_id='%1$s' and student_id='%3$s'
                    and exam_id='%6$s' and class_id='%5$s' and released_version=1
            ), (
                select count(*) from exam_mark where school_id='%1$s' and student_id='%3$s'
            ), (
                select count(*) from exam_mark_delivery where school_id='%1$s' and student_id='%3$s'
                    and exam_id='%6$s' and mark_version=1 and withdrawn_at is null
            ), (
                select count(*) from audit_event where school_id='%1$s' and target_resource_id='%3$s'
                    and action='exams.marks.release' and resource_id='%6$s' and actor_subject='%7$s'
            ), (
                select count(*) from audit_event where school_id='%1$s' and target_resource_id='%3$s'
                    and action in ('exams.marks.recorded','exams.marks.approve','exams.marks.release')
            ), (
                select count(*) from student_account a join school_membership m
                    on m.school_id=a.school_id and m.subject=a.subject and m.active
                join school_member_invite i
                    on i.school_id=a.school_id and i.student_account_student_id=a.student_id
                    and i.redeemed_subject=a.subject and i.redeemed_at is not null
                join audit_event e on e.school_id=a.school_id and e.resource_id=a.student_id
                    and e.actor_subject=a.subject and e.action='school.student-account.linked'
                where a.school_id='%1$s' and a.student_id='%3$s' and a.subject='%9$s' and a.revoked_at is null
            )
            """.formatted(SCHOOL,admission,learner,YEAR,CLASS_A,EXAM_A,REVIEWER,APPLICANT,LEARNER))){
            assertThat(r.next()).isTrue();
            assertThat(List.of(r.getLong(1),r.getLong(2),r.getLong(3),r.getLong(4),r.getLong(5),r.getLong(6),r.getLong(7),r.getLong(8)))
                .containsExactly(1L,1L,1L,1L,1L,1L,3L,1L);
        }
    }

    private ResultActions call(MockHttpServletRequestBuilder request,String actor,String payload)throws Exception{
        if(payload!=null)request.contentType(MediaType.APPLICATION_JSON).content(payload);
        return mvc.perform(request.with(jwt().jwt(j->j.subject(actor))));
    }
    private JsonNode body(ResultActions actions)throws Exception{return json.readTree(actions.andReturn().getResponse().getContentAsString());}
    private String opaqueId(ResultActions actions)throws Exception{return UUID.fromString(body(actions).get("id").asText()).toString();}
    private static UUID id(long number){return new UUID(0xa959000000004000L,0x8000000000000000L+number);}
    private static java.sql.Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static void execute(String sql)throws Exception{try(var c=db();var s=c.createStatement()){s.execute(sql);}}
    private static void grant(String actor,long roleNumber,String... permissions)throws Exception{
        UUID role=id(roleNumber);
        execute("""
            insert into school_membership(school_id,subject) values('%1$s','%2$s');
            insert into school_role(school_id,id,label) values('%1$s','%3$s','Synthetic role %3$s');
            insert into membership_role(school_id,subject,role_id) values('%1$s','%2$s','%3$s');
            """.formatted(SCHOOL,actor,role));
        for(String permission:permissions)execute("""
            insert into role_permission(school_id,role_id,permission) values('%s','%s','%s');
            """.formatted(SCHOOL,role,permission));
    }
}
