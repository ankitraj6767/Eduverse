package com.eduverse;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.junit.jupiter.api.Assertions.assertFalse;

import java.lang.reflect.Proxy;
import java.util.ArrayDeque;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.transaction.support.TransactionSynchronizationManager;
import org.springframework.web.server.ResponseStatusException;

final class ReportAvailabilityReleaseBoundaryTest {
    private static final String PUBLISH = "reports.cards.publish";
    private static final String ACTOR = "synthetic-release-author";
    private static final UUID SCHOOL = new UUID(0, 1);
    private static final UUID YEAR = new UUID(0, 2);
    private static final UUID TERM = new UUID(0, 3);
    private static final UUID STUDENT = new UUID(0, 4);
    private static final UUID CARD = new UUID(0, 5);
    private static final UUID TEMPLATE = new UUID(0, 6);
    private static final UUID EXAM = new UUID(0, 7);

    @Test void reportReleaseRequiresPublishAuthorityBeforeLookingUpReviewOrSignal() {
        var fixture = new Fixture(false, "TEACHER_REMARKS");
        assertEquals(HttpStatus.FORBIDDEN, fixture.attempt(7, 2).getStatusCode());
        assertEquals(1, fixture.permissionChecks);
        assertEquals(0, fixture.snapshots);
        fixture.done();
    }

    @Test void publishAuthorityRecheckAfterExactCardLookupPrecedesReviewOrSignal() {
        var fixture = new Fixture(1, "TEACHER_REMARKS", false);
        assertEquals(HttpStatus.FORBIDDEN, fixture.attempt(7, 2).getStatusCode());
        assertEquals(2, fixture.permissionChecks);
        assertEquals(0, fixture.snapshots);
        fixture.done();
    }

    @Test void staleReviewRevisionCannotLookUpSnapshotOrCaptureFirstRelease() {
        var fixture = new Fixture(true, "TEACHER_REMARKS");
        fixture.review(new ReportReviewStatus(8, 2L, 1L));
        assertEquals(HttpStatus.CONFLICT, fixture.attempt(7, 2).getStatusCode());
        assertEquals(2, fixture.permissionChecks);
        assertEquals(0, fixture.snapshots);
        fixture.done();
    }

    @Test void previousVersionApprovalCannotCaptureSignalForLatestUnapprovedVersion() {
        var fixture = new Fixture(true, "TEACHER_REMARKS");
        fixture.review(new ReportReviewStatus(7, 1L, null));
        assertEquals(HttpStatus.CONFLICT, fixture.attempt(7, 2).getStatusCode());
        assertEquals(1, fixture.snapshots);
        fixture.done();
    }

    @Test void disabledRequiredSourceStopsReleaseBeforeSignalAndHeaderOrAuditWrites() {
        for (var pair : Map.of("ATTENDANCE_SUMMARY", "attendance", "EXAM_RESULTS", "exams").entrySet()) {
            var fixture = new Fixture(true, pair.getKey());
            fixture.review(new ReportReviewStatus(7, 2L, 1L));
            fixture.sql.expect("as module_lock", Map.of("key", "eduverse:school-module:" + SCHOOL + ":" + pair.getValue()),
                Integer.class, "single", 1);
            fixture.sql.expect("from school_module_catalog", Map.of("school", SCHOOL, "module", pair.getValue()),
                Boolean.class, "single", false);
            assertEquals(HttpStatus.CONFLICT, fixture.attempt(7, 2).getStatusCode());
            assertEquals(1, fixture.snapshots);
            fixture.done();
        }
    }

    @Test void missingExactReleasedMarkSourceCannotCaptureSignal() {
        var fixture = new Fixture(3, "EXAM_RESULTS", true);
        fixture.review(new ReportReviewStatus(7, 2L, 1L));
        fixture.sql.expect("as module_lock", Map.of("key", "eduverse:school-module:" + SCHOOL + ":exams"),
            Integer.class, "single", 1);
        fixture.sql.expect("from school_module_catalog", Map.of("school", SCHOOL, "module", "exams"),
            Boolean.class, "single", true);
        fixture.sql.expect("and (not :requireLatest or m.released_version=selected.\"markVersion\")",
            Map.of("school", SCHOOL, "card", CARD, "student", STUDENT, "version", 2L, "requireLatest", true),
            Long.class, "single", 0L);
        assertEquals(HttpStatus.CONFLICT, fixture.attempt(7, 2).getStatusCode());
        assertEquals(1, fixture.snapshots);
        fixture.done();
    }

