package com.eduverse;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.lang.reflect.Proxy;
import java.time.OffsetDateTime;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.web.server.ResponseStatusException;

/** Exact service-call and receipt contract; no HTTP, database, authentication or transaction simulation. */
final class AdmissionEnrollmentReplayContractTest {
    private static final UUID SCHOOL = new UUID(0, 31);
    private static final UUID CASE = new UUID(0, 32);
    private static final String ACTOR = "synthetic-registrar";
    private static final String NUMBER = "QA-EXACT-ENROLLMENT";
    private static final String APPLICANT = "Synthetic Admitted Applicant";
    private static final OffsetDateTime ENROLLED_AT = OffsetDateTime.parse("2026-11-28T14:05:00Z");

    private static final List<String> GRANTS = List.of("admissions.read", "admissions.enroll", "students.create");
    private static final List<String> LOCKED_CASE = List.of("scope", "current enrollment grants", "locked case");
    private static final List<String> CANDIDATE = List.of("scope", "current enrollment grants", "locked case",
            "current enrollment grants", "candidate", "current enrollment grants");
    private static final List<String> REPLAY = List.of("scope", "current enrollment grants", "locked case",
            "current enrollment grants", "candidate", "current enrollment grants", "receipt", "current enrollment grants",
            "candidate", "receipt", "current enrollment grants");

    @Test void originalAdmittedCaseCreatesOneLearnerAndExactReplayPreservesTheFirstReceipt() {
        var fixture = new RecordedJdbc();
        var request = new EnrollAdmission(NUMBER, 2L);
        var initial = fixture.service.enroll(ACTOR, SCHOOL, CASE, request);

        assertEquals(new AdmissionEnrollment(CASE, fixture.learner, NUMBER, ENROLLED_AT), initial);
        assertEquals(List.of("scope", "current enrollment grants", "locked case",
                "current enrollment grants", "candidate", "current enrollment grants", "receipt", "current enrollment grants",
                "require students.create", "scope", "new learner", "learner audit", "case link", "enrollment audit",
                "candidate", "receipt", "current enrollment grants"), fixture.calls);

        fixture.calls.clear();
        assertEquals(initial, fixture.service.enroll(ACTOR, SCHOOL, CASE, request));
        assertEquals(REPLAY, fixture.calls);
        assertEquals(initial, fixture.saved);
    }

    @Test void staleApprovedEnrollmentRetryCannotReadOrReplaceTheExistingReceipt() {
        var fixture = new RecordedJdbc();
        var exact = new EnrollAdmission(NUMBER, 2L);
        var initial = fixture.service.enroll(ACTOR, SCHOOL, CASE, exact);
        fixture.calls.clear();

        var stale = assertThrows(ResponseStatusException.class,
                () -> fixture.service.enroll(ACTOR, SCHOOL, CASE, new EnrollAdmission(NUMBER, 1L)));

        assertEquals(HttpStatus.CONFLICT, stale.getStatusCode());
        assertEquals(CANDIDATE, fixture.calls);
        assertEquals(initial, fixture.saved);
        fixture.calls.clear();
        assertEquals(initial, fixture.service.enroll(ACTOR, SCHOOL, CASE, exact));
        assertEquals(REPLAY, fixture.calls);
    }

    @Test void unadmittedCaseCannotCreateLearnerOrStampAnyReceipt() {
        var fixture = new RecordedJdbc();
        fixture.outcome = "OPEN";
        var denied = assertThrows(ResponseStatusException.class,
            () -> fixture.service.enroll(ACTOR,SCHOOL,CASE,new EnrollAdmission(NUMBER,2L)));
        assertEquals(HttpStatus.UNPROCESSABLE_ENTITY,denied.getStatusCode());
        assertEquals(CANDIDATE,fixture.calls);
        assertNull(fixture.learner);
        assertNull(fixture.saved);
    }

