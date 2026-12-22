package com.eduverse;

import java.sql.DriverManager;
import java.time.OffsetDateTime;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.TestInstance;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Import;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.test.web.servlet.MockMvc;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@SpringBootTest(properties={"EDU_PLATFORM_PROVISIONER_SUBJECTS=synthetic-provisioner",
    "EDU_DOCUMENT_INGEST_SUBJECTS=synthetic-ingest","EDU_DOCUMENT_SCANNER_SUBJECTS=synthetic-scanner",
    "eduverse.scheduled-report-release=true","eduverse.scheduled-report-release-delay-ms=3600000",
    "eduverse.admissions-test-blob-store=true"})
@AutoConfigureMockMvc
@Import(SchoolDirectoryTest.TestJwt.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class SchoolDirectoryTest {
    static final UUID A=UUID.fromString("ab100000-0000-4000-8000-000000000001");
    static final UUID B=UUID.fromString("ab100000-0000-4000-8000-000000000002");
    static final UUID C=UUID.fromString("ab100000-0000-4000-8000-000000000003");
    static final UUID ROLE=UUID.fromString("ab200000-0000-4000-8000-000000000001");
    static final UUID MANAGER=UUID.fromString("ab200000-0000-4000-8000-000000000003");
    static final UUID READER=UUID.fromString("ab200000-0000-4000-8000-000000000002");
    @Autowired MockMvc mvc;
    @Autowired JdbcTemplate app;
    @Autowired ReportCardScheduleService reportSchedules;
    @org.springframework.test.context.DynamicPropertySource
    static void syntheticBlobKey(org.springframework.test.context.DynamicPropertyRegistry registry) {
        byte[] key=new byte[32];
        new java.security.SecureRandom().nextBytes(key);
        var encoded=java.util.Base64.getEncoder().encodeToString(key);
        java.util.Arrays.fill(key,(byte)0);
        registry.add("EDU_ADMISSIONS_TEST_BLOB_KEY",()->encoded);
    }
    @TestConfiguration(proxyBeanMethods=false)
    static class TestJwt {
        @Bean JwtDecoder decoder() {
            return token -> { throw new JwtException("Only injected test principals are allowed"); };
        }
    }

    @BeforeAll
    void fixture() throws Exception {
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
            System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
            var s=c.createStatement()) {
            s.execute("""
                insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                values ('%s','cedar-school','Cedar School','#164E63','Asia/Kolkata','en-IN',true),
                ('%s','willow-school','Willow School','#4C1D95','Europe/London','en-GB',false);
                insert into school_membership(school_id,subject) values ('%s','writer'),('%s','reader'),('%s','other');
                insert into school_role values ('%s','%s','Registrar'),('%s','%s','Reviewer');
                insert into role_permission values ('%s','%s','students.create'),('%s','%s','students.read'),('%s','%s','students.read');
                insert into membership_role values ('%s','writer','%s'),('%s','reader','%s');
                """.formatted(A,B,A,A,B,A,ROLE,A,READER,A,ROLE,A,ROLE,A,READER,A,ROLE,A,READER));
            s.execute("""
                insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                values ('%s','oak-school','Oak School','#164E63','Asia/Kolkata','en-IN',false);
                insert into school_membership(school_id,subject) values ('%s','brand-editor');
                insert into school_role values ('%s','%s','Brand editor');
                insert into role_permission values ('%s','%s','schools.brand.configure');
                insert into membership_role values ('%s','brand-editor','%s');
                """.formatted(C,C,C,ROLE,C,ROLE,C,ROLE));
            s.execute("""
                insert into school_membership(school_id,subject) values ('%s','role-manager');
                insert into school_role(school_id,id,label) values ('%s','%s','Protected administrator');
                insert into role_permission(school_id,role_id,permission)
                values ('%s','%s','schools.roles.manage'),('%s','%s','students.read');
                insert into membership_role values ('%s','role-manager','%s');
                """.formatted(C,C,MANAGER,C,MANAGER,C,MANAGER,C,MANAGER));
            s.execute("insert into school_membership(school_id,subject) values ('"+C+"','role-recipient')");
            s.execute("""
                insert into school_membership(school_id,subject) values ('%s','academics-manager');
                insert into school_role(school_id,id,label) values ('%s','%s','Academic manager');
                insert into role_permission(school_id,role_id,permission)
                values ('%s','%s','academics.read'),('%s','%s','academics.manage'),
                ('%s','%s','students.read'),('%s','%s','students.create');
                insert into membership_role values ('%s','academics-manager','%s');
                """.formatted(B,B,MANAGER,B,MANAGER,B,MANAGER,B,MANAGER,B,MANAGER,B,MANAGER));

        }
    }

    @Test
    void publicBrandHasNoInternalIdAndDisabledSchoolIsHidden() throws Exception {
        mvc.perform(get("/api/v1/public/schools/cedar-school")).andExpect(status().isOk())
            .andExpect(jsonPath("$.brandColor").value("#164E63")).andExpect(jsonPath("$.id").doesNotExist());
        mvc.perform(get("/api/v1/public/schools/willow-school")).andExpect(status().isNotFound());
    }

    @Test
    void membershipsAreBasedOnVerifiedSubject() throws Exception {
        mvc.perform(get("/api/v1/me/schools")).andExpect(status().isUnauthorized());
        mvc.perform(get("/api/v1/me/schools").with(jwt().jwt(j->j.subject("writer"))))
            .andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1))
            .andExpect(jsonPath("$[0].id").value(A.toString()));
    }

    @Test
    void createsAndListsOnlyInAuthorizedTenant() throws Exception {
        var auth=jwt().jwt(j->j.subject("writer"));
        var json="{\"studentNumber\":\"DEMO-01\",\"displayName\":\"  Synthetic Learner  \"}";
        mvc.perform(post("/api/v1/schools/{id}/students",A).with(auth)
                .contentType(MediaType.APPLICATION_JSON).content(json))
            .andExpect(status().isCreated()).andExpect(jsonPath("$.displayName").value("Synthetic Learner"));
        mvc.perform(get("/api/v1/schools/{id}/students",A).with(jwt().jwt(j->j.subject("reader"))))
            .andExpect(status().isOk()).andExpect(jsonPath("$[0].studentNumber").value("DEMO-01"));
        mvc.perform(post("/api/v1/schools/{id}/students",A).with(auth)
                .contentType(MediaType.APPLICATION_JSON).content(json)).andExpect(status().isConflict());
        mvc.perform(get("/api/v1/schools/{id}/students",B).with(auth)).andExpect(status().isForbidden());
        mvc.perform(get("/api/v1/schools/{id}/students",A).with(jwt().jwt(j->j.subject("other"))))
            .andExpect(status().isForbidden());
        mvc.perform(post("/api/v1/schools/{id}/students",A).with(jwt().jwt(j->j.subject("reader")))
                .contentType(MediaType.APPLICATION_JSON).content(json)).andExpect(status().isForbidden());
        assertThat(app.queryForObject("select count(*) from student",Long.class)).isZero();
    }

    @Test
    void invalidInputIsRejectedBeforeMutation() throws Exception {
        mvc.perform(post("/api/v1/schools/{id}/students",A).with(jwt().jwt(j->j.subject("writer")))
                .contentType(MediaType.APPLICATION_JSON).content("{\"studentNumber\":\"  \"}"))
            .andExpect(status().isBadRequest());
        mvc.perform(get("/api/v1/schools/{id}/students?limit=101",A).with(jwt().jwt(j->j.subject("writer"))))
            .andExpect(status().isBadRequest());
    }

    @Test
    void onlyAuthorizedEditorCanPublishAndStaleRevisionCannotOverwrite() throws Exception {
        var request="""
            {"displayName":"Oak Academy","brandColor":"#203040","timezone":"Asia/Kolkata",
             "locale":"en-IN","publicEnabled":true,"expectedRevision":0}
            """;
        var editor=jwt().jwt(j->j.subject("brand-editor"));
        mvc.perform(get("/api/v1/schools/{id}/branding",C).with(editor))
            .andExpect(status().isOk()).andExpect(jsonPath("$.brandRevision").value(0));
        mvc.perform(put("/api/v1/schools/{id}/branding",C).with(jwt().jwt(j->j.subject("writer")))
            .contentType(MediaType.APPLICATION_JSON).content(request)).andExpect(status().isForbidden());
        mvc.perform(put("/api/v1/schools/{id}/branding",A).with(editor)
            .contentType(MediaType.APPLICATION_JSON).content(request)).andExpect(status().isForbidden());
        mvc.perform(put("/api/v1/schools/{id}/branding",C).with(editor)
            .contentType(MediaType.APPLICATION_JSON).content(request.replace("Asia/Kolkata","Moon/Base")))
            .andExpect(status().isBadRequest());
        mvc.perform(put("/api/v1/schools/{id}/branding",C).with(editor)
            .contentType(MediaType.APPLICATION_JSON).content(request))
            .andExpect(status().isOk()).andExpect(jsonPath("$.brandRevision").value(1));
        mvc.perform(put("/api/v1/schools/{id}/branding",C).with(editor)
            .contentType(MediaType.APPLICATION_JSON).content(request)).andExpect(status().isConflict());
        mvc.perform(get("/api/v1/public/schools/oak-school")).andExpect(status().isOk())
            .andExpect(jsonPath("$.displayName").value("Oak Academy"));
        assertThat(app.update("update school set display_name='never written' where id=?",C)).isZero();
    }

    @Test
    void delegatedRoleEditsCannotEscalateOrCrossSchools() throws Exception {
        var manager=jwt().jwt(j->j.subject("role-manager"));
        var allowed="""
            {"label":"Catalog reader","permissions":["students.read"]}
            """;
        mvc.perform(get("/api/v1/schools/{school}/roles",A).with(manager)).andExpect(status().isForbidden());
        mvc.perform(post("/api/v1/schools/{school}/roles",C).with(manager)
            .contentType(MediaType.APPLICATION_JSON).content(allowed.replace("students.read","students.create")))
            .andExpect(status().isForbidden());
        mvc.perform(post("/api/v1/schools/{school}/roles",C).with(manager)
            .contentType(MediaType.APPLICATION_JSON).content(allowed.replace("students.read","schools.roles.manage")))
            .andExpect(status().isBadRequest());
        var result=mvc.perform(post("/api/v1/schools/{school}/roles",C).with(manager)
            .contentType(MediaType.APPLICATION_JSON).content(allowed)).andExpect(status().isCreated())
            .andExpect(jsonPath("$.permissions[0]").value("students.read")).andReturn();
        var id=new com.fasterxml.jackson.databind.ObjectMapper().readTree(result.getResponse().getContentAsString())
            .get("id").asText();
        var edit="""
            {"label":"Reader revised","permissions":["students.read"],"expectedRevision":0}
            """;
        mvc.perform(put("/api/v1/schools/{school}/roles/{role}",C,MANAGER).with(manager)
            .contentType(MediaType.APPLICATION_JSON).content(edit)).andExpect(status().isForbidden());
        mvc.perform(put("/api/v1/schools/{school}/roles/{role}",C,id).with(manager)
            .contentType(MediaType.APPLICATION_JSON).content(edit)).andExpect(status().isOk())
            .andExpect(jsonPath("$.revision").value(1));
        mvc.perform(put("/api/v1/schools/{school}/roles/{role}",C,id).with(manager)
            .contentType(MediaType.APPLICATION_JSON).content(edit)).andExpect(status().isConflict());
    }

    @Test
    void grantAndRevokeOnlyAuthorizedExistingMemberships() throws Exception {
        var manager=jwt().jwt(j->j.subject("role-manager"));
        var recipient=jwt().jwt(j->j.subject("role-recipient"));
        String path="/api/v1/schools/{school}/roles/{role}/members";
        String target="""
            {"subject":"role-recipient"}
            """;
        var create=mvc.perform(post("/api/v1/schools/{school}/roles",C).with(manager)
            .contentType(MediaType.APPLICATION_JSON).content("""
              {"label":"Second catalog reader","permissions":["students.read"]}
              """)).andExpect(status().isCreated()).andReturn();
        var id=new com.fasterxml.jackson.databind.ObjectMapper().readTree(create.getResponse().getContentAsString())
            .get("id").asText();
        mvc.perform(put(path,C,id).with(manager).contentType(MediaType.APPLICATION_JSON)
            .content(target.replace("role-recipient","other"))).andExpect(status().isNotFound());
        mvc.perform(put(path,C,MANAGER).with(manager).contentType(MediaType.APPLICATION_JSON)
            .content(target)).andExpect(status().isForbidden());
        mvc.perform(get("/api/v1/schools/{id}/students",C).with(recipient)).andExpect(status().isForbidden());
        for(int i=0;i<2;i++) mvc.perform(put(path,C,id).with(manager)
            .contentType(MediaType.APPLICATION_JSON).content(target)).andExpect(status().isNoContent());
        mvc.perform(get("/api/v1/schools/{id}/students",C).with(recipient)).andExpect(status().isOk());
        for(int i=0;i<2;i++) mvc.perform(delete(path,C,id).with(manager)
            .contentType(MediaType.APPLICATION_JSON).content(target)).andExpect(status().isNoContent());
        mvc.perform(get("/api/v1/schools/{id}/students",C).with(recipient)).andExpect(status().isForbidden());
    }

    @Test
    void academicYearsAndClassesAreTenantScopedAndValidateDates() throws Exception {
        var auth=jwt().jwt(j->j.subject("academics-manager"));
        String path="/api/v1/schools/{school}/academic-years";
        var year="""
            {"label":"Fall 2026 to Spring 2027","startsOn":"2026-08-10","endsOn":"2027-06-20"}
            """;
        mvc.perform(post(path,A).with(auth).contentType(MediaType.APPLICATION_JSON)
            .content(year)).andExpect(status().isForbidden());
        mvc.perform(post(path,B).with(auth).contentType(MediaType.APPLICATION_JSON)
            .content(year.replace("2027-06-20","2025-06-20"))).andExpect(status().isBadRequest());
        var created=mvc.perform(post(path,B).with(auth).contentType(MediaType.APPLICATION_JSON)
            .content(year)).andExpect(status().isCreated()).andReturn();
        var id=new com.fasterxml.jackson.databind.ObjectMapper().readTree(created.getResponse().getContentAsString())
            .get("id").asText();
        mvc.perform(get(path,B).with(auth)).andExpect(status().isOk())
            .andExpect(jsonPath("$[*].id").value(org.hamcrest.Matchers.hasItem(id)));
        mvc.perform(get(path,A).with(auth)).andExpect(status().isForbidden());
        var group="""
            {"label":"Foundation cohort","section":"Blue"}
            """;
        mvc.perform(post(path+"/{year}/classes",B,UUID.randomUUID()).with(auth)
            .contentType(MediaType.APPLICATION_JSON).content(group)).andExpect(status().isNotFound());
        mvc.perform(post(path+"/{year}/classes",B,id).with(auth)
            .contentType(MediaType.APPLICATION_JSON).content(group)).andExpect(status().isCreated())
            .andExpect(jsonPath("$.yearId").value(id));
        mvc.perform(post(path+"/{year}/classes",B,id).with(auth)
            .contentType(MediaType.APPLICATION_JSON).content(group)).andExpect(status().isConflict());
        mvc.perform(get(path+"/{year}/classes",B,id).with(auth))
            .andExpect(status().isOk()).andExpect(jsonPath("$[0].section").value("Blue"));
        assertThat(app.queryForObject("select count(*) from academic_year",Long.class)).isZero();
    }

    @Test
    void studentPlacementIsIdempotentAndRosterCannotLeakAcrossSchools() throws Exception {
        var admin=jwt().jwt(j->j.subject("academics-manager"));
        String path="/api/v1/schools/"+B+"/academic-years";
        String student=id(mvc.perform(post("/api/v1/schools/{school}/students",B).with(admin)
            .contentType(MediaType.APPLICATION_JSON).content("""
              {"studentNumber":"DEMO-ENROLL","displayName":"Synthetic Roster Student"}
              """)).andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
        String year=id(mvc.perform(post(path).with(admin).contentType(MediaType.APPLICATION_JSON).content("""
              {"label":"Enrollment pilot","startsOn":"2027-01-08","endsOn":"2027-11-29"}
              """)).andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
        String cls1=id(mvc.perform(post(path+"/"+year+"/classes").with(admin).contentType(MediaType.APPLICATION_JSON)
            .content("""
              {"label":"Design cohort","section":"A"}
              """)).andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
        String cls2=id(mvc.perform(post(path+"/"+year+"/classes").with(admin).contentType(MediaType.APPLICATION_JSON)
            .content("""
              {"label":"Design cohort","section":"B"}
              """)).andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
        String placement=path+"/"+year+"/students/"+student+"/placement";
        String body = """
            {"classId":"%s"}
            """;
        mvc.perform(put(placement).with(admin).contentType(MediaType.APPLICATION_JSON)
            .content(body.formatted(UUID.randomUUID()))).andExpect(status().isNotFound());
        for(int i=0;i<2;i++) mvc.perform(put(placement).with(admin)
            .contentType(MediaType.APPLICATION_JSON).content(body.formatted(cls1)))
            .andExpect(status().isOk()).andExpect(jsonPath("$.studentId").value(student));
        mvc.perform(put(placement).with(admin).contentType(MediaType.APPLICATION_JSON)
            .content(body.formatted(cls2))).andExpect(status().isConflict());
        String roster=path+"/"+year+"/classes/"+cls1+"/students";
        mvc.perform(get(roster).with(admin)).andExpect(status().isOk())
            .andExpect(jsonPath("$[0].studentNumber").value("DEMO-ENROLL"));
        mvc.perform(get(roster).with(jwt().jwt(j->j.subject("writer")))).andExpect(status().isForbidden());
        assertThat(app.queryForObject("select count(*) from student_placement",Long.class)).isZero();
    }

    @Test
    void attendanceRequiresPermissionRosterAndExpectedRevision() throws Exception {
        var admin=jwt().jwt(j->j.subject("academics-manager"));
        String classes="/api/v1/schools/"+B+"/academic-years";
        String student=id(mvc.perform(post("/api/v1/schools/{school}/students",B).with(admin)
            .contentType(MediaType.APPLICATION_JSON)
            .content("""
                {"studentNumber":"DEMO-ATTEND","displayName":"Attendance Test Student"}
                """)).andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
        String year=id(mvc.perform(post(classes).with(admin).contentType(MediaType.APPLICATION_JSON).content("""
                {"label":"Attendance pilot","startsOn":"2024-01-08","endsOn":"2099-11-29"}
                """)).andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
        classes+="/"+year;
        String cohort=id(mvc.perform(post(classes+"/classes").with(admin).contentType(MediaType.APPLICATION_JSON)
            .content("""
                {"label":"Attendance QA","section":"A"}
                """)).andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
        String base=classes+"/classes/"+cohort+"/attendance/";
        String roster=base+"2025-01-20";
        String body="""
            {"status":"PRESENT","expectedRevision":0}
            """;
        mvc.perform(get(roster).with(admin)).andExpect(status().isForbidden());
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
            System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
            var s=c.createStatement()) {
            s.execute("""
                insert into role_permission values ('%1$s','%2$s','attendance.read'),('%1$s','%2$s','attendance.manage'),
                    ('%1$s','%2$s','attendance.corrections.decide'),('%1$s','%2$s','calendar.manage')
                """.formatted(B,MANAGER));
        }
        try {
            mvc.perform(put(roster+"/"+student).with(admin).contentType(MediaType.APPLICATION_JSON).content(body))
                .andExpect(status().isNotFound());
            mvc.perform(put(classes+"/students/"+student+"/placement").with(admin)
                .contentType(MediaType.APPLICATION_JSON).content("{\"classId\":\""+cohort+"\"}"))
                .andExpect(status().isOk());
            mvc.perform(get(roster+"/roster").with(admin)).andExpect(status().isOk())
                .andExpect(jsonPath("$[0].studentId").value(student))
                .andExpect(jsonPath("$[0].studentNumber").value("DEMO-ATTEND"))
                .andExpect(jsonPath("$[0].displayName").value("Attendance Test Student"))
                .andExpect(jsonPath("$[0].status").isEmpty())
                .andExpect(jsonPath("$[0].revision").isEmpty());
            mvc.perform(get(roster+"/roster").with(jwt().jwt(j->j.subject("writer"))))
                .andExpect(status().isForbidden());
            mvc.perform(put(roster+"/"+student).with(admin).contentType(MediaType.APPLICATION_JSON).content("""
                {"status":0,"expectedRevision":0}
                """)).andExpect(status().isBadRequest());
            mvc.perform(put(base+"2099-01-20/"+student).with(admin).contentType(MediaType.APPLICATION_JSON).content(body))
                .andExpect(status().isBadRequest());
            mvc.perform(put(roster+"/"+student).with(admin).contentType(MediaType.APPLICATION_JSON).content(body))
                .andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1));
            mvc.perform(put(roster+"/"+student).with(admin).contentType(MediaType.APPLICATION_JSON).content(body))
                .andExpect(status().isConflict());
            mvc.perform(put(roster+"/"+student).with(admin).contentType(MediaType.APPLICATION_JSON).content("""
                {"status":"EXCUSED","expectedRevision":1}
                """)).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(2));
            mvc.perform(get(roster).with(admin)).andExpect(status().isOk())
                .andExpect(jsonPath("$[0].studentId").value(student))
                .andExpect(jsonPath("$[0].status").value("EXCUSED"));
            mvc.perform(get(roster+"/roster?limit=1").with(admin)).andExpect(status().isOk())
                .andExpect(jsonPath("$[0].status").value("EXCUSED"))
                .andExpect(jsonPath("$[0].revision").value(2));
            mvc.perform(get(roster+"/roster?after=DEMO-ATTEND").with(admin)).andExpect(status().isOk())
                .andExpect(jsonPath("$.length()").value(0));
            mvc.perform(get(roster+"?after="+student).with(admin)).andExpect(status().isOk())
                .andExpect(jsonPath("$.length()").value(0));
            mvc.perform(get(roster.replace(B.toString(),A.toString())).with(admin))
                .andExpect(status().isForbidden());
            assertThat(app.queryForObject("select count(*) from class_attendance",Long.class)).isZero();
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
                System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var s=c.createStatement();
                var rs=s.executeQuery("select count(*) from audit_event where action='academic.attendance.marked' and resource_id='"+student+"'")) {
                rs.next();
                assertThat(rs.getLong(1)).isEqualTo(2);
            }
            verifyAttendanceCorrections(roster,student,year,cohort,admin);
            String calendar="/api/v1/schools/"+B+"/calendar-events";
            String closure=id(mvc.perform(post(calendar).with(admin).contentType(MediaType.APPLICATION_JSON)
                .content("""
                   {"yearId":"%s","title":"Synthetic closure","kind":"CLOSURE","startsOn":"2025-01-20","endsOn":"2025-01-20"}
                   """.formatted(year))).andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
            mvc.perform(put(calendar+"/"+closure+"/state").with(admin).contentType(MediaType.APPLICATION_JSON)
                .content("{\"state\":\"PUBLISHED\",\"expectedRevision\":0}")).andExpect(status().isOk());
            mvc.perform(put(roster+"/"+student).with(admin).contentType(MediaType.APPLICATION_JSON)
                .content("{\"status\":\"PRESENT\",\"expectedRevision\":6}")).andExpect(status().isLocked());
            mvc.perform(get(roster).with(admin)).andExpect(jsonPath("$[0].revision").value(6));
            verifyFamilyAttendanceHistory(student);
            verifyAttendanceBatch(classes,cohort,student,roster,admin);
        } finally {
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
                System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var s=c.createStatement()) {
                s.execute("delete from role_permission where school_id='"+B+"' and role_id='"+MANAGER+"' and permission in ('attendance.read','attendance.manage','attendance.corrections.decide','calendar.manage')");
            }
        }
    }

    private void verifyAttendanceBatch(String yearPath,String classId,String regularStudent,String publishedClosureDay,
            org.springframework.test.web.servlet.request.RequestPostProcessor admin) throws Exception {
        String school="/api/v1/schools/"+B;
        String learner=id(mvc.perform(post(school+"/students").with(admin).contentType(MediaType.APPLICATION_JSON)
            .content("{\"studentNumber\":\"ZZ-ATTENDANCE-BATCH\",\"displayName\":\"Synthetic Batch Learner\"}"))
            .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
        mvc.perform(put(yearPath+"/students/"+learner+"/placement").with(admin).contentType(MediaType.APPLICATION_JSON)
            .content("{\"classId\":\""+classId+"\"}")).andExpect(status().isOk());
        String open=publishedClosureDay.replace("2025-01-20","2025-01-22"), endpoint=open+"/batch";
        String item="{\"studentId\":\"%s\",\"status\":\"%s\",\"expectedRevision\":%d}";
        String payload="{\"marks\":[%s,%s]}";
        var unauthorized=jwt().jwt(j->j.subject("writer"));
        mvc.perform(get(endpoint+"/capabilities").with(unauthorized)).andExpect(status().isForbidden());
        mvc.perform(get(endpoint+"/capabilities").with(admin)).andExpect(status().isOk())
            .andExpect(jsonPath("$.closed").value(false)).andExpect(jsonPath("$.requiresApprovalForExisting").value(false));
        mvc.perform(get(publishedClosureDay+"/batch/capabilities").with(admin)).andExpect(status().isOk())
            .andExpect(jsonPath("$.closed").value(true));
        String first=item.formatted(regularStudent,"PRESENT",0);
        String second=item.formatted(learner,"ABSENT",0);
        mvc.perform(put(endpoint).with(unauthorized).contentType(MediaType.APPLICATION_JSON).content(payload.formatted(first,second)))
            .andExpect(status().isForbidden());
        mvc.perform(put(publishedClosureDay+"/batch").with(admin).contentType(MediaType.APPLICATION_JSON).content(payload.formatted(first,second)))
            .andExpect(status().isLocked());
        mvc.perform(put(endpoint).with(admin).contentType(MediaType.APPLICATION_JSON).content(payload.formatted(first,first)))
            .andExpect(status().isBadRequest());
        mvc.perform(put(endpoint).with(admin).contentType(MediaType.APPLICATION_JSON).content(
            payload.formatted(first,item.formatted("7fffffff-ffff-7fff-7fff-ffffffffffff","ABSENT",0))))
            .andExpect(status().isNotFound());
        mvc.perform(get(open).with(admin)).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        mvc.perform(put(endpoint).with(admin).contentType(MediaType.APPLICATION_JSON).content(payload.formatted(first,second)))
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.marks[0].studentId").value(regularStudent))
            .andExpect(jsonPath("$.marks[1].studentId").value(learner))
            .andExpect(jsonPath("$.marks[0].revision").value(1));
        String earlier=UUID.fromString(regularStudent).compareTo(UUID.fromString(learner))<0?regularStudent:learner;
        String later=earlier.equals(learner)?regularStudent:learner;
        mvc.perform(put(endpoint).with(admin).contentType(MediaType.APPLICATION_JSON).content(
            payload.formatted(item.formatted(earlier,"EXCUSED",1),item.formatted(later,"LATE",11))))
            .andExpect(status().isConflict());
        mvc.perform(get(open).with(admin)).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(2))
            .andExpect(jsonPath("$[?(@.studentId == '"+regularStudent+"')].status").value(org.hamcrest.Matchers.contains("PRESENT")))
            .andExpect(jsonPath("$[?(@.studentId == '"+learner+"')].status").value(org.hamcrest.Matchers.contains("ABSENT")))
            .andExpect(jsonPath("$[*].revision").value(org.hamcrest.Matchers.everyItem(org.hamcrest.Matchers.is(1))));
    }

    private void verifyFamilyAttendanceHistory(String student) throws Exception {
        var own=jwt().jwt(j->j.subject("attendance-learner"));
        var parent=jwt().jwt(j->j.subject("attendance-guardian"));
        var unrelated=jwt().jwt(j->j.subject("attendance-unrelated"));
        UUID studentId=UUID.fromString(student);
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
            System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
            var sql=c.createStatement()) {
            sql.execute("""
                insert into school_membership(school_id,subject)
                values ('%1$s','attendance-learner'),('%1$s','attendance-guardian'),('%1$s','attendance-unrelated');
                insert into student_account(school_id,student_id,subject) values ('%1$s','%2$s','attendance-learner');
                insert into guardian_relationship(school_id,student_id,subject) values ('%1$s','%2$s','attendance-guardian');
                """.formatted(B,studentId));
        }
        String reports="/api/v1/schools/"+B+"/my-attendance", child=reports+"/children/"+student;
        final String window="?from=2025-01-20&to=2025-01-21";
        mvc.perform(get(reports+window).with(parent)).andExpect(status().isNotFound());
        mvc.perform(get(child+window).with(own)).andExpect(status().isNotFound());
        mvc.perform(get(child+window).with(unrelated)).andExpect(status().isNotFound());
        mvc.perform(get(child.replace(B.toString(),A.toString())+window).with(parent)).andExpect(status().isNotFound());
        var first=mvc.perform(get(child+window+"&limit=1").with(parent)).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.length()").value(1))
            .andExpect(jsonPath("$[0].date").value("2025-01-21")).andExpect(jsonPath("$[0].status").value("PRESENT"))
            .andExpect(jsonPath("$[0].classLabel").value("Attendance QA"))
            .andExpect(jsonPath("$[0].studentId").doesNotExist()).andExpect(jsonPath("$[0].reason").doesNotExist())
            .andReturn().getResponse().getContentAsString();
        String cursor=new com.fasterxml.jackson.databind.ObjectMapper().readTree(first).get(0).get("cursor").asText();
        mvc.perform(get(child+window).with(parent).param("after",cursor)).andExpect(status().isOk())
            .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].date").value("2025-01-20"))
            .andExpect(jsonPath("$[0].status").value("EXCUSED"));
        mvc.perform(get(reports+window).with(own)).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(2));
        mvc.perform(get(reports+window).with(own).param("after","z".repeat(47))).andExpect(status().isBadRequest());
        mvc.perform(get(reports+"?from=2023-01-01&to=2025-01-21").with(own)).andExpect(status().isBadRequest());
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
            System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
            var sql=c.prepareStatement("update guardian_relationship set revoked_at=now() where school_id=? and student_id=? and subject='attendance-guardian'")) {
            sql.setObject(1,B);sql.setObject(2,studentId);
            assertThat(sql.executeUpdate()).isEqualTo(1);
        }
        mvc.perform(get(child+window).with(parent)).andExpect(status().isNotFound());
        mvc.perform(get(reports+window).with(own)).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(2));
    }

    private void verifyAttendanceCorrections(String date,String student,String year,String cls,
            org.springframework.test.web.servlet.request.RequestPostProcessor admin) throws Exception {
        var teacher=jwt().jwt(j->j.subject("attendance-correction-teacher"));
        var outsider=jwt().jwt(j->j.subject("writer"));
        String requests=date+"/corrections";
        String request="""
            {"studentId":"%s","expectedMarkRevision":2,"requestedStatus":"LATE","reason":"Synthetic bell timing correction"}
            """.formatted(student);
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
            System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
            var sql=c.createStatement()) {
            sql.execute("""
                insert into school_membership(school_id,subject) values ('%1$s','attendance-correction-teacher');
                insert into school_role(school_id,id,label) values ('%1$s','2f414279-7a31-4ef6-940a-fbbff843a53b','Synthetic attendance correction');
                insert into role_permission values ('%1$s','2f414279-7a31-4ef6-940a-fbbff843a53b','attendance.corrections.request'),
                    ('%1$s','2f414279-7a31-4ef6-940a-fbbff843a53b','attendance.corrections.decide');
                insert into membership_role values ('%1$s','attendance-correction-teacher','2f414279-7a31-4ef6-940a-fbbff843a53b');
                """.formatted(B));
        }
        mvc.perform(post(requests).with(teacher).contentType(MediaType.APPLICATION_JSON).content(request)).andExpect(status().isForbidden());
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
            System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
            var sql=c.prepareStatement("insert into class_staff values (?,?,?,'attendance-correction-teacher',true)")) {
            sql.setObject(1,B);sql.setObject(2,UUID.fromString(year));sql.setObject(3,UUID.fromString(cls));sql.executeUpdate();
        }
        mvc.perform(get(requests).with(outsider)).andExpect(status().isForbidden());
        mvc.perform(post(requests).with(teacher).contentType(MediaType.APPLICATION_JSON)
            .content(request.replace("Revision\":2","Revision\":1"))).andExpect(status().isConflict());
        String first=id(mvc.perform(post(requests).with(teacher).contentType(MediaType.APPLICATION_JSON)
            .content(request)).andExpect(status().isCreated()).andExpect(jsonPath("$.state").value("PENDING"))
            .andExpect(jsonPath("$.canDecide").value(false)).andReturn().getResponse().getContentAsString());
        mvc.perform(post(requests).with(teacher).contentType(MediaType.APPLICATION_JSON)
            .content(request)).andExpect(status().isConflict());
        mvc.perform(get(date).with(admin)).andExpect(jsonPath("$[0].status").value("EXCUSED"))
            .andExpect(jsonPath("$[0].revision").value(2));
        String approval="{\"expectedRevision\":0,\"decision\":\"APPROVE\",\"reason\":\"Synthetic reviewed decision\"}";
        mvc.perform(put(requests+"/"+first+"/decision").with(teacher).contentType(MediaType.APPLICATION_JSON)
            .content(approval)).andExpect(status().isForbidden());
        mvc.perform(get(requests).with(admin)).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$[0].canDecide").value(true)).andExpect(jsonPath("$[0].requestSubject").doesNotExist());
        mvc.perform(put(requests+"/"+first+"/decision").with(admin).contentType(MediaType.APPLICATION_JSON)
            .content(approval)).andExpect(status().isOk()).andExpect(jsonPath("$.state").value("APPROVED"));
        mvc.perform(put(requests+"/"+first+"/decision").with(admin).contentType(MediaType.APPLICATION_JSON)
            .content(approval)).andExpect(status().isConflict());
        mvc.perform(get(date).with(admin)).andExpect(jsonPath("$[0].status").value("LATE"))
            .andExpect(jsonPath("$[0].revision").value(3));
        String second=id(mvc.perform(post(requests).with(teacher).contentType(MediaType.APPLICATION_JSON)
            .content(request.replace("Revision\":2","Revision\":3").replace("LATE","PRESENT")))
            .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
        mvc.perform(put(date+"/"+student).with(admin).contentType(MediaType.APPLICATION_JSON)
            .content("{\"status\":\"ABSENT\",\"expectedRevision\":3}")).andExpect(status().isOk());
        mvc.perform(put(requests+"/"+second+"/decision").with(admin).contentType(MediaType.APPLICATION_JSON)
            .content(approval)).andExpect(status().isConflict());
        mvc.perform(put(requests+"/"+second+"/decision").with(admin).contentType(MediaType.APPLICATION_JSON)
            .content(approval.replace("APPROVE","REJECT"))).andExpect(status().isOk()).andExpect(jsonPath("$.state").value("REJECTED"));
        mvc.perform(get(date).with(admin)).andExpect(jsonPath("$[0].status").value("ABSENT"))
            .andExpect(jsonPath("$[0].revision").value(4));
        assertThat(app.queryForObject("select count(*) from attendance_correction",Long.class)).isZero();
        verifyRequiredCorrectionPolicy(date,student,request,approval,admin,teacher);
    }

    private void verifyRequiredCorrectionPolicy(String date,String student,String request,String approval,
            org.springframework.test.web.servlet.request.RequestPostProcessor admin,
            org.springframework.test.web.servlet.request.RequestPostProcessor teacher) throws Exception {
        String scope="/api/v1/schools/"+B+"/modules/attendance-corrections-required";
        String requests=date+"/corrections";
        mvc.perform(get(requests+"/capabilities").with(teacher)).andExpect(status().isOk())
            .andExpect(jsonPath("$.requiresApprovalForExisting").value(false));
        mvc.perform(get(requests+"/source-marks").with(admin)).andExpect(status().isForbidden());
        mvc.perform(get(requests+"/source-marks").with(teacher)).andExpect(status().isOk())
            .andExpect(jsonPath("$[0].studentName").value("Attendance Test Student"))
            .andExpect(jsonPath("$[0].revision").value(4)).andExpect(jsonPath("$[0].studentNumber").doesNotExist());
        mvc.perform(get(requests+"/source-marks").with(teacher).param("after",student))
            .andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
            System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
            var sql=c.createStatement()) {
            sql.execute("insert into role_permission values ('"+B+"','"+MANAGER+"','schools.modules.manage') on conflict do nothing");
            try {
                mvc.perform(put(scope).with(admin).contentType(MediaType.APPLICATION_JSON)
                    .content("{\"enabled\":true,\"expectedRevision\":0}")).andExpect(status().isOk());
                mvc.perform(get(requests+"/capabilities").with(teacher)).andExpect(status().isOk())
                    .andExpect(jsonPath("$.canRequest").value(true)).andExpect(jsonPath("$.requiresApprovalForExisting").value(true));
                mvc.perform(put(date+"/"+student).with(admin).contentType(MediaType.APPLICATION_JSON)
                    .content("{\"status\":\"LATE\",\"expectedRevision\":4}")).andExpect(status().isUnprocessableEntity());
                String freshDay=date.replace("2025-01-20","2025-01-21");
                mvc.perform(put(freshDay+"/"+student).with(admin).contentType(MediaType.APPLICATION_JSON)
                    .content("{\"status\":\"PRESENT\",\"expectedRevision\":0}")).andExpect(status().isOk());
                String third=id(mvc.perform(post(requests).with(teacher).contentType(MediaType.APPLICATION_JSON)
                    .content(request.replace("Revision\":2","Revision\":4"))).andExpect(status().isCreated())
                    .andExpect(jsonPath("$.studentName").value("Attendance Test Student")).andReturn().getResponse().getContentAsString());
                mvc.perform(put(requests+"/"+third+"/decision").with(admin).contentType(MediaType.APPLICATION_JSON)
                    .content(approval)).andExpect(status().isOk()).andExpect(jsonPath("$.state").value("APPROVED"));
                mvc.perform(get(date).with(admin)).andExpect(jsonPath("$[0].status").value("LATE"))
                    .andExpect(jsonPath("$[0].revision").value(5));
                mvc.perform(put(scope).with(admin).contentType(MediaType.APPLICATION_JSON)
                    .content("{\"enabled\":false,\"expectedRevision\":1}")).andExpect(status().isOk());
                mvc.perform(put(date+"/"+student).with(admin).contentType(MediaType.APPLICATION_JSON)
                    .content("{\"status\":\"EXCUSED\",\"expectedRevision\":5}")).andExpect(status().isOk());
            } finally {
                sql.execute("delete from role_permission where school_id='"+B+"' and role_id='"+MANAGER+"' and permission='schools.modules.manage'");
            }
        }
    }

    @Test
    void membershipPickerShowsOnlyActiveMembersOfAuthorizedSchool() throws Exception {
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
            System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
            var s=c.createStatement()) {
            s.execute("insert into school_membership(school_id,subject,active) values ('"+C+"','disabled-member',false)");
        }
        var manager=jwt().jwt(j->j.subject("role-manager"));
        String url="/api/v1/schools/"+C+"/members";
        mvc.perform(get(url+"?limit=1").with(manager)).andExpect(status().isOk())
            .andExpect(jsonPath("$.length()").value(1))
            .andExpect(jsonPath("$[0].subject").value("brand-editor"));
        mvc.perform(get(url+"?after=invited-synthetic").with(manager)).andExpect(status().isOk())
            .andExpect(jsonPath("$.length()").value(2))
            .andExpect(jsonPath("$[0].subject").value("role-manager"))
            .andExpect(jsonPath("$[1].subject").value("role-recipient"));
        mvc.perform(get(url).with(jwt().jwt(j->j.subject("role-recipient"))))
            .andExpect(status().isForbidden());
        mvc.perform(get(url.replace(C.toString(),B.toString())).with(manager))
            .andExpect(status().isForbidden());
    }

    @Test
    void invitesRequireVerifiedEmailAndAreTenantBoundRevocableAndSingleUse() throws Exception {
        var manager=jwt().jwt(j->j.subject("role-manager"));
        var recipient=jwt().jwt(j->j.subject("invited-synthetic").claim("email","candidate@example.test")
            .claim("email_verified",true));
        var wrongEmail=jwt().jwt(j->j.subject("invited-synthetic").claim("email","other@example.test")
            .claim("email_verified",true));
        var unverified=jwt().jwt(j->j.subject("invited-synthetic").claim("email","candidate@example.test")
            .claim("email_verified",false));
        String base="/api/v1/schools/"+C+"/member-invites";
        String email="""
            {"email":"candidate@EXAMPLE.test"}
            """;
        mvc.perform(post(base).with(recipient).contentType(MediaType.APPLICATION_JSON).content(email))
            .andExpect(status().isForbidden());
        String body=mvc.perform(post(base).with(manager).contentType(MediaType.APPLICATION_JSON).content(email))
            .andExpect(status().isCreated()).andExpect(header().string("Cache-Control","no-store"))
            .andReturn().getResponse().getContentAsString();
        var result=new com.fasterxml.jackson.databind.ObjectMapper().readTree(body);
        var token=result.get("token").asText();
        String request="{\"token\":\""+token+"\"}";
        mvc.perform(post(base+"/redeem").with(unverified).contentType(MediaType.APPLICATION_JSON).content(request))
            .andExpect(status().isForbidden());
        mvc.perform(post(base+"/redeem").with(wrongEmail).contentType(MediaType.APPLICATION_JSON).content(request))
            .andExpect(status().isNotFound());
        mvc.perform(post(base.replace(C.toString(),A.toString())+"/redeem").with(recipient)
            .contentType(MediaType.APPLICATION_JSON).content(request)).andExpect(status().isNotFound());
        mvc.perform(get("/api/v1/me/schools").with(recipient)).andExpect(jsonPath("$.length()").value(0));
        mvc.perform(post(base+"/redeem").with(recipient).contentType(MediaType.APPLICATION_JSON).content(request))
            .andExpect(status().isNoContent());
        mvc.perform(post(base+"/redeem").with(recipient).contentType(MediaType.APPLICATION_JSON).content(request))
            .andExpect(status().isNotFound());
        mvc.perform(get("/api/v1/me/schools").with(recipient)).andExpect(status().isOk())
            .andExpect(jsonPath("$[0].id").value(C.toString()))
            .andExpect(jsonPath("$[0].permissions.length()").value(0));
        mvc.perform(get("/api/v1/schools/"+C+"/students").with(recipient)).andExpect(status().isForbidden());
        assertThat(app.queryForObject("select count(*) from school_member_invite",Long.class)).isZero();
        assertThatThrownBy(()->app.update("insert into school_membership(school_id,subject,active) values (?,'direct-enroll',true)",C))
            .isInstanceOf(org.springframework.dao.DataAccessException.class);
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
            System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
            var s=c.prepareStatement("select count(*) from school_member_invite where id=? and token_hash<>? and redeemed_at is not null")) {
            s.setObject(1,UUID.fromString(result.get("id").asText()));
            s.setString(2,token);
            try(var rs=s.executeQuery()) {
                rs.next();
                assertThat(rs.getLong(1)).isEqualTo(1);
            }
        }
        result=new com.fasterxml.jackson.databind.ObjectMapper().readTree(
            mvc.perform(post(base).with(manager).contentType(MediaType.APPLICATION_JSON).content(email))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
        mvc.perform(delete(base+"/"+result.get("id").asText()).with(manager))
            .andExpect(status().isNoContent());
        mvc.perform(post(base+"/redeem").with(recipient).contentType(MediaType.APPLICATION_JSON)
            .content("{\"token\":\""+result.get("token").asText()+"\"}")).andExpect(status().isNotFound());
    }

    @Test
    void studentNameEditsAreScopedAndRejectStaleVersions() throws Exception {
        var editor=jwt().jwt(j->j.subject("academics-manager"));
        String base="/api/v1/schools/"+B+"/students";
        String[] invalidNames={"\\u0000","\\ud800","\\udc00"};
        String original="Synthetic Original नमस्ते "+Character.toString(0x20000);
        String revised="Synthetic Revised नमस्ते "+Character.toString(0x20001);
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
            System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
            var p=c.prepareStatement("select count(*) from audit_event where school_id=? and actor_subject='academics-manager' and action='student.created'")) {
            p.setObject(1,B);
            long before;
            try(var rows=p.executeQuery()){rows.next();before=rows.getLong(1);}
            for(String invalid:invalidNames)
                mvc.perform(post(base).with(editor).contentType(MediaType.APPLICATION_JSON)
                    .content("{\"studentNumber\":\"DEMO-REVISION\",\"displayName\":\"Synthetic "+invalid+"\"}"))
                    .andExpect(status().isBadRequest());
            try(var rows=p.executeQuery()){rows.next();assertThat(rows.getLong(1)).isEqualTo(before);}
        }
        String id=id(mvc.perform(post(base).with(editor).contentType(MediaType.APPLICATION_JSON).content("""
            {"studentNumber":"DEMO-REVISION","displayName":"Synthetic Original नमस्ते \\ud840\\udc00"}
            """)).andExpect(status().isCreated()).andExpect(jsonPath("$.displayName").value(original))
            .andReturn().getResponse().getContentAsString());
        String url=base+"/"+id;
        var change="""
            {"displayName":"Synthetic Revised नमस्ते \\ud840\\udc01","expectedRevision":0}
            """;
        mvc.perform(get(url).with(editor)).andExpect(status().isOk())
            .andExpect(jsonPath("$.displayName").value(original))
            .andExpect(jsonPath("$.revision").value(0));
        mvc.perform(put(url).with(editor).contentType(MediaType.APPLICATION_JSON).content(change))
            .andExpect(status().isForbidden());
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
            System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
            var s=c.createStatement()) {
            s.execute("insert into role_permission values ('"+B+"','"+MANAGER+"','students.update')");
        }
        try {
            for(String invalid:invalidNames)
                mvc.perform(put(url).with(editor).contentType(MediaType.APPLICATION_JSON)
                    .content("{\"displayName\":\"Synthetic "+invalid+"\",\"expectedRevision\":0}"))
                    .andExpect(status().isBadRequest());
            mvc.perform(get(url).with(editor)).andExpect(status().isOk())
                .andExpect(jsonPath("$.displayName").value(original)).andExpect(jsonPath("$.revision").value(0));
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
                System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var p=c.prepareStatement("select count(*) from audit_event where school_id=? and resource_id=? and action='student.record.revised'")) {
                p.setObject(1,B);p.setObject(2,UUID.fromString(id));
                try(var rows=p.executeQuery()){rows.next();assertThat(rows.getLong(1)).isZero();}
            }
            mvc.perform(put(url).with(editor).contentType(MediaType.APPLICATION_JSON).content(change))
                .andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1))
                .andExpect(jsonPath("$.studentNumber").value("DEMO-REVISION"));
            mvc.perform(put(url).with(editor).contentType(MediaType.APPLICATION_JSON).content(change))
                .andExpect(status().isConflict());
            mvc.perform(put(url.replace(B.toString(),A.toString())).with(editor)
                .contentType(MediaType.APPLICATION_JSON).content(change)).andExpect(status().isForbidden());
            mvc.perform(put(base+"/"+UUID.randomUUID()).with(editor)
                .contentType(MediaType.APPLICATION_JSON).content(change)).andExpect(status().isNotFound());
            assertThat(app.update("update student set display_name='Invalid' where id=?",UUID.fromString(id))).isZero();
            mvc.perform(get(url).with(editor)).andExpect(status().isOk())
                .andExpect(jsonPath("$.displayName").value(revised)).andExpect(jsonPath("$.revision").value(1));
        } finally {
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
                System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var s=c.createStatement()) {
                s.execute("delete from role_permission where school_id='"+B+"' and role_id='"+MANAGER+"' and permission='students.update'");
            }
        }
    }

    @Test
    void moduleSettingsSuppressOnlyTenantCapabilitiesAndEnforceStaleWriteProtection() throws Exception {
        var admin=jwt().jwt(j->j.subject("academics-manager"));
        String base="/api/v1/schools/"+B+"/modules";
        String marks="/api/v1/schools/"+B+"/academic-years/"+UUID.randomUUID()+"/classes/"+UUID.randomUUID()
            +"/attendance/2025-01-15";
        String off="""
            {"enabled":false,"expectedRevision":0}
            """;
        String on="""
            {"enabled":true,"expectedRevision":1}
            """;
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
            System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
            var s=c.createStatement()) {
            s.execute("""
                insert into role_permission values
                ('%s','%s','schools.modules.manage'),('%s','%s','attendance.read'),
                ('%s','%s','schools.modules.manage'),('%s','%s','attendance.read')
                """.formatted(B,MANAGER,B,MANAGER,A,ROLE,A,ROLE));
        }
        try {
            mvc.perform(get(base).with(admin)).andExpect(status().isOk())
                .andExpect(jsonPath("$[?(@.key == 'attendance')].enabled").value(org.hamcrest.Matchers.contains(true)))
                .andExpect(jsonPath("$[?(@.key == 'attendance')].revision").value(org.hamcrest.Matchers.contains(0)))
                .andExpect(jsonPath("$[?(@.key == 'announcements')].enabled").value(org.hamcrest.Matchers.contains(false)));
            mvc.perform(get(marks).with(admin)).andExpect(status().isNotFound());
            mvc.perform(put(base+"/not-yet-supported").with(admin).contentType(MediaType.APPLICATION_JSON).content(off))
                .andExpect(status().isNotFound());
            mvc.perform(put(base+"/attendance").with(admin).contentType(MediaType.APPLICATION_JSON).content(off))
                .andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1))
                .andExpect(jsonPath("$.enabled").value(false));
            mvc.perform(get("/api/v1/me/schools").with(admin)).andExpect(status().isOk())
                .andExpect(jsonPath("$[0].permissions[?(@ == 'attendance.read')]").isEmpty())
                .andExpect(jsonPath("$[0].permissions[?(@ == 'students.read')]").isNotEmpty());
            mvc.perform(get(marks).with(admin)).andExpect(status().isForbidden());
            mvc.perform(put(base+"/attendance").with(admin).contentType(MediaType.APPLICATION_JSON).content(off))
                .andExpect(status().isConflict());
            mvc.perform(get(base.replace(B.toString(),A.toString())).with(admin))
                .andExpect(status().isForbidden());
            mvc.perform(get(base.replace(B.toString(),A.toString())).with(jwt().jwt(j->j.subject("writer"))))
                .andExpect(status().isOk()).andExpect(jsonPath("$[?(@.key == 'attendance')].enabled").value(org.hamcrest.Matchers.contains(true)))
                .andExpect(jsonPath("$[?(@.key == 'attendance')].revision").value(org.hamcrest.Matchers.contains(0)));
            assertThat(app.update("update school_module_setting set enabled=true where school_id=?",B)).isZero();
            mvc.perform(put(base+"/attendance").with(admin).contentType(MediaType.APPLICATION_JSON).content(on))
                .andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(2));
            mvc.perform(get(marks).with(admin)).andExpect(status().isNotFound());
        } finally {
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
                System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var s=c.createStatement()) {
                s.execute("delete from school_module_setting where school_id='"+B+"'");
                s.execute("delete from role_permission where school_id in ('"+B+"','"+A+"') and permission in ('schools.modules.manage','attendance.read')");
            }
        }
    }

    @Test
    void classStaffCanSeeOnlyAssignedRosterAndCanBeRevoked() throws Exception {
        var manager=jwt().jwt(j->j.subject("academics-manager"));
        var teacher=jwt().jwt(j->j.subject("class-teacher"));
        String schoolPath="/api/v1/schools/"+B;
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
            System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
            var s=c.createStatement()) {
            s.execute("""
                insert into school_membership(school_id,subject) values ('%s','class-teacher');
                insert into role_permission values ('%s','%s','academics.class-staff.manage'),('%s','%s','attendance.manage'),('%s','%s','attendance.read');
                """.formatted(B,B,MANAGER,B,MANAGER,B,MANAGER));
        }
        try {
            String year=id(mvc.perform(post(schoolPath+"/academic-years").with(manager).contentType(MediaType.APPLICATION_JSON)
                .content("""
                    {"label":"Teacher QA","startsOn":"2024-01-01","endsOn":"2025-12-31"}
                    """)).andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
            String classes=schoolPath+"/academic-years/"+year+"/classes";
            String cls1=id(mvc.perform(post(classes).with(manager).contentType(MediaType.APPLICATION_JSON)
                .content("{\"label\":\"Teacher QA\",\"section\":\"A\"}"))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
            String cls2=id(mvc.perform(post(classes).with(manager).contentType(MediaType.APPLICATION_JSON)
                .content("{\"label\":\"Teacher QA\",\"section\":\"B\"}"))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
            String learner=id(mvc.perform(post(schoolPath+"/students").with(manager).contentType(MediaType.APPLICATION_JSON)
                .content("{\"studentNumber\":\"DEMO-TEACHER\",\"displayName\":\"Assigned Test Learner\"}"))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
            mvc.perform(put(schoolPath+"/academic-years/"+year+"/students/"+learner+"/placement").with(manager)
                .contentType(MediaType.APPLICATION_JSON).content("{\"classId\":\""+cls1+"\"}"))
                .andExpect(status().isOk());
            String assign=classes+"/"+cls1+"/staff";
            String roster=classes+"/"+cls1+"/students";
            String attendance=classes+"/"+cls1+"/attendance/2025-02-15";
            String assignView="{\"subject\":\"class-teacher\",\"canMarkAttendance\":false}";
            String assignMark="{\"subject\":\"class-teacher\",\"canMarkAttendance\":true}";
            String mark="{\"status\":\"PRESENT\",\"expectedRevision\":0}";
            mvc.perform(get(roster).with(teacher)).andExpect(status().isForbidden());
            mvc.perform(put(assign).with(teacher).contentType(MediaType.APPLICATION_JSON).content(assignMark))
                .andExpect(status().isForbidden());
            mvc.perform(put(assign).with(manager).contentType(MediaType.APPLICATION_JSON).content(assignView))
                .andExpect(status().isNoContent());
            mvc.perform(get(schoolPath+"/my-classes").with(teacher)).andExpect(status().isOk())
                .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].classId").value(cls1))
                .andExpect(jsonPath("$[0].canMarkAttendance").value(false));
            mvc.perform(get(schoolPath.replace(B.toString(),A.toString())+"/my-classes").with(teacher))
                .andExpect(status().isForbidden());
            mvc.perform(get(schoolPath+"/students").with(teacher)).andExpect(status().isForbidden());
            mvc.perform(get(roster).with(teacher)).andExpect(status().isOk())
                .andExpect(jsonPath("$[0].studentNumber").value("DEMO-TEACHER"));
            mvc.perform(get(roster.replace(cls1,cls2)).with(teacher)).andExpect(status().isForbidden());
            mvc.perform(get(attendance+"/roster").with(teacher)).andExpect(status().isOk());
            mvc.perform(put(attendance+"/"+learner).with(teacher).contentType(MediaType.APPLICATION_JSON).content(mark))
                .andExpect(status().isForbidden());
            mvc.perform(put(assign).with(manager).contentType(MediaType.APPLICATION_JSON).content(assignMark))
                .andExpect(status().isNoContent());
            mvc.perform(put(attendance+"/"+learner).with(teacher).contentType(MediaType.APPLICATION_JSON).content(mark))
                .andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1));
            mvc.perform(delete(assign).with(manager).contentType(MediaType.APPLICATION_JSON).content("{\"subject\":\"class-teacher\"}"))
                .andExpect(status().isNoContent());
            mvc.perform(get(attendance+"/roster").with(teacher)).andExpect(status().isForbidden());
            mvc.perform(get(roster).with(teacher)).andExpect(status().isForbidden());
            assertThat(app.queryForObject("select count(*) from class_staff",Long.class)).isZero();
        } finally {
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
                System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var s=c.createStatement()) {
                s.execute("delete from role_permission where school_id='"+B+"' and role_id='"+MANAGER
                    +"' and permission in ('academics.class-staff.manage','attendance.manage','attendance.read')");
            }
        }
    }

    @Test
    void guardianInvitationsGrantOnlySelectedChildrenAcrossSeparateSchools() throws Exception {
        var managerA=jwt().jwt(j->j.subject("writer"));
        var managerB=jwt().jwt(j->j.subject("academics-manager"));
        var guardian=jwt().jwt(j->j.subject("verified-guardian").claim("email","guardian@example.test")
            .claim("email_verified",true));
        String a="/api/v1/schools/"+A, b="/api/v1/schools/"+B;
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
            System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
            var s=c.createStatement()) {
            s.execute("""
                insert into role_permission values
                ('%s','%s','students.guardians.manage'),('%s','%s','students.guardians.manage')
                """.formatted(A,ROLE,B,MANAGER));
        }
        try {
            var json=new com.fasterxml.jackson.databind.ObjectMapper();
            String learnerA=id(mvc.perform(post(a+"/students").with(managerA).contentType(MediaType.APPLICATION_JSON)
                .content("{\"studentNumber\":\"DEMO-GUARD-A\",\"displayName\":\"Synthetic Child One\"}"))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
            String learnerB=id(mvc.perform(post(b+"/students").with(managerB).contentType(MediaType.APPLICATION_JSON)
                .content("{\"studentNumber\":\"DEMO-GUARD-B\",\"displayName\":\"Synthetic Child Two\"}"))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
            String inviteA=a+"/students/"+learnerA+"/guardian-invites";
            String inviteB=b+"/students/"+learnerB+"/guardian-invites";
            String email="{\"email\":\"guardian@example.test\"}";
            mvc.perform(post(inviteA.replace(learnerA,learnerB)).with(managerA)
                .contentType(MediaType.APPLICATION_JSON).content(email)).andExpect(status().isNotFound());
            mvc.perform(post(inviteA).with(guardian).contentType(MediaType.APPLICATION_JSON).content(email))
                .andExpect(status().isForbidden());
            String tokenA=json.readTree(mvc.perform(post(inviteA).with(managerA).contentType(MediaType.APPLICATION_JSON).content(email))
                .andExpect(status().isCreated()).andExpect(header().string("Cache-Control","no-store"))
                .andReturn().getResponse().getContentAsString()).get("token").asText();
            String tokenB=json.readTree(mvc.perform(post(inviteB).with(managerB).contentType(MediaType.APPLICATION_JSON).content(email))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString()).get("token").asText();
            var tokenBody="{\"token\":\"%s\"}";
            mvc.perform(post(b+"/member-invites/redeem").with(guardian).contentType(MediaType.APPLICATION_JSON)
                .content(tokenBody.formatted(tokenA))).andExpect(status().isNotFound());
            mvc.perform(post(a+"/member-invites/redeem").with(guardian).contentType(MediaType.APPLICATION_JSON)
                .content(tokenBody.formatted(tokenA))).andExpect(status().isNoContent());
            mvc.perform(post(b+"/member-invites/redeem").with(guardian).contentType(MediaType.APPLICATION_JSON)
                .content(tokenBody.formatted(tokenB))).andExpect(status().isNoContent());
            mvc.perform(get(a+"/my-children").with(guardian)).andExpect(status().isOk())
                .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].studentId").value(learnerA));
            mvc.perform(get(b+"/my-children").with(guardian)).andExpect(status().isOk())
                .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].studentId").value(learnerB));
            mvc.perform(get(a+"/students").with(guardian)).andExpect(status().isForbidden());
            mvc.perform(get(b+"/students/"+learnerB).with(guardian)).andExpect(status().isForbidden());
            var links=a+"/students/"+learnerA+"/guardians";
            mvc.perform(get(links).with(managerA)).andExpect(status().isOk())
                .andExpect(jsonPath("$[0].subject").value("verified-guardian"));
            mvc.perform(get(links).with(guardian)).andExpect(status().isForbidden());
            mvc.perform(delete(links).with(managerA).contentType(MediaType.APPLICATION_JSON)
                .content("{\"subject\":\"verified-guardian\"}")).andExpect(status().isNoContent());
            mvc.perform(get(a+"/my-children").with(guardian)).andExpect(status().isOk())
                .andExpect(jsonPath("$.length()").value(0));
            mvc.perform(get(b+"/my-children").with(guardian)).andExpect(status().isOk())
                .andExpect(jsonPath("$.length()").value(1));
            String replacement=json.readTree(mvc.perform(post(inviteA).with(managerA).contentType(MediaType.APPLICATION_JSON).content(email))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString()).get("token").asText();
            mvc.perform(post(a+"/member-invites/redeem").with(guardian).contentType(MediaType.APPLICATION_JSON)
                .content(tokenBody.formatted(replacement))).andExpect(status().isForbidden());
            assertThat(app.queryForObject("select count(*) from guardian_relationship",Long.class)).isZero();
        } finally {
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
                System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var s=c.createStatement()) {
                s.execute("delete from role_permission where school_id in ('"+A+"','"+B+"') and permission='students.guardians.manage'");
            }
        }
    }

    @Test
    void admissionPipelineIsConfigurableValidatedAndTenantOwned() throws Exception {
        var manager=jwt().jwt(j->j.subject("academics-manager"));
        var other=jwt().jwt(j->j.subject("writer"));
        String path="/api/v1/schools/"+B+"/admission-pipelines";
        String definition="""
            {"label":"Synthetic enrollment pipeline","stages":[
               {"key":"enquiry","label":"Initial questions","entryPoint":true,"outcome":"OPEN"},
               {"key":"meeting","label":"Meet the family","entryPoint":false,"outcome":"OPEN"},
               {"key":"accepted","label":"Offer approved","entryPoint":false,"outcome":"ADMITTED"},
               {"key":"rejected","label":"Not eligible","entryPoint":false,"outcome":"REJECTED"}],
             "transitions":[
               {"fromStage":"enquiry","toStage":"meeting"},
               {"fromStage":"meeting","toStage":"enquiry"},
               {"fromStage":"meeting","toStage":"accepted"},
               {"fromStage":"meeting","toStage":"rejected"}]}
            """;
        mvc.perform(post(path).with(manager).contentType(MediaType.APPLICATION_JSON).content(definition))
            .andExpect(status().isForbidden());
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
            System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
            var s=c.createStatement()) {
            s.execute("""
                insert into role_permission values
                ('%s','%s','admissions.configure'),('%s','%s','admissions.read')
                """.formatted(B,MANAGER,A,ROLE));
        }
        try {
            var invalid=definition.replace("{\"fromStage\":\"meeting\",\"toStage\":\"rejected\"}",
                "{\"fromStage\":\"accepted\",\"toStage\":\"rejected\"}");
            mvc.perform(post(path).with(manager).contentType(MediaType.APPLICATION_JSON).content(invalid))
                .andExpect(status().isBadRequest());
            mvc.perform(post(path).with(manager).contentType(MediaType.APPLICATION_JSON)
                .content(definition.replace("\"key\":\"rejected\"","\"key\":\"meeting\"")))
                .andExpect(status().isBadRequest());
            String id=id(mvc.perform(post(path).with(manager).contentType(MediaType.APPLICATION_JSON).content(definition))
                .andExpect(status().isCreated()).andExpect(jsonPath("$.stages[0].label").value("Initial questions"))
                .andExpect(jsonPath("$.transitions.length()").value(4)).andReturn().getResponse().getContentAsString());
            mvc.perform(get(path+"/"+id).with(manager)).andExpect(status().isOk())
                .andExpect(jsonPath("$.stages[2].outcome").value("ADMITTED"));
            mvc.perform(get(path).with(manager)).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1));
            mvc.perform(get(path.replace(B.toString(),A.toString())+"/"+id).with(other)).andExpect(status().isNotFound());
            mvc.perform(post(path.replace(B.toString(),A.toString())).with(other).contentType(MediaType.APPLICATION_JSON)
                .content(definition)).andExpect(status().isForbidden());
            assertThat(app.queryForObject("select count(*) from admission_pipeline",Long.class)).isZero();
        } finally {
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
                System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var s=c.createStatement()) {
                s.execute("delete from role_permission where school_id in ('"+A+"','"+B+"')"
                    +" and permission in ('admissions.configure','admissions.read')");
            }
        }
    }

    @Test
    void admissionCaseMovesFollowConfiguredPathAndRequireDecisionAuthority() throws Exception {
        var admin=jwt().jwt(j->j.subject("academics-manager"));
        var outsider=jwt().jwt(j->j.subject("writer"));
        String prefix="/api/v1/schools/"+B, cases=prefix+"/admission-cases";
        String definition="""
            {"label":"Admissions progression QA","stages":[
                {"key":"start","label":"Inquiry","entryPoint":true,"outcome":"OPEN"},
                {"key":"assess","label":"Interview","entryPoint":false,"outcome":"OPEN"},
                {"key":"yes","label":"Offer approved","entryPoint":false,"outcome":"ADMITTED"}],
             "transitions":[{"fromStage":"start","toStage":"assess"},{"fromStage":"assess","toStage":"yes"}]}
            """;
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
            System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
            var s=c.createStatement()) {
            for (String capability : new String[]{"admissions.configure","admissions.read","admissions.intake","admissions.transition","admissions.documents.manage"}) {
                s.execute("insert into role_permission values ('"+B+"','"+MANAGER+"','"+capability+"')");
            }
        }
        try {
            String pid=id(mvc.perform(post(prefix+"/admission-pipelines").with(admin).contentType(MediaType.APPLICATION_JSON)
                .content(definition)).andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
            String body="""
                {"pipelineId":"%s","reference":"CASE-QA-001","applicantName":"Synthetic Applicant"}
                """.formatted(pid);
            String id=id(mvc.perform(post(cases).with(admin).contentType(MediaType.APPLICATION_JSON).content(body))
                .andExpect(status().isCreated()).andExpect(jsonPath("$.stageKey").value("start"))
                .andReturn().getResponse().getContentAsString());
            mvc.perform(post(cases).with(admin).contentType(MediaType.APPLICATION_JSON).content(body))
                .andExpect(status().isConflict());
            String item=cases+"/"+id;
            String move=item+"/moves";
            String enroll=item+"/enrollment";
            String enrollmentBody="{\"studentNumber\":\"CASE-ENROLLED\",\"expectedRevision\":%d}";
            mvc.perform(put(enroll).with(admin).contentType(MediaType.APPLICATION_JSON).content(enrollmentBody.formatted(0)))
                .andExpect(status().isForbidden());
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
                System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var sql=c.createStatement()) {
                sql.execute("insert into role_permission values ('"+B+"','"+MANAGER+"','admissions.enroll')");
            }
            mvc.perform(put(enroll).with(admin).contentType(MediaType.APPLICATION_JSON).content(enrollmentBody.formatted(0)))
                .andExpect(status().isUnprocessableEntity());
            String transition="{\"targetStage\":\"%s\",\"expectedRevision\":%d}";
            mvc.perform(post(move).with(admin).contentType(MediaType.APPLICATION_JSON).content(transition.formatted("yes",0)))
                .andExpect(status().isUnprocessableEntity());
            mvc.perform(post(move).with(admin).contentType(MediaType.APPLICATION_JSON).content(transition.formatted("assess",0)))
                .andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1));
            mvc.perform(post(move).with(admin).contentType(MediaType.APPLICATION_JSON).content(transition.formatted("yes",0)))
                .andExpect(status().isConflict());
            mvc.perform(post(move).with(admin).contentType(MediaType.APPLICATION_JSON).content(transition.formatted("yes",1)))
                .andExpect(status().isForbidden());
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
                System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var s=c.createStatement()) {
                s.execute("insert into role_permission values ('"+B+"','"+MANAGER+"','admissions.decide')");
            }
            mvc.perform(post(move).with(admin).contentType(MediaType.APPLICATION_JSON).content(transition.formatted("yes",1)))
                .andExpect(status().isOk()).andExpect(jsonPath("$.outcome").value("ADMITTED"))
                .andExpect(jsonPath("$.revision").value(2));
            mvc.perform(post(move).with(admin).contentType(MediaType.APPLICATION_JSON).content(transition.formatted("start",2)))
                .andExpect(status().isUnprocessableEntity());
            mvc.perform(get(item+"/history").with(admin)).andExpect(status().isOk())
                .andExpect(jsonPath("$.length()").value(3))
                .andExpect(jsonPath("$[2].previousStage").value("assess"))
                .andExpect(jsonPath("$[2].nextStage").value("yes"));
            mvc.perform(get(item).with(admin)).andExpect(status().isOk())
                .andExpect(jsonPath("$.applicantName").value("Synthetic Applicant"));
            mvc.perform(get(item.replace(B.toString(),A.toString())).with(outsider)).andExpect(status().isForbidden());
            mvc.perform(put(enroll).with(admin).contentType(MediaType.APPLICATION_JSON).content(enrollmentBody.formatted(1)))
                .andExpect(status().isConflict());
            String result=mvc.perform(put(enroll).with(admin).contentType(MediaType.APPLICATION_JSON).content(enrollmentBody.formatted(2)))
                .andExpect(status().isOk()).andExpect(jsonPath("$.studentNumber").value("CASE-ENROLLED"))
                .andReturn().getResponse().getContentAsString();
            String student=new com.fasterxml.jackson.databind.ObjectMapper().readTree(result).get("studentId").asText();
            mvc.perform(put(enroll).with(admin).contentType(MediaType.APPLICATION_JSON).content(enrollmentBody.formatted(2)))
                .andExpect(status().isOk()).andExpect(jsonPath("$.studentId").value(student));
            mvc.perform(put(enroll).with(admin).contentType(MediaType.APPLICATION_JSON)
                .content(enrollmentBody.formatted(2).replace("CASE-ENROLLED","CASE-OTHER")))
                .andExpect(status().isConflict());
            mvc.perform(get(enroll).with(admin)).andExpect(status().isOk())
                .andExpect(jsonPath("$.studentId").value(student));
            mvc.perform(get(prefix+"/students/"+student).with(admin)).andExpect(status().isOk())
                .andExpect(jsonPath("$.displayName").value("Synthetic Applicant"));
            exerciseQuarantine(admin,outsider,prefix,id);
            assertThat(app.queryForObject("select count(*) from admission_enrollment",Long.class)).isZero();
            assertThat(app.queryForObject("select count(*) from admission_case",Long.class)).isZero();
            assertThat(app.queryForObject("select count(*) from admission_case_history",Long.class)).isZero();
        } finally {
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
                System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var s=c.createStatement()) {
                s.execute("delete from role_permission where school_id='"+B+"' and role_id='"+MANAGER
                    +"' and permission like 'admissions.%'");
            }
        }
    }

    @Test
    void platformProvisioningIsDoubleGatedPrivateAndBindsOwnerToVerifiedEmail() throws Exception {
        var roles=java.util.Map.of("roles",java.util.List.of("eduverse-platform-admin"));
        var operator=jwt().jwt(j->j.subject("synthetic-provisioner").claim("realm_access",roles));
        var onlyRole=jwt().jwt(j->j.subject("unlisted").claim("realm_access",roles));
        var onlyAllowlisted=jwt().jwt(j->j.subject("synthetic-provisioner"));
        var owner=jwt().jwt(j->j.subject("new-school-owner").claim("email","owner@example.test").claim("email_verified",true));
        var wrong=jwt().jwt(j->j.subject("wrong-school-owner").claim("email","wrong@example.test").claim("email_verified",true));
        String provisioning="/api/v1/platform/schools";
        String input="""
            {"slug":"synthetic-new-school","displayName":"Synthetic New School","brandColor":"#0A224F",
             "locale":"en-IN","timezone":"Asia/Kolkata","ownerEmail":"owner@example.test"}
            """;
        mvc.perform(get("/api/v1/platform/access").with(onlyAllowlisted)).andExpect(status().isForbidden());
        mvc.perform(get("/api/v1/platform/access").with(operator)).andExpect(status().isOk())
            .andExpect(jsonPath("$.canProvision").value(true));
        mvc.perform(post(provisioning).with(onlyRole).contentType(MediaType.APPLICATION_JSON).content(input))
            .andExpect(status().isForbidden());
        mvc.perform(post(provisioning).with(onlyAllowlisted).contentType(MediaType.APPLICATION_JSON).content(input))
            .andExpect(status().isForbidden());
        String body=mvc.perform(post(provisioning).with(operator).contentType(MediaType.APPLICATION_JSON).content(input))
            .andExpect(status().isCreated()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.publicEnabled").value(false))
            .andReturn().getResponse().getContentAsString();
        var json=new com.fasterxml.jackson.databind.ObjectMapper().readTree(body);
        String created=json.get("id").asText();
        String base="/api/v1/schools/"+created;
        var token=json.get("ownerInvitation").get("token").asText();
        String claim="{\"token\":\""+token+"\"}";
        mvc.perform(post(provisioning).with(operator).contentType(MediaType.APPLICATION_JSON).content(input))
            .andExpect(status().isConflict());
        mvc.perform(get("/api/v1/public/schools/synthetic-new-school")).andExpect(status().isNotFound());
        mvc.perform(get(base+"/branding").with(operator)).andExpect(status().isForbidden());
        mvc.perform(post(base+"/member-invites/redeem").with(wrong)
            .contentType(MediaType.APPLICATION_JSON).content(claim)).andExpect(status().isNotFound());
        String rotate=provisioning+"/"+created+"/owner-invites/rotate";
        String email="{\"email\":\"owner@example.test\"}";
        mvc.perform(post(rotate).with(onlyRole).contentType(MediaType.APPLICATION_JSON).content(email))
            .andExpect(status().isForbidden());
        String next=new com.fasterxml.jackson.databind.ObjectMapper().readTree(mvc.perform(post(rotate).with(operator)
            .contentType(MediaType.APPLICATION_JSON).content(email)).andExpect(status().isCreated())
            .andExpect(header().string("Cache-Control","no-store")).andReturn().getResponse().getContentAsString())
            .get("token").asText();
        mvc.perform(post(base+"/member-invites/redeem").with(owner)
            .contentType(MediaType.APPLICATION_JSON).content(claim)).andExpect(status().isNotFound());
        String newClaim="{\"token\":\""+next+"\"}";
        mvc.perform(post(base+"/member-invites/redeem").with(owner)
            .contentType(MediaType.APPLICATION_JSON).content(newClaim)).andExpect(status().isNoContent());
        mvc.perform(post(base+"/member-invites/redeem").with(owner)
            .contentType(MediaType.APPLICATION_JSON).content(newClaim)).andExpect(status().isNotFound());
        mvc.perform(post(rotate).with(operator).contentType(MediaType.APPLICATION_JSON).content(email))
            .andExpect(status().isConflict());
        mvc.perform(get("/api/v1/me/schools").with(owner)).andExpect(status().isOk())
            .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].id").value(created))
            .andExpect(jsonPath("$[0].permissions[?(@ == 'schools.roles.manage')]").isNotEmpty());
        mvc.perform(get(base+"/branding").with(owner)).andExpect(status().isOk())
            .andExpect(jsonPath("$.displayName").value("Synthetic New School"));
        mvc.perform(get(base.replace(created,B.toString())+"/branding").with(owner)).andExpect(status().isForbidden());
        verifyNewlyAdmittedCohortStaff(base,"synthetic-new-school",owner);
    }

    private void verifyNewlyAdmittedCohortStaff(String school,String slug,
            org.springframework.test.web.servlet.request.RequestPostProcessor owner) throws Exception {
        var mapper=new com.fasterxml.jackson.databind.ObjectMapper();
        var applicant=jwt().jwt(j->j.subject("ordinary-cohort-applicant").claim("email","cohort-applicant@example.test")
            .claim("email_verified",true));
        final String decisionSubject="ordinary-cohort-decision", registrarSubject="ordinary-cohort-registrar";
        final String decisionEmail=decisionSubject+"@example.test", registrarEmail=registrarSubject+"@example.test";
        var decision=jwt().jwt(j->j.subject(decisionSubject).claim("email",decisionEmail).claim("email_verified",true));
        var registrar=jwt().jwt(j->j.subject(registrarSubject).claim("email",registrarEmail).claim("email_verified",true));
        var teacher=jwt().jwt(j->j.subject("ordinary-cohort-attendance").claim("email","cohort-attendance@example.test")
            .claim("email_verified",true));
        final String authorSubject="ordinary-cohort-author";
        var author=jwt().jwt(j->j.subject(authorSubject).claim("email","cohort-author@example.test")
            .claim("email_verified",true));
        class Fixture {
            com.fasterxml.jackson.databind.JsonNode write(String method,String path,
                    org.springframework.test.web.servlet.request.RequestPostProcessor actor,String body,int expected) throws Exception {
                var req=method.equals("POST")?post(path):put(path);
                var result=mvc.perform(req.with(actor).contentType(MediaType.APPLICATION_JSON).content(body))
                    .andExpect(status().is(expected)).andReturn().getResponse();
                return expected==204?null:mapper.readTree(result.getContentAsString());
            }
            com.fasterxml.jackson.databind.JsonNode read(String path,
                    org.springframework.test.web.servlet.request.RequestPostProcessor actor) throws Exception {
                return mapper.readTree(mvc.perform(get(path).with(actor)).andExpect(status().isOk())
                    .andReturn().getResponse().getContentAsString());
            }
            String create(String path,String body) throws Exception {
                return UUID.fromString(write("POST",path,owner,body,201).path("id").asText()).toString();
            }
            void admitStaff(org.springframework.test.web.servlet.request.RequestPostProcessor actor,String recipient) throws Exception {
                String invite=write("POST",school+"/member-invites",owner,"{\"email\":\""+recipient+"\"}",201)
                    .path("token").asText();
                assertThat(invite).matches("[A-Za-z0-9_-]{43}");
                write("POST",school+"/member-invites/redeem",actor,"{\"token\":\""+invite+"\"}",204);
                mvc.perform(get("/api/v1/me/schools").with(actor)).andExpect(status().isOk())
                    .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].id").value(school.substring(school.lastIndexOf('/')+1)))
                    .andExpect(jsonPath("$[0].permissions.length()").value(0));
            }

            String giveRole(String label,String subject,String... permissions) throws Exception {
                var request=mapper.createObjectNode().put("label",label);
                var selected=request.putArray("permissions");
                for(String permission:permissions) selected.add(permission);
                String id=create(school+"/roles",request.toString());
                write("PUT",school+"/roles/"+id+"/members",owner,
                    mapper.createObjectNode().put("subject",subject).toString(),204);
                return id;
            }

            // A verified child link is not ownership of the original application or a staff grant.
            void guardianCannotReadAdmission(
                    org.springframework.test.web.servlet.request.RequestPostProcessor guardian,
                    String applicantStatus,String admissionCase) throws Exception {
                mvc.perform(get(applicantStatus).with(guardian)).andExpect(status().isNotFound());
                mvc.perform(get(school+"/admission-cases").with(guardian)).andExpect(status().isForbidden());
                mvc.perform(get(admissionCase).with(guardian)).andExpect(status().isForbidden());
                mvc.perform(get(admissionCase+"/enrollment").with(guardian)).andExpect(status().isForbidden());
            }

            void verifyRole(org.springframework.test.web.servlet.request.RequestPostProcessor actor,
                    String... expected) throws Exception {
                var memberships=read("/api/v1/me/schools",actor);
                assertThat(memberships.size()).isEqualTo(1);
                assertThat(memberships.get(0).path("id").asText()).isEqualTo(school.substring(school.lastIndexOf('/')+1));
                var permissions=memberships.get(0).path("permissions");
                assertThat(permissions.isArray()).isTrue();
                assertThat(java.util.stream.StreamSupport.stream(permissions.spliterator(),false)
                    .map(com.fasterxml.jackson.databind.JsonNode::asText).toList()).containsExactlyInAnyOrder(expected);
            }
        }
        var f=new Fixture();
        // This tenant was just provisioned by the ordinary fixture, not a previously registered school.
        String branding="""
            {"displayName":"Synthetic New School","brandColor":"#0A224F",
             "locale":"en-IN","timezone":"Asia/Kolkata","publicEnabled":%s,"expectedRevision":%d}
            """;
        String brand=school+"/branding";
        String form="/api/v1/public/schools/"+slug+"/admission-forms/ordinary-cohort";
        var prior=f.read(brand,owner);
        assertThat(prior.path("publicEnabled").isBoolean() && !prior.path("publicEnabled").asBoolean()).isTrue();
        assertThat(prior.path("brandRevision").asLong(-1)).isZero();
        var modules=f.read(school+"/modules",owner);
        for(String key:java.util.List.of("attendance","exams","calendar")) {
            var matching=java.util.stream.StreamSupport.stream(modules.spliterator(),false)
                .filter(row->row.path("key").asText().equals(key)).toList();
            assertThat(matching).hasSize(1);
            var enabled=matching.getFirst().path("enabled");
            assertThat(enabled.isBoolean() && enabled.asBoolean()).isTrue();
            assertThat(matching.getFirst().path("revision").asLong(-1)).isZero();
        }
        // Register cleanup before attempting the public change; its response can fail after a commit.
        try(AutoCloseable privateAgain=()-> {
            var actual=f.read(brand,owner);
            assertThat(actual.path("publicEnabled").isBoolean()).isTrue();
            if(actual.path("publicEnabled").asBoolean()) {
                long revision=actual.path("brandRevision").asLong(-1);
                assertThat(revision).isGreaterThanOrEqualTo(0);
                f.write("PUT",brand,owner,branding.formatted(false,revision),200);
            }
            var restored=f.read(brand,owner).path("publicEnabled");
            assertThat(restored.isBoolean() && !restored.asBoolean()).isTrue();
        }) {
            f.write("PUT",brand,owner,branding.formatted(true,0),200);
            String pipeline=f.create(school+"/admission-pipelines","""
                {"label":"Ordinary cohort intake","stages":[
                 {"key":"start","label":"New application","entryPoint":true,"outcome":"OPEN"},
                 {"key":"accepted","label":"Offer approved","entryPoint":false,"outcome":"ADMITTED"}],
                 "transitions":[{"fromStage":"start","toStage":"accepted"}]}
                """);
            String formId=f.create(school+"/admission-forms","""
                {"pipelineId":"%s","formKey":"ordinary-cohort","title":"Ordinary cohort intake","guidance":"Synthetic only",
                 "questions":[{"key":"program","label":"Program","required":true,"options":["Day","Boarding"]}]}
                """.formatted(pipeline));
            f.write("PUT",school+"/admission-forms/"+formId+"/publication",owner,
                "{\"enabled\":true,\"expectedRevision\":0}",200);
            var submitted=f.write("POST",form+"/applications",applicant,
                "{\"applicantName\":\"Ordinary Cohort Learner\",\"answers\":{\"program\":\"Day\"}}",200);
            assertThat(submitted.path("outcome").asText()).isEqualTo("OPEN");
            assertThat(submitted.path("reference").asText()).matches("APP-[A-F0-9]{32}");
            mvc.perform(get(school+"/admission-cases").with(applicant)).andExpect(status().isForbidden());
            var cases=mapper.readTree(mvc.perform(get(school+"/admission-cases").with(owner)).andExpect(status().isOk())
                .andExpect(jsonPath("$.length()").value(1)).andReturn().getResponse().getContentAsString());
            var current=cases.get(0);
            assertThat(current.path("reference").asText()).isEqualTo(submitted.path("reference").asText());
            String caseId=UUID.fromString(current.path("id").asText()).toString();
            String admitted=school+"/admission-cases/"+caseId;
            String move="{\"targetStage\":\"accepted\",\"expectedRevision\":0}";
            String enroll="{\"studentNumber\":\"ORDINARY-COHORT-1\",\"expectedRevision\":1}";
            // The new case was created by the public POST. Separate current,
            // ordinary delegated staff act on its exact persisted reference.
            f.admitStaff(decision,decisionEmail);
            f.admitStaff(registrar,registrarEmail);
            f.giveRole("Ordinary cohort decision",decisionSubject,
                "admissions.read","admissions.transition","admissions.decide");
            f.giveRole("Ordinary cohort registrar",registrarSubject,
                "admissions.read","admissions.enroll","students.create","students.read","academics.manage");
            f.verifyRole(decision,"admissions.read","admissions.transition","admissions.decide");
            f.verifyRole(registrar,"admissions.read","admissions.enroll","students.create","students.read","academics.manage");
            String applicantStatus=form+"/my-application/verified-status";
            mvc.perform(get(applicantStatus).with(applicant)).andExpect(status().isOk())
                .andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.outcome").value("OPEN"))
                .andExpect(jsonPath("$.submittedAt").value(submitted.path("submittedAt").asText()));
            mvc.perform(get(applicantStatus).with(teacher)).andExpect(status().isNotFound());
            f.write("POST",admitted+"/moves",applicant,move,403);
            f.write("POST",admitted+"/moves",registrar,move,403);
            var accepted=f.write("POST",admitted+"/moves",decision,move,200);
            assertThat(accepted.path("id").asText()).isEqualTo(caseId);
            assertThat(accepted.path("reference").asText()).isEqualTo(submitted.path("reference").asText());
            assertThat(accepted.path("outcome").asText()).isEqualTo("ADMITTED");
            assertThat(accepted.path("revision").asLong()).isEqualTo(1);
            mvc.perform(get(admitted+"/enrollment").with(registrar)).andExpect(status().isNotFound());
            f.write("PUT",admitted+"/enrollment",applicant,enroll,403);
            f.write("PUT",admitted+"/enrollment",decision,enroll,403);
            var enrolled=f.write("PUT",admitted+"/enrollment",registrar,enroll,200);
            assertThat(enrolled.path("caseId").asText()).isEqualTo(caseId);
            String child=UUID.fromString(enrolled.path("studentId").asText()).toString();
            mvc.perform(get(admitted+"/enrollment").with(owner)).andExpect(status().isOk())
                .andExpect(jsonPath("$.studentId").value(child));
            mvc.perform(get(form+"/my-application").with(applicant)).andExpect(status().isOk())
                .andExpect(jsonPath("$.reference").value(submitted.path("reference").asText()))
                .andExpect(jsonPath("$.outcome").value("ADMITTED")).andExpect(jsonPath("$.studentId").doesNotExist());

            var day=java.time.LocalDate.now(java.time.ZoneId.of("Asia/Kolkata"));
            String year=f.create(school+"/academic-years","""
                {"label":"Ordinary cohort year","startsOn":"%s","endsOn":"%s"}
                """.formatted(day.minusDays(2),day.plusDays(2)));
            String years=school+"/academic-years/"+year;
            String term=f.create(years+"/terms","""
                {"label":"Ordinary cohort term","startsOn":"%s","endsOn":"%s"}
                """.formatted(day.minusDays(1),day.plusDays(1)));
            String cls=f.create(years+"/classes","{\"label\":\"Ordinary cohort class\",\"section\":\"A\"}");
            String placementPath=years+"/students/"+child+"/placement";
            String placementBody="{\"classId\":\""+cls+"\"}";
            String history=school+"/students/"+child+"/placements";
            f.write("PUT",placementPath,applicant,placementBody,403);
            f.write("PUT",placementPath,decision,placementBody,403);
            f.write("PUT",placementPath.replace(school,"/api/v1/schools/"+B),registrar,placementBody,403);
            mvc.perform(get(history).with(owner)).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
            var placement=f.write("PUT",placementPath,registrar,placementBody,200);
            assertThat(placement.path("classId").asText()).isEqualTo(cls);
            assertThat(placement.path("yearId").asText()).isEqualTo(year);
            assertThat(placement.path("studentId").asText()).isEqualTo(child);
            mvc.perform(get(history).with(owner)).andExpect(status().isOk())
                .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].classId").value(cls))
                .andExpect(jsonPath("$[0].yearId").value(year));
            mvc.perform(get(history).with(applicant)).andExpect(status().isForbidden());
            mvc.perform(get(applicantStatus).with(applicant)).andExpect(status().isOk())
                .andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.outcome").value("ADMITTED"))
                .andExpect(jsonPath("$.submittedAt").value(submitted.path("submittedAt").asText()))
                .andExpect(jsonPath("$.studentId").doesNotExist()).andExpect(jsonPath("$.classId").doesNotExist());
            f.admitStaff(teacher,"cohort-attendance@example.test");
            f.admitStaff(author,"cohort-author@example.test");
            String attendance=years+"/classes/"+cls+"/attendance/"+day+"/"+child;
            String report=years+"/terms/"+term+"/students/"+child+"/report-card";
            String roster=years+"/terms/"+term+"/classes/"+cls+"/report-card-roster";
            String mark="{\"status\":\"PRESENT\",\"expectedRevision\":0}";
            f.write("PUT",attendance,teacher,mark,403);
            mvc.perform(get(report+"/context").with(author)).andExpect(status().isForbidden());

            // No role/fixture SQL: the ordinary newly provisioned school owner delegates only this case's test role.
            String role=f.create(school+"/roles","{\"label\":\"Ordinary cohort author\",\"permissions\":[\"reports.cards.draft\"]}");
            f.write("PUT",school+"/roles/"+role+"/members",owner,"{\"subject\":\"ordinary-cohort-author\"}",204);
            mvc.perform(get("/api/v1/me/schools").with(author)).andExpect(status().isOk())
                .andExpect(jsonPath("$[0].permissions.length()").value(1))
                .andExpect(jsonPath("$[0].permissions[0]").value("reports.cards.draft"));
            String staff=years+"/classes/"+cls+"/staff";
            f.write("PUT",staff,owner,"{\"subject\":\"ordinary-cohort-attendance\",\"canMarkAttendance\":true}",204);
            mvc.perform(get(school+"/my-classes").with(teacher)).andExpect(status().isOk())
                .andExpect(jsonPath("$[0].yearId").value(year)).andExpect(jsonPath("$[0].classId").value(cls))
                .andExpect(jsonPath("$[0].canMarkAttendance").value(true));
            var first=f.write("PUT",attendance,teacher,mark,200);
            assertThat(first.path("studentId").asText()).isEqualTo(child);
            assertThat(first.path("revision").asInt()).isEqualTo(1);
            // A real exact attendance mark exists while the author is still unassigned.
            String attendanceRoster=years+"/classes/"+cls+"/attendance/"+day+"/roster";
            mvc.perform(get(attendanceRoster).with(author)).andExpect(status().isForbidden());
            mvc.perform(get(report+"/context").with(author)).andExpect(status().isNotFound());
            mvc.perform(get(roster).with(author)).andExpect(status().isNotFound());
            mvc.perform(get(school+"/report-card-cohorts").with(author)).andExpect(status().isOk())
                .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.length()").value(0));
            mvc.perform(get(school+"/exam-mark-sessions").with(author)).andExpect(status().isForbidden());
            f.write("PUT",staff,owner,"{\"subject\":\"ordinary-cohort-author\",\"canMarkAttendance\":false}",204);
            mvc.perform(get(school+"/my-classes").with(author)).andExpect(status().isOk())
                .andExpect(jsonPath("$[0].yearId").value(year)).andExpect(jsonPath("$[0].classId").value(cls))
                .andExpect(jsonPath("$[0].canMarkAttendance").value(false));
            // The draft author can now independently read the same official source, not write it.
            mvc.perform(get(attendanceRoster).with(author)).andExpect(status().isOk())
                .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_JSON))
                .andExpect(header().string("Cache-Control",org.hamcrest.Matchers.containsString("no-store")))
                .andExpect(header().doesNotExist("Content-Range"))
                .andExpect(jsonPath("$.length()").value(1))
                .andExpect(jsonPath("$[0].studentId").value(child))
                .andExpect(jsonPath("$[0].status").value("PRESENT"))
                .andExpect(jsonPath("$[0].revision").value(1));
            String otherDayRoster=years+"/classes/"+cls+"/attendance/"+day.minusDays(1)+"/roster";
            mvc.perform(get(otherDayRoster).with(author)).andExpect(status().isOk())
                .andExpect(jsonPath("$.length()").value(1))
                .andExpect(jsonPath("$[0].studentId").value(child))
                .andExpect(jsonPath("$[0].status").value(org.hamcrest.Matchers.nullValue()))
                .andExpect(jsonPath("$[0].revision").value(org.hamcrest.Matchers.nullValue()));
            f.write("PUT",attendance,author,mark,403);
            mvc.perform(get(report+"/context").with(teacher)).andExpect(status().isForbidden());
            mvc.perform(get(report+"/context").with(author)).andExpect(status().isOk())
                .andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.classId").value(cls)).andExpect(jsonPath("$.studentName").value("Ordinary Cohort Learner"))
                .andExpect(jsonPath("$.termLabel").value("Ordinary cohort term"));
            mvc.perform(get(roster).with(author)).andExpect(status().isOk())
                .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].studentId").value(child));

            String guardianEmail="ordinary-cohort-first-guardian@example.test";
            var guardian=jwt().jwt(j->j.subject("ordinary-cohort-first-guardian").claim("email",guardianEmail)
                .claim("email_verified",true));
            String invitationPath=school+"/students/"+child+"/guardian-invites";
            var issued=mvc.perform(post(invitationPath).with(owner).contentType(MediaType.APPLICATION_JSON)
                .content("{\"email\":\""+guardianEmail+"\"}"))
                .andExpect(status().isCreated()).andExpect(header().string("Cache-Control","no-store"))
                .andReturn().getResponse();
            String token=mapper.readTree(issued.getContentAsString()).path("token").asText();
            assertThat(token.matches("[A-Za-z0-9_-]{43}")).isTrue();

            // Issuing the pending invite must not give the verified account school or child access.
            mvc.perform(get("/api/v1/me/schools").with(guardian)).andExpect(status().isOk())
                .andExpect(jsonPath("$.length()").value(0));
            mvc.perform(get(school+"/my-children").with(guardian)).andExpect(status().isForbidden());
            f.write("POST",school+"/member-invites/redeem",guardian,"{\"token\":\""+token+"\"}",204);

            mvc.perform(get("/api/v1/me/schools").with(guardian)).andExpect(status().isOk())
                .andExpect(jsonPath("$.length()").value(1))
                .andExpect(jsonPath("$[0].id").value(school.substring(school.lastIndexOf('/')+1)))
                .andExpect(jsonPath("$[0].permissions.length()").value(0));
            var linked=mvc.perform(get(school+"/my-children").with(guardian)).andExpect(status().isOk())
                .andExpect(jsonPath("$.length()").value(1))
                .andExpect(jsonPath("$[0].studentId").value(child))
                .andExpect(jsonPath("$[0].displayName").value("Ordinary Cohort Learner"))
                .andReturn().getResponse();
            f.guardianCannotReadAdmission(guardian,applicantStatus,admitted);
            var admittedApplicantStatus=mapper.createObjectNode().put("outcome","ADMITTED")
                .put("submittedAt",submitted.path("submittedAt").asText());
            var applicantStatusBefore=mvc.perform(get(applicantStatus).with(applicant))
                .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andReturn().getResponse();
            assertThat(mapper.readTree(applicantStatusBefore.getContentAsString())).isEqualTo(admittedApplicantStatus);
            assertThat(f.read(admitted+"/enrollment",registrar)).isEqualTo(enrolled);
            String linkedChild=mapper.readTree(linked.getContentAsString()).get(0).path("studentId").asText();
            String familyAttendance=school+"/my-attendance/children/"+linkedChild;
            String localDay=day.toString();
            mvc.perform(get(familyAttendance).with(guardian).param("from",localDay).param("to",localDay))
                .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.length()").value(1))
                .andExpect(jsonPath("$[0].cursor").value(localDay+"~"+year))
                .andExpect(jsonPath("$[0].date").value(localDay))
                .andExpect(jsonPath("$[0].status").value("PRESENT"))
                .andExpect(jsonPath("$[0].classLabel").value("Ordinary cohort class"))
                .andExpect(jsonPath("$[0].section").value("A"));

            // Extend this exact cohort, not a preseeded exam student or the attendance recorder's permissions.
            String reviewerSubject="ordinary-cohort-first-report-reviewer";
            String reviewerEmail=reviewerSubject+"@example.test";
            var reviewer=jwt().jwt(j->j.subject(reviewerSubject).claim("email",reviewerEmail).claim("email_verified",true));
            String publisherSubject="ordinary-cohort-first-report-publisher";
            String publisherEmail=publisherSubject+"@example.test";
            var publisher=jwt().jwt(j->j.subject(publisherSubject).claim("email",publisherEmail).claim("email_verified",true));
            f.admitStaff(reviewer,reviewerEmail);
            f.admitStaff(publisher,publisherEmail);
            f.giveRole("Ordinary cohort exam entry","ordinary-cohort-author","exams.marks.enter");
            String reviewerRole=f.giveRole("Ordinary cohort review",reviewerSubject,
                "exams.marks.approve","reports.cards.approve");
            f.giveRole("Ordinary cohort publication",publisherSubject,"exams.marks.publish","reports.cards.publish");
            f.verifyRole(author,"exams.marks.enter","reports.cards.draft");
            f.verifyRole(reviewer,"exams.marks.approve","reports.cards.approve");
            f.verifyRole(publisher,"exams.marks.publish","reports.cards.publish");
            String exactStatus=years+"/terms/"+term+"/classes/"+cls+"/students/"+child+"/report-review-status";
            String preflight=exactStatus+"/preflight";
            String draftPreview=exactStatus+"/draft-preview";
            String assignedReviewCohorts=school+"/assigned-report-review-cohorts";
            String existingReportLearners=assignedReviewCohorts+"/"+year+"/terms/"+term+"/classes/"+cls+"/existing-report-learners";
            // The new status path never uses the native review's draft- or manager-wide branch.
            mvc.perform(get(exactStatus)).andExpect(status().isUnauthorized());
            for(var actor:java.util.List.of(reviewer,publisher)) {
                mvc.perform(get(exactStatus).with(actor)).andExpect(status().isNotFound());
            }
            for(String target:java.util.List.of(reviewerSubject,publisherSubject)) {
                f.write("PUT",staff,owner,mapper.createObjectNode().put("subject",target)
                    .put("canMarkAttendance",false).toString(),204);
            }
            for(var actor:java.util.List.of(reviewer,publisher)) {
                mvc.perform(get(school+"/my-classes").with(actor)).andExpect(status().isOk())
                    .andExpect(jsonPath("$.length()").value(1))
                    .andExpect(jsonPath("$[0].yearId").value(year)).andExpect(jsonPath("$[0].classId").value(cls))
                    .andExpect(jsonPath("$[0].canMarkAttendance").value(false));
            }

            String subject=f.create(years+"/subjects","{\"code\":\"COHORT\",\"label\":\"Ordinary Cohort Subject\"}");
            var examDraft=f.write("POST",school+"/exam-sessions",owner,"""
                {"yearId":"%s","termId":"%s","classId":"%s","subjectId":"%s","title":"Ordinary Cohort Exam",
                 "examOn":"%s","startsAt":"09:00","endsAt":"10:00"}
                """.formatted(year,term,cls,subject,localDay),201);
            assertThat(examDraft.path("state").asText()).isEqualTo("DRAFT");
            assertThat(examDraft.path("revision").asLong(-1)).isZero();
            String examId=UUID.fromString(examDraft.path("id").asText()).toString();
            String examPath=school+"/exam-sessions/"+examId;
            var publishedExam=f.write("PUT",examPath+"/state",owner,"{\"state\":\"PUBLISHED\",\"expectedRevision\":0}",200);
            assertThat(publishedExam.path("state").asText()).isEqualTo("PUBLISHED");
            assertThat(publishedExam.path("revision").asLong(-1)).isEqualTo(1);
            f.write("POST",examPath+"/mark-policy",owner,"{\"maximumPoints\":100}",201);
            mvc.perform(get(examPath+"/mark-roster").with(author)).andExpect(status().isOk())
                .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].studentId").value(child));

            String examMark=examPath+"/students/"+child+"/mark";
            var score=f.write("PUT",examMark,author,"{\"status\":\"SCORED\",\"points\":77,\"expectedRevision\":0}",200);
            assertThat(score.path("version").asLong(-1)).isEqualTo(1);
            assertThat(score.path("revision").asLong(-1)).isEqualTo(1);
            var approvedMark=f.write("PUT",examMark+"/state",reviewer,"{\"action\":\"APPROVE\",\"version\":1,\"expectedRevision\":1}",200);
            assertThat(approvedMark.path("approvedVersion").asLong(-1)).isEqualTo(1);
            assertThat(approvedMark.path("revision").asLong(-1)).isEqualTo(2);
            assertThat(approvedMark.hasNonNull("releasedVersion")).isFalse();
            var publishedMark=f.write("PUT",examMark+"/state",publisher,"{\"action\":\"RELEASE\",\"version\":1,\"expectedRevision\":2}",200);
            assertThat(publishedMark.path("releasedVersion").asLong(-1)).isEqualTo(1);
            assertThat(publishedMark.path("revision").asLong(-1)).isEqualTo(3);

            String reportCohorts=school+"/report-card-cohorts";
            String reviewPath=report+"/review";
            // An assigned reviewer or publisher without draft authority discovers existing reports only.
            for(var actor:java.util.List.of(reviewer,publisher)) {
                mvc.perform(get(reportCohorts).with(actor)).andExpect(status().isOk())
                    .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.length()").value(0));
                mvc.perform(get(roster).with(actor)).andExpect(status().isOk())
                    .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.length()").value(0));
                mvc.perform(get(reviewPath).with(actor)).andExpect(status().isNotFound());
            }

            mvc.perform(get(assignedReviewCohorts)).andExpect(status().isUnauthorized());
            for(var actor:java.util.List.of(reviewer,publisher)) {
                mvc.perform(get(assignedReviewCohorts).with(actor)).andExpect(status().isOk())
                    .andExpect(header().string("Cache-Control","no-store")).andExpect(content().json("[]"));
            }
            for(var actor:java.util.List.of(author,teacher,guardian)) {
                mvc.perform(get(assignedReviewCohorts).with(actor)).andExpect(status().isForbidden());
            }

            mvc.perform(get(existingReportLearners)).andExpect(status().isUnauthorized());
            for(var actor:java.util.List.of(reviewer,publisher)) {
                mvc.perform(get(existingReportLearners).with(actor)).andExpect(status().isNotFound());
            }
            for(var actor:java.util.List.of(author,teacher,guardian)) {
                mvc.perform(get(existingReportLearners).with(actor)).andExpect(status().isForbidden());
            }

            String reportTemplate=f.create(school+"/report-card-templates","""
                {"key":"ordinary-cohort-first-report","label":"Ordinary Cohort Report","expectedVersion":0,
                 "sections":[{"kind":"EXAM_RESULTS","heading":"Results"},{"kind":"ATTENDANCE_SUMMARY","heading":"Attendance"}]}
                """);
            var drafted=mvc.perform(put(report).with(author).contentType(MediaType.APPLICATION_JSON)
                .content("{\"templateId\":\""+reportTemplate+"\",\"expectedRevision\":0}"))
                .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.templateId").value(reportTemplate))
                .andExpect(jsonPath("$.cardRevision").value(1)).andExpect(jsonPath("$.version").value(1))
                .andExpect(jsonPath("$.content.studentName").value("Ordinary Cohort Learner"))
                .andExpect(jsonPath("$.content.classLabel").value("Ordinary cohort class"))
                .andExpect(jsonPath("$.content.termLabel").value("Ordinary cohort term"))
                .andExpect(jsonPath("$.content.exams.length()").value(1))
                .andExpect(jsonPath("$.content.exams[0].examId").value(examId))
                .andExpect(jsonPath("$.content.exams[0].markVersion").value(1))
                .andExpect(jsonPath("$.content.exams[0].points").value(77))
                .andExpect(jsonPath("$.content.attendance.length()").value(1))
                .andExpect(jsonPath("$.content.attendance[0].status").value("PRESENT"))
                .andExpect(jsonPath("$.content.attendance[0].recordedDays").value(1))
                .andReturn().getResponse();
            String cardId=UUID.fromString(mapper.readTree(drafted.getContentAsString()).path("id").asText()).toString();
            mvc.perform(draftPreviewRequest(draftPreview,cardId,"1","0")).andExpect(status().isUnauthorized());
            for(var other:java.util.List.of(publisher,author,teacher,guardian)) {
                mvc.perform(draftPreviewRequest(draftPreview,cardId,"1","0").with(other)).andExpect(status().isForbidden());
            }
            mvc.perform(draftPreviewRequest(draftPreview,cardId,"1","0").with(owner)).andExpect(status().isNotFound());
            mvc.perform(draftPreviewRequest(draftPreview,cardId,"1","0")
                .header("X-Eduverse-Report-Version","2").with(reviewer)).andExpect(status().isBadRequest());
            mvc.perform(draftPreviewRequest(draftPreview.replace(school,"/api/v1/schools/"+B),cardId,"1","0").with(reviewer))
                .andExpect(status().isForbidden());
            mvc.perform(draftPreviewRequest(draftPreview.replace("/classes/"+cls,"/classes/00000000-0000-4000-8000-000000000001"),
                cardId,"1","0").with(reviewer)).andExpect(status().isNotFound());
            mvc.perform(draftPreviewRequest(draftPreview,"00000000-0000-4000-8000-000000000001","1","0").with(reviewer))
                .andExpect(status().isConflict()).andExpect(jsonPath("$.content").doesNotExist());
            var previewResponse=mvc.perform(draftPreviewRequest(draftPreview,cardId,"1","0").with(reviewer))
                .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_JSON))
                .andExpect(jsonPath("$.content.templateLabel").value("Ordinary Cohort Report"))
                .andExpect(jsonPath("$.content.sections[0].kind").value("EXAM_RESULTS"))
                .andExpect(jsonPath("$.content.sections[0].heading").value("Results"))
                .andExpect(jsonPath("$.content.exams[0].subjectLabel").value("Ordinary Cohort Subject"))
                .andExpect(jsonPath("$.content.exams[0].examTitle").value("Ordinary Cohort Exam"))
                .andExpect(jsonPath("$.content.exams[0].points").value(77))
                .andExpect(jsonPath("$.content.attendance[0].recordedDays").value(1))
                .andReturn().getResponse();
            var exactPreview=mapper.readTree(previewResponse.getContentAsString());
            assertThat(exactPreview.size()).isEqualTo(9);
            assertThat(exactPreview.path("schoolId").asText()).isEqualTo(school.substring(school.lastIndexOf('/')+1));
            assertThat(exactPreview.path("yearId").asText()).isEqualTo(year);
            assertThat(exactPreview.path("termId").asText()).isEqualTo(term);
            assertThat(exactPreview.path("classId").asText()).isEqualTo(cls);
            assertThat(exactPreview.path("studentId").asText()).isEqualTo(child);
            assertThat(exactPreview.path("cardId").asText()).isEqualTo(cardId);
            assertThat(exactPreview.path("currentDraftVersion").asLong()).isEqualTo(1);
            assertThat(exactPreview.path("reviewRevision").asLong()).isZero();
            var capturedPreview=exactPreview.path("content");
            assertThat(capturedPreview.size()).isEqualTo(6);
            assertThat(capturedPreview.path("studentName").isMissingNode()).isTrue();
            assertThat(capturedPreview.path("teacherRemarks").isNull()).isTrue();
            assertThat(capturedPreview.path("principalRemarks").isNull()).isTrue();
            assertThat(capturedPreview.path("exams").get(0).size()).isEqualTo(6);
            assertThat(capturedPreview.path("exams").get(0).path("examId").isMissingNode()).isTrue();
            assertThat(capturedPreview.path("exams").get(0).path("markVersion").isMissingNode()).isTrue();
            mvc.perform(reportPreflight(preflight,"APPROVE",cardId,"1","0")).andExpect(status().isUnauthorized());
            mvc.perform(reportPreflight(preflight,"APPROVE",cardId,"1","0").with(publisher)).andExpect(status().isForbidden());
            mvc.perform(reportPreflight(preflight,"RELEASE",cardId,"1","0").with(reviewer)).andExpect(status().isForbidden());
            mvc.perform(reportPreflight(preflight,"WITHDRAW",cardId,"1","0").with(publisher)).andExpect(status().isBadRequest());
            mvc.perform(reportPreflight(preflight,"APPROVE",cardId,"1","0")
                .header("X-Eduverse-Report-Review-Intent","RELEASE").with(reviewer)).andExpect(status().isBadRequest());
            var observation=mapper.createObjectNode().put("schoolId",school.substring(school.lastIndexOf('/')+1))
                .put("yearId",year).put("termId",term).put("classId",cls).put("studentId",child).put("cardId",cardId)
                .put("currentDraftVersion",1).put("reviewRevision",0).put("intent","APPROVE")
                .put("observedState","MATCHES_RECORDED_STATE");
            var seenApproval=mvc.perform(reportPreflight(preflight,"APPROVE",cardId,"1","0").with(reviewer))
                .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_JSON)).andReturn().getResponse();
            assertThat(mapper.readTree(seenApproval.getContentAsString())).isEqualTo(observation);
            mvc.perform(reportPreflight(preflight,"RELEASE",cardId,"1","0").with(publisher))
                .andExpect(status().isOk()).andExpect(jsonPath("$.observedState").value("DOES_NOT_MATCH_RECORDED_STATE"));
            for(var actor:java.util.List.of(reviewer,publisher)) {
                mvc.perform(get(exactStatus).with(actor)).andExpect(status().isOk())
                    .andExpect(header().string("Cache-Control","no-store"))
                    .andExpect(jsonPath("$.cardId").value(cardId)).andExpect(jsonPath("$.currentDraftVersion").value(1))
                    .andExpect(jsonPath("$.reviewRevision").value(0))
                    .andExpect(jsonPath("$.approvedVersion").value(org.hamcrest.Matchers.nullValue()))
                    .andExpect(jsonPath("$.releasedVersion").value(org.hamcrest.Matchers.nullValue()));
            }
            var expectedLearnerPage=mapper.createObjectNode().put("schoolId",school.substring(school.lastIndexOf('/')+1))
                .put("yearId",year).put("termId",term).put("classId",cls);
            var firstLearner=expectedLearnerPage.putArray("learners").addObject()
                .put("studentId",child).put("displayName","Ordinary Cohort Learner");
            for(var actor:java.util.List.of(reviewer,publisher)) {
                var observed=mvc.perform(get(existingReportLearners).with(actor)).andExpect(status().isOk())
                    .andExpect(header().string("Cache-Control","no-store"))
                    .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_JSON)).andReturn().getResponse();
                assertThat(mapper.readTree(observed.getContentAsString())).isEqualTo(expectedLearnerPage);
            }
            mvc.perform(get(existingReportLearners).with(owner)).andExpect(status().isNotFound());
            mvc.perform(get(existingReportLearners.replace(school,"/api/v1/schools/"+B)).with(reviewer))
                .andExpect(status().isForbidden());
            mvc.perform(get(existingReportLearners.replace("/terms/"+term,"/terms/00000000-0000-4000-8000-000000000001"))
                .with(reviewer)).andExpect(status().isNotFound());
            mvc.perform(get(existingReportLearners.replace("/classes/"+cls,"/classes/00000000-0000-4000-8000-000000000001"))
                .with(reviewer)).andExpect(status().isNotFound());
            mvc.perform(get(existingReportLearners).param("after","not-a-cursor").with(reviewer)).andExpect(status().isBadRequest());
            mvc.perform(get(existingReportLearners).param("limit","26").with(reviewer)).andExpect(status().isBadRequest());
            var expectedCohorts=mapper.createArrayNode();
            expectedCohorts.addObject().put("schoolId",school.substring(school.lastIndexOf('/')+1))
                .put("cursor",term+"~"+cls).put("yearId",year).put("yearLabel","Ordinary cohort year")
                .put("termId",term).put("termLabel","Ordinary cohort term")
                .put("classId",cls).put("classLabel","Ordinary cohort class").put("section","A");
            for(var actor:java.util.List.of(reviewer,publisher)) {
                var observed=mvc.perform(get(assignedReviewCohorts).param("limit","1").with(actor)).andExpect(status().isOk())
                    .andExpect(header().string("Cache-Control","no-store"))
                    .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_JSON)).andReturn().getResponse();
                assertThat(mapper.readTree(observed.getContentAsString())).isEqualTo(expectedCohorts);
                mvc.perform(get(assignedReviewCohorts).param("limit","1").param("after",term+"~"+cls).with(actor))
                    .andExpect(status().isOk()).andExpect(content().json("[]"));
            }
            mvc.perform(get(assignedReviewCohorts).param("after","not-a-cursor").with(reviewer)).andExpect(status().isBadRequest());
            mvc.perform(get(assignedReviewCohorts).param("limit","26").with(reviewer)).andExpect(status().isBadRequest());
            mvc.perform(get(assignedReviewCohorts.replace(school,"/api/v1/schools/"+B)).with(reviewer))
                .andExpect(status().isForbidden());
            mvc.perform(get(assignedReviewCohorts).with(owner)).andExpect(status().isOk()).andExpect(content().json("[]"));
            var approved=f.write("PUT",reviewPath,reviewer,"{\"action\":\"APPROVE\",\"version\":1,\"expectedReviewRevision\":0}",200);
            assertThat(approved.path("review").path("reviewRevision").asLong(-1)).isEqualTo(1);
            assertThat(approved.path("review").path("approvedVersion").asLong(-1)).isEqualTo(1);
            assertThat(approved.path("review").hasNonNull("releasedVersion")).isFalse();
            mvc.perform(draftPreviewRequest(draftPreview,cardId,"1","0").with(reviewer))
                .andExpect(status().isConflict()).andExpect(jsonPath("$.content").doesNotExist());
            var samePreview=mvc.perform(draftPreviewRequest(draftPreview,cardId,"1","1").with(reviewer))
                .andExpect(status().isOk()).andReturn().getResponse();
            assertThat(mapper.readTree(samePreview.getContentAsString()))
                .isEqualTo(((com.fasterxml.jackson.databind.node.ObjectNode)exactPreview).deepCopy().put("reviewRevision",1));
            mvc.perform(reportPreflight(preflight,"APPROVE",cardId,"1","0").with(reviewer))
                .andExpect(status().isConflict()).andExpect(jsonPath("$.observedState").doesNotExist());
            mvc.perform(reportPreflight(preflight,"APPROVE",cardId,"1","1").with(reviewer))
                .andExpect(status().isOk()).andExpect(jsonPath("$.observedState").value("DOES_NOT_MATCH_RECORDED_STATE"));
            var seenRelease=mvc.perform(reportPreflight(preflight,"RELEASE",cardId,"1","1").with(publisher))
                .andExpect(status().isOk()).andReturn().getResponse();
            assertThat(mapper.readTree(seenRelease.getContentAsString())).isEqualTo(observation.deepCopy()
                .put("reviewRevision",1).put("intent","RELEASE"));
            mvc.perform(reportPreflight(preflight,"RELEASE","00000000-0000-4000-8000-000000000001","1","1")
                .with(publisher)).andExpect(status().isConflict());
            mvc.perform(reportPreflight(preflight,"RELEASE",cardId,"1","1").with(owner)).andExpect(status().isNotFound());
            mvc.perform(reportPreflight(preflight.replace(school,"/api/v1/schools/"+B),"RELEASE",cardId,"1","1")
                .with(publisher)).andExpect(status().isForbidden());
            // Starting with the native role-scoped selector, both staff roles can verify the same first approval.
            for(var actor:java.util.List.of(reviewer,publisher)) {
                mvc.perform(get(reportCohorts).with(actor)).andExpect(status().isOk())
                    .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.length()").value(1))
                    .andExpect(jsonPath("$[0].cursor").value(term+"~"+cls))
                    .andExpect(jsonPath("$[0].yearId").value(year)).andExpect(jsonPath("$[0].termId").value(term))
                    .andExpect(jsonPath("$[0].classId").value(cls));
                mvc.perform(get(roster).with(actor)).andExpect(status().isOk())
                    .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.length()").value(1))
                    .andExpect(jsonPath("$[0].studentId").value(child));
                var observed=mvc.perform(get(reviewPath).with(actor)).andExpect(status().isOk())
                    .andExpect(header().string("Cache-Control","no-store")).andReturn().getResponse();
                assertThat(mapper.readTree(observed.getContentAsString())).isEqualTo(approved);
            }
            for(var actor:java.util.List.of(teacher,guardian)) {
                mvc.perform(get(reportCohorts).with(actor)).andExpect(status().isForbidden());
                mvc.perform(get(roster).with(actor)).andExpect(status().isForbidden());
                mvc.perform(get(reviewPath).with(actor)).andExpect(status().isForbidden());
            }
            var statusV1=mapper.createObjectNode().put("schoolId",school.substring(school.lastIndexOf('/')+1))
                .put("yearId",year).put("termId",term).put("classId",cls).put("studentId",child).put("cardId",cardId)
                .put("currentDraftVersion",1).put("reviewRevision",1).put("approvedVersion",1).putNull("releasedVersion");
            for(var actor:java.util.List.of(reviewer,publisher)) {
                var observed=mvc.perform(get(exactStatus).with(actor)).andExpect(status().isOk())
                    .andExpect(header().string("Cache-Control","no-store"))
                    .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_JSON)).andReturn().getResponse();
                assertThat(mapper.readTree(observed.getContentAsString())).isEqualTo(statusV1);
            }
            for(var actor:java.util.List.of(author,teacher,guardian)) {
                mvc.perform(get(exactStatus).with(actor)).andExpect(status().isForbidden());
            }
            mvc.perform(get(exactStatus).with(owner)).andExpect(status().isNotFound());
            String wrongClass=exactStatus.replace("/classes/"+cls,"/classes/00000000-0000-4000-8000-000000000001");
            mvc.perform(get(wrongClass).with(reviewer)).andExpect(status().isNotFound());
            mvc.perform(get(exactStatus.replace(school,"/api/v1/schools/"+B)).with(reviewer))
                .andExpect(status().isForbidden());
            String familyList=school+"/my-report-cards/children/"+linkedChild;
            mvc.perform(get(familyList).with(guardian)).andExpect(status().isOk())
                .andExpect(jsonPath("$.length()").value(0));
            String release="{\"action\":\"RELEASE\",\"version\":1,\"expectedReviewRevision\":1}";
            f.write("PUT",reviewPath,author,release,403);
            // Observe V1 between the exact transitions: audit rows themselves carry no version.
            UUID auditSchool=UUID.fromString(school.substring(school.lastIndexOf('/')+1));
            UUID auditCard=UUID.fromString(cardId), auditLearner=UUID.fromString(child);
            var expectedDraft=Map.entry("reports.cards.draft-version-created",authorSubject);
            var expectedApproval=Map.entry("reports.cards.approve",reviewerSubject);
            var beforeReleaseAudit=firstReportAudit(auditSchool,auditCard,auditLearner);
            assertThat(beforeReleaseAudit).extracting(FirstReportAudit::attribution)
                .containsExactlyInAnyOrder(expectedDraft,expectedApproval);
            var released=f.write("PUT",reviewPath,publisher,release,200);
            assertThat(released.path("review").path("reviewRevision").asLong(-1)).isEqualTo(2);
            assertThat(released.path("review").path("releasedVersion").asLong(-1)).isEqualTo(1);
            assertThat(released.path("current").path("id").asText()).isEqualTo(cardId);
            var afterReleaseAudit=firstReportAudit(auditSchool,auditCard,auditLearner);
            assertThat(afterReleaseAudit).extracting(FirstReportAudit::attribution)
                .containsExactlyInAnyOrder(expectedDraft,expectedApproval,Map.entry("reports.cards.release",publisherSubject));
            assertThat(afterReleaseAudit).containsAll(beforeReleaseAudit);
            for(var actor:java.util.List.of(reviewer,publisher)) {
                var observed=mvc.perform(get(reviewPath).with(actor)).andExpect(status().isOk())
                    .andExpect(header().string("Cache-Control","no-store")).andReturn().getResponse();
                assertThat(mapper.readTree(observed.getContentAsString())).isEqualTo(released);
            }

            var family=mvc.perform(get(familyList).with(guardian)).andExpect(status().isOk())
                .andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.length()").value(1))
                .andExpect(jsonPath("$[0].cursor").value(cardId))
                .andExpect(jsonPath("$[0].yearId").value(year)).andExpect(jsonPath("$[0].termId").value(term))
                .andExpect(jsonPath("$[0].version").value(1))
                .andReturn().getResponse();
            var selected=mapper.readTree(family.getContentAsString()).get(0);
            mvc.perform(get(years+"/terms/"+term+"/my-report-card/children/"+linkedChild+"/exact").with(guardian)
                .header("X-Eduverse-Report-Cursor",selected.path("cursor").asText())
                .header("X-Eduverse-Report-Version",selected.path("version").asText()))
                .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.version").value(1))
                .andExpect(jsonPath("$.studentName").value("Ordinary Cohort Learner"))
                .andExpect(jsonPath("$.classLabel").value("Ordinary cohort class"))
                .andExpect(jsonPath("$.section").value("A"))
                .andExpect(jsonPath("$.exams.length()").value(1)).andExpect(jsonPath("$.exams[0].points").value(77))
                .andExpect(jsonPath("$.exams[0].examId").doesNotExist())
                .andExpect(jsonPath("$.attendance.length()").value(1))
                .andExpect(jsonPath("$.attendance[0].status").value("PRESENT"))
                .andExpect(jsonPath("$.attendance[0].recordedDays").value(1));

            // Use the same admitted learner, current released selection and separately linked guardian.
            String exactPdf=years+"/terms/"+term+"/my-report-card/children/"+linkedChild+"/pdf";
            expectExactReportPdf(mvc.perform(get(exactPdf).with(guardian).param("version",selected.path("version").asText())
                .header("X-Eduverse-Report-Cursor",selected.path("cursor").asText())
                .header("X-Eduverse-Report-Version",selected.path("version").asText()).accept(MediaType.APPLICATION_PDF)));
            for(var unrelated:java.util.List.of(applicant,teacher)) {
                var denied=mvc.perform(get(exactPdf).with(unrelated).param("version","1")
                    .header("X-Eduverse-Report-Cursor",cardId)
                    .header("X-Eduverse-Report-Version","1").accept(MediaType.APPLICATION_PDF))
                    .andExpect(status().isNotFound()).andExpect(header().doesNotExist("Content-Disposition"))
                    .andExpect(header().doesNotExist("X-Eduverse-Report-Selection")).andReturn().getResponse();
                assertThat(denied.getContentType()).isNotEqualTo(MediaType.APPLICATION_PDF_VALUE);
            }

            // The original template has no remarks section; append a new native template version.
            var firstSnapshot=mapper.readTree(drafted.getContentAsString()).path("content");
            var updatedTemplate=f.write("POST",school+"/report-card-templates",owner,"""
                {"key":"ordinary-cohort-first-report","label":"Ordinary Cohort Revised Report","expectedVersion":1,
                 "sections":[{"kind":"EXAM_RESULTS","heading":"Results"},{"kind":"ATTENDANCE_SUMMARY","heading":"Attendance"},
                             {"kind":"TEACHER_REMARKS","heading":"Teacher Remarks"}]}
                """,201);
            assertThat(updatedTemplate.path("version").asLong(-1)).isEqualTo(2);
            String updatedTemplateId=UUID.fromString(updatedTemplate.path("id").asText()).toString();
            assertThat(updatedTemplateId).isNotEqualTo(reportTemplate);
            String updatedRemark="Synthetic second report remark";
            var second=f.write("PUT",report,author,mapper.createObjectNode().put("templateId",updatedTemplateId)
                .put("expectedRevision",1).put("teacherRemarks",updatedRemark).toString(),200);
            assertThat(second.path("id").asText()).isEqualTo(cardId);
            assertThat(second.path("templateId").asText()).isEqualTo(updatedTemplateId);
            assertThat(second.path("cardRevision").asLong(-1)).isEqualTo(2);
            assertThat(second.path("version").asLong(-1)).isEqualTo(2);
            var secondSnapshot=second.path("content");
            assertThat(secondSnapshot.path("teacherRemarks").asText()).isEqualTo(updatedRemark);
            assertThat(secondSnapshot.path("exams")).isEqualTo(firstSnapshot.path("exams"));
            assertThat(secondSnapshot.path("attendance")).isEqualTo(firstSnapshot.path("attendance"));

            var secondApproval=f.write("PUT",reviewPath,reviewer,"{\"action\":\"APPROVE\",\"version\":2,\"expectedReviewRevision\":2}",200);
            assertThat(secondApproval.path("review").path("reviewRevision").asLong(-1)).isEqualTo(3);
            assertThat(secondApproval.path("review").path("approvedVersion").asLong(-1)).isEqualTo(2);
            assertThat(secondApproval.path("review").path("releasedVersion").asLong(-1)).isEqualTo(1);
            String exactReport=years+"/terms/"+term+"/my-report-card/children/"+linkedChild+"/exact";
            String firstCursor=selected.path("cursor").asText(), firstVersion=selected.path("version").asText();
            // Keep V1 released while correcting the active source after V2 was frozen for review.
            var revisedMark=f.write("PUT",attendance,teacher,"{\"status\":\"ABSENT\",\"expectedRevision\":1}",200);
            assertThat(revisedMark.path("studentId").asText()).isEqualTo(child);
            assertThat(revisedMark.path("revision").asLong(-1)).isEqualTo(2);
            mvc.perform(get(familyAttendance).with(guardian).param("from",localDay).param("to",localDay))
                .andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1))
                .andExpect(jsonPath("$[0].status").value("ABSENT"));
            mvc.perform(get(exactReport).with(guardian).header("X-Eduverse-Report-Cursor",firstCursor)
                .header("X-Eduverse-Report-Version",firstVersion))
                .andExpect(status().isOk()).andExpect(jsonPath("$.version").value(1))
                .andExpect(jsonPath("$.templateLabel").value("Ordinary Cohort Report"))
                .andExpect(jsonPath("$.teacherRemarks").doesNotExist())
                .andExpect(jsonPath("$.exams[0].points").value(77))
                .andExpect(jsonPath("$.attendance[0].status").value("PRESENT"));
            assertThat(f.read(report+"?version=1",author).path("content")).isEqualTo(firstSnapshot);
            expectExactReportPdf(mvc.perform(get(exactPdf).with(guardian).param("version",firstVersion)
                .header("X-Eduverse-Report-Cursor",firstCursor)
                .header("X-Eduverse-Report-Version",firstVersion).accept(MediaType.APPLICATION_PDF)));

            var secondRelease=f.write("PUT",reviewPath,publisher,"{\"action\":\"RELEASE\",\"version\":2,\"expectedReviewRevision\":3}",200);
            assertThat(secondRelease.path("review").path("reviewRevision").asLong(-1)).isEqualTo(4);
            assertThat(secondRelease.path("review").path("releasedVersion").asLong(-1)).isEqualTo(2);

            var previous=f.read(report+"?version=1",author);
            assertThat(previous.path("id").asText()).isEqualTo(cardId);
            assertThat(previous.path("templateId").asText()).isEqualTo(reportTemplate);
            assertThat(previous.path("cardRevision").asLong(-1)).isEqualTo(2);
            assertThat(previous.path("version").asLong(-1)).isEqualTo(1);
            assertThat(previous.path("content")).isEqualTo(firstSnapshot);

            // With the same guardian link active, reject only the superseded exact version.
            mvc.perform(get(exactReport).with(guardian).header("X-Eduverse-Report-Cursor",firstCursor)
                .header("X-Eduverse-Report-Version",firstVersion)).andExpect(status().isNotFound());
            var supersededPdf=mvc.perform(get(exactPdf).with(guardian).param("version",firstVersion)
                .header("X-Eduverse-Report-Cursor",firstCursor)
                .header("X-Eduverse-Report-Version",firstVersion).accept(MediaType.APPLICATION_PDF))
                .andExpect(status().isNotFound()).andExpect(header().doesNotExist("Content-Disposition"))
                .andExpect(header().doesNotExist("X-Eduverse-Report-Selection")).andReturn().getResponse();
            assertThat(supersededPdf.getContentType()).isNotEqualTo(MediaType.APPLICATION_PDF_VALUE);
            var currentFamily=mvc.perform(get(familyList).with(guardian)).andExpect(status().isOk())
                .andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].cursor").value(cardId))
                .andExpect(jsonPath("$[0].yearId").value(year)).andExpect(jsonPath("$[0].termId").value(term))
                .andExpect(jsonPath("$[0].version").value(2)).andReturn().getResponse();
            var currentSelection=mapper.readTree(currentFamily.getContentAsString()).get(0);
            mvc.perform(get(exactReport).with(guardian)
                .header("X-Eduverse-Report-Cursor",currentSelection.path("cursor").asText())
                .header("X-Eduverse-Report-Version",currentSelection.path("version").asText()))
                .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.version").value(2)).andExpect(jsonPath("$.teacherRemarks").value(updatedRemark))
                .andExpect(jsonPath("$.exams[0].points").value(77))
                .andExpect(jsonPath("$.attendance[0].status").value("PRESENT"))
                .andExpect(jsonPath("$.attendance[0].recordedDays").value(1));

            // Control: same guardian, school, year and class, but a genuinely
            // distinct child, link and released card. No additional grants.
            var siblingStudent=f.write("POST",school+"/students",registrar,
                "{\"studentNumber\":\"ORDINARY-COHORT-SIBLING\",\"displayName\":\"Synthetic Linked Sibling\"}",201);
            String sibling=UUID.fromString(siblingStudent.path("id").asText()).toString();
            assertThat(sibling).isNotEqualTo(child);
            var siblingPlacement=f.write("PUT",years+"/students/"+sibling+"/placement",registrar,placementBody,200);
            assertThat(siblingPlacement.path("classId").asText()).isEqualTo(cls);
            assertThat(siblingPlacement.path("studentId").asText()).isEqualTo(sibling);
            // The same class contains two placed learners, but only the existing report is selectable.
            assertThat(f.read(roster,author).size()).isEqualTo(2);
            assertThat(f.read(existingReportLearners,reviewer)).isEqualTo(expectedLearnerPage);
            assertThat(f.read(existingReportLearners,publisher)).isEqualTo(expectedLearnerPage);
            var siblingInvite=f.write("POST",school+"/students/"+sibling+"/guardian-invites",owner,
                mapper.createObjectNode().put("email",guardianEmail).toString(),201);
            String siblingToken=siblingInvite.path("token").asText();
            assertThat(siblingToken.matches("[A-Za-z0-9_-]{43}")).isTrue();
            f.write("POST",school+"/member-invites/redeem",guardian,
                mapper.createObjectNode().put("token",siblingToken).toString(),204);
            var twoLinks=f.read(school+"/my-children",guardian);
            assertThat(twoLinks.size()).isEqualTo(2);
            assertThat(java.util.Set.of(twoLinks.get(0).path("studentId").asText(),
                twoLinks.get(1).path("studentId").asText())).containsExactlyInAnyOrder(child,sibling);

            String siblingReport=years+"/terms/"+term+"/students/"+sibling+"/report-card";
            String siblingRemark="Synthetic distinct sibling report";
            var siblingDraft=f.write("PUT",siblingReport,author,mapper.createObjectNode().put("templateId",updatedTemplateId)
                .put("expectedRevision",0).put("teacherRemarks",siblingRemark).toString(),200);
            String siblingCard=UUID.fromString(siblingDraft.path("id").asText()).toString();
            assertThat(siblingCard).isNotEqualTo(cardId);
            f.write("PUT",siblingReport+"/review",reviewer,"{\"action\":\"APPROVE\",\"version\":1,\"expectedReviewRevision\":0}",200);
            f.write("PUT",siblingReport+"/review",publisher,release,200);
            var secondLearner=mapper.createObjectNode().put("studentId",sibling).put("displayName","Synthetic Linked Sibling");
            boolean childFirst=child.compareTo(sibling)<0;
            var firstExpected=childFirst?firstLearner:secondLearner;
            var secondExpected=childFirst?secondLearner:firstLearner;
            var firstPage=expectedLearnerPage.deepCopy();
            firstPage.putArray("learners").add(firstExpected);
            var secondPage=expectedLearnerPage.deepCopy();
            secondPage.putArray("learners").add(secondExpected);
            var finishedPage=expectedLearnerPage.deepCopy();
            finishedPage.putArray("learners");
            for(var actor:java.util.List.of(reviewer,publisher)) {
                var observedFirst=mvc.perform(get(existingReportLearners).param("limit","1").with(actor))
                    .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store")).andReturn().getResponse();
                var selectedFirst=mapper.readTree(observedFirst.getContentAsString());
                assertThat(selectedFirst).isEqualTo(firstPage);
                String firstReportLearnerCursor=selectedFirst.path("learners").get(0).path("studentId").asText();
                var observedSecond=mvc.perform(get(existingReportLearners).param("limit","1").param("after",firstReportLearnerCursor).with(actor))
                    .andExpect(status().isOk()).andReturn().getResponse();
                var selectedSecond=mapper.readTree(observedSecond.getContentAsString());
                assertThat(selectedSecond).isEqualTo(secondPage);
                String secondReportLearnerCursor=selectedSecond.path("learners").get(0).path("studentId").asText();
                var observedEnd=mvc.perform(get(existingReportLearners).param("limit","1").param("after",secondReportLearnerCursor).with(actor))
                    .andExpect(status().isOk()).andReturn().getResponse();
                assertThat(mapper.readTree(observedEnd.getContentAsString())).isEqualTo(finishedPage);
            }
            String siblingList=school+"/my-report-cards/children/"+sibling;
            String siblingExact=years+"/terms/"+term+"/my-report-card/children/"+sibling+"/exact";
            var siblingListBefore=f.read(siblingList,guardian);
            assertThat(siblingListBefore.size()).isEqualTo(1);
            assertThat(siblingListBefore.get(0).path("cursor").asText()).isEqualTo(siblingCard);
            assertThat(siblingListBefore.get(0).path("version").asInt()).isEqualTo(1);
            var siblingExactBefore=mvc.perform(get(siblingExact).with(guardian)
                .header("X-Eduverse-Report-Cursor",siblingCard).header("X-Eduverse-Report-Version","1"))
                .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.version").value(1))
                .andExpect(jsonPath("$.studentName").value("Synthetic Linked Sibling"))
                .andExpect(jsonPath("$.teacherRemarks").value(siblingRemark)).andReturn().getResponse();

            mvc.perform(delete(school+"/students/"+child+"/guardians").with(owner)
                .contentType(MediaType.APPLICATION_JSON).content("{\"subject\":\"ordinary-cohort-first-guardian\"}"))
                .andExpect(status().isNoContent());

            // Keep school membership and the exact observation fixed; only the guardian link changed.
            mvc.perform(get("/api/v1/me/schools").with(guardian)).andExpect(status().isOk())
                .andExpect(jsonPath("$.length()").value(1))
                .andExpect(jsonPath("$[0].id").value(school.substring(school.lastIndexOf('/')+1)))
                .andExpect(jsonPath("$[0].permissions.length()").value(0));
            mvc.perform(get(school+"/my-children").with(guardian)).andExpect(status().isOk())
                .andExpect(jsonPath("$.length()").value(1))
                .andExpect(jsonPath("$[0].studentId").value(sibling));
            mvc.perform(get(familyAttendance).with(guardian).param("from",localDay).param("to",localDay))
                .andExpect(status().isNotFound());

            f.guardianCannotReadAdmission(guardian,applicantStatus,admitted);
            var applicantStatusAfter=mvc.perform(get(applicantStatus).with(applicant))
                .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andReturn().getResponse();
            assertThat(mapper.readTree(applicantStatusAfter.getContentAsString())).isEqualTo(admittedApplicantStatus);
            assertThat(f.read(admitted+"/enrollment",registrar)).isEqualTo(enrolled);

            // v1 was already refused while linked because v2 superseded it.
            // Now reuse the *current* v2 selection after only the verified link was revoked.
            String currentCursor=currentSelection.path("cursor").asText();
            String currentVersion=currentSelection.path("version").asText();
            assertThat(currentCursor).isEqualTo(cardId);
            assertThat(currentVersion).isEqualTo("2");
            mvc.perform(get(familyList).with(guardian)).andExpect(status().isNotFound());
            mvc.perform(get(exactReport).with(guardian).header("X-Eduverse-Report-Cursor",currentCursor)
                .header("X-Eduverse-Report-Version",currentVersion))
                .andExpect(status().isNotFound()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.version").doesNotExist()).andExpect(jsonPath("$.teacherRemarks").doesNotExist());
            // The native PDF route must deny this selection before invoking the renderer;
            // trusted fonts and successful PDF generation are not prerequisites for this denial.
            var deniedPdf=mvc.perform(get(exactPdf).with(guardian).param("version",currentVersion)
                .header("X-Eduverse-Report-Cursor",currentCursor)
                .header("X-Eduverse-Report-Version",currentVersion).accept(MediaType.APPLICATION_PDF))
                .andExpect(status().isNotFound()).andExpect(header().doesNotExist("Content-Disposition"))
                .andExpect(header().doesNotExist("X-Eduverse-Report-Selection")).andReturn().getResponse();
            assertThat(deniedPdf.getContentType()).isNotEqualTo(MediaType.APPLICATION_PDF_VALUE);
            // The same signed-in principal still has the other exact child and report.
            assertThat(f.read(siblingList,guardian)).isEqualTo(siblingListBefore);
            var siblingExactAfter=mvc.perform(get(siblingExact).with(guardian)
                .header("X-Eduverse-Report-Cursor",siblingCard).header("X-Eduverse-Report-Version","1"))
                .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andReturn().getResponse();
            assertThat(mapper.readTree(siblingExactAfter.getContentAsString()))
                .isEqualTo(mapper.readTree(siblingExactBefore.getContentAsString()));
            // Revoking one guardian is not an unrelease or any revision edit.
            assertThat(f.read(reviewPath,publisher)).isEqualTo(secondRelease);
            assertThat(f.read(report+"?version=1",author).path("content")).isEqualTo(firstSnapshot);

            var finalStatus=statusV1.deepCopy().put("currentDraftVersion",2).put("reviewRevision",4)
                .put("approvedVersion",2).put("releasedVersion",2);
            assertThat(f.read(exactStatus,reviewer)).isEqualTo(finalStatus);
            mvc.perform(reportPreflight(preflight,"RELEASE",cardId,"2","4").with(publisher))
                .andExpect(status().isOk()).andExpect(jsonPath("$.observedState").value("DOES_NOT_MATCH_RECORDED_STATE"));
            mvc.perform(reportPreflight(preflight,"RELEASE",cardId,"1","4").with(publisher)).andExpect(status().isConflict());
            mvc.perform(delete(school+"/roles/"+reviewerRole+"/members").with(owner)
                .contentType(MediaType.APPLICATION_JSON).content("{\"subject\":\""+reviewerSubject+"\"}"))
                .andExpect(status().isNoContent());
            f.verifyRole(reviewer);
            mvc.perform(get(exactStatus).with(reviewer)).andExpect(status().isForbidden());
            assertThat(f.read(exactStatus,publisher)).isEqualTo(finalStatus);
            assertThat(f.read(reviewPath,publisher)).isEqualTo(secondRelease);
            mvc.perform(get(assignedReviewCohorts).with(reviewer)).andExpect(status().isForbidden());
            mvc.perform(draftPreviewRequest(draftPreview,cardId,"2","4").with(reviewer)).andExpect(status().isForbidden());
            mvc.perform(reportPreflight(preflight,"APPROVE",cardId,"2","4").with(reviewer)).andExpect(status().isForbidden());
            mvc.perform(get(existingReportLearners).with(reviewer)).andExpect(status().isForbidden());
            assertThat(f.read(existingReportLearners,publisher).path("learners").size()).isEqualTo(2);
            assertThat(f.read(assignedReviewCohorts,publisher)).isEqualTo(expectedCohorts);
            mvc.perform(delete(staff).with(owner).contentType(MediaType.APPLICATION_JSON)
                .content(mapper.createObjectNode().put("subject",publisherSubject).toString())).andExpect(status().isNoContent());
            f.verifyRole(publisher,"exams.marks.publish","reports.cards.publish");
            mvc.perform(get(assignedReviewCohorts).with(publisher)).andExpect(status().isOk()).andExpect(content().json("[]"));
            mvc.perform(get(exactStatus).with(publisher)).andExpect(status().isNotFound());
            mvc.perform(get(existingReportLearners).with(publisher)).andExpect(status().isNotFound());
        }
    }


    private record FirstReportAudit(String action,String actor,OffsetDateTime occurredAt) {
        Map.Entry<String,String> attribution() { return Map.entry(action,actor); }
    }

    private static List<FirstReportAudit> firstReportAudit(UUID school,UUID card,UUID learner) throws Exception {
        // Migration-owner inspection is confined to the disposable PostgreSQL fixture, not an app permission.
        try(var observer=DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),
                System.getenv("EDU_MIGRATION_PASSWORD"))) {
            observer.setReadOnly(true);
            try(var check=observer.prepareStatement("""
                    select action,actor_subject,occurred_at from audit_event
                    where school_id=? and resource_id=? and target_resource_id=?
                      and action in ('reports.cards.draft-version-created','reports.cards.approve','reports.cards.release')
                    """)) {
                check.setObject(1,school);
                check.setObject(2,card);
                check.setObject(3,learner);
                try(var rows=check.executeQuery()) {
                    var observed=new ArrayList<FirstReportAudit>();
                    while(rows.next()) {
                        var occurredAt=rows.getObject(3,OffsetDateTime.class);
                        assertThat(occurredAt).isNotNull();
                        observed.add(new FirstReportAudit(rows.getString(1),rows.getString(2),occurredAt));
                    }
                    return List.copyOf(observed);
                }
            }
        }
    }

    private static org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder reportPreflight(
            String path,String intent,String card,String version,String revision) {
        return get(path).header("X-Eduverse-Report-Review-Intent",intent).header("X-Eduverse-Report-Card",card)
            .header("X-Eduverse-Report-Version",version).header("X-Eduverse-Review-Revision",revision);
    }

    @Test
    void assignedReportIntentObservesWithdrawnPointersWithoutClaimingReleaseReadiness() {
        UUID context=UUID.fromString("00000000-0000-4000-8000-000000000001");
        var released=new AssignedReportReviewStatus(context,context,context,context,context,context,1,2,1L,1L);
        var withdrawn=new AssignedReportReviewStatus(context,context,context,context,context,context,1,3,1L,null);
        assertThat(ReportReviewIntent.RELEASE.observe(released))
            .isEqualTo(ReportReviewObservedState.DOES_NOT_MATCH_RECORDED_STATE);
        assertThat(ReportReviewIntent.RELEASE.observe(withdrawn)).isEqualTo(ReportReviewObservedState.MATCHES_RECORDED_STATE);
        assertThat(ReportReviewIntent.APPROVE.observe(withdrawn))
            .isEqualTo(ReportReviewObservedState.DOES_NOT_MATCH_RECORDED_STATE);
    }

    private static org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder draftPreviewRequest(
            String path,String card,String version,String revision) {
        return get(path).header("X-Eduverse-Report-Card",card).header("X-Eduverse-Report-Version",version)
            .header("X-Eduverse-Review-Revision",revision);
    }

    @Test
    void assignedReviewerDraftPreviewRejectsMalformedAndOversizeCapturedFields() throws Exception {
        var json=new com.fasterxml.jackson.databind.ObjectMapper();
        var normal=json.readTree("""
            {"templateLabel":"Synthetic only","sections":[{"kind":"ATTENDANCE_SUMMARY","heading":"Captured attendance"}],
             "exams":[],"attendance":[{"status":"PRESENT","recordedDays":1}]}
            """);
        assertThat(AssignedReportDraftPreviewService.project(normal).attendance())
            .containsExactly(new ReviewerAttendancePreview("PRESENT",1));
        var invalid=json.readTree("""
            {"templateLabel":"Synthetic only","sections":[{"kind":"ATTENDANCE_SUMMARY","heading":"Captured attendance"}],
             "exams":[],"attendance":[{"status":"PRESENT","recordedDays":"1"}]}
            """);
        org.assertj.core.api.Assertions.assertThatThrownBy(()->AssignedReportDraftPreviewService.project(invalid))
            .isInstanceOf(IllegalArgumentException.class);
        var oversized=((com.fasterxml.jackson.databind.node.ObjectNode)normal).deepCopy();
        oversized.put("templateLabel","x".repeat(121));
        org.assertj.core.api.Assertions.assertThatThrownBy(()->AssignedReportDraftPreviewService.project(oversized))
            .isInstanceOf(IllegalArgumentException.class);
    }


    private static void expectExactReportPdf(org.springframework.test.web.servlet.ResultActions result) throws Exception {
        String fonts=System.getenv("EDU_REPORT_PDF_FONT_DIR");
        if(fonts==null||fonts.isBlank()) {
            var unavailable=result.andExpect(status().isServiceUnavailable())
                .andExpect(header().doesNotExist("Content-Disposition"))
                .andExpect(header().doesNotExist("X-Eduverse-Report-Selection")).andReturn().getResponse();
            assertThat(unavailable.getContentType()).isNotEqualTo(MediaType.APPLICATION_PDF_VALUE);
            return;
        }
        var response=result.andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(header().string("X-Eduverse-Report-Selection","exact-v1"))
            .andExpect(header().string("Content-Disposition","attachment; filename=\"Eduverse-Report-Card.pdf\""))
            .andExpect(header().string("X-Content-Type-Options","nosniff"))
            .andExpect(content().contentType(MediaType.APPLICATION_PDF)).andReturn().getResponse();
        byte[] data=response.getContentAsByteArray();
        assertThat(data.length).isBetween(1_000,1_000_000);
        String container=new String(data,java.nio.charset.StandardCharsets.ISO_8859_1);
        assertThat(container.startsWith("%PDF-") && container.contains("/StructTreeRoot") && container.contains("/Type /Pages")
            && container.endsWith("%%EOF\n")).isTrue();
    }

    @Test
    void academicTermsAndSubjectCodesAreSchoolAndYearScoped() throws Exception {
        var admin=jwt().jwt(j->j.subject("academics-manager"));
        var nonAdmin=jwt().jwt(j->j.subject("writer"));
        String origin="/api/v1/schools/"+B+"/academic-years";
        String year=id(mvc.perform(post(origin).with(admin).contentType(MediaType.APPLICATION_JSON)
            .content("""
                {"label":"Synthetic curriculum","startsOn":"2026-06-01","endsOn":"2027-03-31"}
                """)).andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
        String terms=origin+"/"+year+"/terms", subjects=origin+"/"+year+"/subjects";
        String oldTerm="""
            {"label":"Term 1","startsOn":"2026-05-01","endsOn":"2026-09-30"}
            """;
        mvc.perform(post(terms).with(admin).contentType(MediaType.APPLICATION_JSON).content(oldTerm))
            .andExpect(status().isBadRequest());
        String term=oldTerm.replace("2026-05-01","2026-06-01");
        mvc.perform(post(terms).with(admin).contentType(MediaType.APPLICATION_JSON).content(term))
            .andExpect(status().isCreated()).andExpect(jsonPath("$.label").value("Term 1"));
        mvc.perform(post(terms).with(admin).contentType(MediaType.APPLICATION_JSON).content(term))
            .andExpect(status().isConflict());
        mvc.perform(get(terms).with(admin)).andExpect(status().isOk())
            .andExpect(jsonPath("$[0].startsOn").value("2026-06-01"));
        String subject="""
            {"code":"math-1","label":"Foundations in mathematics"}
            """;
        mvc.perform(post(subjects).with(admin).contentType(MediaType.APPLICATION_JSON).content(subject))
            .andExpect(status().isCreated()).andExpect(jsonPath("$.code").value("MATH-1"));
        mvc.perform(post(subjects).with(admin).contentType(MediaType.APPLICATION_JSON).content(subject.replace("math-1","MATH-1")))
            .andExpect(status().isConflict());
        mvc.perform(get(subjects).with(admin)).andExpect(status().isOk())
            .andExpect(jsonPath("$.length()").value(1));
        mvc.perform(get(subjects.replace(year,UUID.randomUUID().toString())).with(admin))
            .andExpect(status().isNotFound());
        mvc.perform(get(subjects.replace(B.toString(),A.toString())).with(nonAdmin))
            .andExpect(status().isForbidden());
        assertThat(app.queryForObject("select count(*) from academic_term",Long.class)).isZero();
        assertThat(app.queryForObject("select count(*) from academic_subject",Long.class)).isZero();
    }

    @Test
    void academicTermWindowsAreInclusiveConfiguredDatesWithinTheExactYear() throws Exception {
        var manager=jwt().jwt(j->j.subject("academics-manager"));
        var outsider=jwt().jwt(j->j.subject("writer"));
        String years="/api/v1/schools/{school}/academic-years", terms=years+"/{year}/terms";
        UUID year=UUID.fromString(id(mvc.perform(post(years,B).with(manager).contentType(MediaType.APPLICATION_JSON)
            .content("""
                {"label":"Synthetic Leap Window","startsOn":"2028-02-28","endsOn":"2028-03-02"}
                """)).andExpect(status().isCreated()).andReturn().getResponse().getContentAsString()));
        UUID foreignYear=UUID.randomUUID(), missingYear=UUID.randomUUID();
        try(var owner=DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),
                    System.getenv("EDU_MIGRATION_PASSWORD"));
            var seed=owner.prepareStatement("""
                insert into academic_year(school_id,id,label,starts_on,ends_on)
                values(?,?,'Synthetic Foreign Leap Window',date '2028-02-28',date '2028-03-02')
                """)) {
            seed.setObject(1,A);seed.setObject(2,foreignYear);seed.executeUpdate();
            try {
                String full=termPayload("Full configured window","2028-02-28","2028-03-02");
                String leap=termPayload("Leap day","2028-02-29","2028-02-29");
                String last=termPayload("Last day","2028-03-02","2028-03-02");
                mvc.perform(get(terms,B,year).with(manager)).andExpect(status().isOk())
                    .andExpect(jsonPath("$.length()").value(0));
                for(var body:java.util.List.of(full,leap,last)) {
                    mvc.perform(post(terms,B,year).with(manager).contentType(MediaType.APPLICATION_JSON).content(body))
                        .andExpect(status().isCreated());
                }
                for(var body:java.util.List.of(
                    termPayload("Early","2028-02-27","2028-02-28"),
                    termPayload("Late","2028-03-02","2028-03-03"),
                    termPayload("Reversed","2028-03-02","2028-02-29"),
                    termPayload("Invalid civil date","2028-02-30","2028-03-02"))) {
                    mvc.perform(post(terms,B,year).with(manager).contentType(MediaType.APPLICATION_JSON).content(body))
                        .andExpect(status().isBadRequest());
                }
                mvc.perform(post(terms,B,year).with(manager).contentType(MediaType.APPLICATION_JSON)
                    .content(termPayload("  Leap day  ","2028-02-28","2028-02-28"))).andExpect(status().isConflict());
                for(var missing:java.util.List.of(missingYear,foreignYear)) {
                    mvc.perform(get(terms,B,missing).with(manager)).andExpect(status().isNotFound());
                    mvc.perform(post(terms,B,missing).with(manager).contentType(MediaType.APPLICATION_JSON).content(full))
                        .andExpect(status().isNotFound());
                }
                mvc.perform(get(terms,A,foreignYear).with(manager)).andExpect(status().isForbidden());
                mvc.perform(post(terms,A,foreignYear).with(manager).contentType(MediaType.APPLICATION_JSON).content(full))
                    .andExpect(status().isForbidden());
                mvc.perform(get(terms,B,year).with(outsider)).andExpect(status().isForbidden());
                mvc.perform(post(terms,B,year).with(outsider).contentType(MediaType.APPLICATION_JSON).content(full))
                    .andExpect(status().isForbidden());
                mvc.perform(get(terms,B,year).with(manager)).andExpect(status().isOk())
                    .andExpect(jsonPath("$.length()").value(3))
                    .andExpect(jsonPath("$[0].label").value("Full configured window"))
                    .andExpect(jsonPath("$[0].startsOn").value("2028-02-28"))
                    .andExpect(jsonPath("$[0].endsOn").value("2028-03-02"))
                    .andExpect(jsonPath("$[1].label").value("Leap day"))
                    .andExpect(jsonPath("$[1].startsOn").value("2028-02-29"))
                    .andExpect(jsonPath("$[1].endsOn").value("2028-02-29"))
                    .andExpect(jsonPath("$[2].label").value("Last day"))
                    .andExpect(jsonPath("$[2].startsOn").value("2028-03-02"))
                    .andExpect(jsonPath("$[2].endsOn").value("2028-03-02"));
                try(var check=owner.prepareStatement("""
                    select count(*),count(t.id) from audit_event a
                    left join academic_term t on t.school_id=a.school_id and t.year_id=a.target_resource_id and t.id=a.resource_id
                    where a.school_id=? and a.target_resource_id=? and a.action='academic.term.created'
                    """)) {
                    check.setObject(1,B);check.setObject(2,year);
                    try(var rows=check.executeQuery()) {
                        rows.next();
                        assertThat(rows.getLong(1)).isEqualTo(3);
                        assertThat(rows.getLong(2)).isEqualTo(3);
                    }
                }
                try(var check=owner.prepareStatement("""
                    select (select count(*) from academic_term where school_id=? and year_id=?),
                           (select count(*) from audit_event where target_resource_id in (?,?) and action='academic.term.created')
                    """)) {
                    check.setObject(1,A);check.setObject(2,foreignYear);
                    check.setObject(3,foreignYear);check.setObject(4,missingYear);
                    try(var rows=check.executeQuery()) {
                        rows.next();
                        assertThat(rows.getLong(1)).isZero();
                        assertThat(rows.getLong(2)).isZero();
                    }
                }
            } finally {
                // Other tests may list School A's years. Remove only this explicitly seeded foreign row.
                try(var clear=owner.prepareStatement("delete from academic_year where school_id=? and id=?")) {
                    clear.setObject(1,A);clear.setObject(2,foreignYear);clear.executeUpdate();
                }
            }
        }
    }

    private static String termPayload(String label,String startsOn,String endsOn) {
        return """
            {"label":"%s","startsOn":"%s","endsOn":"%s"}
            """.formatted(label,startsOn,endsOn);
    }

    @Test
    void timetableRejectsClassTeacherAndRoomClashesButAcceptsAdjacentPeriods() throws Exception {
        var admin=jwt().jwt(j->j.subject("academics-manager"));
        var teacher=jwt().jwt(j->j.subject("timetable-teacher"));
        String school="/api/v1/schools/"+B, years=school+"/academic-years";
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
            System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
            var s=c.createStatement()) {
            s.execute("""
                insert into school_membership(school_id,subject) values ('%s','timetable-teacher');
                insert into role_permission values ('%s','%s','academics.class-staff.manage'),('%s','%s','attendance.read');
                """.formatted(B,B,MANAGER,B,MANAGER));
        }
        try {
            String year=id(mvc.perform(post(years).with(admin).contentType(MediaType.APPLICATION_JSON)
                .content("{\"label\":\"Timetable pilot\",\"startsOn\":\"2026-06-01\",\"endsOn\":\"2027-03-30\"}"))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
            String yearPath=years+"/"+year;
            String term=id(mvc.perform(post(yearPath+"/terms").with(admin).contentType(MediaType.APPLICATION_JSON)
                .content("{\"label\":\"Term test\",\"startsOn\":\"2026-06-04\",\"endsOn\":\"2026-10-14\"}"))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
            String subject=id(mvc.perform(post(yearPath+"/subjects").with(admin).contentType(MediaType.APPLICATION_JSON)
                .content("{\"code\":\"SCI-01\",\"label\":\"Science\"}"))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
            var classes=new java.util.ArrayList<String>();
            for(String section : new String[]{"A","B","C"}) {
                String cls=id(mvc.perform(post(yearPath+"/classes").with(admin).contentType(MediaType.APPLICATION_JSON)
                    .content("{\"label\":\"Grade Test\",\"section\":\""+section+"\"}"))
                    .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
                classes.add(yearPath+"/classes/"+cls);
                if(!section.equals("C")) mvc.perform(put(classes.getLast()+"/staff").with(admin).contentType(MediaType.APPLICATION_JSON)
                    .content("{\"subject\":\"timetable-teacher\",\"canMarkAttendance\":false}")).andExpect(status().isNoContent());
            }
            String suffix="/terms/"+term+"/timetable", first=classes.get(0)+suffix, second=classes.get(1)+suffix;
            String period="""
                {"subjectId":"%s","weekday":1,"startsAt":"09:00","endsAt":"09:50",
                 "room":"Lab 1","teacherSubject":"timetable-teacher"}
                """.formatted(subject);
            mvc.perform(post(first).with(admin).contentType(MediaType.APPLICATION_JSON).content(period))
                .andExpect(status().isCreated()).andExpect(jsonPath("$.subjectLabel").value("Science"));
            mvc.perform(post(first).with(admin).contentType(MediaType.APPLICATION_JSON)
                .content(period.replace("Lab 1","Lab 3").replace(",\"teacherSubject\":\"timetable-teacher\"","")))
                .andExpect(status().isConflict());
            mvc.perform(post(second).with(admin).contentType(MediaType.APPLICATION_JSON)
                .content(period.replace("Lab 1","Lab 3"))).andExpect(status().isConflict());
            mvc.perform(post(second).with(admin).contentType(MediaType.APPLICATION_JSON)
                .content(period.replace("Lab 1","lab 1").replace(",\"teacherSubject\":\"timetable-teacher\"","")))
                .andExpect(status().isConflict());
            mvc.perform(post(second).with(admin).contentType(MediaType.APPLICATION_JSON)
                .content(period.replace("09:50","10:30").replace("09:00","09:50"))).andExpect(status().isCreated());
            mvc.perform(get(classes.get(0)+"/timetable-terms").with(teacher))
                .andExpect(status().isOk()).andExpect(jsonPath("$[0].id").value(term));
            mvc.perform(get(classes.get(2)+"/timetable-terms").with(teacher)).andExpect(status().isForbidden());
            mvc.perform(get(first).with(teacher)).andExpect(status().isOk())
                .andExpect(jsonPath("$[0].startsAt").value("09:00"))
                .andExpect(jsonPath("$[0].teacherSubject").doesNotExist());
            mvc.perform(get(classes.get(2)+suffix).with(teacher)).andExpect(status().isForbidden());
            mvc.perform(post(first).with(teacher).contentType(MediaType.APPLICATION_JSON).content(period))
                .andExpect(status().isForbidden());
            assertThat(app.queryForObject("select count(*) from class_timetable_period",Long.class)).isZero();
        } finally {
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
                System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var s=c.createStatement()) {
                s.execute("delete from role_permission where school_id='"+B+"' and role_id='"+MANAGER
                    +"' and permission in ('academics.class-staff.manage','attendance.read')");
            }
        }
    }

    private void exerciseQuarantine(
            org.springframework.test.web.servlet.request.RequestPostProcessor staff,
            org.springframework.test.web.servlet.request.RequestPostProcessor outsider,String prefix,String caseId) throws Exception {
        var ingest=jwt().jwt(j->j.subject("synthetic-ingest").claim("realm_access",
            java.util.Map.of("roles",java.util.List.of("eduverse-document-ingest"))));
        var scanner=jwt().jwt(j->j.subject("synthetic-scanner").claim("realm_access",
            java.util.Map.of("roles",java.util.List.of("eduverse-document-scanner"))));
        String root=prefix+"/admission-cases/"+caseId;
        var mapper=new com.fasterxml.jackson.databind.ObjectMapper();
        var intent=mapper.readTree(mvc.perform(post(root+"/document-intents").with(staff).contentType(MediaType.APPLICATION_JSON)
            .content("{\"label\":\"Synthetic document\"}"))
            .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
        String doc=intent.get("id").asText(), key=intent.get("objectKey").asText(), digest="a".repeat(64);
        String callbacks="/api/v1/internal/schools/"+B+"/admission-documents/"+doc;
        String stored="""
            {"objectKey":"%s","objectVersion":"immutable-v1","sha256":"%s","sizeBytes":10}
            """.formatted(key,digest);
        String scan="""
            {"eventId":"%s","objectKey":"%s","objectVersion":"immutable-v1","sha256":"%s","verdict":"%s"}
            """;
        String good=scan.formatted("scan-1",key,digest,"CLEAN");
        mvc.perform(post(callbacks+"/scan-results").with(staff).contentType(MediaType.APPLICATION_JSON).content(good))
            .andExpect(status().isForbidden());
        mvc.perform(put(callbacks+"/object").with(scanner).contentType(MediaType.APPLICATION_JSON).content(stored))
            .andExpect(status().isForbidden());
        mvc.perform(post(callbacks+"/scan-results").with(scanner).contentType(MediaType.APPLICATION_JSON).content(good))
            .andExpect(status().isConflict());
        mvc.perform(post(callbacks+"/scan-results").with(scanner).contentType(MediaType.APPLICATION_JSON).content(good))
            .andExpect(status().isConflict());
        mvc.perform(get(root+"/documents").with(staff)).andExpect(status().isOk())
            .andExpect(jsonPath("$[0].state").value("PENDING"));
        mvc.perform(put(callbacks+"/object").with(ingest).contentType(MediaType.APPLICATION_JSON).content(stored))
            .andExpect(status().isNoContent());
        mvc.perform(get(root+"/documents").with(staff)).andExpect(status().isOk())
            .andExpect(jsonPath("$[0].state").value("SCANNING"));
        mvc.perform(post(callbacks+"/scan-results").with(scanner).contentType(MediaType.APPLICATION_JSON).content(good))
            .andExpect(status().isNoContent());
        mvc.perform(post(callbacks+"/scan-results").with(scanner).contentType(MediaType.APPLICATION_JSON).content(good))
            .andExpect(status().isNoContent());
        mvc.perform(get(root+"/documents").with(staff)).andExpect(status().isOk())
            .andExpect(jsonPath("$[0].state").value("CLEAN"))
            .andExpect(jsonPath("$[0].objectKey").doesNotExist()).andExpect(jsonPath("$[0].sha256").doesNotExist());
        mvc.perform(put(callbacks+"/object").with(ingest).contentType(MediaType.APPLICATION_JSON)
            .content(stored.replace("immutable-v1","other-version"))).andExpect(status().isConflict());
        mvc.perform(post(callbacks+"/scan-results").with(scanner).contentType(MediaType.APPLICATION_JSON)
            .content(good.replace("CLEAN","FAILED"))).andExpect(status().isConflict());
        mvc.perform(post(callbacks+"/scan-results").with(scanner).contentType(MediaType.APPLICATION_JSON)
            .content(scan.formatted("scan-other",key,"b".repeat(64),"CLEAN"))).andExpect(status().isConflict());
        mvc.perform(post(callbacks+"/scan-results").with(scanner).contentType(MediaType.APPLICATION_JSON)
            .content(scan.formatted("scan-2",key,digest,"UNSUPPORTED"))).andExpect(status().isNoContent());
        mvc.perform(post(callbacks+"/scan-results").with(scanner).contentType(MediaType.APPLICATION_JSON)
            .content(scan.formatted("scan-3",key,digest,"CLEAN"))).andExpect(status().isNoContent());
        mvc.perform(get(root+"/documents").with(staff)).andExpect(status().isOk())
            .andExpect(jsonPath("$[0].state").value("QUARANTINED"));
        mvc.perform(get(root.replace(B.toString(),A.toString())+"/documents").with(outsider))
            .andExpect(status().isForbidden());
        assertThat(app.queryForObject("select count(*) from admission_document",Long.class)).isZero();
        exerciseEncryptedAdmissionBytes(staff,outsider,scanner,root);
    }

    private void exerciseEncryptedAdmissionBytes(
            org.springframework.test.web.servlet.request.RequestPostProcessor staff,
            org.springframework.test.web.servlet.request.RequestPostProcessor outsider,
            org.springframework.test.web.servlet.request.RequestPostProcessor scanner,String root) throws Exception {
        var registration=mvc.perform(post(root+"/document-intents").with(staff).contentType(MediaType.APPLICATION_JSON)
            .content("{\"label\":\"Synthetic encrypted sample\"}"))
            .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString();
        String doc=id(registration), path=root+"/documents/"+doc+"/content";
        byte[] sample="%PDF-1.7\nPurely synthetic offline file fixture.\n".getBytes(java.nio.charset.StandardCharsets.US_ASCII);
        String internal="/api/v1/internal/schools/"+B;
        String queue=internal+"/admission-document-scan-queue", read=internal+"/admission-documents/"+doc+"/scan-source";
        mvc.perform(get(root+"/document-content-capability").with(outsider)).andExpect(status().isForbidden());
        mvc.perform(get(root+"/document-content-capability").with(staff)).andExpect(status().isOk()).andExpect(jsonPath("$.enabled").value(true));
        mvc.perform(get(path+"/availability").with(staff)).andExpect(status().isOk())
            .andExpect(jsonPath("$.canUpload").value(true)).andExpect(jsonPath("$.canDownload").value(false));
        mvc.perform(get(path).with(staff)).andExpect(status().isNotFound());
        mvc.perform(put(path).with(outsider).contentType(MediaType.APPLICATION_PDF).content(sample)).andExpect(status().isForbidden());
        mvc.perform(put(path).with(staff).contentType(MediaType.IMAGE_PNG).content(sample)).andExpect(status().isUnsupportedMediaType());
        mvc.perform(put(path).with(staff).contentType(MediaType.APPLICATION_PDF).content(sample)).andExpect(status().isCreated())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.state").value("SCANNING"))
            .andExpect(jsonPath("$.objectVersion").doesNotExist()).andExpect(jsonPath("$.sha256").doesNotExist());
        mvc.perform(put(path).with(staff).contentType(MediaType.APPLICATION_PDF).content(sample)).andExpect(status().isConflict());
        mvc.perform(get(path).with(staff)).andExpect(status().isNotFound());
        mvc.perform(get(queue).with(staff)).andExpect(status().isForbidden());
        var item=new com.fasterxml.jackson.databind.ObjectMapper().readTree(mvc.perform(get(queue).with(scanner)).andExpect(status().isOk())
            .andExpect(jsonPath("$[0].id").value(doc)).andExpect(jsonPath("$[0].sizeBytes").value(sample.length))
            .andReturn().getResponse().getContentAsString()).get(0);
        String version=item.get("objectVersion").asText(),digest=item.get("sha256").asText(),key=item.get("objectKey").asText();
        mvc.perform(get(read).with(outsider).param("version",version).param("sha256",digest)).andExpect(status().isForbidden());
        mvc.perform(get(read).with(scanner).param("version",version).param("sha256","a".repeat(64))).andExpect(status().isNotFound());
        mvc.perform(get(read).with(scanner).param("version",version).param("sha256",digest))
            .andExpect(status().isOk()).andExpect(content().bytes(sample));
        String verdict="""
            {"eventId":"%s","objectKey":"%s","objectVersion":"%s","sha256":"%s","verdict":"%s"}
            """;
        String notify=internal+"/admission-documents/"+doc+"/scan-results";
        mvc.perform(post(notify).with(scanner).contentType(MediaType.APPLICATION_JSON)
            .content(verdict.formatted("verdict-exact-clean",key,version,digest,"CLEAN"))).andExpect(status().isNoContent());
        mvc.perform(get(path).with(staff)).andExpect(status().isOk()).andExpect(content().bytes(sample))
            .andExpect(content().contentType(MediaType.APPLICATION_PDF)).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(header().string("Content-Disposition","attachment; filename=\"Eduverse-Admission-Document.pdf\""));
        mvc.perform(get(path.replace(B.toString(),A.toString())).with(outsider)).andExpect(status().isForbidden());
        mvc.perform(get(path+"/availability").with(staff)).andExpect(status().isOk())
            .andExpect(jsonPath("$.canUpload").value(false)).andExpect(jsonPath("$.canDownload").value(true));
        mvc.perform(get(queue).with(scanner)).andExpect(jsonPath("$.length()").value(0));
        assertThat(app.queryForObject("select count(*) from admission_document_blob",Long.class)).isZero();
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
            System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
            var s=c.createStatement()) {
            try(var result=s.executeQuery("select ciphertext from admission_document_blob where document_id='"+doc+"'")) {
                assertThat(result.next()).isTrue();
                byte[] ciphertext=result.getBytes(1);
                assertThat(ciphertext).hasSize(sample.length+16);
                assertThat(new String(ciphertext,java.nio.charset.StandardCharsets.ISO_8859_1)).doesNotContain("Purely synthetic offline file fixture");
            }
            s.execute("update admission_document_blob set ciphertext=set_byte(ciphertext,0,get_byte(ciphertext,0)#1) where document_id='"+doc+"'");
            mvc.perform(get(path).with(staff)).andExpect(status().isServiceUnavailable());
            s.execute("update admission_document_blob set ciphertext=set_byte(ciphertext,0,get_byte(ciphertext,0)#1) where document_id='"+doc+"'");
        }
        mvc.perform(post(notify).with(scanner).contentType(MediaType.APPLICATION_JSON)
            .content(verdict.formatted("negative-revocation",key,version,digest,"UNSUPPORTED"))).andExpect(status().isNoContent());
        mvc.perform(get(path).with(staff)).andExpect(status().isNotFound());
        mvc.perform(get(path+"/availability").with(staff)).andExpect(status().isOk())
            .andExpect(jsonPath("$.state").value("QUARANTINED")).andExpect(jsonPath("$.canDownload").value(false));
    }

    @Test
    void publicAdmissionFormKeysetKeepsLegacyAndExactPublicScope() throws Exception {
        String catalogue="/api/v1/public/schools/synthetic-keyset-public/admission-forms";
        UUID primary=UUID.randomUUID(),sibling=UUID.randomUUID(),hidden=UUID.randomUUID();
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),
            System.getenv("EDU_MIGRATION_PASSWORD"));var sql=c.createStatement()) {
            c.setAutoCommit(false);
            for(UUID school:List.of(primary,sibling,hidden)) {
                String slug=school.equals(primary)?"public":school.equals(sibling)?"sibling":"hidden";
                UUID pipeline=UUID.randomUUID();
                sql.execute("""
                    insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                    values ('%s','synthetic-keyset-%s','Synthetic school','#164E63','Asia/Kolkata','en-IN',%s);
                    select set_config('eduverse.school_id','%s',true);
                    insert into admission_pipeline(school_id,id,label) values ('%s','%s','Synthetic intake');
                    """.formatted(school,slug,!school.equals(hidden),school,school,pipeline));
                sql.execute("""
                    insert into public_admission_form(school_id,id,pipeline_id,form_key,title,guidance,questions,enabled)
                    select '%s',gen_random_uuid(),'%s', 'form-'||lpad(n::text,3,'0'),'Synthetic form','', '[]'::jsonb,n<>50
                    from generate_series(%s,%s) n
                    """.formatted(school,pipeline,school.equals(primary)?1:102,school.equals(primary)?103:102));
            }
            sql.execute("update school set active=false where id='"+hidden+"'");
            c.commit();
        }
        mvc.perform(get(catalogue)).andExpect(status().isOk()).andExpect(jsonPath("$").isArray())
            .andExpect(jsonPath("$.length()").value(100));
        mvc.perform(get(catalogue).param("pagination","keyset")).andExpect(status().isOk())
            .andExpect(jsonPath("$.items.length()").value(100)).andExpect(jsonPath("$.items[0].formKey").value("form-001"))
            .andExpect(jsonPath("$.items[49].formKey").value("form-051")).andExpect(jsonPath("$.nextAfter").value("form-101"));
        mvc.perform(get(catalogue).param("pagination","keyset").param("after","form-101")).andExpect(status().isOk())
            .andExpect(jsonPath("$.items.length()").value(2)).andExpect(jsonPath("$.items[0].formKey").value("form-102"))
            .andExpect(jsonPath("$.items[1].formKey").value("form-103")).andExpect(jsonPath("$.nextAfter").value(org.hamcrest.Matchers.nullValue()));
        mvc.perform(get(catalogue).param("pagination","keyset").param("after","form-103")).andExpect(status().isOk())
            .andExpect(jsonPath("$.items.length()").value(0)).andExpect(jsonPath("$.nextAfter").value(org.hamcrest.Matchers.nullValue()));
        mvc.perform(get(catalogue.replace("keyset-public","keyset-sibling")).param("pagination","keyset").param("after","form-101"))
            .andExpect(status().isOk()).andExpect(jsonPath("$.items.length()").value(1));
        mvc.perform(get(catalogue.replace("keyset-public","keyset-hidden")).param("pagination","keyset"))
            .andExpect(status().isNotFound());
        mvc.perform(get(catalogue).param("after","form-101")).andExpect(status().isBadRequest());
        mvc.perform(get(catalogue).param("pagination","keyset","keyset")).andExpect(status().isBadRequest());
        mvc.perform(get(catalogue).param("pagination","keyset").param("after","")).andExpect(status().isBadRequest());
        mvc.perform(get(catalogue).param("pagination","keyset").param("after","form-101","form-102")).andExpect(status().isBadRequest());
    }

    @Test
    void publicAdmissionsProjectionsArePublishedScopedAndApplicantOwned() throws Exception {
        var config=jwt().jwt(j->j.subject("writer"));
        var unverified=jwt().jwt(j->j.subject("applicant-qa").claim("email","applicant@example.test").claim("email_verified",false));
        var applicant=jwt().jwt(j->j.subject("applicant-qa").claim("email","applicant@example.test").claim("email_verified",true));
        var someone=jwt().jwt(j->j.subject("other-applicant").claim("email","other@example.test").claim("email_verified",true));
        String root="/api/v1/schools/"+A, manage=root+"/admission-forms";
        String catalog="/api/v1/public/schools/cedar-school/admission-forms", form=catalog+"/grade-five";
        String graph="""
            {"label":"Public intake pilot","stages":[
               {"key":"open","label":"New","entryPoint":true,"outcome":"OPEN"},
               {"key":"done","label":"Approved","entryPoint":false,"outcome":"ADMITTED"}],
             "transitions":[{"fromStage":"open","toStage":"done"}]}
            """;
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
            System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
            var sql=c.createStatement()) {
            sql.execute("""
                insert into role_permission values ('%s','%s','admissions.configure'),('%s','%s','admissions.read')
                """.formatted(A,ROLE,A,ROLE));
        }
        try {
            String pipeline=id(mvc.perform(post(root+"/admission-pipelines").with(config).contentType(MediaType.APPLICATION_JSON)
                .content(graph)).andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
            String def="""
                {"pipelineId":"%s","formKey":"grade-five","title":"Grade 5 admissions",
                 "guidance":"Select your preferred program.",
                 "questions":[{"key":"program","label":"Program","required":true,"options":["Day","Boarding"]}]}
                """.formatted(pipeline);
            String key=id(mvc.perform(post(manage).with(config).contentType(MediaType.APPLICATION_JSON)
                .content(def)).andExpect(status().isCreated()).andExpect(jsonPath("$.enabled").value(false))
                .andReturn().getResponse().getContentAsString());
            mvc.perform(get(form)).andExpect(status().isNotFound());
            mvc.perform(get(catalog)).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
            String publish=manage+"/"+key+"/publication";
            mvc.perform(put(publish).with(config).contentType(MediaType.APPLICATION_JSON)
                .content("{\"enabled\":true,\"expectedRevision\":0}")).andExpect(status().isOk())
                .andExpect(jsonPath("$.revision").value(1));
            mvc.perform(put(publish).with(config).contentType(MediaType.APPLICATION_JSON)
                .content("{\"enabled\":true,\"expectedRevision\":0}")).andExpect(status().isConflict());
            mvc.perform(get(catalog)).andExpect(status().isOk()).andExpect(jsonPath("$[0].formKey").value("grade-five"));
            mvc.perform(get(form)).andExpect(status().isOk()).andExpect(jsonPath("$.pipelineId").doesNotExist());
            mvc.perform(get(form.replace("cedar-school","willow-school"))).andExpect(status().isNotFound());
            String submission="{\"applicantName\":\"Synthetic Application\",\"answers\":{\"program\":\"Day\"}}";
            mvc.perform(post(form+"/applications").contentType(MediaType.APPLICATION_JSON).content(submission))
                .andExpect(status().isUnauthorized());
            mvc.perform(post(form+"/applications").with(unverified).contentType(MediaType.APPLICATION_JSON).content(submission))
                .andExpect(status().isForbidden());
            mvc.perform(post(form+"/applications").with(applicant).contentType(MediaType.APPLICATION_JSON)
                .content(submission.replace("Day","Unknown"))).andExpect(status().isBadRequest());
            var json=new com.fasterxml.jackson.databind.ObjectMapper().readTree(
                mvc.perform(post(form+"/applications").with(applicant).contentType(MediaType.APPLICATION_JSON)
                    .content(submission)).andExpect(status().isOk()).andExpect(jsonPath("$.outcome").value("OPEN"))
                    .andReturn().getResponse().getContentAsString());
            String reference=json.get("reference").asText();
            assertThat(reference).startsWith("APP-");
            mvc.perform(post(form+"/applications").with(applicant).contentType(MediaType.APPLICATION_JSON)
                .content(submission.replace("Synthetic Application","Second Attempt")))
                .andExpect(status().isOk()).andExpect(jsonPath("$.reference").value(reference));
            mvc.perform(get(form+"/my-application").with(someone)).andExpect(status().isNotFound());
            mvc.perform(get(root+"/admission-cases").with(applicant)).andExpect(status().isForbidden());
            String data=mvc.perform(get(root+"/admission-cases").with(config)).andExpect(status().isOk())
                .andExpect(jsonPath("$[0].applicantName").value("Synthetic Application"))
                .andExpect(jsonPath("$.length()").value(1)).andReturn().getResponse().getContentAsString();
            String caseId=new com.fasterxml.jackson.databind.ObjectMapper().readTree(data).get(0).get("id").asText();
            mvc.perform(get(root+"/admission-cases/"+caseId+"/form-answers").with(config))
                .andExpect(status().isOk()).andExpect(jsonPath("$[0].selected").value("Day"));
            mvc.perform(put(publish).with(config).contentType(MediaType.APPLICATION_JSON)
                .content("{\"enabled\":false,\"expectedRevision\":1}")).andExpect(status().isOk());
            mvc.perform(get(form)).andExpect(status().isNotFound());
            mvc.perform(get(form+"/my-application").with(applicant)).andExpect(status().isOk())
                .andExpect(jsonPath("$.reference").value(reference));
            assertThat(app.queryForObject("select count(*) from public_admission_submission",Long.class)).isZero();
        } finally {
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
                System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var sql=c.createStatement()) {
                sql.execute("delete from role_permission where school_id='"+A+"' and role_id='"+ROLE
                    +"' and permission in ('admissions.configure','admissions.read')");
            }
        }
    }

    @Test
    void feePlansUseIntegerAmountsAndRequireTenantFinancePermissions() throws Exception {
        var finance=jwt().jwt(j->j.subject("academics-manager"));
        var other=jwt().jwt(j->j.subject("writer"));
        String school="/api/v1/schools/"+B;
        String year=id(mvc.perform(post(school+"/academic-years").with(finance).contentType(MediaType.APPLICATION_JSON)
            .content("{\"label\":\"Fees QA\",\"startsOn\":\"2026-06-01\",\"endsOn\":\"2027-04-01\"}"))
            .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
        String plans=school+"/fee-plans";
        String body="""
            {"yearId":"%s","label":"Year tuition","currency":"INR","lines":[
                {"label":"Term tuition","amountMinor":300000,"dueOn":"2026-08-01"},
                {"label":"Lab materials","amountMinor":50000,"dueOn":"2026-09-15"}]}
            """.formatted(year);
        mvc.perform(post(plans).with(finance).contentType(MediaType.APPLICATION_JSON).content(body))
            .andExpect(status().isForbidden());
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
            System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
            var sql=c.createStatement()) { sql.execute("insert into role_permission values ('"+B+"','"+MANAGER+"','fees.manage')"); }
        try {
            mvc.perform(get(plans+"/currencies").with(finance)).andExpect(status().isOk())
                .andExpect(jsonPath("$[?(@.code == 'INR')].currencyMinorDigits").value(org.hamcrest.Matchers.contains(2)))
                .andExpect(jsonPath("$[?(@.code == 'XXX')]").isEmpty());
            mvc.perform(post(plans).with(finance).contentType(MediaType.APPLICATION_JSON)
                .content(body.replace("2026-08-01","2026-05-01"))).andExpect(status().isBadRequest());
            mvc.perform(post(plans).with(finance).contentType(MediaType.APPLICATION_JSON)
                .content(body.replace("INR","XXX"))).andExpect(status().isBadRequest());
            mvc.perform(post(plans).with(finance).contentType(MediaType.APPLICATION_JSON)
                .content(body.replace("300000","300000.5"))).andExpect(status().isBadRequest());
            String created=mvc.perform(post(plans).with(finance).contentType(MediaType.APPLICATION_JSON).content(body))
                .andExpect(status().isCreated()).andExpect(jsonPath("$.plan.published").value(false))
                .andExpect(jsonPath("$.totalMinor").value(350000)).andReturn().getResponse().getContentAsString();
            String id=new com.fasterxml.jackson.databind.ObjectMapper().readTree(created).get("plan").get("id").asText();
            String entry=plans+"/"+id;
            mvc.perform(get(entry).with(other)).andExpect(status().isForbidden());
            mvc.perform(put(entry+"/publication").with(finance).contentType(MediaType.APPLICATION_JSON)
                .content("{\"published\":true,\"expectedRevision\":0}"))
                .andExpect(status().isOk()).andExpect(jsonPath("$.plan.revision").value(1));
            mvc.perform(put(entry+"/publication").with(finance).contentType(MediaType.APPLICATION_JSON)
                .content("{\"published\":false,\"expectedRevision\":0}")).andExpect(status().isConflict());
            mvc.perform(get(entry).with(finance)).andExpect(status().isOk())
                .andExpect(jsonPath("$.plan.published").value(true)).andExpect(jsonPath("$.lines.length()").value(2));
            String student=id(mvc.perform(post(school+"/students").with(finance).contentType(MediaType.APPLICATION_JSON)
                .content("{\"studentNumber\":\"FEE-QA-1\",\"displayName\":\"Synthetic Billing Student\"}"))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
            String draft=entry+"/draft-invoices/"+student;
            String request="{\"expectedPlanRevision\":1}";
            mvc.perform(put(draft).with(finance).contentType(MediaType.APPLICATION_JSON).content(request))
                .andExpect(status().isForbidden());
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
                System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var sql=c.createStatement()) { sql.execute("insert into role_permission values ('"+B+"','"+MANAGER
                    +"','fees.read'), ('"+B+"','"+MANAGER+"','fees.issue')"); }
            mvc.perform(put(draft).with(finance).contentType(MediaType.APPLICATION_JSON).content(request))
                .andExpect(status().isUnprocessableEntity());
            String currentYear=school+"/academic-years/"+year;
            String classId=id(mvc.perform(post(currentYear+"/classes").with(finance).contentType(MediaType.APPLICATION_JSON)
                .content("{\"label\":\"Invoice QA\",\"section\":\"A\"}"))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
            mvc.perform(put(currentYear+"/students/"+student+"/placement").with(finance).contentType(MediaType.APPLICATION_JSON)
                .content("{\"classId\":\""+classId+"\"}")).andExpect(status().isOk());
            mvc.perform(put(draft).with(finance).contentType(MediaType.APPLICATION_JSON).content("{\"expectedPlanRevision\":0}"))
                .andExpect(status().isConflict());
            var response=mvc.perform(put(draft).with(finance).contentType(MediaType.APPLICATION_JSON).content(request))
                .andExpect(status().isOk()).andExpect(jsonPath("$.invoice.state").value("DRAFT"))
                .andExpect(jsonPath("$.invoice.currencyMinorDigits").value(2))
                .andExpect(jsonPath("$.totalMinor").value(350000)).andReturn().getResponse().getContentAsString();
            String invoice=new com.fasterxml.jackson.databind.ObjectMapper().readTree(response).get("invoice").get("id").asText();
            mvc.perform(put(draft).with(finance).contentType(MediaType.APPLICATION_JSON).content(request))
                .andExpect(status().isOk()).andExpect(jsonPath("$.invoice.id").value(invoice));
            mvc.perform(get(school+"/fee-invoices/"+invoice).with(other)).andExpect(status().isForbidden());
            mvc.perform(get(school+"/fee-invoices").with(finance)).andExpect(status().isOk())
                .andExpect(jsonPath("$.length()").value(1));
            var guardian=jwt().jwt(j->j.subject("fee-guardian"));
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
                System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var sql=c.createStatement()) {
                sql.execute("insert into school_membership(school_id,subject) values ('"+B+"','fee-guardian')");
                sql.execute("insert into guardian_relationship(school_id,student_id,subject) values ('"+B+"','"
                    +UUID.fromString(student)+"','fee-guardian')");
            }
            String family=school+"/my-fee-invoices";
            mvc.perform(get(family).with(guardian)).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
            mvc.perform(get(family+"/"+invoice).with(guardian)).andExpect(status().isNotFound());
            mvc.perform(get(school+"/fee-invoices/"+invoice+"/recorded-payments").with(finance)).andExpect(status().isNotFound());
            String issue=school+"/fee-invoices/"+invoice+"/issue";
            String revision="{\"expectedRevision\":0}";
            mvc.perform(put(issue).with(guardian).contentType(MediaType.APPLICATION_JSON).content(revision))
                .andExpect(status().isForbidden());
            mvc.perform(put(issue).with(finance).contentType(MediaType.APPLICATION_JSON).content(revision))
                .andExpect(status().isOk()).andExpect(jsonPath("$.invoice.state").value("ISSUED"))
                .andExpect(jsonPath("$.invoice.revision").value(1));
            mvc.perform(put(issue).with(finance).contentType(MediaType.APPLICATION_JSON).content(revision))
                .andExpect(status().isConflict());
            mvc.perform(get(family).with(guardian)).andExpect(status().isOk())
                .andExpect(jsonPath("$[0].studentName").value("Synthetic Billing Student"))
                .andExpect(jsonPath("$[0].totalMinor").value(350000))
                .andExpect(jsonPath("$[0].studentId").doesNotExist());
            mvc.perform(get(family+"/"+invoice).with(guardian)).andExpect(status().isOk())
                .andExpect(jsonPath("$.lines.length()").value(2));
            mvc.perform(get(family+"/"+invoice).with(finance)).andExpect(status().isNotFound());
            verifyRecordedFeeLedger(school,invoice,finance,guardian);
            mvc.perform(get(family.replace(B.toString(),A.toString())).with(guardian))
                .andExpect(status().isForbidden());
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
                System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var sql=c.createStatement()) {
                sql.execute("update guardian_relationship set revoked_at=now() where school_id='"+B+"' and subject='fee-guardian'");
            }
            mvc.perform(get(family+"/"+invoice).with(guardian)).andExpect(status().isNotFound());
            mvc.perform(get(family+"/"+invoice+"/recorded-payments").with(guardian)).andExpect(status().isNotFound());
            assertThat(app.queryForObject("select count(*) from fee_invoice",Long.class)).isZero();
            assertThat(app.queryForObject("select count(*) from fee_plan",Long.class)).isZero();
            assertThat(app.queryForObject("select count(*) from fee_plan_line",Long.class)).isZero();
        } finally {
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
                System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var sql=c.createStatement()) { sql.execute("delete from role_permission where school_id='"+B
                    +"' and role_id='"+MANAGER+"' and permission in ('fees.manage','fees.read','fees.issue')"); }
        }
    }

    private void verifyRecordedFeeLedger(String school,String invoice,
            org.springframework.test.web.servlet.request.RequestPostProcessor finance,
            org.springframework.test.web.servlet.request.RequestPostProcessor family) throws Exception {
        String ledger=school+"/fee-invoices/"+invoice+"/recorded-payments";
        String report=school+"/my-fee-invoices/"+invoice+"/recorded-payments";
        String zone=app.queryForObject("select timezone from school where id=?",String.class,B);
        String today=java.time.LocalDate.now(java.time.ZoneId.of(zone)).toString();
        String operation=UUID.randomUUID().toString();
        String record="""
            {"operationId":"%s","method":"BANK_TRANSFER","amountMinor":100000,"receivedOn":"%s"}
            """.formatted(operation,today);
        mvc.perform(get(ledger).with(family)).andExpect(status().isForbidden());
        mvc.perform(get(report).with(finance)).andExpect(status().isNotFound());
        mvc.perform(get(report).with(family)).andExpect(status().isOk()).andExpect(jsonPath("$.payments.length()").value(0));
        mvc.perform(get(ledger).with(finance)).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.balance.remainingMinor").value(350000)).andExpect(jsonPath("$.balance.currencyMinorDigits").value(2));
        mvc.perform(post(ledger).with(finance).contentType(MediaType.APPLICATION_JSON).content(record)).andExpect(status().isForbidden());
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
            System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
            var sql=c.createStatement()) {
            sql.execute("""
                insert into role_permission values ('%1$s','%2$s','fees.payments.record'),('%1$s','%2$s','fees.payments.reverse');
                """.formatted(B,MANAGER));
        }
        try {
            mvc.perform(post(ledger).with(finance).contentType(MediaType.APPLICATION_JSON)
                .content(record.replace(today,"2000-01-01"))).andExpect(status().isBadRequest());
            String payment=id(mvc.perform(post(ledger).with(finance).contentType(MediaType.APPLICATION_JSON).content(record))
                .andExpect(status().isCreated()).andExpect(jsonPath("$.method").value("BANK_TRANSFER"))
                .andExpect(jsonPath("$.amountMinor").value(100000)).andExpect(jsonPath("$.reversed").value(false))
                .andExpect(jsonPath("$.operationId").doesNotExist()).andReturn().getResponse().getContentAsString());
            mvc.perform(post(ledger).with(finance).contentType(MediaType.APPLICATION_JSON).content(record))
                .andExpect(status().isOk()).andExpect(jsonPath("$.id").value(payment));
            mvc.perform(post(ledger).with(finance).contentType(MediaType.APPLICATION_JSON)
                .content(record.replace("100000","100001"))).andExpect(status().isConflict());
            mvc.perform(post(ledger).with(finance).contentType(MediaType.APPLICATION_JSON)
                .content(record.replace("100000","250001").replace(operation,UUID.randomUUID().toString())))
                .andExpect(status().isConflict());
            mvc.perform(get(ledger).with(finance)).andExpect(status().isOk()).andExpect(jsonPath("$.payments.length()").value(1))
                .andExpect(jsonPath("$.balance.recordedMinor").value(100000))
                .andExpect(jsonPath("$.balance.remainingMinor").value(250000));
            mvc.perform(get(report).with(family)).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.payments[0].id").value(payment)).andExpect(jsonPath("$.payments[0].operationId").doesNotExist())
                .andExpect(jsonPath("$.balance.remainingMinor").value(250000));
            String cancel=ledger+"/"+payment+"/reverse", reason="{\"reason\":\"Synthetic duplicate cashbook record\"}";
            mvc.perform(put(cancel).with(family).contentType(MediaType.APPLICATION_JSON).content(reason)).andExpect(status().isForbidden());
            mvc.perform(put(cancel).with(finance).contentType(MediaType.APPLICATION_JSON).content(reason)).andExpect(status().isOk())
                .andExpect(jsonPath("$.reversed").value(true)).andExpect(jsonPath("$.reason").doesNotExist());
            mvc.perform(put(cancel).with(finance).contentType(MediaType.APPLICATION_JSON).content(reason)).andExpect(status().isOk());
            mvc.perform(put(cancel).with(finance).contentType(MediaType.APPLICATION_JSON)
                .content(reason.replace("duplicate","different"))).andExpect(status().isConflict());
            mvc.perform(get(ledger).with(finance)).andExpect(status().isOk()).andExpect(jsonPath("$.payments.length()").value(1))
                .andExpect(jsonPath("$.balance.recordedMinor").value(0)).andExpect(jsonPath("$.balance.remainingMinor").value(350000));
            assertThat(app.queryForObject("select count(*) from fee_recorded_payment",Long.class)).isZero();
        } finally {
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
                System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var sql=c.createStatement()) {
                sql.execute("delete from role_permission where school_id='"+B+"' and role_id='"+MANAGER
                    +"' and permission in ('fees.payments.record','fees.payments.reverse')");
            }
        }
    }

    @Test
    void promotionUsesNextSchoolYearAndPreservesPreviousEnrollment() throws Exception {
        var admin=jwt().jwt(j->j.subject("academics-manager"));
        var unassigned=jwt().jwt(j->j.subject("writer"));
        String school="/api/v1/schools/"+B, years=school+"/academic-years";
        String yearBody="{\"label\":\"Year %d\",\"startsOn\":\"%d-04-01\",\"endsOn\":\"%d-03-31\"}";
        var ordered=new java.util.ArrayList<String>();
        for(int year=2002;year<=2004;year++) ordered.add(id(mvc.perform(post(years).with(admin).contentType(MediaType.APPLICATION_JSON)
            .content(yearBody.formatted(year,year,year+1))).andExpect(status().isCreated()).andReturn().getResponse().getContentAsString()));
        String currentYear=years+"/"+ordered.getFirst(), nextYear=years+"/"+ordered.get(1);
        String classBody="{\"label\":\"Promotion QA\",\"section\":\"A\"}";
        String current=id(mvc.perform(post(currentYear+"/classes").with(admin).contentType(MediaType.APPLICATION_JSON)
            .content(classBody)).andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
        String next=id(mvc.perform(post(nextYear+"/classes").with(admin).contentType(MediaType.APPLICATION_JSON)
            .content(classBody)).andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
        String student=id(mvc.perform(post(school+"/students").with(admin).contentType(MediaType.APPLICATION_JSON)
            .content("{\"studentNumber\":\"ROLLOVER-01\",\"displayName\":\"Synthetic Learner\"}"))
            .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
        mvc.perform(put(currentYear+"/students/"+student+"/placement").with(admin).contentType(MediaType.APPLICATION_JSON)
            .content("{\"classId\":\""+current+"\"}")).andExpect(status().isOk());
        String path=currentYear+"/students/"+student+"/promotion";
        String body="{\"targetYearId\":\"%s\",\"targetClassId\":\"%s\"}";
        mvc.perform(put(path).with(admin).contentType(MediaType.APPLICATION_JSON).content(body.formatted(ordered.get(2),next)))
            .andExpect(status().isUnprocessableEntity());
        mvc.perform(put(path).with(unassigned).contentType(MediaType.APPLICATION_JSON).content(body.formatted(ordered.get(1),next)))
            .andExpect(status().isForbidden());
        String result=mvc.perform(put(path).with(admin).contentType(MediaType.APPLICATION_JSON).content(body.formatted(ordered.get(1),next)))
            .andExpect(status().isOk()).andExpect(jsonPath("$.targetClassId").value(next))
            .andReturn().getResponse().getContentAsString();
        mvc.perform(put(path).with(admin).contentType(MediaType.APPLICATION_JSON).content(body.formatted(ordered.get(1),next)))
            .andExpect(status().isOk()).andExpect(content().json(result));
        mvc.perform(put(path).with(admin).contentType(MediaType.APPLICATION_JSON)
            .content(body.formatted(ordered.get(1),UUID.randomUUID())))
            .andExpect(status().isConflict());
        mvc.perform(get(school+"/students/"+student+"/placements").with(admin)).andExpect(status().isOk())
            .andExpect(jsonPath("$.length()").value(2))
            .andExpect(jsonPath("$[0].classId").value(next)).andExpect(jsonPath("$[1].classId").value(current));
        mvc.perform(get(currentYear+"/classes/"+current+"/students").with(admin))
            .andExpect(status().isOk()).andExpect(jsonPath("$[0].studentNumber").value("ROLLOVER-01"));
        assertThat(app.queryForObject("select count(*) from student_promotion",Long.class)).isZero();
    }

    @Test
    void dynamicRoleCatalogAllowsHeldFinanceKeysWithoutDelegatingOwnership() throws Exception {
        var actor=jwt().jwt(j->j.subject("role-manager"));
        var nonManager=jwt().jwt(j->j.subject("reader"));
        String base="/api/v1/schools/"+C;
        String registry=base+"/role-capabilities";
        mvc.perform(get(registry).with(nonManager)).andExpect(status().isForbidden());
        mvc.perform(get(registry).with(actor)).andExpect(status().isOk())
            .andExpect(jsonPath("$[?(@.key == 'students.read')]").isNotEmpty())
            .andExpect(jsonPath("$[?(@.key == 'schools.roles.manage')]").isEmpty())
            .andExpect(jsonPath("$[?(@.key == 'fees.read')]").isEmpty());
        var capabilities=new String[]{"fees.read","fees.manage","admissions.read","academics.read","schools.modules.manage"};
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
            System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
            var sql=c.prepareStatement("insert into role_permission(school_id,role_id,permission) values (?,?,?)")) {
            for(String key : capabilities) {
                sql.setObject(1,C); sql.setObject(2,MANAGER); sql.setString(3,key); sql.addBatch();
            }
            sql.executeBatch();
        }
        try {
            mvc.perform(get(registry).with(actor)).andExpect(status().isOk())
                .andExpect(jsonPath("$[?(@.key == 'fees.read')].groupName").value(org.hamcrest.Matchers.contains("Fees")))
                .andExpect(jsonPath("$[?(@.key == 'fees.issue')]").isEmpty());
            String allowed="""
                {"label":"Configured operations team","permissions":["students.read","fees.read","fees.manage",
                 "admissions.read","academics.read","schools.modules.manage"]}
                """;
            mvc.perform(post(base+"/roles").with(actor).contentType(MediaType.APPLICATION_JSON).content(allowed))
                .andExpect(status().isCreated()).andExpect(jsonPath("$.permissions.length()").value(6));
            mvc.perform(post(base+"/roles").with(actor).contentType(MediaType.APPLICATION_JSON)
                .content(allowed.replace("fees.manage","fees.issue"))).andExpect(status().isForbidden());
            mvc.perform(post(base+"/roles").with(actor).contentType(MediaType.APPLICATION_JSON)
                .content(allowed.replace("fees.manage","schools.roles.manage"))).andExpect(status().isBadRequest());
        } finally {
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
                System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var sql=c.prepareStatement("delete from role_permission where school_id=? and role_id=? and permission=?")) {
                for(String key:capabilities) {
                    sql.setObject(1,C); sql.setObject(2,MANAGER); sql.setString(3,key); sql.addBatch();
                }
                sql.executeBatch();
            }
        }
    }

    @Test
    void teacherHomeworkIsClassScopedAndOnlyPublishedItemsReachLinkedFamilies() throws Exception {
        var admin=jwt().jwt(j->j.subject("academics-manager"));
        var tutor=jwt().jwt(j->j.subject("homework-tutor"));
        var parent=jwt().jwt(j->j.subject("homework-family"));
        var learner=jwt().jwt(j->j.subject("homework-learner"));
        String school="/api/v1/schools/"+B;
        UUID role=UUID.randomUUID();
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
            System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
            var sql=c.createStatement()) {
            sql.execute("""
                insert into school_membership(school_id,subject) values ('%s','homework-tutor'),('%s','homework-family'),('%s','homework-learner');
                insert into school_role(school_id,id,label) values ('%s','%s','Homework tutor');
                insert into membership_role values ('%s','homework-tutor','%s');
                insert into role_permission values ('%s','%s','academics.assignments.manage'),('%s','%s','academics.submissions.read'),('%s','%s','academics.submissions.grade'),
                    ('%s','%s','academics.class-staff.manage'),('%s','%s','attendance.read');
                """.formatted(B,B,B,B,role,B,role,B,role,B,role,B,role,B,MANAGER,B,MANAGER));
        }
        try {
            String years=school+"/academic-years";
            String year=id(mvc.perform(post(years).with(admin).contentType(MediaType.APPLICATION_JSON)
                .content("{\"label\":\"Homework QA\",\"startsOn\":\"2098-01-01\",\"endsOn\":\"2098-12-31\"}"))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
            String root=years+"/"+year;
            String term=id(mvc.perform(post(root+"/terms").with(admin).contentType(MediaType.APPLICATION_JSON)
                .content("{\"label\":\"Homework term\",\"startsOn\":\"2098-01-01\",\"endsOn\":\"2098-08-31\"}"))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
            String subject=id(mvc.perform(post(root+"/subjects").with(admin).contentType(MediaType.APPLICATION_JSON)
                .content("{\"code\":\"HW-1\",\"label\":\"Science\"}"))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
            String firstClass=id(mvc.perform(post(root+"/classes").with(admin).contentType(MediaType.APPLICATION_JSON)
                .content("{\"label\":\"Homework QA\",\"section\":\"A\"}"))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
            String otherClass=id(mvc.perform(post(root+"/classes").with(admin).contentType(MediaType.APPLICATION_JSON)
                .content("{\"label\":\"Homework QA\",\"section\":\"B\"}"))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
            String scope=root+"/classes/"+firstClass;
            mvc.perform(put(scope+"/staff").with(admin).contentType(MediaType.APPLICATION_JSON)
                .content("{\"subject\":\"homework-tutor\",\"canMarkAttendance\":false}"))
                .andExpect(status().isNoContent());
            String student=id(mvc.perform(post(school+"/students").with(admin).contentType(MediaType.APPLICATION_JSON)
                .content("{\"studentNumber\":\"HOMEWORK-01\",\"displayName\":\"Synthetic Homework Student\"}"))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
            mvc.perform(put(root+"/students/"+student+"/placement").with(admin).contentType(MediaType.APPLICATION_JSON)
                .content("{\"classId\":\""+firstClass+"\"}")).andExpect(status().isOk());
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
                System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var sql=c.prepareStatement("insert into guardian_relationship(school_id,student_id,subject) values (?,?,?)")) {
                sql.setObject(1,B); sql.setObject(2,UUID.fromString(student)); sql.setString(3,"homework-family"); sql.executeUpdate();
                try(var link=c.prepareStatement("insert into student_account(school_id,student_id,subject) values (?,?,?)")) {
                    link.setObject(1,B); link.setObject(2,UUID.fromString(student)); link.setString(3,"homework-learner");
                    link.executeUpdate();
                }
            }
            String item="""
                {"termId":"%s","subjectId":"%s","title":"Read and reflect",
                 "instructions":"Review the synthetic exercise.","dueOn":"2098-02-02"}
                """.formatted(term,subject);
            String homework=scope+"/homework", family=school+"/my-homework";
            mvc.perform(get(scope+"/homework-options").with(tutor)).andExpect(status().isOk())
                .andExpect(jsonPath("$.canManage").value(true))
                .andExpect(jsonPath("$.terms[0].id").value(term))
                .andExpect(jsonPath("$.subjects[0].id").value(subject));
            mvc.perform(post(homework.replace(firstClass,otherClass)).with(tutor).contentType(MediaType.APPLICATION_JSON)
                .content(item)).andExpect(status().isForbidden());
            mvc.perform(post(homework).with(tutor).contentType(MediaType.APPLICATION_JSON)
                .content(item.replace("2098-02-02","2098-12-31"))).andExpect(status().isBadRequest());
            String id=id(mvc.perform(post(homework).with(tutor).contentType(MediaType.APPLICATION_JSON).content(item))
                .andExpect(status().isCreated()).andExpect(jsonPath("$.published").value(false))
                .andReturn().getResponse().getContentAsString());
            org.springframework.test.web.servlet.ResultMatcher wholePrivateJson=result -> {
                content().contentTypeCompatibleWith(MediaType.APPLICATION_JSON).match(result);
                header().string("Cache-Control",org.hamcrest.Matchers.containsString("no-store")).match(result);
                header().doesNotExist("Content-Range").match(result);
            };
            mvc.perform(get(homework).with(tutor)).andExpect(status().isOk()).andExpect(wholePrivateJson)
                .andExpect(jsonPath("$.length()").value(1));
            mvc.perform(get(family).with(parent)).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
            String publish=homework+"/"+id+"/publication";
            String body="{\"published\":true,\"expectedRevision\":0}";
            mvc.perform(put(publish).with(tutor).contentType(MediaType.APPLICATION_JSON).content(body))
                .andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1));
            mvc.perform(put(publish).with(tutor).contentType(MediaType.APPLICATION_JSON).content(body))
                .andExpect(status().isConflict());
            mvc.perform(get(family).with(parent)).andExpect(status().isOk())
                .andExpect(jsonPath("$[0].title").value("Read and reflect"))
                .andExpect(jsonPath("$[0].studentId").doesNotExist());
            mvc.perform(get(family.replace(B.toString(),A.toString())).with(parent)).andExpect(status().isForbidden());
            String own=school+"/my-student-homework", submit=own+"/"+id+"/submission";
            mvc.perform(get(own).with(learner)).andExpect(status().isOk())
                .andExpect(jsonPath("$[0].id").value(id)).andExpect(jsonPath("$[0].submissionRevision").isEmpty());
            String response="{\"answer\":\"Synthetic written response\",\"expectedRevision\":0}";
            mvc.perform(put(submit).with(parent).contentType(MediaType.APPLICATION_JSON).content(response))
                .andExpect(status().isForbidden());
            mvc.perform(put(submit).with(learner).contentType(MediaType.APPLICATION_JSON).content(response))
                .andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1));
            mvc.perform(put(submit).with(learner).contentType(MediaType.APPLICATION_JSON).content(response))
                .andExpect(status().isConflict());
            mvc.perform(get(submit).with(learner)).andExpect(status().isOk())
                .andExpect(jsonPath("$.answer").value("Synthetic written response"));
            var mapper=new com.fasterxml.jackson.databind.ObjectMapper();
            var submitted=mapper.readTree(mvc.perform(get(homework+"/"+id+"/submissions").with(tutor))
                .andExpect(status().isOk()).andExpect(wholePrivateJson)
                .andExpect(jsonPath("$[0].studentName").value("Synthetic Homework Student"))
                .andExpect(jsonPath("$[0].revision").value(1))
                .andReturn().getResponse().getContentAsString()).get(0);
            var submittedAt=java.time.OffsetDateTime.parse(submitted.path("submittedAt").asText());
            mvc.perform(get(homework.replace(firstClass,otherClass)+"/"+id+"/submissions").with(tutor)).andExpect(status().isForbidden());
            String feedback=homework+"/"+id+"/submissions/"+student+"/feedback";
            String draft=own+"/"+id+"/feedback";
            String grade="{\"submissionRevision\":1,\"expectedRevision\":0,\"score\":8,\"maxScore\":10,\"comment\":\"Good synthetic work\"}";
            mvc.perform(put(feedback).with(tutor).contentType(MediaType.APPLICATION_JSON)
                .content(grade.replace("\"score\":8","\"score\":12"))).andExpect(status().isBadRequest());
            var initialFeedback=mapper.readTree(mvc.perform(put(feedback).with(tutor)
                .contentType(MediaType.APPLICATION_JSON).content(grade))
                .andExpect(status().isOk()).andExpect(wholePrivateJson).andExpect(jsonPath("$.published").value(false))
                .andExpect(jsonPath("$.submissionRevision").value(1)).andExpect(jsonPath("$.revision").value(1))
                .andReturn().getResponse().getContentAsString());
            var initialGradedAt=java.time.OffsetDateTime.parse(initialFeedback.path("gradedAt").asText());
            assertThat(initialGradedAt.isBefore(submittedAt)).isFalse();
            String edit=grade.replace("\"expectedRevision\":0","\"expectedRevision\":1")
                .replace("\"score\":8","\"score\":9").replace("Good synthetic work","More precise synthetic feedback");
            mvc.perform(put(feedback.replace(firstClass,otherClass)).with(tutor).contentType(MediaType.APPLICATION_JSON)
                .content(edit)).andExpect(status().isForbidden());
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
                System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var sql=c.createStatement()) {
                assertThat(sql.executeUpdate("delete from role_permission where school_id='"+B+"' and role_id='"+role+
                    "' and permission='academics.submissions.grade'")).isEqualTo(1);
                try {
                    // Retain the exact assignment and separate read grant.
                    mvc.perform(get(feedback).with(tutor)).andExpect(status().isOk())
                        .andExpect(jsonPath("$.revision").value(1)).andExpect(jsonPath("$.published").value(false));
                    mvc.perform(put(feedback).with(tutor).contentType(MediaType.APPLICATION_JSON).content(edit))
                        .andExpect(status().isForbidden());
                    mvc.perform(put(feedback+"/publication").with(tutor).contentType(MediaType.APPLICATION_JSON)
                        .content("{\"published\":true,\"expectedRevision\":1}")).andExpect(status().isForbidden());
                } finally {
                    sql.execute("insert into role_permission values ('"+B+"','"+role+"','academics.submissions.grade')");
                }
            }
            var savedFeedback=mapper.readTree(mvc.perform(put(feedback).with(tutor)
                .contentType(MediaType.APPLICATION_JSON).content(edit))
                .andExpect(status().isOk()).andExpect(wholePrivateJson).andExpect(jsonPath("$.revision").value(2))
                .andExpect(jsonPath("$.published").value(false)).andExpect(jsonPath("$.score").value(9))
                .andExpect(jsonPath("$.comment").value("More precise synthetic feedback"))
                .andReturn().getResponse().getContentAsString());
            String savedGradedAt=savedFeedback.path("gradedAt").asText();
            assertThat(java.time.OffsetDateTime.parse(savedGradedAt).isBefore(initialGradedAt)).isFalse();
            mvc.perform(get(feedback).with(tutor)).andExpect(status().isOk()).andExpect(wholePrivateJson)
                .andExpect(jsonPath("$.submissionRevision").value(1)).andExpect(jsonPath("$.revision").value(2))
                .andExpect(jsonPath("$.gradedAt").value(savedGradedAt));
            mvc.perform(put(feedback).with(tutor).contentType(MediaType.APPLICATION_JSON).content(edit))
                .andExpect(status().isConflict());
            mvc.perform(get(draft).with(learner)).andExpect(status().isNotFound());
            String release="{\"published\":true,\"expectedRevision\":2}";
            mvc.perform(put(feedback+"/publication").with(tutor).contentType(MediaType.APPLICATION_JSON).content(release))
                .andExpect(status().isOk()).andExpect(wholePrivateJson).andExpect(jsonPath("$.revision").value(3))
                .andExpect(jsonPath("$.published").value(true)).andExpect(jsonPath("$.submissionRevision").value(1))
                .andExpect(jsonPath("$.gradedAt").value(savedGradedAt));
            mvc.perform(put(feedback+"/publication").with(tutor).contentType(MediaType.APPLICATION_JSON).content(release))
                .andExpect(status().isConflict());
            mvc.perform(get(draft).with(learner)).andExpect(status().isOk()).andExpect(jsonPath("$.score").value(9))
                .andExpect(jsonPath("$.comment").value("More precise synthetic feedback"));
            mvc.perform(get(draft).with(parent)).andExpect(status().isNotFound());
            mvc.perform(put(submit).with(learner).contentType(MediaType.APPLICATION_JSON)
                .content(response.replace("expectedRevision\":0","expectedRevision\":1")))
                .andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(2));
            mvc.perform(get(draft).with(learner)).andExpect(status().isNotFound());
            mvc.perform(put(feedback+"/publication").with(tutor).contentType(MediaType.APPLICATION_JSON)
                .content(release.replace("expectedRevision\":2","expectedRevision\":3")))
                .andExpect(status().isConflict());
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
                System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var check=c.prepareStatement("""
                    select count(*) filter (where action='academic.homework.feedback-saved'),
                           count(*) filter (where action='academic.homework.feedback-published')
                    from audit_event where school_id=? and actor_subject='homework-tutor'
                        and resource_id=? and target_resource_id=?
                    """)) {
                check.setObject(1,B);check.setObject(2,UUID.fromString(id));check.setObject(3,UUID.fromString(student));
                try(var counts=check.executeQuery()) {
                    assertThat(counts.next()).isTrue();
                    assertThat(counts.getLong(1)).isEqualTo(2); // initial create and one existing draft edit
                    assertThat(counts.getLong(2)).isEqualTo(1); // replay and resubmission did not publish again
                }
            }
            mvc.perform(get(family).with(parent)).andExpect(status().isOk())
                .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].id").value(id));
            mvc.perform(get(family).param("after",id).with(parent)).andExpect(status().isOk())
                .andExpect(jsonPath("$.length()").value(0));
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
                System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var membership=c.prepareStatement("update school_membership set active=? where school_id=? and subject=?")) {
                membership.setObject(2,B);
                membership.setString(3,"homework-family");
                membership.setBoolean(1,false);
                assertThat(membership.executeUpdate()).isEqualTo(1);
                try {
                    mvc.perform(get(family).with(parent)).andExpect(status().isForbidden());
                    mvc.perform(get(family).param("after",id).with(parent)).andExpect(status().isForbidden());
                } finally {
                    membership.setBoolean(1,true);
                    assertThat(membership.executeUpdate()).isEqualTo(1);
                }
            }
            mvc.perform(put(publish).with(tutor).contentType(MediaType.APPLICATION_JSON)
                .content("{\"published\":false,\"expectedRevision\":1}")).andExpect(status().isOk())
                .andExpect(jsonPath("$.revision").value(2));
            mvc.perform(get(family).with(parent)).andExpect(status().isOk())
                .andExpect(jsonPath("$.length()").value(0));
            assertThat(app.queryForObject("select count(*) from homework_feedback",Long.class)).isZero();
            assertThat(app.queryForObject("select count(*) from homework_submission",Long.class)).isZero();
            assertThat(app.queryForObject("select count(*) from class_homework",Long.class)).isZero();
        } finally {
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
                System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var sql=c.createStatement()) {
                sql.execute("delete from role_permission where school_id='"+B+"' and role_id='"+MANAGER
                    +"' and permission in ('academics.class-staff.manage','attendance.read')");
            }
        }
    }

    @Test
    void verifiedStudentAccountOnlyLinksItsSelectedRecordAndRevocationClosesAccess() throws Exception {
        var manager=jwt().jwt(j->j.subject("academics-manager"));
        var student=jwt().jwt(j->j.subject("verified-learner").claim("email","learner@example.test").claim("email_verified",true));
        var wrong=jwt().jwt(j->j.subject("different-learner").claim("email","other@example.test").claim("email_verified",true));
        String school="/api/v1/schools/"+B;
        var mapper=new com.fasterxml.jackson.databind.ObjectMapper();
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
            System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
            var sql=c.createStatement()) {
            sql.execute("insert into role_permission values ('"+B+"','"+MANAGER+"','students.accounts.manage')");
        }
        try {
            String first=id(mvc.perform(post(school+"/students").with(manager).contentType(MediaType.APPLICATION_JSON)
                .content("{\"studentNumber\":\"SELF-01\",\"displayName\":\"Synthetic Learner Account\"}"))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
            String second=id(mvc.perform(post(school+"/students").with(manager).contentType(MediaType.APPLICATION_JSON)
                .content("{\"studentNumber\":\"SELF-02\",\"displayName\":\"Other Synthetic Learner\"}"))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
            String issue=school+"/students/"+first+"/account-invites";
            String mail="{\"email\":\"learner@example.test\"}";
            String receipt=mvc.perform(post(issue).with(manager).contentType(MediaType.APPLICATION_JSON).content(mail))
                .andExpect(status().isCreated()).andExpect(header().string("Cache-Control","no-store"))
                .andReturn().getResponse().getContentAsString();
            String token=mapper.readTree(receipt).get("token").asText();
            String request="{\"token\":\"%s\"}";
            String redeem=school+"/member-invites/redeem";
            mvc.perform(post(redeem).with(wrong).contentType(MediaType.APPLICATION_JSON).content(request.formatted(token)))
                .andExpect(status().isNotFound());
            mvc.perform(post(redeem).with(student).contentType(MediaType.APPLICATION_JSON).content(request.formatted(token)))
                .andExpect(status().isNoContent());
            mvc.perform(get(school+"/my-student").with(student)).andExpect(status().isOk())
                .andExpect(jsonPath("$.displayName").value("Synthetic Learner Account"))
                .andExpect(jsonPath("$.studentId").doesNotExist());
            mvc.perform(get(school+"/students/"+second).with(student)).andExpect(status().isForbidden());
            String otherToken=mapper.readTree(mvc.perform(post(issue.replace(first,second)).with(manager)
                .contentType(MediaType.APPLICATION_JSON).content(mail))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString()).get("token").asText();
            mvc.perform(post(redeem).with(student).contentType(MediaType.APPLICATION_JSON).content(request.formatted(otherToken)))
                .andExpect(status().isConflict());
            String status=school+"/students/"+first+"/account";
            mvc.perform(get(status).with(manager)).andExpect(status().isOk()).andExpect(jsonPath("$.active").value(true));
            mvc.perform(delete(status).with(manager)).andExpect(status().isNoContent());
            mvc.perform(get(status).with(manager)).andExpect(status().isOk()).andExpect(jsonPath("$.active").value(false));
            mvc.perform(get(school+"/my-student").with(student)).andExpect(status().isNotFound());
            assertThat(app.queryForObject("select count(*) from student_account",Long.class)).isZero();
        } finally {
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
                System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var sql=c.createStatement()) {
                sql.execute("delete from role_permission where school_id='"+B+"' and role_id='"+MANAGER
                    +"' and permission='students.accounts.manage'");
            }
        }
    }

    @Test
    void examSessionsAreConflictCheckedAndVisibleOnlyToEligibleFamilies() throws Exception {
        var admin=jwt().jwt(j->j.subject("academics-manager"));
        var family=jwt().jwt(j->j.subject("exam-family"));
        var entry=jwt().jwt(j->j.subject("exam-entry"));
        String school="/api/v1/schools/"+B;
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
            System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
            var sql=c.createStatement()) {
            sql.execute("""
                insert into school_membership(school_id,subject) values ('%1$s','exam-family'),('%1$s','exam-entry'),('%1$s','exam-student');
                insert into school_role(school_id,id,label) values ('%1$s','c8641045-84e4-4e3e-84ce-ba45bfff5341','Synthetic exam entry');
                insert into membership_role(school_id,subject,role_id) values ('%1$s','exam-entry','c8641045-84e4-4e3e-84ce-ba45bfff5341');
                insert into role_permission values ('%1$s','c8641045-84e4-4e3e-84ce-ba45bfff5341','exams.marks.enter');
                insert into role_permission values ('%1$s','%2$s','exams.read'),('%1$s','%2$s','exams.manage'),('%1$s','%2$s','schools.modules.manage'),
                    ('%1$s','%2$s','exams.marks.approve'),('%1$s','%2$s','exams.marks.publish'),
                    ('%1$s','%2$s','reports.cards.template'),('%1$s','%2$s','reports.cards.draft'),
                    ('%1$s','%2$s','reports.cards.approve'),('%1$s','%2$s','reports.cards.publish'),
                    ('%1$s','%2$s','calendar.manage');
                """.formatted(B,MANAGER));
        }
        try {
            String years=school+"/academic-years";
            String year=id(mvc.perform(post(years).with(admin).contentType(MediaType.APPLICATION_JSON)
                .content("{\"label\":\"Exams QA\",\"startsOn\":\"2030-01-01\",\"endsOn\":\"2030-12-31\"}"))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
            String root=years+"/"+year;
            String term=id(mvc.perform(post(root+"/terms").with(admin).contentType(MediaType.APPLICATION_JSON)
                .content("{\"label\":\"Term exams\",\"startsOn\":\"2030-01-01\",\"endsOn\":\"2030-06-30\"}"))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
            String subject=id(mvc.perform(post(root+"/subjects").with(admin).contentType(MediaType.APPLICATION_JSON)
                .content("{\"code\":\"EXAM01\",\"label\":\"Mathematics\"}"))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
            String cls=id(mvc.perform(post(root+"/classes").with(admin).contentType(MediaType.APPLICATION_JSON)
                .content("{\"label\":\"Grade six\",\"section\":\"A\"}"))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
            String otherClass=id(mvc.perform(post(root+"/classes").with(admin).contentType(MediaType.APPLICATION_JSON)
                .content("{\"label\":\"Grade six\",\"section\":\"B\"}"))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
            String student=id(mvc.perform(post(school+"/students").with(admin).contentType(MediaType.APPLICATION_JSON)
                .content("{\"studentNumber\":\"EXAMS-QA-01\",\"displayName\":\"Synthetic Exam Learner\"}"))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
            mvc.perform(put(root+"/students/"+student+"/placement").with(admin).contentType(MediaType.APPLICATION_JSON)
                .content("{\"classId\":\""+cls+"\"}")).andExpect(status().isOk());
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
                System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var sql=c.prepareStatement("insert into guardian_relationship(school_id,student_id,subject) values(?,?,?)")) {
                sql.setObject(1,B); sql.setObject(2,UUID.fromString(student)); sql.setString(3,"exam-family"); sql.executeUpdate();
            }
            String schedule=school+"/exam-sessions", mine=school+"/my-exams";
            String session="""
                {"yearId":"%s","termId":"%s","classId":"%s","subjectId":"%s",
                 "title":"Synthetic midterm","examOn":"2030-04-15","startsAt":"09:00","endsAt":"10:30","room":"Hall A"}
                """.formatted(year,term,cls,subject);
            mvc.perform(post(schedule).with(admin).contentType(MediaType.APPLICATION_JSON)
                .content(session.replace("2030-04-15","2030-10-01"))).andExpect(status().isBadRequest());
            String exam=id(mvc.perform(post(schedule).with(admin).contentType(MediaType.APPLICATION_JSON)
                .content(session)).andExpect(status().isCreated()).andExpect(jsonPath("$.state").value("DRAFT"))
                .andReturn().getResponse().getContentAsString());
            mvc.perform(get(mine).with(family)).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
            mvc.perform(post(schedule).with(admin).contentType(MediaType.APPLICATION_JSON)
                .content(session.replace(cls,otherClass).replace("Hall A","hall a"))).andExpect(status().isConflict());
            String second=id(mvc.perform(post(schedule).with(admin).contentType(MediaType.APPLICATION_JSON)
                .content(session.replace(cls,otherClass).replace("Hall A","Hall B")))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
            String publication="{\"state\":\"PUBLISHED\",\"expectedRevision\":0}";
            String calendar=school+"/calendar-events", visible=school+"/my-calendar?from=2030-04-01&to=2030-04-30";
            String closure="""
                {"yearId":"%s","classId":"%s","title":"Synthetic school closure","kind":"CLOSURE","startsOn":"2030-04-15","endsOn":"2030-04-15"}
                """.formatted(year,cls);
            mvc.perform(get(visible).with(family)).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
            mvc.perform(post(calendar).with(admin).contentType(MediaType.APPLICATION_JSON)
                .content(closure.replace("2030-04-15","2031-01-01"))).andExpect(status().isBadRequest());
            String holiday=id(mvc.perform(post(calendar).with(admin).contentType(MediaType.APPLICATION_JSON).content(closure))
                .andExpect(status().isCreated()).andExpect(jsonPath("$.state").value("DRAFT")).andReturn().getResponse().getContentAsString());
            mvc.perform(get(visible).with(family)).andExpect(jsonPath("$.length()").value(0));
            mvc.perform(put(calendar+"/"+holiday+"/state").with(admin).contentType(MediaType.APPLICATION_JSON)
                .content(publication)).andExpect(status().isOk());
            mvc.perform(get(visible).with(family)).andExpect(status().isOk())
                .andExpect(jsonPath("$[0].kind").value("CLOSURE")).andExpect(jsonPath("$[0].classLabel").value("Grade six"))
                .andExpect(jsonPath("$[0].classId").doesNotExist()).andExpect(jsonPath("$[0].studentId").doesNotExist());
            mvc.perform(get(visible).with(entry)).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
            mvc.perform(get(calendar+"?from=2030-04-01&to=2030-04-30").with(family)).andExpect(status().isForbidden());
            mvc.perform(put(schedule+"/"+exam+"/state").with(admin).contentType(MediaType.APPLICATION_JSON)
                .content(publication)).andExpect(status().isLocked());
            mvc.perform(post(schedule).with(admin).contentType(MediaType.APPLICATION_JSON)
                .content(session.replace("09:00","12:00").replace("10:30","13:00"))).andExpect(status().isLocked());
            mvc.perform(put(schedule+"/"+second+"/state").with(admin).contentType(MediaType.APPLICATION_JSON)
                .content(publication)).andExpect(status().isOk());
            mvc.perform(put(calendar+"/"+holiday+"/state").with(admin).contentType(MediaType.APPLICATION_JSON)
                .content("{\"state\":\"CANCELLED\",\"expectedRevision\":1}")).andExpect(status().isOk());
            mvc.perform(get(visible).with(family)).andExpect(jsonPath("$.length()").value(0));
            mvc.perform(put(schedule+"/"+exam+"/state").with(admin).contentType(MediaType.APPLICATION_JSON)
                .content(publication)).andExpect(status().isOk());
            assertThat(app.queryForObject("select count(*) from school_calendar_event",Long.class)).isZero();
            mvc.perform(get(mine).with(family)).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1))
                .andExpect(jsonPath("$[0].id").value(exam)).andExpect(jsonPath("$[0].startsAt").value("09:00"))
                .andExpect(jsonPath("$[0].studentId").doesNotExist());
            verifyExamMarks(school,student,year,term,cls,exam,second,admin,entry,family);
            mvc.perform(put(school+"/modules/exams").with(admin).contentType(MediaType.APPLICATION_JSON)
                .content("{\"enabled\":false,\"expectedRevision\":0}")).andExpect(status().isOk());
            mvc.perform(get(mine).with(family)).andExpect(status().isForbidden());
            mvc.perform(get(schedule).with(admin)).andExpect(status().isForbidden());
            mvc.perform(put(school+"/modules/exams").with(admin).contentType(MediaType.APPLICATION_JSON)
                .content("{\"enabled\":true,\"expectedRevision\":1}")).andExpect(status().isOk());
            mvc.perform(get(mine).with(family)).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1));
            mvc.perform(put(schedule+"/"+exam+"/state").with(admin).contentType(MediaType.APPLICATION_JSON)
                .content("{\"state\":\"CANCELLED\",\"expectedRevision\":1}")).andExpect(status().isOk());
            mvc.perform(get(mine).with(family)).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
            assertThat(app.queryForObject("select count(*) from exam_session",Long.class)).isZero();
        } finally {
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
                System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var sql=c.createStatement()) {
                sql.execute("delete from role_permission where school_id='"+B+"' and role_id='"+MANAGER
                    +"' and permission in ('exams.read','exams.manage','schools.modules.manage','exams.marks.approve','exams.marks.publish','reports.cards.template','reports.cards.draft','reports.cards.approve','reports.cards.publish','calendar.manage')");
            }
        }
    }

    private void verifyExamMarks(String school,String student,String year,String term,String cls,String exam,String otherExam,
            org.springframework.test.web.servlet.request.RequestPostProcessor admin,
            org.springframework.test.web.servlet.request.RequestPostProcessor entry,
            org.springframework.test.web.servlet.request.RequestPostProcessor family) throws Exception {
        String prefix=school+"/exam-sessions/"+exam;
        String mark=prefix+"/students/"+student+"/mark";
        String familyResult=school+"/my-exams/"+exam+"/children/"+student+"/result";
        String scored="{\"status\":\"SCORED\",\"points\":77.50,\"expectedRevision\":0}";
        String exams=school+"/exam-mark-sessions", roster=prefix+"/mark-roster";
        mvc.perform(get(exams).with(entry)).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        mvc.perform(get(roster).with(entry)).andExpect(status().isNotFound());
        mvc.perform(get(exams).with(family)).andExpect(status().isForbidden());
        mvc.perform(get(roster).with(family)).andExpect(status().isForbidden());
        mvc.perform(put(mark).with(entry).contentType(MediaType.APPLICATION_JSON).content(scored))
            .andExpect(status().isNotFound());
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
            System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
            var assign=c.prepareStatement("insert into class_staff values (?,?,?,'exam-entry',false)")) {
            assign.setObject(1,B); assign.setObject(2,UUID.fromString(year)); assign.setObject(3,UUID.fromString(cls));
            assign.executeUpdate();
        }
        mvc.perform(get(exams).with(entry)).andExpect(status().isOk())
            .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].id").value(exam))
            .andExpect(jsonPath("$[0].maximumPoints").isEmpty()).andExpect(header().string("Cache-Control","no-store"));
        mvc.perform(get(exams).with(entry).param("after",exam)).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        mvc.perform(get(roster).with(entry)).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1))
            .andExpect(jsonPath("$[0].studentId").value(student)).andExpect(jsonPath("$[0].studentName").value("Synthetic Exam Learner"))
            .andExpect(jsonPath("$[0].studentNumber").doesNotExist());
        mvc.perform(get(roster).with(entry).param("after",student)).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        mvc.perform(get(roster.replace(exam,otherExam)).with(entry)).andExpect(status().isNotFound());
        mvc.perform(post(prefix+"/mark-policy").with(entry).contentType(MediaType.APPLICATION_JSON)
            .content("{\"maximumPoints\":100}")).andExpect(status().isForbidden());
        String scales=school+"/exam-grading-scales";
        String scale="""
            {"key":"qa-math","label":"Synthetic scale","expectedVersion":0,"bands":[
                {"minimumPercent":0,"gradeLabel":"Pass band"},
                {"minimumPercent":77.50,"gradeLabel":"Higher band"}]}
            """;
        mvc.perform(get(scales).with(entry)).andExpect(status().isForbidden());
        mvc.perform(post(scales).with(admin).contentType(MediaType.APPLICATION_JSON)
            .content(scale.replace("minimumPercent\":0","minimumPercent\":1"))).andExpect(status().isBadRequest());
        mvc.perform(post(scales).with(admin).contentType(MediaType.APPLICATION_JSON)
            .content(scale.replace("Higher band","pass band"))).andExpect(status().isBadRequest());
        String gradeScale=id(mvc.perform(post(scales).with(admin).contentType(MediaType.APPLICATION_JSON)
            .content(scale)).andExpect(status().isCreated()).andExpect(jsonPath("$.bands[0].minimumPercent").value(77.50))
            .andReturn().getResponse().getContentAsString());
        mvc.perform(post(scales).with(admin).contentType(MediaType.APPLICATION_JSON)
            .content(scale)).andExpect(status().isConflict());
        mvc.perform(post(prefix+"/mark-policy").with(admin).contentType(MediaType.APPLICATION_JSON)
            .content("{\"maximumPoints\":100,\"gradingScaleId\":\""+UUID.randomUUID()+"\"}")).andExpect(status().isNotFound());
        mvc.perform(post(prefix+"/mark-policy").with(admin).contentType(MediaType.APPLICATION_JSON)
            .content("{\"maximumPoints\":100,\"gradingScaleId\":\""+gradeScale+"\"}")).andExpect(status().isCreated())
            .andExpect(jsonPath("$.gradingScaleId").value(gradeScale));
        String amendedScale=id(mvc.perform(post(scales).with(admin).contentType(MediaType.APPLICATION_JSON)
            .content(scale.replace("expectedVersion\":0","expectedVersion\":1").replace("Higher band","New band")))
            .andExpect(status().isCreated()).andExpect(jsonPath("$.version").value(2))
            .andReturn().getResponse().getContentAsString());
        mvc.perform(get(scales).with(admin)).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1))
            .andExpect(jsonPath("$[0].id").value(amendedScale));
        mvc.perform(get(scales+"/"+gradeScale).with(admin)).andExpect(status().isOk())
            .andExpect(jsonPath("$.bands[0].gradeLabel").value("Higher band"));
        assertThat(app.queryForObject("select count(*) from exam_grading_scale",Long.class)).isZero();
        mvc.perform(post(prefix+"/mark-policy").with(admin).contentType(MediaType.APPLICATION_JSON)
            .content("{\"maximumPoints\":90}")).andExpect(status().isConflict());
        mvc.perform(get(exams).with(entry)).andExpect(status().isOk()).andExpect(jsonPath("$[0].maximumPoints").value(100));
        mvc.perform(put(mark).with(entry).contentType(MediaType.APPLICATION_JSON)
            .content(scored.replace("77.50","101"))).andExpect(status().isBadRequest());
        mvc.perform(put(mark).with(entry).contentType(MediaType.APPLICATION_JSON)
            .content(scored.replace("77.50","77.501"))).andExpect(status().isBadRequest());
        mvc.perform(get(mark.replace(exam,otherExam)).with(entry)).andExpect(status().isNotFound());
        mvc.perform(put(mark).with(entry).contentType(MediaType.APPLICATION_JSON).content(scored))
            .andExpect(status().isOk()).andExpect(jsonPath("$.version").value(1)).andExpect(jsonPath("$.revision").value(1));
        mvc.perform(get(familyResult).with(family)).andExpect(status().isNotFound());
        String approve="{\"action\":\"APPROVE\",\"expectedRevision\":1,\"version\":1}";
        mvc.perform(put(mark+"/state").with(entry).contentType(MediaType.APPLICATION_JSON)
            .content(approve)).andExpect(status().isForbidden());
        mvc.perform(put(mark+"/state").with(admin).contentType(MediaType.APPLICATION_JSON)
            .content(approve.replace("APPROVE","RELEASE"))).andExpect(status().isConflict());
        mvc.perform(put(mark+"/state").with(admin).contentType(MediaType.APPLICATION_JSON)
            .content(approve)).andExpect(status().isOk()).andExpect(jsonPath("$.approvedVersion").value(1));
        mvc.perform(get(familyResult).with(family)).andExpect(status().isNotFound());
        String release="{\"action\":\"RELEASE\",\"expectedRevision\":2,\"version\":1}";
        mvc.perform(put(mark+"/state").with(admin).contentType(MediaType.APPLICATION_JSON)
            .content(release)).andExpect(status().isOk()).andExpect(jsonPath("$.releasedVersion").value(1));
        mvc.perform(get(familyResult).with(family)).andExpect(status().isOk()).andExpect(jsonPath("$.points").value(77.50))
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.studentId").doesNotExist())
            .andExpect(jsonPath("$.gradeLabel").value("Higher band"));
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
            System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
            var link=c.prepareStatement("insert into student_account(school_id,student_id,subject) values (?,?,'exam-student')")) {
            link.setObject(1,B); link.setObject(2,UUID.fromString(student)); link.executeUpdate();
        }
        var own=jwt().jwt(j->j.subject("exam-student"));
        mvc.perform(get(school+"/my-exams/"+exam+"/result").with(own)).andExpect(status().isOk())
            .andExpect(jsonPath("$.version").value(1)).andExpect(jsonPath("$.studentId").doesNotExist());
        mvc.perform(get(familyResult).with(own)).andExpect(status().isNotFound());
        mvc.perform(get(familyResult.replace(student,UUID.randomUUID().toString())).with(family)).andExpect(status().isNotFound());
        mvc.perform(get(mark).with(family)).andExpect(status().isForbidden());
        mvc.perform(get(school+"/my-exams/"+exam+"/result").with(family)).andExpect(status().isNotFound());
        mvc.perform(get(familyResult.replace(B.toString(),A.toString())).with(family)).andExpect(status().isNotFound());
        String template=id(mvc.perform(post(school+"/report-card-templates").with(admin).contentType(MediaType.APPLICATION_JSON)
            .content("""
                {"key":"exam-year-qa","label":"Synthetic term card","expectedVersion":0,"sections":[
                    {"kind":"EXAM_RESULTS","heading":"Results"},{"kind":"TEACHER_REMARKS","heading":"Comments"}]}
                """)).andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
        String report=school+"/academic-years/"+year+"/terms/"+term+"/students/"+student+"/report-card";
        String draft="""
            {"templateId":"%s","expectedRevision":0,"teacherRemarks":"Synthetic remark"}
            """.formatted(template);
        mvc.perform(put(report).with(entry).contentType(MediaType.APPLICATION_JSON).content(draft))
            .andExpect(status().isForbidden());
        mvc.perform(get(report+"/context").with(entry)).andExpect(status().isForbidden());
        mvc.perform(get(report+"/context").with(admin)).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.classId").value(cls))
            .andExpect(jsonPath("$.termLabel").value("Term exams")).andExpect(jsonPath("$.studentNumber").doesNotExist());
        mvc.perform(put(report).with(admin).contentType(MediaType.APPLICATION_JSON).content(draft))
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.version").value(1)).andExpect(jsonPath("$.content.exams.length()").value(1))
            .andExpect(jsonPath("$.content.exams[0].examId").value(exam))
            .andExpect(jsonPath("$.content.exams[0].markVersion").value(1))
            .andExpect(jsonPath("$.content.exams[0].gradeLabel").value("Higher band"))
            .andExpect(jsonPath("$.content.teacherRemarks").value("Synthetic remark"));
        mvc.perform(get(report).with(family)).andExpect(status().isForbidden());
        mvc.perform(get(report).with(own)).andExpect(status().isForbidden());
        String ownReport=school+"/academic-years/"+year+"/terms/"+term+"/my-report-card";
        String childReport=ownReport+"/children/"+student;
        String listOwn=school+"/my-report-cards", listChild=listOwn+"/children/"+student;
        mvc.perform(get(listOwn).with(own)).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        mvc.perform(get(listOwn).with(family)).andExpect(status().isNotFound());
        mvc.perform(get(listChild).with(own)).andExpect(status().isNotFound());
        String review=report+"/review";
        mvc.perform(get(childReport).with(family)).andExpect(status().isNotFound());
        mvc.perform(get(review).with(admin)).andExpect(status().isOk()).andExpect(jsonPath("$.review.reviewRevision").value(0));
        String approval="{\"action\":\"APPROVE\",\"expectedReviewRevision\":0,\"version\":1}";
        mvc.perform(put(review).with(entry).contentType(MediaType.APPLICATION_JSON).content(approval))
            .andExpect(status().isForbidden());
        mvc.perform(put(review).with(admin).contentType(MediaType.APPLICATION_JSON)
            .content(approval.replace("APPROVE","RELEASE"))).andExpect(status().isConflict());
        mvc.perform(put(review).with(admin).contentType(MediaType.APPLICATION_JSON).content(approval))
            .andExpect(status().isOk()).andExpect(jsonPath("$.review.approvedVersion").value(1));
        mvc.perform(get(childReport).with(family)).andExpect(status().isNotFound());
        mvc.perform(put(review).with(admin).contentType(MediaType.APPLICATION_JSON)
            .content("{\"action\":\"RELEASE\",\"expectedReviewRevision\":1,\"version\":1}"))
            .andExpect(status().isOk()).andExpect(jsonPath("$.review.releasedVersion").value(1));
        mvc.perform(get(childReport).with(family)).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.version").value(1))
            .andExpect(jsonPath("$.exams[0].points").value(77.50)).andExpect(jsonPath("$.exams[0].examId").doesNotExist())
            .andExpect(jsonPath("$.studentId").doesNotExist());
        mvc.perform(get(ownReport).with(own)).andExpect(status().isOk()).andExpect(jsonPath("$.version").value(1));
        mvc.perform(get(childReport+"/pdf").with(family).param("version","2")).andExpect(status().isNotFound());
        mvc.perform(get(ownReport+"/pdf").with(family).param("version","1")).andExpect(status().isNotFound());
        if(System.getenv("EDU_REPORT_PDF_FONT_DIR")!=null) {
            var download=mvc.perform(get(childReport+"/pdf").with(family).param("version","1"))
                .andExpect(status().isOk()).andExpect(content().contentType(MediaType.APPLICATION_PDF))
                .andExpect(header().string("Cache-Control","no-store"))
                .andExpect(header().string("Content-Disposition","attachment; filename=\"Eduverse-Report-Card.pdf\""))
                .andReturn().getResponse().getContentAsByteArray();
            assertThat(new String(download,java.nio.charset.StandardCharsets.ISO_8859_1)).startsWith("%PDF-");
        } else {
            mvc.perform(get(childReport+"/pdf").with(family).param("version","1")).andExpect(status().isServiceUnavailable());
        }
        String cardCursor=new com.fasterxml.jackson.databind.ObjectMapper().readTree(mvc.perform(get(listChild).with(family))
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$[0].termId").value(term)).andExpect(jsonPath("$[0].termLabel").value("Term exams"))
            .andExpect(jsonPath("$[0].studentName").doesNotExist()).andExpect(jsonPath("$[0].exams").doesNotExist())
            .andReturn().getResponse().getContentAsString()).get(0).get("cursor").asText();
        mvc.perform(get(listOwn).with(own)).andExpect(status().isOk()).andExpect(jsonPath("$[0].cursor").value(cardCursor));
        mvc.perform(get(listChild).with(family).param("after",cardCursor)).andExpect(status().isOk())
            .andExpect(jsonPath("$.length()").value(0));
        mvc.perform(get(listChild.replace(student,UUID.randomUUID().toString())).with(family)).andExpect(status().isNotFound());
        mvc.perform(get(ownReport).with(family)).andExpect(status().isNotFound());
        mvc.perform(get(childReport.replace(student,UUID.randomUUID().toString())).with(family)).andExpect(status().isNotFound());
        mvc.perform(put(mark).with(entry).contentType(MediaType.APPLICATION_JSON)
            .content("{\"status\":\"ABSENT\",\"expectedRevision\":3}")).andExpect(status().isOk())
            .andExpect(jsonPath("$.version").value(2)).andExpect(jsonPath("$.releasedVersion").value(1))
            .andExpect(jsonPath("$.approvedVersion").isEmpty()).andExpect(jsonPath("$.gradeLabel").isEmpty());
        mvc.perform(get(familyResult).with(family)).andExpect(status().isOk()).andExpect(jsonPath("$.version").value(1));
        mvc.perform(get(childReport).with(family)).andExpect(status().isOk()).andExpect(jsonPath("$.exams[0].points").value(77.50));
        mvc.perform(put(mark+"/state").with(admin).contentType(MediaType.APPLICATION_JSON)
            .content(release)).andExpect(status().isConflict());
        mvc.perform(put(mark+"/state").with(admin).contentType(MediaType.APPLICATION_JSON)
            .content("{\"action\":\"APPROVE\",\"expectedRevision\":4,\"version\":2}")).andExpect(status().isOk());
        mvc.perform(put(mark+"/state").with(admin).contentType(MediaType.APPLICATION_JSON)
            .content("{\"action\":\"RELEASE\",\"expectedRevision\":5,\"version\":2}")).andExpect(status().isOk());
        mvc.perform(get(familyResult).with(family)).andExpect(status().isOk()).andExpect(jsonPath("$.status").value("ABSENT"));
        mvc.perform(get(childReport).with(family)).andExpect(status().isOk())
            .andExpect(jsonPath("$.exams[0].points").value(77.50));
        mvc.perform(put(mark+"/state").with(admin).contentType(MediaType.APPLICATION_JSON)
            .content("{\"action\":\"WITHDRAW\",\"expectedRevision\":6,\"version\":1}")).andExpect(status().isOk())
            .andExpect(jsonPath("$.releasedVersion").value(2));
        mvc.perform(get(childReport).with(family)).andExpect(status().isNotFound());
        mvc.perform(get(listChild).with(family)).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        mvc.perform(get(childReport+"/pdf").with(family).param("version","1")).andExpect(status().isNotFound());
        mvc.perform(put(mark+"/state").with(admin).contentType(MediaType.APPLICATION_JSON)
            .content("{\"action\":\"WITHDRAW\",\"expectedRevision\":7,\"version\":2}")).andExpect(status().isOk());
        mvc.perform(get(familyResult).with(family)).andExpect(status().isNotFound());
        mvc.perform(put(mark+"/state").with(admin).contentType(MediaType.APPLICATION_JSON)
            .content("{\"action\":\"RELEASE\",\"expectedRevision\":8,\"version\":2}")).andExpect(status().isConflict());
        mvc.perform(put(review).with(admin).contentType(MediaType.APPLICATION_JSON)
            .content("{\"action\":\"WITHDRAW\",\"expectedReviewRevision\":2,\"version\":1}"))
            .andExpect(status().isOk()).andExpect(jsonPath("$.review.releasedVersion").isEmpty());
        mvc.perform(put(report).with(admin).contentType(MediaType.APPLICATION_JSON)
            .content(draft.replace("expectedRevision\":0","expectedRevision\":1")))
            .andExpect(status().isOk()).andExpect(jsonPath("$.version").value(2))
            .andExpect(jsonPath("$.content.exams.length()").value(0));
        mvc.perform(get(report).with(admin).param("version","1")).andExpect(status().isOk())
            .andExpect(jsonPath("$.cardRevision").value(2)).andExpect(jsonPath("$.version").value(1))
            .andExpect(jsonPath("$.content.exams[0].markVersion").value(1));
        mvc.perform(put(report).with(admin).contentType(MediaType.APPLICATION_JSON).content(draft)).andExpect(status().isConflict());
        assertThat(app.queryForObject("select count(*) from exam_mark_version",Long.class)).isZero();
        assertThat(app.queryForObject("select count(*) from school_report_card_revision",Long.class)).isZero();
        verifyScheduledReport(report,review,childReport,draft,admin,entry,family);
        verifyReportCohorts(school,student,year,term,cls,admin,entry,family);
    }

    private void verifyScheduledReport(String report,String review,String familyReport,String draft,
            org.springframework.test.web.servlet.request.RequestPostProcessor admin,
            org.springframework.test.web.servlet.request.RequestPostProcessor entry,
            org.springframework.test.web.servlet.request.RequestPostProcessor family) throws Exception {
        String url=report+"/schedule", future=java.time.OffsetDateTime.now(java.time.ZoneOffset.UTC).plusMinutes(20)
            .truncatedTo(java.time.temporal.ChronoUnit.MICROS).toString();
        String scheduled="""
            {"publishAt":"%s","version":2,"expectedReviewRevision":4,"expectedScheduleRevision":0}
            """.formatted(future);
        mvc.perform(get(url+"/availability").with(entry)).andExpect(status().isForbidden());
        mvc.perform(get(url+"/availability").with(admin)).andExpect(status().isOk()).andExpect(jsonPath("$.enabled").value(true));
        mvc.perform(get(url).with(admin)).andExpect(status().isNotFound());
        mvc.perform(put(url).with(entry).contentType(MediaType.APPLICATION_JSON).content(scheduled)).andExpect(status().isForbidden());
        mvc.perform(put(url).with(admin).contentType(MediaType.APPLICATION_JSON).content(scheduled)).andExpect(status().isConflict());
        mvc.perform(put(review).with(admin).contentType(MediaType.APPLICATION_JSON)
            .content("{\"action\":\"APPROVE\",\"expectedReviewRevision\":3,\"version\":2}")).andExpect(status().isOk());
        mvc.perform(put(url).with(admin).contentType(MediaType.APPLICATION_JSON)
            .content(scheduled.replace(future,"2000-01-01T05:30:00+05:30"))).andExpect(status().isBadRequest());
        mvc.perform(put(url).with(admin).contentType(MediaType.APPLICATION_JSON).content(scheduled))
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.state").value("PENDING")).andExpect(jsonPath("$.scheduleRevision").value(1));
        assertThat(reportSchedules.next(B)).isFalse();
        mvc.perform(get(familyReport).with(family)).andExpect(status().isNotFound());
        mvc.perform(put(url+"/cancel").with(admin).contentType(MediaType.APPLICATION_JSON)
            .content("{\"expectedScheduleRevision\":1}")).andExpect(status().isOk()).andExpect(jsonPath("$.state").value("CANCELLED"));
        mvc.perform(put(url).with(admin).contentType(MediaType.APPLICATION_JSON)
            .content(scheduled.replace("expectedScheduleRevision\":0","expectedScheduleRevision\":2")))
            .andExpect(status().isOk()).andExpect(jsonPath("$.scheduleRevision").value(3));
        markSyntheticReportDue();
        assertThat(reportSchedules.next(B)).isTrue();
        assertThat(reportSchedules.next(B)).isFalse();
        mvc.perform(get(url).with(admin)).andExpect(status().isOk()).andExpect(jsonPath("$.state").value("RELEASED"))
            .andExpect(jsonPath("$.scheduleRevision").value(4));
        mvc.perform(get(familyReport).with(family)).andExpect(status().isOk()).andExpect(jsonPath("$.version").value(2));
        mvc.perform(put(report).with(admin).contentType(MediaType.APPLICATION_JSON)
            .content(draft.replace("expectedRevision\":0","expectedRevision\":2"))).andExpect(status().isOk());
        mvc.perform(put(review).with(admin).contentType(MediaType.APPLICATION_JSON)
            .content("{\"action\":\"APPROVE\",\"expectedReviewRevision\":5,\"version\":3}")).andExpect(status().isOk());
        mvc.perform(put(url).with(admin).contentType(MediaType.APPLICATION_JSON)
            .content(scheduled.replace("version\":2","version\":3").replace("expectedReviewRevision\":4","expectedReviewRevision\":6")
                .replace("expectedScheduleRevision\":0","expectedScheduleRevision\":4"))).andExpect(status().isOk());
        mvc.perform(put(report).with(admin).contentType(MediaType.APPLICATION_JSON)
            .content(draft.replace("expectedRevision\":0","expectedRevision\":3"))).andExpect(status().isOk());
        markSyntheticReportDue();
        var rejection=org.junit.jupiter.api.Assertions.assertThrows(ScheduledReleaseRejected.class,()->reportSchedules.next(B));
        reportSchedules.blocked(rejection.target());
        mvc.perform(get(url).with(admin)).andExpect(status().isOk()).andExpect(jsonPath("$.state").value("BLOCKED"));
        mvc.perform(get(familyReport).with(family)).andExpect(status().isOk()).andExpect(jsonPath("$.version").value(2));
        mvc.perform(put(review).with(admin).contentType(MediaType.APPLICATION_JSON)
            .content("{\"action\":\"APPROVE\",\"expectedReviewRevision\":6,\"version\":4}")).andExpect(status().isOk());
        mvc.perform(put(url).with(admin).contentType(MediaType.APPLICATION_JSON)
            .content(scheduled.replace("version\":2","version\":4").replace("expectedReviewRevision\":4","expectedReviewRevision\":7")
                .replace("expectedScheduleRevision\":0","expectedScheduleRevision\":6"))).andExpect(status().isOk());
        markSyntheticReportDue();
        try(var con=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
            System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
            var sql=con.createStatement()) {
            sql.execute("delete from role_permission where school_id='"+B+"' and role_id='"+MANAGER+"' and permission='reports.cards.publish'");
            try {
                var revoked=org.junit.jupiter.api.Assertions.assertThrows(ScheduledReleaseRejected.class,()->reportSchedules.next(B));
                reportSchedules.blocked(revoked.target());
            } finally {
                sql.execute("insert into role_permission values ('"+B+"','"+MANAGER+"','reports.cards.publish')");
            }
        }
        mvc.perform(get(url).with(admin)).andExpect(status().isOk()).andExpect(jsonPath("$.state").value("BLOCKED"));
        mvc.perform(get(familyReport).with(family)).andExpect(status().isOk()).andExpect(jsonPath("$.version").value(2));
    }

    private void markSyntheticReportDue() throws Exception {
        try(var con=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
            System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
            var sql=con.prepareStatement("update school_report_card_schedule set publish_at=now()-interval '1 minute' where school_id=? and state='PENDING'")) {
            sql.setObject(1,B);
            assertThat(sql.executeUpdate()).isEqualTo(1);
        }
    }

    private void verifyReportCohorts(String school,String student,String year,String term,String cls,
            org.springframework.test.web.servlet.request.RequestPostProcessor admin,
            org.springframework.test.web.servlet.request.RequestPostProcessor entry,
            org.springframework.test.web.servlet.request.RequestPostProcessor family) throws Exception {
        String list=school+"/report-card-cohorts";
        String roster=school+"/academic-years/"+year+"/terms/"+term+"/classes/"+cls+"/report-card-roster";
        mvc.perform(get(list).with(family)).andExpect(status().isForbidden());
        mvc.perform(get(roster).with(entry)).andExpect(status().isForbidden());
        mvc.perform(get(list).with(admin).param("after","z".repeat(73))).andExpect(status().isBadRequest());
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
            System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
            var statement=c.createStatement()) {
            statement.execute("insert into role_permission values ('"+B+"','c8641045-84e4-4e3e-84ce-ba45bfff5341','reports.cards.draft')");
        }
        UUID noDraft=UUID.randomUUID();
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
            System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
            var statement=c.createStatement()) {
            statement.execute("insert into student(school_id,id,student_number,display_name) values ('"+B+"','"+noDraft
                +"','ZZ-REPORT-TEST','Synthetic unstarted card')");
            statement.execute("insert into student_placement(school_id,year_id,student_id,class_id) values ('"+B+"','"+year
                +"','"+noDraft+"','"+cls+"')");
        }
        try {
            mvc.perform(get(list).with(entry)).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].cursor").value(term+"~"+cls));
            mvc.perform(get(list).with(entry).param("after",term+"~"+cls)).andExpect(status().isOk())
                .andExpect(jsonPath("$.length()").value(0));
            mvc.perform(get(roster).with(entry)).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(2))
                .andExpect(jsonPath("$[*].studentId").value(org.hamcrest.Matchers.containsInAnyOrder(student,noDraft.toString())))
                .andExpect(jsonPath("$[0].studentNumber").doesNotExist());
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
                System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var st=c.createStatement()) {
                st.execute("delete from role_permission where school_id='"+B+"' and role_id='c8641045-84e4-4e3e-84ce-ba45bfff5341' and permission='reports.cards.draft'");
                st.execute("insert into role_permission values ('"+B+"','c8641045-84e4-4e3e-84ce-ba45bfff5341','reports.cards.approve')");
            }
            mvc.perform(get(list).with(entry)).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1));
            mvc.perform(get(roster).with(entry)).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1))
                .andExpect(jsonPath("$[0].studentId").value(student));
            mvc.perform(get(roster).with(entry).param("after",student)).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
            mvc.perform(get(roster.replace(cls,UUID.randomUUID().toString())).with(entry)).andExpect(status().isNotFound());
            mvc.perform(get(roster.replace(B.toString(),A.toString())).with(entry)).andExpect(status().isForbidden());
        } finally {
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
                System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var statement=c.createStatement()) {
                statement.execute("delete from role_permission where school_id='"+B
                    +"' and role_id='c8641045-84e4-4e3e-84ce-ba45bfff5341' and permission in ('reports.cards.draft','reports.cards.approve')");
                statement.execute("delete from student_placement where school_id='"+B+"' and student_id='"+noDraft+"'");
                statement.execute("delete from student where school_id='"+B+"' and id='"+noDraft+"'");
            }
        }
    }

    @Test
    void reportTemplatesAreTenantScopedOrderedAndSupersededWithoutMutation() throws Exception {
        var manager=jwt().jwt(j->j.subject("academics-manager"));
        var outsider=jwt().jwt(j->j.subject("guardian-no-template-access"));
        String path="/api/v1/schools/"+B+"/report-card-templates";
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
            System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
            var sql=c.createStatement()) {
            sql.execute("insert into role_permission values ('"+B+"','"+MANAGER+"','reports.cards.template')");
        }
        try {
            String draft="""
                {"key":"term-summary","label":"Term report","expectedVersion":0,"sections":[
                    {"kind":"ATTENDANCE_SUMMARY","heading":"Attendance"},
                    {"kind":"EXAM_RESULTS","heading":"Subjects"},
                    {"kind":"TEACHER_REMARKS","heading":"Class teacher remarks"}]}
                """;
            mvc.perform(get(path).with(outsider)).andExpect(status().isForbidden());
            mvc.perform(post(path).with(outsider).contentType(MediaType.APPLICATION_JSON).content(draft))
                .andExpect(status().isForbidden());
            mvc.perform(post(path).with(manager).contentType(MediaType.APPLICATION_JSON)
                .content(draft.replace("EXAM_RESULTS","ATTENDANCE_SUMMARY"))).andExpect(status().isBadRequest());
            mvc.perform(post(path).with(manager).contentType(MediaType.APPLICATION_JSON)
                .content(draft.replace("EXAM_RESULTS","ARBITRARY_HTML"))).andExpect(status().isBadRequest());
            var row=mvc.perform(post(path).with(manager).contentType(MediaType.APPLICATION_JSON).content(draft))
                .andExpect(status().isCreated()).andExpect(jsonPath("$.sections[0].kind").value("ATTENDANCE_SUMMARY"))
                .andExpect(jsonPath("$.sections[1].heading").value("Subjects")).andReturn();
            String first=id(row.getResponse().getContentAsString());
            mvc.perform(post(path).with(manager).contentType(MediaType.APPLICATION_JSON).content(draft))
                .andExpect(status().isConflict());
            String next=id(mvc.perform(post(path).with(manager).contentType(MediaType.APPLICATION_JSON)
                .content(draft.replace("expectedVersion\":0","expectedVersion\":1").replace("Subjects","Assessments")))
                .andExpect(status().isCreated()).andExpect(jsonPath("$.version").value(2)).andReturn().getResponse().getContentAsString());
            mvc.perform(get(path).with(manager)).andExpect(status().isOk())
                .andExpect(jsonPath("$[?(@.key == 'term-summary')].id").value(org.hamcrest.Matchers.contains(next)));
            mvc.perform(get(path+"/"+first).with(manager)).andExpect(status().isOk()).andExpect(jsonPath("$.sections[1].heading").value("Subjects"));
            mvc.perform(get(path+"/"+next).with(manager)).andExpect(status().isOk()).andExpect(jsonPath("$.sections[1].heading").value("Assessments"));
            mvc.perform(get(path.replace(B.toString(),A.toString())+"/"+first).with(manager)).andExpect(status().isForbidden());
            assertThat(app.queryForObject("select count(*) from report_card_template",Long.class)).isZero();
        } finally {
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
                System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var sql=c.createStatement()) {
                sql.execute("delete from role_permission where school_id='"+B+"' and role_id='"+MANAGER
                    +"' and permission='reports.cards.template'");
            }
        }
    }

    @Test
    void minimalAuditTimelineIsAuthorizedRedactedAndTenantForced() throws Exception {
        var reader=jwt().jwt(j->j.subject("writer"));
        var outsider=jwt().jwt(j->j.subject("other"));
        String origin="/api/v1/schools/"+A+"/audit-events";
        String query="?from=2025-04-01T00:00:00Z&to=2025-04-03T00:00:00Z&prefix=qa.audit";
        mvc.perform(get(origin+query).with(reader)).andExpect(status().isForbidden());
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
            System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
            var s=c.createStatement()) {
            s.execute("insert into role_permission values ('"+A+"','"+ROLE+"','audit.events.read')");
            s.execute("""
                insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id,occurred_at) values
                ('fd42df7d-e5e7-4a93-aa3b-7cdd0eb14430','%1$s','synthetic-code-a','qa.audit.created','fd42df7d-e5e7-4a93-aa3b-7cdd0eb14431',null,'2025-04-01 08:15:00+00'),
                ('fd42df7d-e5e7-4a93-aa3b-7cdd0eb14432','%1$s','synthetic-code-b','qa.audit.updated','fd42df7d-e5e7-4a93-aa3b-7cdd0eb14433','fd42df7d-e5e7-4a93-aa3b-7cdd0eb14434','2025-04-02 08:15:00+00'),
                ('fd42df7d-e5e7-4a93-aa3b-7cdd0eb14435','%2$s','outside-code','qa.audit.other','fd42df7d-e5e7-4a93-aa3b-7cdd0eb14436',null,'2025-04-02 12:00:00+00')
                """.formatted(A,B));
        }
        try {
            var result=mvc.perform(get(origin+query+"&limit=1").with(reader)).andExpect(status().isOk())
                .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$[0].action").value("qa.audit.updated"))
                .andExpect(jsonPath("$[0].actorSubject").doesNotExist()).andExpect(jsonPath("$[0].targetResourceId").doesNotExist())
                .andExpect(jsonPath("$[0].schoolId").doesNotExist()).andReturn().getResponse().getContentAsString();
            String cursor=new com.fasterxml.jackson.databind.ObjectMapper().readTree(result).get(0).get("cursor").asText();
            mvc.perform(get(origin+query).with(reader).param("after",cursor)).andExpect(status().isOk())
                .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].action").value("qa.audit.created"));
            mvc.perform(get(origin+query).with(reader).param("after","invalid--token")).andExpect(status().isBadRequest());
            mvc.perform(get(origin).with(reader).param("from","2025-04-02T09:00:00Z")
                .param("to","2025-04-03T00:00:00Z").param("after",cursor)).andExpect(status().isBadRequest());
            mvc.perform(get(origin).with(reader).param("from","2025-04-01T00:00:00.000000001Z")
                .param("to","2025-04-03T00:00:00Z")).andExpect(status().isBadRequest());
            mvc.perform(get(origin+"?from=2025-01-01T00:00:00Z&to=2025-04-03T00:00:00Z").with(reader))
                .andExpect(status().isBadRequest());
            mvc.perform(get(origin+query).with(outsider)).andExpect(status().isForbidden());
            mvc.perform(get(origin.replace(A.toString(),B.toString())+query).with(reader)).andExpect(status().isForbidden());
            assertThat(app.queryForObject("select count(id) from audit_event",Long.class)).isZero();
            org.assertj.core.api.Assertions.assertThatThrownBy(()->app.queryForList("select actor_subject from audit_event"))
                .isInstanceOf(org.springframework.dao.DataAccessException.class);
        } finally {
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
                System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var s=c.createStatement()) {
                s.execute("delete from role_permission where school_id='"+A+"' and role_id='"+ROLE+"' and permission='audit.events.read'");
            }
        }
    }

    @Test
    void conferencesReserveOnlyAnEligibleLinkedChildWithNoDelivery() throws Exception {
        var broad=jwt().jwt(j->j.subject("academics-manager"));
        var teacher=jwt().jwt(j->j.subject("conference-fixture-teacher"));
        var guardian=jwt().jwt(j->j.subject("conference-fixture-guardian"));
        var second=jwt().jwt(j->j.subject("conference-fixture-other-guardian"));
        String school="/api/v1/schools/"+B, family=school+"/my-conferences";
        mvc.perform(get(school+"/conference-capabilities").with(broad)).andExpect(status().isForbidden());
        UUID year=UUID.randomUUID(), cls=UUID.randomUUID(), other=UUID.randomUUID(), learner=UUID.randomUUID(), role=UUID.randomUUID();
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
            var sql=c.createStatement()) {
            sql.execute("""
                insert into role_permission values ('%1$s','%2$s','conferences.slots.manage');
                insert into school_module_setting(school_id,module_key,enabled,revision) values ('%1$s','conferences',true,1);
                insert into school_membership(school_id,subject) values
                    ('%1$s','conference-fixture-teacher'),('%1$s','conference-fixture-guardian'),('%1$s','conference-fixture-other-guardian');
                insert into school_role(school_id,id,label) values ('%1$s','%7$s','Synthetic Conference Teacher');
                insert into role_permission values ('%1$s','%7$s','conferences.slots.assigned');
                insert into membership_role values ('%1$s','conference-fixture-teacher','%7$s');
                insert into academic_year(school_id,id,label,starts_on,ends_on) values
                  ('%1$s','%3$s','Synthetic conference year',current_date-5,current_date+90);
                insert into academic_class(school_id,year_id,id,label,section) values
                  ('%1$s','%3$s','%4$s','Synthetic conference cohort','A'),('%1$s','%3$s','%5$s','Synthetic other conference cohort','B');
                insert into class_staff values ('%1$s','%3$s','%4$s','conference-fixture-teacher',false);
                insert into student(school_id,id,student_number,display_name) values ('%1$s','%6$s','ZZ-CONFERENCE-STUDENT','Synthetic Conference Learner');
                insert into student_placement(school_id,year_id,student_id,class_id) values ('%1$s','%3$s','%6$s','%4$s');
                insert into guardian_relationship(school_id,student_id,subject) values
                   ('%1$s','%6$s','conference-fixture-guardian'),('%1$s','%6$s','conference-fixture-other-guardian');
                """.formatted(B,MANAGER,year,cls,other,learner,role));
        }
        try {
            String tz=app.queryForObject("select timezone from school where id=?",String.class,B);
            var zone=java.time.ZoneId.of(tz);
            var date=java.time.LocalDate.now(zone).plusDays(1);
            var start=date.atTime(9,0).atZone(zone).toOffsetDateTime();
            var end=start.plusMinutes(20);
            String base=school+"/academic-years/"+year+"/classes/"+cls+"/conference-slots";
            String otherBase=school+"/academic-years/"+year+"/classes/"+other+"/conference-slots";
            String exact=family+"/children/"+learner;
            String body="""
                {"facilitatorLabel":"Fictional Teacher","label":"Synthetic coursework meeting","startsAt":"%s","endsAt":"%s"}
                """.formatted(start,end);
            mvc.perform(get(family+"/capabilities").with(guardian)).andExpect(status().isOk()).andExpect(jsonPath("$.enabled").value(true));
            mvc.perform(get(school+"/conference-capabilities").with(teacher)).andExpect(status().isOk())
                .andExpect(jsonPath("$.canPlanForOthers").value(false)).andExpect(jsonPath("$.timezone").value(tz));
            mvc.perform(post(otherBase).with(teacher).contentType(MediaType.APPLICATION_JSON).content(body)).andExpect(status().isForbidden());
            if(!start.getOffset().equals(java.time.ZoneOffset.UTC)) {
                mvc.perform(post(base).with(teacher).contentType(MediaType.APPLICATION_JSON)
                    .content(body.replace(start.toString(),start.withOffsetSameInstant(java.time.ZoneOffset.UTC).toString())))
                    .andExpect(status().isBadRequest());
            }
            String id=id(mvc.perform(post(base).with(teacher).contentType(MediaType.APPLICATION_JSON).content(body))
                .andExpect(status().isCreated()).andExpect(jsonPath("$.reserved").value(false)).andReturn().getResponse().getContentAsString());
            mvc.perform(post(base).with(teacher).contentType(MediaType.APPLICATION_JSON).content(body))
                .andExpect(status().isConflict());
            mvc.perform(get(exact+"/slots").with(guardian)).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$[0].id").value(id)).andExpect(jsonPath("$[0].facilitatorSubject").doesNotExist())
                .andExpect(jsonPath("$[0].localStart").value("09:00")).andExpect(jsonPath("$[0].localEnd").value("09:20"))
                .andExpect(jsonPath("$[0].serviceOn").value(date.toString()));
            mvc.perform(get(exact.replace(learner.toString(),UUID.randomUUID().toString())+"/slots").with(guardian))
                .andExpect(status().isNotFound());
            String bookingUrl=exact+"/slots/"+id+"/reservation";
            String booking=id(mvc.perform(post(bookingUrl).with(guardian)).andExpect(status().isCreated())
                .andExpect(jsonPath("$.active").value(true)).andExpect(jsonPath("$.canCancel").value(true))
                .andExpect(jsonPath("$.guardianSubject").doesNotExist())
                .andReturn().getResponse().getContentAsString());
            mvc.perform(post(bookingUrl).with(guardian)).andExpect(status().isOk()).andExpect(jsonPath("$.id").value(booking));
            mvc.perform(post(bookingUrl).with(second)).andExpect(status().isConflict());
            mvc.perform(get(exact+"/slots").with(second)).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
            mvc.perform(get(exact+"/reservations").with(second)).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
            String cancelSlot="""
                {"expectedRevision":0}
                """;
            mvc.perform(put(base+"/"+id+"/cancel").with(teacher).contentType(MediaType.APPLICATION_JSON).content(cancelSlot))
                .andExpect(status().isConflict());
            String cancel=exact+"/reservations/"+booking+"/cancel";
            mvc.perform(put(cancel).with(second)).andExpect(status().isNotFound());
            mvc.perform(put(cancel).with(guardian)).andExpect(status().isOk()).andExpect(jsonPath("$.active").value(false))
                .andExpect(jsonPath("$.canCancel").value(false));
            mvc.perform(put(cancel).with(guardian)).andExpect(status().isOk()).andExpect(jsonPath("$.active").value(false))
                .andExpect(jsonPath("$.canCancel").value(false));
            String laterBody=body.replace(start.toString(),start.plusHours(2).toString())
                .replace(end.toString(),end.plusHours(2).toString());
            String later=id(mvc.perform(post(base).with(teacher).contentType(MediaType.APPLICATION_JSON).content(laterBody))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
            String laterUrl=exact+"/slots/"+later+"/reservation";
            try(var workers=java.util.concurrent.Executors.newFixedThreadPool(2)) {
                var gate=new java.util.concurrent.CountDownLatch(1);
                var one=workers.submit(()->{gate.await();return mvc.perform(post(laterUrl).with(guardian)).andReturn().getResponse().getStatus();});
                var two=workers.submit(()->{gate.await();return mvc.perform(post(laterUrl).with(second)).andReturn().getResponse().getStatus();});
                gate.countDown();
                assertThat(java.util.List.of(one.get(6,java.util.concurrent.TimeUnit.SECONDS),two.get(6,java.util.concurrent.TimeUnit.SECONDS)))
                    .containsExactlyInAnyOrder(201,409);
            }
            String replacement=id(mvc.perform(post(bookingUrl).with(second)).andExpect(status().isCreated())
                .andReturn().getResponse().getContentAsString());
            assertThat(replacement).isNotEqualTo(booking);
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var sql=c.createStatement()) {
                sql.execute("update guardian_relationship set revoked_at=now() where school_id='"+B+"' and subject='conference-fixture-other-guardian'");
            }
            mvc.perform(put(exact+"/reservations/"+replacement+"/cancel").with(second)).andExpect(status().isNotFound());
            String staffRelease=base+"/"+id+"/release-reservation";
            mvc.perform(put(staffRelease).with(teacher).contentType(MediaType.APPLICATION_JSON).content(cancelSlot.replace(":0",":3")))
                .andExpect(status().isForbidden());
            mvc.perform(put(staffRelease).with(broad).contentType(MediaType.APPLICATION_JSON).content(cancelSlot.replace(":0",":1")))
                .andExpect(status().isConflict());
            mvc.perform(put(staffRelease).with(broad).contentType(MediaType.APPLICATION_JSON).content(cancelSlot.replace(":0",":3")))
                .andExpect(status().isOk()).andExpect(jsonPath("$.reserved").value(false))
                .andExpect(jsonPath("$.revision").value(4));
            mvc.perform(get(exact+"/reservations").with(second)).andExpect(status().isNotFound());
            mvc.perform(put(base+"/"+id+"/cancel").with(broad).contentType(MediaType.APPLICATION_JSON).content(cancelSlot.replace(":0",":4")))
                .andExpect(status().isOk()).andExpect(jsonPath("$.state").value("CANCELLED"));
            mvc.perform(post(bookingUrl).with(guardian)).andExpect(status().isConflict());
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var sql=c.createStatement()) {
                sql.execute("update guardian_relationship set revoked_at=now() where school_id='"+B+"' and subject='conference-fixture-guardian'");
            }
            mvc.perform(get(exact+"/reservations").with(guardian)).andExpect(status().isNotFound());
        } finally {
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var sql=c.createStatement()) {
                sql.execute("delete from school_module_setting where school_id='"+B+"' and module_key='conferences'");
                sql.execute("delete from role_permission where school_id='"+B+"' and role_id='"+MANAGER+"' and permission='conferences.slots.manage'");
            }
        }
    }

    @Test
    void hostelAllocationsExposeOnlyTheExactCurrentPrivateBed() throws Exception {
        var manager=jwt().jwt(j->j.subject("academics-manager"));
        var self=jwt().jwt(j->j.subject("hostel-fixture-learner"));
        var guardian=jwt().jwt(j->j.subject("hostel-fixture-guardian"));
        var unrelated=jwt().jwt(j->j.subject("writer"));
        String school="/api/v1/schools/"+B, hostel=school+"/hostel", family=school+"/my-hostel";
        mvc.perform(get(hostel+"/allocation-capabilities").with(manager)).andExpect(status().isForbidden());
        UUID year=UUID.randomUUID(), cls=UUID.randomUUID(), learner=UUID.randomUUID(), other=UUID.randomUUID();
        UUID building=UUID.randomUUID(), room=UUID.randomUUID(), bed=UUID.randomUUID();
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
            var sql=c.createStatement()) {
            sql.execute("""
                insert into role_permission values ('%1$s','%2$s','hostel.allocations.manage'),('%1$s','%2$s','hostel.inventory.manage');
                insert into school_module_setting(school_id,module_key,enabled,revision) values ('%1$s','hostel',true,1);
                insert into school_membership(school_id,subject) values ('%1$s','hostel-fixture-learner'),('%1$s','hostel-fixture-guardian');
                insert into academic_year(school_id,id,label,starts_on,ends_on) values ('%1$s','%3$s','Synthetic hostel year',current_date-5,current_date+60);
                insert into academic_class(school_id,year_id,id,label,section) values ('%1$s','%3$s','%4$s','Synthetic hostel cohort','A');
                insert into student(school_id,id,student_number,display_name) values
                  ('%1$s','%5$s','SYN-HOSTEL-ONE','Synthetic Hostel Learner'),('%1$s','%6$s','SYN-HOSTEL-TWO','Another Synthetic Learner');
                insert into student_placement(school_id,year_id,student_id,class_id) values
                  ('%1$s','%3$s','%5$s','%4$s'),('%1$s','%3$s','%6$s','%4$s');
                insert into student_account(school_id,student_id,subject) values ('%1$s','%5$s','hostel-fixture-learner');
                insert into guardian_relationship(school_id,student_id,subject) values ('%1$s','%5$s','hostel-fixture-guardian');
                insert into hostel_building(school_id,id,code,label) values ('%1$s','%7$s','SYN-BOARDING','Synthetic Boarding House');
                insert into hostel_room(school_id,building_id,id,code,label,floor_label,capacity)
                  values ('%1$s','%7$s','%8$s','ROOM01','Synthetic Room','Floor 1',1);
                insert into hostel_bed(school_id,building_id,room_id,id,code) values ('%1$s','%7$s','%8$s','%9$s','BED01');
                """.formatted(B,MANAGER,year,cls,learner,other,building,room,bed));
        }
        try {
            String known=hostel+"/students/"+learner+"/allocation", otherPath=hostel+"/students/"+other+"/allocation";
            String child=family+"/children/"+learner+"/allocation", own=family+"/allocation";
            String body="""
                {"buildingId":"%s","roomId":"%s","bedId":"%s"}
                """.formatted(building,room,bed);
            mvc.perform(get(family+"/capabilities").with(self)).andExpect(status().isOk()).andExpect(jsonPath("$.enabled").value(true));
            mvc.perform(get(known+"-options").with(manager)).andExpect(status().isOk()).andExpect(jsonPath("$.eligible").value(true));
            mvc.perform(get(hostel+"/available-beds").with(manager)).andExpect(status().isOk()).andExpect(jsonPath("$[0].bedId").value(bed.toString()));
            mvc.perform(get(hostel+"/available-beds").with(self)).andExpect(status().isForbidden());
            mvc.perform(post(known).with(unrelated).contentType(MediaType.APPLICATION_JSON).content(body)).andExpect(status().isForbidden());
            mvc.perform(post(known).with(manager).contentType(MediaType.APPLICATION_JSON)
                .content(body.replace(room.toString(),UUID.randomUUID().toString()))).andExpect(status().isNotFound());
            String allocation=id(mvc.perform(post(known).with(manager).contentType(MediaType.APPLICATION_JSON).content(body))
                .andExpect(status().isCreated()).andExpect(jsonPath("$.active").value(true)).andReturn().getResponse().getContentAsString());
            String property=hostel+"/buildings/"+building, roomPath=property+"/rooms/"+room, bedPath=roomPath+"/beds/"+bed;
            mvc.perform(put(property).with(manager).contentType(MediaType.APPLICATION_JSON).content("""
                {"label":"Synthetic Boarding House","active":false,"expectedRevision":0}
                """)).andExpect(status().isConflict());
            mvc.perform(put(roomPath).with(manager).contentType(MediaType.APPLICATION_JSON).content("""
                {"label":"Synthetic Room","floorLabel":"Floor 1","capacity":1,"active":false,"expectedRevision":0}
                """)).andExpect(status().isConflict());
            mvc.perform(put(bedPath).with(manager).contentType(MediaType.APPLICATION_JSON).content("""
                {"active":false,"expectedRevision":0}
                """)).andExpect(status().isConflict());
            mvc.perform(post(otherPath).with(manager).contentType(MediaType.APPLICATION_JSON).content(body)).andExpect(status().isConflict());
            mvc.perform(get(hostel+"/available-beds").with(manager)).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
            mvc.perform(get(child).with(guardian)).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.bedCode").value("BED01")).andExpect(jsonPath("$.bedId").doesNotExist())
                .andExpect(jsonPath("$.studentId").doesNotExist()).andExpect(jsonPath("$.roomId").doesNotExist());
            mvc.perform(get(own).with(self)).andExpect(status().isOk()).andExpect(jsonPath("$.buildingLabel").value("Synthetic Boarding House"));
            mvc.perform(get(own).with(guardian)).andExpect(status().isNotFound());
            mvc.perform(get(child.replace(learner.toString(),other.toString())).with(guardian)).andExpect(status().isNotFound());
            mvc.perform(put(otherPath+"/"+allocation+"/release").with(manager)).andExpect(status().isNotFound());
            mvc.perform(put(known+"/"+allocation+"/release").with(manager)).andExpect(status().isOk()).andExpect(jsonPath("$.active").value(false));
            mvc.perform(put(known+"/"+allocation+"/release").with(manager)).andExpect(status().isOk()).andExpect(jsonPath("$.active").value(false));
            mvc.perform(post(otherPath).with(manager).contentType(MediaType.APPLICATION_JSON).content(body)).andExpect(status().isCreated());
            mvc.perform(get(child).with(guardian)).andExpect(status().isNotFound());
            mvc.perform(get(own).with(self)).andExpect(status().isNotFound());
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var sql=c.createStatement();
                var rs=sql.executeQuery("select count(*) from audit_event where action='hostel.allocation.released' and resource_id='"+allocation+"'")) {
                rs.next(); assertThat(rs.getLong(1)).isEqualTo(1);
            }
        } finally {
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var sql=c.createStatement()) {
                sql.execute("delete from school_module_setting where school_id='"+B+"' and module_key='hostel'");
                sql.execute("delete from role_permission where school_id='"+B+"' and role_id='"+MANAGER+"' and permission in ('hostel.allocations.manage','hostel.inventory.manage')");
            }
        }
    }

    @Test
    void inAppNoticesOnlyPublishToAnExactCurrentAudience() throws Exception {
        var manager=jwt().jwt(j->j.subject("academics-manager"));
        var staff=jwt().jwt(j->j.subject("announcement-teacher"));
        var learner=jwt().jwt(j->j.subject("announcement-learner"));
        var guardian=jwt().jwt(j->j.subject("announcement-guardian"));
        var member=jwt().jwt(j->j.subject("announcement-member"));
        String school="/api/v1/schools/"+B, notices=school+"/announcements", mine=school+"/my-announcements";
        mvc.perform(get(notices).with(manager)).andExpect(status().isForbidden());
        UUID year=UUID.randomUUID(), cls=UUID.randomUUID(), other=UUID.randomUUID(), student=UUID.randomUUID(), role=UUID.randomUUID();
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
            var sql=c.createStatement()) {
            sql.execute("""
                insert into role_permission values ('%1$s','%2$s','announcements.manage'),('%1$s','%2$s','schools.modules.manage') on conflict do nothing;
                insert into school_module_setting(school_id,module_key,enabled,revision) values ('%1$s','announcements',true,1);
                insert into school_membership(school_id,subject) values
                  ('%1$s','announcement-teacher'),('%1$s','announcement-learner'),('%1$s','announcement-guardian'),('%1$s','announcement-member');
                insert into academic_year(school_id,id,label,starts_on,ends_on) values
                  ('%1$s','%3$s','Synthetic notices year',current_date-5,current_date+90);
                insert into academic_class(school_id,year_id,id,label,section) values
                  ('%1$s','%3$s','%4$s','Synthetic notices class','A'),('%1$s','%3$s','%5$s','Synthetic unrelated class','B');
                insert into school_role(school_id,id,label) values ('%1$s','%7$s','Synthetic Notice Author');
                insert into role_permission values ('%1$s','%7$s','announcements.manage');
                insert into membership_role values ('%1$s','announcement-teacher','%7$s');
                insert into class_staff values ('%1$s','%3$s','%4$s','announcement-teacher',false);
                insert into student(school_id,id,student_number,display_name) values ('%1$s','%6$s','ZZ-ANNOUNCEMENT-STUDENT','Synthetic Notice Learner');
                insert into student_placement(school_id,year_id,student_id,class_id) values ('%1$s','%3$s','%6$s','%4$s');
                insert into student_account(school_id,student_id,subject) values ('%1$s','%6$s','announcement-learner');
                insert into guardian_relationship(school_id,student_id,subject) values ('%1$s','%6$s','announcement-guardian');
                """.formatted(B,MANAGER,year,cls,other,student,role));
        }
        try {
            String child=mine+"/children/"+student;
            mvc.perform(get(mine+"/capabilities").with(member)).andExpect(status().isOk()).andExpect(jsonPath("$.enabled").value(true));
            mvc.perform(get(notices+"/capabilities").with(staff)).andExpect(status().isOk())
                .andExpect(jsonPath("$.schoolWideManage").value(false));
            String global="""
                {"title":"Test term welcome","body":"Welcome to the synthetic school."}
                """;
            mvc.perform(post(notices).with(staff).contentType(MediaType.APPLICATION_JSON).content(global)).andExpect(status().isForbidden());
            String published="""
                {"state":"PUBLISHED","expectedRevision":0}
                """;
            String general=id(mvc.perform(post(notices).with(manager).contentType(MediaType.APPLICATION_JSON).content(global))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
            mvc.perform(put(notices+"/"+general+"/publication").with(manager).contentType(MediaType.APPLICATION_JSON).content(published))
                .andExpect(status().isOk());
            String scoped="""
                {"yearId":"%s","classId":"%s","title":"Synthetic class activity","body":"Bring a notebook."}
                """.formatted(year,cls);
            mvc.perform(post(notices).with(staff).contentType(MediaType.APPLICATION_JSON).content(scoped.replace(cls.toString(),other.toString())))
                .andExpect(status().isForbidden());
            String exact=id(mvc.perform(post(notices).with(staff).contentType(MediaType.APPLICATION_JSON).content(scoped))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
            mvc.perform(get(notices+"/"+exact).with(staff)).andExpect(status().isNotFound());
            mvc.perform(get(child).with(guardian)).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1));
            String edit="""
                {"title":"Private class notice","body":"Bring a blue notebook.","expectedRevision":0}
                """;
            mvc.perform(put(notices+"/"+exact+"/draft").with(staff).param("year",year.toString()).param("schoolClass",cls.toString())
                .contentType(MediaType.APPLICATION_JSON).content(edit)).andExpect(status().isOk());
            String publish=notices+"/"+exact+"/publication";
            mvc.perform(put(publish).with(staff).param("year",year.toString()).param("schoolClass",cls.toString())
                .contentType(MediaType.APPLICATION_JSON).content(published)).andExpect(status().isConflict());
            String reviewedPublication=published.replace(":0",":1");
            mvc.perform(get(school+"/my-classes").with(staff)).andExpect(status().isOk())
                .andExpect(jsonPath("$[0].yearId").value(year.toString()))
                .andExpect(jsonPath("$[0].classId").value(cls.toString()));
            mvc.perform(put(publish).with(staff).param("year",year.toString()).param("schoolClass",other.toString())
                .contentType(MediaType.APPLICATION_JSON).content(reviewedPublication)).andExpect(status().isForbidden());
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var sql=c.createStatement()) {
                sql.execute("delete from class_staff where school_id='"+B+"' and class_id='"+cls+"' and subject='announcement-teacher'");
                try {
                    mvc.perform(put(publish).with(staff).param("year",year.toString()).param("schoolClass",cls.toString())
                        .contentType(MediaType.APPLICATION_JSON).content(reviewedPublication)).andExpect(status().isForbidden());
                    mvc.perform(get(child).with(guardian)).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1));
                } finally {
                    sql.execute("insert into class_staff values ('"+B+"','"+year+"','"+cls+"','announcement-teacher',false)");
                }
            }
            mvc.perform(put(publish).with(staff).param("year",year.toString()).param("schoolClass",cls.toString())
                .contentType(MediaType.APPLICATION_JSON).content(reviewedPublication)).andExpect(status().isOk())
                .andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.id").value(exact)).andExpect(jsonPath("$.state").value("PUBLISHED"))
                .andExpect(jsonPath("$.revision").value(2));
            mvc.perform(put(publish).with(staff).param("year",year.toString()).param("schoolClass",cls.toString())
                .contentType(MediaType.APPLICATION_JSON).content(reviewedPublication)).andExpect(status().isConflict());
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var sql=c.createStatement();
                var count=sql.executeQuery("select count(*) from audit_event where school_id='"+B+"' and action='announcements.published' and resource_id='"+exact+"'")) {
                assertThat(count.next()).isTrue();
                assertThat(count.getLong(1)).isEqualTo(1);
            }
            mvc.perform(get(child).with(guardian)).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.length()").value(2)).andExpect(jsonPath("$[0].classId").doesNotExist())
                .andExpect(jsonPath("$[?(@.audience == 'CLASS')].body").value(org.hamcrest.Matchers.hasItem("Bring a blue notebook.")));
            mvc.perform(get(mine).with(learner)).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(2));
            mvc.perform(get(mine).with(guardian)).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1));
            mvc.perform(get(mine).with(member)).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1));
            mvc.perform(get(child.replace(student.toString(),UUID.randomUUID().toString())).with(guardian)).andExpect(status().isNotFound());
            mvc.perform(get(mine.replace(B.toString(),A.toString())).with(learner)).andExpect(status().isForbidden());
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var sql=c.createStatement()) {
                sql.execute("update guardian_relationship set revoked_at=now() where school_id='"+B+"' and subject='announcement-guardian'");
            }
            mvc.perform(get(child).with(guardian)).andExpect(status().isNotFound());
            mvc.perform(put(publish).with(staff).param("year",year.toString()).param("schoolClass",cls.toString())
                .contentType(MediaType.APPLICATION_JSON).content(published.replace("PUBLISHED","WITHDRAWN").replace(":0",":2")))
                .andExpect(status().isOk());
            mvc.perform(get(mine).with(learner)).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1));
        } finally {
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var sql=c.createStatement()) {
                sql.execute("delete from school_module_setting where school_id='"+B+"' and module_key='announcements'");
                sql.execute("delete from role_permission where school_id='"+B+"' and role_id='"+MANAGER+"' and permission in ('announcements.manage','schools.modules.manage')");
            }
        }
    }

    @Test
    void transportRoutePlansStayPrivateAndFreezePublishedSchedules() throws Exception {
        var manager=jwt().jwt(j->j.subject("academics-manager"));
        var reader=jwt().jwt(j->j.subject("transport-route-reader"));
        var elsewhere=jwt().jwt(j->j.subject("writer"));
        String school="/api/v1/schools/"+B+"/transport", routes=school+"/routes";
        mvc.perform(get(routes).with(manager)).andExpect(status().isForbidden());
        UUID role=UUID.randomUUID();
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
            var sql=c.createStatement()) {
            sql.execute("""
                insert into role_permission values ('%1$s','%2$s','transport.routes.manage'),('%1$s','%2$s','transport.assignments.manage');
                insert into school_module_setting(school_id,module_key,enabled,revision) values ('%1$s','transport',true,1);
                insert into school_membership(school_id,subject) values ('%1$s','transport-route-reader');
                insert into school_role(school_id,id,label) values ('%1$s','%3$s','Synthetic Transport Reader');
                insert into role_permission values ('%1$s','%3$s','transport.routes.read');
                insert into membership_role values ('%1$s','transport-route-reader','%3$s');
                """.formatted(B,MANAGER,role));
        }
        try {
            mvc.perform(get(school+"/route-capabilities").with(reader)).andExpect(status().isOk())
                .andExpect(jsonPath("$.canManage").value(false)).andExpect(jsonPath("$.timezone").isString());
            mvc.perform(get(routes).with(elsewhere)).andExpect(status().isForbidden());
            mvc.perform(get(routes.replace(B.toString(),A.toString())).with(manager)).andExpect(status().isForbidden());
            String create="{\"code\":\"test-bus42\",\"label\":\"Synthetic Bus Route\"}";
            mvc.perform(post(routes).with(reader).contentType(MediaType.APPLICATION_JSON).content(create)).andExpect(status().isForbidden());
            String route=id(mvc.perform(post(routes).with(manager).contentType(MediaType.APPLICATION_JSON).content(create))
                .andExpect(status().isCreated()).andExpect(jsonPath("$.code").value("TEST-BUS42"))
                .andReturn().getResponse().getContentAsString());
            mvc.perform(post(routes).with(manager).contentType(MediaType.APPLICATION_JSON).content(create.replace("test-bus42","TEST-BUS42")))
                .andExpect(status().isConflict());
            String path=routes+"/"+route, publication=path+"/publication", stops=path+"/stops";
            mvc.perform(get(path).with(reader)).andExpect(status().isNotFound());
            mvc.perform(get(routes).with(reader)).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
            String release="{\"state\":\"PUBLISHED\",\"expectedRevision\":0}";
            mvc.perform(put(publication).with(manager).contentType(MediaType.APPLICATION_JSON).content(release))
                .andExpect(status().isConflict());
            String stop="{\"label\":\"Synthetic Stop\",\"pickup\":\"07:45\",\"expectedRevision\":0}";
            mvc.perform(post(stops).with(manager).contentType(MediaType.APPLICATION_JSON).content(stop.replace("07:45","24:00")))
                .andExpect(status().isBadRequest());
            String exact=id(mvc.perform(post(stops).with(manager).contentType(MediaType.APPLICATION_JSON).content(stop))
                .andExpect(status().isCreated()).andExpect(jsonPath("$.position").value(1))
                .andReturn().getResponse().getContentAsString());
            mvc.perform(post(stops).with(manager).contentType(MediaType.APPLICATION_JSON).content(stop))
                .andExpect(status().isConflict());
            mvc.perform(put(stops+"/"+exact).with(manager).contentType(MediaType.APPLICATION_JSON)
                .content(stop.replace("07:45","08:05").replace(":0}",":1}")))
                .andExpect(status().isOk()).andExpect(jsonPath("$.pickup").value("08:05"));
            mvc.perform(put(publication).with(manager).contentType(MediaType.APPLICATION_JSON).content(release.replace(":0}",":2}")))
                .andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(3));
            mvc.perform(get(path).with(reader)).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.stops[0].pickup").value("08:05")).andExpect(jsonPath("$.stops[0].studentId").doesNotExist())
                .andExpect(jsonPath("$.stops[0].coordinates").doesNotExist());
            mvc.perform(post(stops).with(manager).contentType(MediaType.APPLICATION_JSON).content(stop.replace(":0}",":3}")))
                .andExpect(status().isConflict());
            verifyTransportScope(school,route,exact,manager,reader);
            verifyTransportSupervisorScope(school,route,manager);
            verifyTransportTripSnapshots(school,route,exact,manager);
            mvc.perform(put(publication).with(manager).contentType(MediaType.APPLICATION_JSON)
                .content(release.replace("PUBLISHED","ARCHIVED").replace(":0}",":3}"))).andExpect(status().isOk());
            mvc.perform(get(path).with(reader)).andExpect(status().isNotFound());
            mvc.perform(get(path).with(manager)).andExpect(status().isOk()).andExpect(jsonPath("$.route.state").value("ARCHIVED"));
        } finally {
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var sql=c.createStatement()) {
                sql.execute("delete from school_module_setting where school_id='"+B+"' and module_key='transport'");
                sql.execute("delete from role_permission where school_id='"+B+"' and role_id='"+MANAGER+"' and permission in ('transport.routes.manage','transport.assignments.manage')");
            }
        }
    }

    private void verifyTransportTripSnapshots(String transport,String route,String stop,
             org.springframework.test.web.servlet.request.RequestPostProcessor manager) throws Exception {
        String school=transport.substring(0,transport.lastIndexOf("/transport"));
        var own=jwt().jwt(j->j.subject("fixture-trip-learner"));
        var guardian=jwt().jwt(j->j.subject("fixture-trip-guardian"));
        var unscoped=jwt().jwt(j->j.subject("synthetic-transport-supervisor"));
        UUID year=UUID.randomUUID(), cls=UUID.randomUUID(), learner=UUID.randomUUID();
        UUID other=UUID.randomUUID(), otherStop=UUID.randomUUID();
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
            var sql=c.createStatement()) {
            sql.execute("""
                insert into role_permission values ('%1$s','%2$s','transport.trips.manage');
                insert into school_membership(school_id,subject) values ('%1$s','fixture-trip-learner'),('%1$s','fixture-trip-guardian');
                insert into academic_year(school_id,id,label,starts_on,ends_on) values ('%1$s','%3$s','Synthetic trip year',current_date-4,current_date+80);
                insert into academic_class(school_id,year_id,id,label,section) values ('%1$s','%3$s','%4$s','Synthetic trip class','A');
                insert into student(school_id,id,student_number,display_name) values ('%1$s','%5$s','ZZ-TRIP-LEARNER','Synthetic Trip Learner');
                insert into student_placement(school_id,year_id,student_id,class_id) values ('%1$s','%3$s','%5$s','%4$s');
                insert into student_account(school_id,student_id,subject) values ('%1$s','%5$s','fixture-trip-learner');
                insert into guardian_relationship(school_id,student_id,subject) values ('%1$s','%5$s','fixture-trip-guardian');
                insert into transport_route(school_id,id,code,label,state) values ('%1$s','%6$s','SYN-NEXT','Synthetic reassigned route','PUBLISHED');
                insert into transport_stop(school_id,route_id,id,position,label,pickup)
                    values ('%1$s','%6$s','%7$s',1,'Synthetic reassigned stop','09:10');
                """.formatted(B,MANAGER,year,cls,learner,other,otherStop));
        }
        try {
            var tz=app.queryForObject("select timezone from school where id=?",String.class,B);
            String today=java.time.LocalDate.now(java.time.ZoneId.of(tz)).toString();
            mvc.perform(get(school+"/my-transport/trip-window").with(own)).andExpect(status().isOk())
                .andExpect(jsonPath("$.schoolToday").value(today))
                .andExpect(jsonPath("$.earliestDay").value(java.time.LocalDate.parse(today).minusDays(31).toString()));
            mvc.perform(get(school.replace(B.toString(),A.toString())+"/my-transport/trip-window").with(own))
                .andExpect(status().isForbidden());
            String assigned=transport+"/students/"+learner+"/assignment";
            String ownFeed=school+"/my-transport/trips", childFeed=school+"/my-transport/children/"+learner+"/trips";
            String selection="""
                {"routeId":"%s","stopId":"%s"}
                """.formatted(route,stop);
            String original=id(mvc.perform(post(assigned).with(manager).contentType(MediaType.APPLICATION_JSON).content(selection))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
            String routeTrips=transport+"/routes/"+route+"/trips", otherTrips=transport+"/routes/"+other+"/trips";
            String create="""
                {"serviceOn":"%s","direction":"PICKUP"}
                """.formatted(today);
            var record=mvc.perform(post(routeTrips).with(manager).contentType(MediaType.APPLICATION_JSON).content(create))
                .andExpect(status().isCreated()).andExpect(jsonPath("$.state").value("READY")).andReturn();
            String first=routeTrips+"/"+id(record.getResponse().getContentAsString());
            mvc.perform(post(routeTrips).with(manager).contentType(MediaType.APPLICATION_JSON).content(create))
                .andExpect(status().isConflict());
            mvc.perform(get(first+"/riders").with(unscoped)).andExpect(status().isForbidden());
            mvc.perform(get(ownFeed).with(own).param("day",today)).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
            String start="""
                {"state":"STARTED","expectedRevision":0}
                """;
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var sql=c.createStatement()) {
                sql.execute("""
                    insert into role_permission(school_id,role_id,permission)
                    select '%1$s',id,'transport.trips.assigned' from school_role where school_id='%1$s' and label='Transport Supervisor';
                    insert into transport_supervisor_grant(school_id,route_id,subject,id)
                    values ('%1$s','%2$s','synthetic-transport-supervisor','%3$s');
                    """.formatted(B,route,UUID.randomUUID()));
            }
            mvc.perform(put(first+"/state").with(manager).contentType(MediaType.APPLICATION_JSON).content(start)).andExpect(status().isOk());
            mvc.perform(put(first+"/state").with(manager).contentType(MediaType.APPLICATION_JSON).content(start)).andExpect(status().isConflict());
            mvc.perform(get(first+"/riders").with(manager)).andExpect(status().isOk()).andExpect(jsonPath("$[0].studentId").value(learner.toString()));
            mvc.perform(put(first+"/riders/"+learner+"/mark").with(manager).contentType(MediaType.APPLICATION_JSON)
                .content("""
                    {"mark":"BOARDED","expectedRevision":0}
                    """)).andExpect(status().isOk()).andExpect(jsonPath("$.mark").value("BOARDED"));
            mvc.perform(put(assigned+"/"+original+"/revoke").with(manager)).andExpect(status().isOk());
            String newAssignment=id(mvc.perform(post(assigned).with(manager).contentType(MediaType.APPLICATION_JSON)
                .content(selection.replace(route,other.toString()).replace(stop,otherStop.toString())))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
            String following=otherTrips+"/"+id(mvc.perform(post(otherTrips).with(manager).contentType(MediaType.APPLICATION_JSON).content(create))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
            mvc.perform(get(transport+"/trip-capabilities").with(unscoped)).andExpect(status().isOk())
                .andExpect(jsonPath("$.canPlan").value(false)).andExpect(jsonPath("$.schoolToday").value(today));
            mvc.perform(get(transport+"/trip-routes").with(unscoped)).andExpect(status().isOk())
                .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].id").value(route));
            mvc.perform(get(first+"/riders").with(unscoped)).andExpect(status().isOk());
            mvc.perform(get(following).with(unscoped)).andExpect(status().isNotFound());
            mvc.perform(post(routeTrips).with(unscoped).contentType(MediaType.APPLICATION_JSON).content(create))
                .andExpect(status().isForbidden());
            mvc.perform(put(following+"/state").with(manager).contentType(MediaType.APPLICATION_JSON).content(start)).andExpect(status().isOk());
            mvc.perform(get(first+"/riders").with(manager)).andExpect(status().isOk())
                .andExpect(jsonPath("$[0].stopLabel").value("Synthetic Stop")).andExpect(jsonPath("$[0].mark").value("BOARDED"));
            mvc.perform(get(following+"/riders").with(manager)).andExpect(status().isOk())
                .andExpect(jsonPath("$[0].stopLabel").value("Synthetic reassigned stop")).andExpect(jsonPath("$[0].mark").value("UNMARKED"));
            mvc.perform(get(childFeed).with(guardian).param("day",today)).andExpect(status().isOk())
                .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.length()").value(2))
                .andExpect(jsonPath("$[?(@.stopLabel == 'Synthetic Stop')].scheduledTime").value(org.hamcrest.Matchers.contains("08:05")))
                .andExpect(jsonPath("$[0].studentId").doesNotExist()).andExpect(jsonPath("$[0].routeId").doesNotExist());
            mvc.perform(get(childFeed.replace(learner.toString(),UUID.randomUUID().toString())).with(guardian).param("day",today)).andExpect(status().isNotFound());
            String archive="""
                {"state":"ARCHIVED","expectedRevision":3}
                """;
            mvc.perform(put(transport+"/routes/"+route+"/publication").with(manager).contentType(MediaType.APPLICATION_JSON).content(archive))
                .andExpect(status().isConflict());
            String end="""
                {"state":"ENDED","expectedRevision":1}
                """;
            mvc.perform(put(first+"/state").with(manager).contentType(MediaType.APPLICATION_JSON).content(end)).andExpect(status().isOk());
            mvc.perform(put(following+"/state").with(manager).contentType(MediaType.APPLICATION_JSON).content(end)).andExpect(status().isOk());
            mvc.perform(put(first+"/riders/"+learner+"/mark").with(manager).contentType(MediaType.APPLICATION_JSON)
                .content("""
                    {"mark":"ABSENT","expectedRevision":1}
                    """)).andExpect(status().isConflict());
            mvc.perform(put(assigned+"/"+newAssignment+"/revoke").with(manager)).andExpect(status().isOk());
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var sql=c.createStatement()) {
                sql.execute("update guardian_relationship set revoked_at=now() where school_id='"+B+"' and subject='fixture-trip-guardian'");
            }
            mvc.perform(get(childFeed).with(guardian).param("day",today)).andExpect(status().isNotFound());
        } finally {
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var sql=c.createStatement()) {
                sql.execute("delete from role_permission where school_id='"+B+"' and role_id='"+MANAGER+"' and permission='transport.trips.manage'");
            }
        }
    }

    private void verifyTransportSupervisorScope(String transport,String route,
             org.springframework.test.web.servlet.request.RequestPostProcessor manager) throws Exception {
        UUID role=UUID.randomUUID(), other=UUID.randomUUID(), otherStop=UUID.randomUUID();
        var supervisor=jwt().jwt(j->j.subject("synthetic-transport-supervisor"));
        String routes=transport+"/routes", exact=routes+"/"+route, grants=exact+"/supervisors";
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
            var sql=c.createStatement()) {
            sql.execute("""
                insert into school_membership(school_id,subject) values ('%1$s','synthetic-transport-supervisor'),('%1$s','transport-ineligible-member');
                insert into school_role(school_id,id,label) values ('%1$s','%2$s','Transport Supervisor');
                insert into role_permission values ('%1$s','%2$s','transport.routes.assigned'),('%1$s','%3$s','transport.supervisors.manage');
                insert into membership_role values ('%1$s','synthetic-transport-supervisor','%2$s');
                insert into transport_route(school_id,id,code,label,state) values ('%1$s','%4$s','SYN-OTHER','Synthetic unrelated route','PUBLISHED');
                insert into transport_stop(school_id,route_id,id,position,label,pickup)
                values ('%1$s','%4$s','%5$s',1,'Synthetic unrelated stop','06:30');
                """.formatted(B,role,MANAGER,other,otherStop));
        }
        try {
            mvc.perform(get(transport+"/route-capabilities").with(supervisor)).andExpect(status().isForbidden());
            mvc.perform(get(routes).with(supervisor)).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
            mvc.perform(get(exact).with(supervisor)).andExpect(status().isNotFound());
            String request="""
                {"subject":"synthetic-transport-supervisor"}
                """;
            mvc.perform(post(grants).with(supervisor).contentType(MediaType.APPLICATION_JSON).content(request)).andExpect(status().isForbidden());
            mvc.perform(post(grants).with(manager).contentType(MediaType.APPLICATION_JSON)
                .content(request.replace("synthetic-transport-supervisor","transport-ineligible-member"))).andExpect(status().isNotFound());
            String grant=id(mvc.perform(post(grants).with(manager).contentType(MediaType.APPLICATION_JSON).content(request))
                .andExpect(status().isCreated()).andExpect(jsonPath("$.active").value(true)).andReturn().getResponse().getContentAsString());
            mvc.perform(get(transport+"/route-capabilities").with(supervisor)).andExpect(status().isOk())
                .andExpect(jsonPath("$.canRead").value(true)).andExpect(jsonPath("$.canManage").value(false));
            mvc.perform(get(routes).with(supervisor)).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1))
                .andExpect(jsonPath("$[0].id").value(route));
            mvc.perform(get(exact).with(supervisor)).andExpect(status().isOk()).andExpect(jsonPath("$.stops[0].pickup").value("08:05"));
            mvc.perform(get(routes+"/"+other).with(supervisor)).andExpect(status().isNotFound());
            mvc.perform(get(exact.replace(B.toString(),A.toString())).with(supervisor)).andExpect(status().isForbidden());
            mvc.perform(get("/api/v1/schools/"+B+"/students").with(supervisor)).andExpect(status().isForbidden());
            mvc.perform(get(transport+"/assignment-route-options").with(supervisor)).andExpect(status().isForbidden());
            mvc.perform(get(grants).with(supervisor)).andExpect(status().isForbidden());
            mvc.perform(post(exact+"/stops").with(supervisor).contentType(MediaType.APPLICATION_JSON)
                .content("""
                    {"label":"Denied stop","pickup":"08:00","expectedRevision":3}
                    """)).andExpect(status().isForbidden());
            mvc.perform(put(grants+"/"+grant+"/revoke").with(manager)).andExpect(status().isOk()).andExpect(jsonPath("$.active").value(false));
            mvc.perform(put(grants+"/"+grant+"/revoke").with(manager)).andExpect(status().isOk()).andExpect(jsonPath("$.active").value(false));
            mvc.perform(get(exact).with(supervisor)).andExpect(status().isNotFound());
            mvc.perform(get(transport+"/route-capabilities").with(supervisor)).andExpect(status().isForbidden());
        } finally {
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var sql=c.createStatement()) {
                sql.execute("delete from role_permission where school_id='"+B+"' and role_id='"+MANAGER+"' and permission='transport.supervisors.manage'");
            }
        }
    }

    private void verifyTransportScope(String transport,String route,String stop,
       org.springframework.test.web.servlet.request.RequestPostProcessor manager,
       org.springframework.test.web.servlet.request.RequestPostProcessor reader) throws Exception {
        var self=jwt().jwt(j->j.subject("transport-verified-learner"));
        var guardian=jwt().jwt(j->j.subject("transport-linked-guardian"));
        String root=transport.substring(0,transport.lastIndexOf("/transport"));
        UUID year=UUID.randomUUID(), cls=UUID.randomUUID(), student=UUID.randomUUID(), unplaced=UUID.randomUUID();
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
            var sql=c.createStatement()) {
            sql.execute("""
                insert into school_membership(school_id,subject) values ('%1$s','transport-verified-learner'),('%1$s','transport-linked-guardian');
                insert into academic_year(school_id,id,label,starts_on,ends_on) values ('%1$s','%2$s','Synthetic transport year',current_date-5,current_date+90);
                insert into academic_class(school_id,year_id,id,label,section) values ('%1$s','%2$s','%3$s','Synthetic transport cohort','A');
                insert into student(school_id,id,student_number,display_name) values
                  ('%1$s','%4$s','ZZ-TRANSPORT-LEARNER','Synthetic Transport Learner'), ('%1$s','%5$s','ZZ-TRANSPORT-UNPLACED','Unplaced Learner');
                insert into student_placement(school_id,year_id,student_id,class_id) values ('%1$s','%2$s','%4$s','%3$s');
                insert into student_account(school_id,student_id,subject) values ('%1$s','%4$s','transport-verified-learner');
                insert into guardian_relationship(school_id,student_id,subject) values ('%1$s','%4$s','transport-linked-guardian');
                """.formatted(B,year,cls,student,unplaced));
        }
        String staff=transport+"/students/"+student+"/assignment";
        String child=root+"/my-transport/children/"+student+"/assignment", mine=root+"/my-transport/assignment";
        String body="""
            {"routeId":"%s","stopId":"%s"}
            """.formatted(route,stop);
        mvc.perform(get(root+"/my-transport/capabilities").with(self)).andExpect(status().isOk())
            .andExpect(jsonPath("$.enabled").value(true));
        mvc.perform(get(transport+"/assignment-capabilities").with(manager)).andExpect(status().isOk());
        String options=transport+"/assignment-route-options";
        mvc.perform(get(options).with(manager)).andExpect(status().isOk()).andExpect(jsonPath("$[0].id").value(route))
            .andExpect(jsonPath("$[0].revision").doesNotExist());
        mvc.perform(get(options).with(reader)).andExpect(status().isForbidden());
        mvc.perform(get(options+"/"+route+"/stops").with(manager)).andExpect(status().isOk())
            .andExpect(jsonPath("$[0].id").value(stop));
        mvc.perform(get(transport+"/students/"+student+"/assignment-options").with(manager)).andExpect(status().isOk())
            .andExpect(jsonPath("$.eligible").value(true));
        mvc.perform(get(transport+"/students/"+unplaced+"/assignment-options").with(manager)).andExpect(status().isOk())
            .andExpect(jsonPath("$.eligible").value(false));
        mvc.perform(get(staff).with(reader)).andExpect(status().isForbidden());
        mvc.perform(get(mine).with(self)).andExpect(status().isNotFound());
        mvc.perform(post(staff.replace(student.toString(),unplaced.toString())).with(manager).contentType(MediaType.APPLICATION_JSON).content(body))
            .andExpect(status().isNotFound());
        mvc.perform(post(staff).with(manager).contentType(MediaType.APPLICATION_JSON).content(body.replace(stop,UUID.randomUUID().toString())))
            .andExpect(status().isNotFound());
        String assignment=id(mvc.perform(post(staff).with(manager).contentType(MediaType.APPLICATION_JSON).content(body))
            .andExpect(status().isCreated()).andExpect(jsonPath("$.active").value(true)).andReturn().getResponse().getContentAsString());
        mvc.perform(post(staff).with(manager).contentType(MediaType.APPLICATION_JSON).content(body)).andExpect(status().isConflict());
        mvc.perform(get(mine).with(self)).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.pickup").value("08:05")).andExpect(jsonPath("$.studentId").doesNotExist())
            .andExpect(jsonPath("$.stopId").doesNotExist()).andExpect(jsonPath("$.routeId").doesNotExist());
        mvc.perform(get(child).with(guardian)).andExpect(status().isOk()).andExpect(jsonPath("$.stopLabel").value("Synthetic Stop"));
        mvc.perform(get(mine).with(guardian)).andExpect(status().isNotFound());
        mvc.perform(get(child.replace(student.toString(),unplaced.toString())).with(guardian)).andExpect(status().isNotFound());
        mvc.perform(put(transport+"/routes/"+route+"/publication").with(manager).contentType(MediaType.APPLICATION_JSON)
            .content("{\"state\":\"ARCHIVED\",\"expectedRevision\":3}")).andExpect(status().isConflict());
        mvc.perform(put(staff+"/"+assignment+"/revoke").with(manager)).andExpect(status().isOk()).andExpect(jsonPath("$.active").value(false));
        mvc.perform(put(staff+"/"+assignment+"/revoke").with(manager)).andExpect(status().isOk()).andExpect(jsonPath("$.active").value(false));
        mvc.perform(get(mine).with(self)).andExpect(status().isNotFound());
        mvc.perform(get(child).with(guardian)).andExpect(status().isNotFound());
    }

    @Test
    void learningCoursesKeepDraftsAndOtherCohortsPrivate() throws Exception {
        var manager=jwt().jwt(j->j.subject("academics-manager"));
        var own=jwt().jwt(j->j.subject("learning-learner"));
        var guardian=jwt().jwt(j->j.subject("learning-guardian"));
        var teacher=jwt().jwt(j->j.subject("learning-teacher"));
        var outsider=jwt().jwt(j->j.subject("writer"));
        String school="/api/v1/schools/"+B, years=school+"/academic-years", mine=school+"/my-learning/courses";
        mvc.perform(get(mine).with(own)).andExpect(status().isForbidden());
        UUID year=UUID.randomUUID(), cls=UUID.randomUUID(), other=UUID.randomUUID(),
            subject=UUID.randomUUID(), student=UUID.randomUUID(), authorRole=UUID.randomUUID();
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
            var sql=c.createStatement()) {
            sql.execute("""
                insert into role_permission values ('%1$s','%2$s','learning.courses.read'),('%1$s','%2$s','learning.courses.manage');
                insert into school_module_setting(school_id,module_key,enabled,revision) values ('%1$s','learning',true,1);
                insert into school_membership(school_id,subject) values ('%1$s','learning-learner'),('%1$s','learning-guardian'),('%1$s','learning-teacher');
                insert into academic_year(school_id,id,label,starts_on,ends_on) values ('%1$s','%3$s','Synthetic learning year',current_date-5,current_date+90);
                insert into academic_class(school_id,year_id,id,label,section) values
                  ('%1$s','%3$s','%4$s','Synthetic learning cohort','A'), ('%1$s','%3$s','%5$s','Synthetic other cohort','B');
                insert into school_role(school_id,id,label) values ('%1$s','%8$s','Synthetic Learning Author');
                insert into role_permission values ('%1$s','%8$s','learning.courses.manage');
                insert into membership_role(school_id,subject,role_id) values ('%1$s','learning-teacher','%8$s');
                insert into class_staff values ('%1$s','%3$s','%4$s','learning-teacher',false);
                insert into academic_subject(school_id,year_id,id,code,label) values ('%1$s','%3$s','%6$s','LMS01','Synthetic learning subject');
                insert into student(school_id,id,student_number,display_name) values ('%1$s','%7$s','ZZ-LEARNING-STUDENT','Synthetic Learning Learner');
                insert into student_placement(school_id,year_id,student_id,class_id) values ('%1$s','%3$s','%7$s','%4$s');
                insert into student_account(school_id,student_id,subject) values ('%1$s','%7$s','learning-learner');
                insert into guardian_relationship(school_id,student_id,subject) values ('%1$s','%7$s','learning-guardian');
                """.formatted(B,MANAGER,year,cls,other,subject,student,authorRole));
        }
        try {
            mvc.perform(get(school+"/my-learning/capabilities").with(own)).andExpect(status().isOk())
                .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.enabled").value(true));
            mvc.perform(get(school+"/learning-capabilities").with(own)).andExpect(status().isForbidden());
            mvc.perform(get(school+"/learning-capabilities").with(manager)).andExpect(status().isOk())
                .andExpect(jsonPath("$.canManage").value(true));
            mvc.perform(get(years+"/"+year+"/classes/"+cls+"/learning-options").with(manager)).andExpect(status().isOk())
                .andExpect(jsonPath("$.classLabel").value("Synthetic learning cohort"))
                .andExpect(jsonPath("$.yearLabel").value("Synthetic learning year"))
                .andExpect(jsonPath("$.subjects[0].id").value(subject.toString()));
            String base=years+"/"+year+"/classes/"+cls+"/learning-courses";
            String otherBase=years+"/"+year+"/classes/"+other+"/learning-courses";
            String child=school+"/my-learning/children/"+student+"/courses";
            String create="""
                {"subjectId":"%s","title":"Synthetic course","summary":"School-scoped plain text"}
                """.formatted(subject);
            mvc.perform(post(base).with(own).contentType(MediaType.APPLICATION_JSON).content(create)).andExpect(status().isForbidden());
            mvc.perform(post(otherBase).with(teacher).contentType(MediaType.APPLICATION_JSON).content(create)).andExpect(status().isForbidden());
            mvc.perform(post(base).with(manager).contentType(MediaType.APPLICATION_JSON).content(create.replace(subject.toString(),UUID.randomUUID().toString())))
                .andExpect(status().isNotFound());
            String id=id(mvc.perform(post(base).with(teacher).contentType(MediaType.APPLICATION_JSON).content(create))
                .andExpect(status().isCreated()).andExpect(jsonPath("$.state").value("DRAFT")).andReturn().getResponse().getContentAsString());
            mvc.perform(get(base+"/"+id).with(manager)).andExpect(status().isOk()).andExpect(jsonPath("$.lessons.length()").value(0));
            mvc.perform(get(otherBase+"/"+id).with(manager)).andExpect(status().isNotFound());
            mvc.perform(get(mine+"/"+id).with(own)).andExpect(status().isNotFound());
            mvc.perform(get(child).with(guardian)).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
            mvc.perform(get(child.replace(student.toString(),UUID.randomUUID().toString())).with(guardian)).andExpect(status().isNotFound());
            mvc.perform(get(child).with(outsider)).andExpect(status().isNotFound());
            String release=base+"/"+id+"/publication";
            mvc.perform(put(release).with(manager).contentType(MediaType.APPLICATION_JSON).content("{\"state\":\"PUBLISHED\",\"expectedRevision\":0}"))
                .andExpect(status().isConflict());
            String lesson="{\"title\":\"Synthetic Lesson\",\"body\":\"Observe and record.\",\"expectedRevision\":0}";
            String lessonId=id(mvc.perform(post(base+"/"+id+"/lessons").with(manager).contentType(MediaType.APPLICATION_JSON).content(lesson))
                .andExpect(status().isCreated()).andExpect(jsonPath("$.position").value(1)).andReturn().getResponse().getContentAsString());
            mvc.perform(post(base+"/"+id+"/lessons").with(manager).contentType(MediaType.APPLICATION_JSON).content(lesson))
                .andExpect(status().isConflict());
            String draft="{\"title\":\"Edited Course\",\"summary\":\"Revised draft.\",\"expectedRevision\":1}";
            mvc.perform(put(base+"/"+id+"/draft").with(teacher).contentType(MediaType.APPLICATION_JSON).content(draft))
                .andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(2));
            mvc.perform(put(base+"/"+id+"/draft").with(manager).contentType(MediaType.APPLICATION_JSON).content(draft))
                .andExpect(status().isConflict());
            String edit=lesson.replace("Synthetic Lesson","Revised Lesson").replace(":0",":2");
            mvc.perform(put(base+"/"+id+"/lessons/"+lessonId).with(manager).contentType(MediaType.APPLICATION_JSON).content(edit))
                .andExpect(status().isOk()).andExpect(jsonPath("$.title").value("Revised Lesson"))
                .andExpect(jsonPath("$.position").value(1));
            mvc.perform(put(release).with(manager).contentType(MediaType.APPLICATION_JSON).content("{\"state\":\"PUBLISHED\",\"expectedRevision\":3}"))
                .andExpect(status().isOk()).andExpect(jsonPath("$.state").value("PUBLISHED"));
            mvc.perform(get(mine+"/"+id).with(own)).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.lessons[0].body").value("Observe and record."));
            mvc.perform(get(child).with(guardian)).andExpect(status().isOk()).andExpect(jsonPath("$[0].id").value(id));
            String progress=mine+"/"+id+"/progress", childProgress=child+"/"+id+"/progress";
            String completion=mine+"/"+id+"/lessons/"+lessonId+"/completion";
            mvc.perform(get(progress).with(own)).andExpect(status().isOk()).andExpect(jsonPath("$.lessonCount").value(1))
                .andExpect(jsonPath("$.completed.length()").value(0));
            mvc.perform(put(completion).with(guardian)).andExpect(status().isNotFound());
            mvc.perform(put(completion.replace(lessonId,UUID.randomUUID().toString())).with(own)).andExpect(status().isNotFound());
            var first=mvc.perform(put(completion).with(own)).andExpect(status().isOk())
                .andExpect(jsonPath("$.lessonId").value(lessonId)).andExpect(jsonPath("$.studentId").doesNotExist())
                .andReturn().getResponse().getContentAsString();
            mvc.perform(put(completion).with(own)).andExpect(status().isOk()).andExpect(content().json(first));
            mvc.perform(get(childProgress).with(guardian)).andExpect(status().isOk())
                .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.completed[0].lessonId").value(lessonId));
            mvc.perform(get(childProgress.replace(student.toString(),UUID.randomUUID().toString())).with(guardian)).andExpect(status().isNotFound());
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var sql=c.createStatement();
                var rows=sql.executeQuery("select count(*) from audit_event where action='learning.lesson.completed' and resource_id='"+lessonId+"'")) {
                rows.next(); assertThat(rows.getLong(1)).isEqualTo(1);
                sql.execute("update guardian_relationship set revoked_at=now() where school_id='"+B+"' and subject='learning-guardian'");
            }
            mvc.perform(get(childProgress).with(guardian)).andExpect(status().isNotFound());
            mvc.perform(get(mine).with(guardian)).andExpect(status().isNotFound());
            mvc.perform(post(base+"/"+id+"/lessons").with(manager).contentType(MediaType.APPLICATION_JSON).content(lesson.replace(":0",":4")))
                .andExpect(status().isConflict());
            mvc.perform(put(base+"/"+id+"/lessons/"+lessonId).with(manager).contentType(MediaType.APPLICATION_JSON).content(edit.replace(":2",":4")))
                .andExpect(status().isConflict());
            mvc.perform(put(release).with(manager).contentType(MediaType.APPLICATION_JSON).content("{\"state\":\"ARCHIVED\",\"expectedRevision\":4}"))
                .andExpect(status().isOk()).andExpect(jsonPath("$.state").value("ARCHIVED"));
            mvc.perform(get(mine+"/"+id).with(own)).andExpect(status().isNotFound());
            mvc.perform(get(progress).with(own)).andExpect(status().isNotFound());
            mvc.perform(put(completion).with(own)).andExpect(status().isNotFound());
            mvc.perform(get(child+"/"+id).with(guardian)).andExpect(status().isNotFound());
        } finally {
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var sql=c.createStatement()) {
                sql.execute("delete from school_module_setting where school_id='"+B+"' and module_key='learning'");
                sql.execute("delete from role_permission where school_id='"+B+"' and role_id='"+MANAGER+"' and permission in ('learning.courses.read','learning.courses.manage')");
            }
        }
    }

    @Test
    void schoolLibraryCatalogPublishesScopedInventoryWithoutAccessionDetails() throws Exception {
        var librarian=jwt().jwt(j->j.subject("academics-manager"));
        var member=jwt().jwt(j->j.subject("library-browser"));
        var outsider=jwt().jwt(j->j.subject("writer"));
        String school="/api/v1/schools/"+B, books=school+"/library/books", catalog=school+"/my-library";
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
            System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
            var sql=c.createStatement()) {
            sql.execute("""
                insert into school_membership(school_id,subject) values ('%1$s','library-browser');
                insert into role_permission values ('%1$s','%2$s','library.read'),('%1$s','%2$s','library.manage'),
                    ('%1$s','%2$s','schools.modules.manage');
                """.formatted(B,MANAGER));
        }
        try {
            String draft="{\"title\":\"Synthetic reference book\",\"author\":\"Synthetic author\",\"isbn\":\"0-000-00000-0\"}";
            mvc.perform(get(books).with(member)).andExpect(status().isForbidden());
            mvc.perform(get(catalog).with(outsider)).andExpect(status().isForbidden());
            mvc.perform(get(catalog+"/capability").with(member)).andExpect(status().isOk()).andExpect(jsonPath("$.enabled").value(true));
            mvc.perform(post(books).with(librarian).contentType(MediaType.APPLICATION_JSON)
                .content(draft.replace("0-000-00000-0","9780000000009"))).andExpect(status().isBadRequest());
            String book=id(mvc.perform(post(books).with(librarian).contentType(MediaType.APPLICATION_JSON).content(draft))
                .andExpect(status().isCreated()).andExpect(jsonPath("$.isbn").value("9780000000002"))
                .andExpect(jsonPath("$.state").value("DRAFT")).andReturn().getResponse().getContentAsString());
            mvc.perform(post(books).with(librarian).contentType(MediaType.APPLICATION_JSON)
                .content(draft.replace("0-000-00000-0","9780000000002"))).andExpect(status().isConflict());
            mvc.perform(get(catalog).with(member)).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
            mvc.perform(get(books+"/"+book).with(librarian)).andExpect(status().isOk()).andExpect(jsonPath("$.state").value("DRAFT"));
            mvc.perform(get(books+"/"+book).with(member)).andExpect(status().isForbidden());
            String copies=books+"/"+book+"/copies";
            String accession="{\"accessionCode\":\"qa-ref-1\"}";
            String first=id(mvc.perform(post(copies).with(librarian).contentType(MediaType.APPLICATION_JSON).content(accession))
                .andExpect(status().isCreated()).andExpect(jsonPath("$.accessionCode").value("QA-REF-1"))
                .andReturn().getResponse().getContentAsString());
            mvc.perform(post(copies).with(librarian).contentType(MediaType.APPLICATION_JSON).content(accession))
                .andExpect(status().isConflict());
            mvc.perform(post(copies).with(librarian).contentType(MediaType.APPLICATION_JSON)
                .content("{\"accessionCode\":\"QA-REF-2\"}")).andExpect(status().isCreated());
            String state=books+"/"+book+"/state", publish="{\"state\":\"PUBLISHED\",\"expectedRevision\":0}";
            mvc.perform(put(state).with(member).contentType(MediaType.APPLICATION_JSON).content(publish)).andExpect(status().isForbidden());
            mvc.perform(put(state).with(librarian).contentType(MediaType.APPLICATION_JSON).content(publish))
                .andExpect(status().isOk()).andExpect(jsonPath("$.activeCopies").value(2));
            mvc.perform(get(catalog).with(member).param("search","synthetic")).andExpect(status().isOk())
                .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.length()").value(1))
                .andExpect(jsonPath("$[0].activeCopies").value(2)).andExpect(jsonPath("$[0].title").value("Synthetic reference book"))
                .andExpect(jsonPath("$[0].accessionCode").doesNotExist()).andExpect(jsonPath("$[0].state").doesNotExist());
            mvc.perform(get(catalog).with(member).param("after",book)).andExpect(status().isOk())
                .andExpect(jsonPath("$.length()").value(0));
            mvc.perform(get(copies).with(member)).andExpect(status().isForbidden());
            verifyLibraryLoanLifecycle(school,book,first,librarian,member);
            String retirement=copies+"/"+first+"/retire", revision="{\"expectedRevision\":0}";
            mvc.perform(put(retirement).with(member).contentType(MediaType.APPLICATION_JSON).content(revision))
                .andExpect(status().isForbidden());
            mvc.perform(post(copies+"/lookup").with(librarian).contentType(MediaType.APPLICATION_JSON)
                .content("{\"accessionCode\":\"QA-REF-1\"}")).andExpect(status().isOk())
                .andExpect(jsonPath("$.bookId").value(book)).andExpect(jsonPath("$.status").value("ACTIVE"))
                .andExpect(jsonPath("$.revision").value(0));
            mvc.perform(put(retirement).with(librarian).contentType(MediaType.APPLICATION_JSON).content(revision))
                .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.id").value(first)).andExpect(jsonPath("$.accessionCode").value("QA-REF-1"))
                .andExpect(jsonPath("$.status").value("RETIRED")).andExpect(jsonPath("$.revision").value(1));
            mvc.perform(get(catalog).with(member)).andExpect(status().isOk()).andExpect(jsonPath("$[0].activeCopies").value(1));
            mvc.perform(put(state).with(librarian).contentType(MediaType.APPLICATION_JSON)
                .content(publish.replace("PUBLISHED","ARCHIVED"))).andExpect(status().isConflict());
            mvc.perform(put(state).with(librarian).contentType(MediaType.APPLICATION_JSON)
                .content("{\"state\":\"ARCHIVED\",\"expectedRevision\":1}")).andExpect(status().isOk());
            mvc.perform(get(catalog).with(member)).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
            mvc.perform(post(copies).with(librarian).contentType(MediaType.APPLICATION_JSON)
                .content("{\"accessionCode\":\"QA-REF-3\"}")).andExpect(status().isConflict());
            var module=school+"/modules/library";
            mvc.perform(put(module).with(librarian).contentType(MediaType.APPLICATION_JSON)
                .content("{\"enabled\":false,\"expectedRevision\":0}")).andExpect(status().isOk());
            mvc.perform(get(catalog).with(member)).andExpect(status().isForbidden());
            mvc.perform(get(catalog+"/capability").with(member)).andExpect(status().isForbidden());
            mvc.perform(get(books).with(librarian)).andExpect(status().isForbidden());
            mvc.perform(put(module).with(librarian).contentType(MediaType.APPLICATION_JSON)
                .content("{\"enabled\":true,\"expectedRevision\":1}")).andExpect(status().isOk());
            mvc.perform(get(copies).with(librarian)).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(2));
            assertThat(app.queryForObject("select count(*) from library_book",Long.class)).isZero();
            assertThat(app.queryForObject("select count(*) from library_copy",Long.class)).isZero();
        } finally {
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
                System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var sql=c.createStatement()) {sql.execute("delete from role_permission where school_id='"+B+"' and role_id='"+MANAGER
                    +"' and permission in ('library.read','library.manage','schools.modules.manage')");}
        }
    }

    private void verifyLibraryLoanLifecycle(String school,String book,String copy,
            org.springframework.test.web.servlet.request.RequestPostProcessor staff,
            org.springframework.test.web.servlet.request.RequestPostProcessor ordinary) throws Exception {
        String loans=school+"/library/loans";
        var self=jwt().jwt(j->j.subject("library-student-self"));
        var parent=jwt().jwt(j->j.subject("library-student-guardian"));
        mvc.perform(get(loans).with(staff)).andExpect(status().isForbidden());
        String capabilities=school+"/library/loan-capabilities", lendable=school+"/library/lendable-copies";
        mvc.perform(get(capabilities).with(staff)).andExpect(status().isForbidden());
        mvc.perform(get(lendable).with(ordinary)).andExpect(status().isForbidden());
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
            System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
            var sql=c.createStatement()) {
            sql.execute("""
                insert into role_permission values ('%1$s','%2$s','library.loans.read'),('%1$s','%2$s','library.loans.manage');
                insert into school_membership(school_id,subject) values ('%1$s','library-student-self'),('%1$s','library-student-guardian');
                """.formatted(B,MANAGER));
        }
        try {
            String timezone=app.queryForObject("select timezone from school where id=?",String.class,B);
            var day=java.time.LocalDate.now(java.time.ZoneId.of(timezone));
            mvc.perform(get(capabilities).with(staff)).andExpect(status().isOk())
                .andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.canRead").value(true)).andExpect(jsonPath("$.canIssue").value(true))
                .andExpect(jsonPath("$.schoolToday").value(day.toString()));
            mvc.perform(get(lendable).with(staff)).andExpect(status().isOk())
                .andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$[?(@.copyId == '%s')].bookId".formatted(copy)).value(org.hamcrest.Matchers.hasItem(book)))
                .andExpect(jsonPath("$[0].studentId").doesNotExist());
            mvc.perform(get(lendable).with(staff).param("search","never-matching-copy")).andExpect(status().isOk())
                .andExpect(jsonPath("$.length()").value(0));
            String years=school+"/academic-years";
            String year=id(mvc.perform(post(years).with(staff).contentType(MediaType.APPLICATION_JSON)
                .content("""
                    {"label":"Synthetic library circulation year","startsOn":"%s","endsOn":"%s"}
                    """.formatted(day.minusDays(5),day.plusDays(90))))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
            String cls=id(mvc.perform(post(years+"/"+year+"/classes").with(staff).contentType(MediaType.APPLICATION_JSON)
                .content("{\"label\":\"Synthetic library cohort\",\"section\":\"L\"}"))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
            String student=id(mvc.perform(post(school+"/students").with(staff).contentType(MediaType.APPLICATION_JSON)
                .content("{\"studentNumber\":\"ZZ-LIBRARY-CIRCULATION\",\"displayName\":\"Synthetic Library Borrower\"}"))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString());
            mvc.perform(put(years+"/"+year+"/students/"+student+"/placement").with(staff).contentType(MediaType.APPLICATION_JSON)
                .content("{\"classId\":\""+cls+"\"}")).andExpect(status().isOk());
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
                System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var sql=c.createStatement()) {
                sql.execute("""
                    insert into student_account(school_id,student_id,subject) values ('%1$s','%2$s','library-student-self');
                    insert into guardian_relationship(school_id,student_id,subject) values ('%1$s','%2$s','library-student-guardian');
                    """.formatted(B,UUID.fromString(student)));
            }
            mvc.perform(get(school+"/library/borrowers").with(staff).param("search","Synthetic Library Borrower")).andExpect(status().isOk())
                .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].studentId").value(student))
                .andExpect(jsonPath("$[0].studentNumber").doesNotExist());
            String catalog=school+"/my-library";
            String form=school+"/library/books/"+book+"/copies/"+copy;
            String operation=UUID.randomUUID().toString();
            String request="""
                {"operationId":"%s","studentId":"%s","dueOn":"%s"}
                """.formatted(operation,student,day.plusDays(14));
            mvc.perform(post(form+"/loans").with(ordinary).contentType(MediaType.APPLICATION_JSON).content(request)).andExpect(status().isForbidden());
            mvc.perform(post(form+"/loans").with(staff).contentType(MediaType.APPLICATION_JSON)
                .content(request.replace(day.plusDays(14).toString(),day.minusDays(1).toString()))).andExpect(status().isBadRequest());
            String loan=id(mvc.perform(post(form+"/loans").with(staff).contentType(MediaType.APPLICATION_JSON).content(request))
                .andExpect(status().isCreated()).andExpect(jsonPath("$.studentName").value("Synthetic Library Borrower"))
                .andExpect(jsonPath("$.operationId").doesNotExist()).andReturn().getResponse().getContentAsString());
            mvc.perform(post(form+"/loans").with(staff).contentType(MediaType.APPLICATION_JSON).content(request))
                .andExpect(status().isOk()).andExpect(jsonPath("$.id").value(loan));
            mvc.perform(post(form+"/loans").with(staff).contentType(MediaType.APPLICATION_JSON)
                .content(request.replace(operation,UUID.randomUUID().toString()))).andExpect(status().isConflict());
            mvc.perform(get(catalog).with(ordinary)).andExpect(status().isOk()).andExpect(jsonPath("$[0].activeCopies").value(2))
                .andExpect(jsonPath("$[0].availableCopies").value(1));
            mvc.perform(get(lendable).with(staff)).andExpect(status().isOk())
                .andExpect(jsonPath("$[?(@.copyId == '%s')]".formatted(copy)).isEmpty());
            mvc.perform(put(form+"/retire").with(staff).contentType(MediaType.APPLICATION_JSON)
                .content("{\"expectedRevision\":0}")).andExpect(status().isConflict());
            mvc.perform(put(school+"/library/books/"+book+"/state").with(staff).contentType(MediaType.APPLICATION_JSON)
                .content("{\"state\":\"ARCHIVED\",\"expectedRevision\":1}")).andExpect(status().isConflict());
            String own=catalog+"/loans", child=own+"/children/"+student;
            mvc.perform(get(own).with(ordinary)).andExpect(status().isNotFound());
            mvc.perform(get(own).with(self)).andExpect(status().isOk()).andExpect(jsonPath("$[0].cursor").value(loan))
                .andExpect(jsonPath("$[0].dueOn").value(day.plusDays(14).toString())).andExpect(jsonPath("$[0].studentId").doesNotExist())
                .andExpect(jsonPath("$[0].accessionCode").doesNotExist());
            mvc.perform(get(child).with(parent)).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.length()").value(1));
            mvc.perform(get(child.replace(student,UUID.randomUUID().toString())).with(parent)).andExpect(status().isNotFound());
            mvc.perform(put(loans+"/"+loan+"/return").with(ordinary)).andExpect(status().isForbidden());
            mvc.perform(put(loans+"/"+loan+"/return").with(staff)).andExpect(status().isOk()).andExpect(jsonPath("$.returnedOn").value(day.toString()));
            mvc.perform(put(loans+"/"+loan+"/return").with(staff)).andExpect(status().isOk()).andExpect(jsonPath("$.returnedOn").value(day.toString()));
            mvc.perform(get(catalog).with(ordinary)).andExpect(status().isOk()).andExpect(jsonPath("$[0].availableCopies").value(2));
            mvc.perform(get(lendable).with(staff)).andExpect(status().isOk())
                .andExpect(jsonPath("$[?(@.copyId == '%s')].bookId".formatted(copy)).value(org.hamcrest.Matchers.hasItem(book)));
            mvc.perform(get(child).with(parent)).andExpect(status().isOk()).andExpect(jsonPath("$[0].returnedOn").value(day.toString()));
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
                System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var sql=c.createStatement()) {
                sql.execute("update guardian_relationship set revoked_at=now() where school_id='"+B+"' and subject='library-student-guardian'");
                try(var count=sql.executeQuery("select count(*) from audit_event where action='library.loan.returned' and resource_id='"+loan+"'")) {
                    count.next(); assertThat(count.getLong(1)).isEqualTo(1);
                }
            }
            mvc.perform(get(child).with(parent)).andExpect(status().isNotFound());
            mvc.perform(get(own).with(self)).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1));
            assertThat(app.queryForObject("select count(*) from library_loan",Long.class)).isZero();
        } finally {
            try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
                System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
                var sql=c.createStatement()) {sql.execute("delete from role_permission where school_id='"+B+"' and role_id='"+MANAGER
                    +"' and permission in ('library.loans.read','library.loans.manage')");}
        }
    }

    private static String id(String json) throws Exception {
        return new com.fasterxml.jackson.databind.ObjectMapper().readTree(json).get("id").asText();
    }
}