    @Test void currentApproverPermissionIsCheckedAfterExactMarkSourcesBeforeAnyReviewWrite() {
        var fixture = new Fixture(2, "EXAM_RESULTS", true, "APPROVE", "reports.cards.approve");
        fixture.review(new ReportReviewStatus(7, 1L, 1L));
        fixture.sql.expect("as module_lock", Map.of("key", "eduverse:school-module:" + SCHOOL + ":exams"),
            Integer.class, "single", 1);
        fixture.sql.expect("from school_module_catalog", Map.of("school", SCHOOL, "module", "exams"),
            Boolean.class, "single", true);
        fixture.sql.expect("for share of m,e,delivery",
            Map.of("school", SCHOOL, "card", CARD, "student", STUDENT, "version", 2L, "requireLatest", true),
            Long.class, "single", 1L);
        assertEquals(HttpStatus.FORBIDDEN, fixture.attempt(7, 2).getStatusCode());
        assertEquals(3, fixture.permissionChecks);
        assertEquals(1, fixture.snapshots);
        fixture.done();
    }

    @Test void firstReleaseCaptureRejectsAbsentOrReadOnlyTransactionWithoutJdbc() {
        var sql = new SqlScript();
        var service = new ReportCardAvailabilityService(sql.db(), null);
        assertThrows(IllegalStateException.class, () -> service.captureFirstRelease(SCHOOL, CARD, STUDENT, 2));
        withTransactionMarker(true, () ->
            assertThrows(IllegalStateException.class, () -> service.captureFirstRelease(SCHOOL, CARD, STUDENT, 2)));
        sql.done();
    }

    @Test void ineligibleOrAlreadyReservedExactRevisionDoesNotEnterCaptureFlow() {
        var sql = new SqlScript();
        sql.expect("and v.signal_eligible", Map.of("school", SCHOOL, "card", CARD, "version", 2L),
            Boolean.class, "single", false);
        var service = new ReportCardAvailabilityService(sql.db(), null);
        withTransactionMarker(false, () -> assertNull(service.captureFirstRelease(SCHOOL, CARD, STUDENT, 2)));
        sql.done();
    }

    // Thread-local markers exercise only the service guard, not Spring transactions or database rollback.
    private static void withTransactionMarker(boolean readOnly, Runnable assertion) {
        assertFalse(TransactionSynchronizationManager.isActualTransactionActive());
        try {
            TransactionSynchronizationManager.setActualTransactionActive(true);
            TransactionSynchronizationManager.setCurrentTransactionReadOnly(readOnly);
            assertion.run();
        } finally {
            TransactionSynchronizationManager.setCurrentTransactionReadOnly(false);
            TransactionSynchronizationManager.setActualTransactionActive(false);
        }
    }

    private static final class Fixture {
        final SqlScript sql = new SqlScript();
        final ReportCardReleaseService service;
        final String action;
        int permissionChecks;
        int snapshots;

        Fixture(boolean canPublish, String section) {
            this(canPublish ? 3 : 0, section, false);
        }

        Fixture(int allowedPermissionChecks, String section, boolean withPin) {
            this(allowedPermissionChecks, section, withPin, "RELEASE", PUBLISH);
        }