    @Test void freshScopeDenialPrecedesLearnerCreationAndReceiptDisclosure() {
        var request = new EnrollAdmission(NUMBER, 2L);
        for (boolean alreadyEnrolled : List.of(false, true)) {
            for (int i = 0; i < GRANTS.size(); i++) {
                var fixture = new RecordedJdbc();
                AdmissionEnrollment prior = alreadyEnrolled ? fixture.service.enroll(ACTOR, SCHOOL, CASE, request) : null;
                UUID originalLearner = fixture.learner;
                fixture.calls.clear();
                fixture.deniedAfterRead = GRANTS.get(i);

                var denied = assertThrows(ResponseStatusException.class,
                        () -> fixture.service.enroll(ACTOR, SCHOOL, CASE, request));
                assertEquals(HttpStatus.FORBIDDEN, denied.getStatusCode());
                var expected = new ArrayList<>(LOCKED_CASE);
                expected.add("current enrollment grants");
                assertEquals(expected, fixture.calls);
                assertEquals(originalLearner, fixture.learner);
                assertEquals(prior, fixture.saved);
            }
        }
    }

    private static final class RecordedJdbc {
        final List<String> calls = new ArrayList<>();
        final JdbcClient db = this::statement;
        final AdmissionEnrollmentService service = new AdmissionEnrollmentService(db, new SchoolService(db));
        UUID learner;
        String outcome = "ADMITTED";
        String deniedAfterRead;
        AdmissionEnrollment saved;

        private JdbcClient.StatementSpec statement(String source) {
            var sql = source.strip().replaceAll("\\s+", " ");
            final String operation;
            if (sql.startsWith("select exists(") && sql.contains("from school_membership m")
                    && sql.contains("m.school_id=:school and m.subject=:subject and m.active and rp.permission=:permission"))
                operation = "permission";
            else if (sql.startsWith("select exists(select 1 from school_membership m join school s")
                    && sql.contains("count(distinct rp.permission)") && sql.contains("rp.permission='admissions.read'")
                    && sql.contains(":writing and rp.permission in ('admissions.enroll','students.create')")
                    && sql.contains("not :writing and rp.permission='students.read'")
                    && sql.contains("not coalesce(pref.enabled,mod.default_enabled)")
                    && sql.endsWith(")=:required)")) operation = "current enrollment grants";
            else if (sql.equals("select set_config('eduverse.school_id', :school, true)")) operation = "scope";
            else if (sql.equals("select id from admission_case where school_id=:school and id=:id for update")) operation = "locked case";
            else if (sql.startsWith("select a.applicant_name,a.revision,s.outcome")
                    && sql.contains("s.school_id=a.school_id and s.pipeline_id=a.pipeline_id and s.stage_key=a.stage_key")
                    && sql.endsWith("a.school_id=:school and a.id=:id")) operation = "candidate";
            else if (sql.contains("admission_enrollment e join student s on s.school_id=e.school_id and s.id=e.student_id")
                    && sql.endsWith("e.school_id=:school and e.case_id=:id")) operation = "receipt";
            else if (sql.startsWith("insert into student(")) operation = "new learner";
            else if (sql.startsWith("insert into admission_enrollment(school_id,case_id,student_id")) {
                assertEquals("insert into admission_enrollment(school_id,case_id,student_id,enrolled_at) "
                    + "values(:school,:id,:student,statement_timestamp()) returning enrolled_at",sql,
                    "the immutable enrollment receipt must be stamped after the locked case check");
                operation = "case link";
            }
            else if (sql.startsWith("insert into audit_event(") && sql.contains("'student.created'")) operation = "learner audit";
            else if (sql.startsWith("insert into audit_event(") && sql.contains("'admissions.case.enrolled'")) operation = "enrollment audit";
            else throw new AssertionError("Unexpected enrollment statement");

            var parameters = new HashMap<String, Object>();
            return JdbcClient.StatementSpec.class.cast(Proxy.newProxyInstance(getClass().getClassLoader(),
                    new Class<?>[]{JdbcClient.StatementSpec.class}, (proxy, method, args) -> switch (method.getName()) {
                        case "param" -> {
                            assertEquals(2, args.length);
                            assertNotNull(args[1]);
                            assertFalse(parameters.containsKey((String) args[0]));
                            parameters.put((String) args[0], args[1]);
                            yield proxy;
                        }
                        case "query" -> query(operation, parameters, args[0]);
                        case "update" -> update(operation, parameters);
                        default -> throw new AssertionError("Unexpected Enrollment StatementSpec method");
                    }));
        }