        Fixture(int allowedPermissionChecks, String section, boolean withPin, String action, String requiredPermission) {
            this.action = action;
            var db = sql.db();
            var schools = new SchoolService(db) {
                @Override void require(String subject, UUID school, String permission) {
                    assertEquals(List.of(ACTOR, SCHOOL, requiredPermission), List.of(subject, school, permission));
                    permissionChecks++;
                    if (permissionChecks > allowedPermissionChecks) throw new ResponseStatusException(HttpStatus.FORBIDDEN);
                }
            };
            var drafts = new ReportCardDraftService(db, schools, null, null, null) {
                @Override ReportCardScope scope(String actor, UUID school, UUID year, UUID term, UUID student, String permission) {
                    assertEquals(List.of(ACTOR, SCHOOL, YEAR, TERM, STUDENT, requiredPermission),
                        List.of(actor, school, year, term, student, permission));
                    schools.require(actor, school, permission);
                    // The fixture supplies a previously scoped exact projection; no SQL scope proof.
                    return null;
                }

                @Override ReportCardIdentity card(UUID school, UUID year, UUID term, UUID student, boolean lock) {
                    assertEquals(List.of(SCHOOL, YEAR, TERM, STUDENT, true), List.of(school, year, term, student, lock));
                    return new ReportCardIdentity(CARD, 2);
                }

                @Override ReportCardDraft version(UUID school, ReportCardIdentity card, Long requested) {
                    assertEquals(SCHOOL, school);
                    assertEquals(new ReportCardIdentity(CARD, 2), card);
                    assertNull(requested);
                    snapshots++;
                    return new ReportCardDraft(CARD, TEMPLATE, 2, 2, new CardContent(
                        "Learner", "Class", "A", "Term", "Template",
                        List.of(new ReportTemplateSection(section, "Section")),
                        withPin ? List.of(new DraftExamMark(EXAM, 4L, "Exam", "Subject", "ABSENT", null, null, null))
                            : List.of(), List.of(), null, null));
                }
            };
            service = new ReportCardReleaseService(db, schools, drafts, new ReportCardAvailabilityService(db, schools) {
                @Override Long captureFirstRelease(UUID school, UUID card, UUID student, long version) {
                    throw new AssertionError("A denied release must not attempt availability capture");
                }
            });
        }

        void review(ReportReviewStatus desired) {
            sql.expect("from school_report_card_review", Map.of("school", SCHOOL, "card", CARD),
                ReportReviewStatus.class, "optional", Optional.of(desired));
        }

        ResponseStatusException attempt(long reviewRevision, long version) {
            return assertThrows(ResponseStatusException.class, () ->
                service.change(ACTOR, SCHOOL, YEAR, TERM, STUDENT, new ReviewReportCard(action, reviewRevision, version)));
        }

        void done() { sql.done(); }
    }

    /** Strict, deterministic fixture: any other statement including mutation or audit fails. */
    private static final class SqlScript {
        record Step(String contains, Map<String, Object> bindings, Class<?> projection, String mode, Object answer) {}
        private final ArrayDeque<Step> steps = new ArrayDeque<>();

        void expect(String contains, Map<String, Object> bindings, Class<?> projection, String mode, Object answer) {
            steps.add(new Step(contains, bindings, projection, mode, answer));
        }

        JdbcClient db() {
            return (String sql) -> {
                var step = steps.pollFirst();
                if (step == null || !sql.contains(step.contains())) throw new AssertionError("Unexpected SQL: " + sql);
                var seen = new HashMap<String, Object>();
                var type = JdbcClient.StatementSpec.class;
                return type.cast(Proxy.newProxyInstance(type.getClassLoader(), new Class<?>[]{type}, (self, method, args) ->
                    switch (method.getName()) {
                        case "param" -> {
                            if (args.length != 2 || seen.containsKey(args[0])) throw new AssertionError("Unexpected binding");
                            seen.put((String) args[0], args[1]);
                            yield self;
                        }
                        case "query" -> {
                            assertEquals(step.bindings(), seen);
                            assertEquals(step.projection(), args[0]);
                            var resultType = JdbcClient.MappedQuerySpec.class;
                            yield Proxy.newProxyInstance(resultType.getClassLoader(), new Class<?>[]{resultType},
                                (result, resultMethod, values) -> {
                                    assertEquals(step.mode(), resultMethod.getName());
                                    return step.answer();
                                });
                        }
                        default -> throw new AssertionError("Unexpected statement method: " + method.getName());
                    }));
            };
        }

        void done() { assertTrue(steps.isEmpty()); }
    }
}