        private Object query(String operation, Map<String, Object> parameters, Object type) {
            return Proxy.newProxyInstance(getClass().getClassLoader(), new Class<?>[]{JdbcClient.MappedQuerySpec.class},
                    (proxy, method, args) -> switch (operation + "/" + method.getName()) {
                        case "permission/single" -> {
                            assertEquals(Boolean.class, type);
                            var permission = parameters.get("permission");
                            assertEquals(Map.of("school", SCHOOL, "subject", ACTOR, "ignoreAvailability", false,
                                    "permission", permission), parameters);
                            calls.add("require " + permission);
                            yield !(permission.equals(deniedAfterRead) && calls.contains("locked case"));
                        }
                        case "current enrollment grants/single" -> {
                            assertEquals(Boolean.class, type);
                            assertEquals(Map.of("actor", ACTOR,"school", SCHOOL,"writing", true,"required", 3), parameters);
                            calls.add(operation);
                            yield !(deniedAfterRead!=null && GRANTS.contains(deniedAfterRead) && calls.contains("locked case"));
                        }
                        case "scope/single" -> {
                            assertEquals(String.class, type);
                            assertEquals(Map.of("school", SCHOOL.toString()), parameters);
                            calls.add(operation);
                            yield SCHOOL.toString();
                        }
                        case "locked case/optional" -> {
                            assertEquals(UUID.class, type);
                            assertEquals(Map.of("school", SCHOOL, "id", CASE), parameters);
                            calls.add(operation);
                            yield Optional.of(CASE);
                        }
                        case "candidate/optional" -> {
                            assertEquals(EnrollmentCandidate.class, type);
                            assertEquals(Map.of("school", SCHOOL, "id", CASE), parameters);
                            calls.add(operation);
                            yield Optional.of(new EnrollmentCandidate(APPLICANT, 2L, outcome));
                        }
                        case "receipt/optional" -> {
                            assertEquals(AdmissionEnrollment.class, type);
                            assertEquals(Map.of("school", SCHOOL, "id", CASE), parameters);
                            calls.add(operation);
                            yield Optional.ofNullable(saved);
                        }
                        case "case link/single" -> {
                            assertEquals(OffsetDateTime.class, type);
                            assertEquals(Map.of("school", SCHOOL, "id", CASE, "student", learner), parameters);
                            assertNull(saved);
                            saved = new AdmissionEnrollment(CASE, learner, NUMBER, ENROLLED_AT);
                            calls.add(operation);
                            yield ENROLLED_AT;
                        }
                        default -> throw new AssertionError("Unexpected Enrollment MappedQuerySpec query");
                    });
        }

        private int update(String operation, Map<String, Object> parameters) {
            switch (operation) {
                case "new learner" -> {
                    assertNull(learner);
                    assertTrue(parameters.get("id") instanceof UUID);
                    learner = (UUID) parameters.get("id");
                    assertEquals(Map.of("school", SCHOOL, "id", learner, "number", NUMBER, "name", APPLICANT), parameters);
                }
                case "learner audit" -> {
                    assertTrue(parameters.get("id") instanceof UUID);
                    assertEquals(Map.of("school", SCHOOL, "id", parameters.get("id"), "actor", ACTOR, "resource", learner), parameters);
                }
                case "enrollment audit" -> {
                    assertNotNull(saved);
                    assertTrue(parameters.get("audit") instanceof UUID);
                    assertEquals(Map.of("school", SCHOOL, "audit", parameters.get("audit"), "actor", ACTOR,
                            "case", CASE, "student", learner), parameters);
                }
                default -> throw new AssertionError("Unexpected enrollment mutation");
            }
            calls.add(operation);
            return 1;
        }
    }
}
