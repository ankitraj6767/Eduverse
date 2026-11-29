package com.eduverse;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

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
import org.springframework.web.server.ResponseStatusException;

/** Verifies report read query shape and exact binds; no database or concurrent request simulation. */
final class ReportGuardianLinkReadContractTest {
    private static UUID id(int value) { return new UUID(0, value); }
    private static final UUID SCHOOL = id(1), YEAR = id(2), TERM = id(3), CHILD = id(4), CARD = id(5), AFTER = id(6);
    private static final String GUARDIAN = "synthetic-linked-guardian";

    @Test void finalReportPageChecksTheSameCurrentLinkAfterInitialChildSelection() {
        var fixture = new Fixture();
        var previous = new FamilyReportSummary(CARD, YEAR, TERM, "Synthetic term", "Synthetic report v1", 1);

        fixture.reportPage(List.of(previous));
        assertEquals(List.of(previous), fixture.page());
        fixture.done();

        // A previously resolved child is not authority for the final page.
        // These are two prescribed read results, not an execution of a database race.
        fixture.reportPage(List.of());
        assertEquals(List.of(), fixture.page());
        fixture.done();
    }

    @Test void missingCurrentGuardianLinkStopsListAndDetailBeforeReadingReportSnapshots() {
        var fixture = new Fixture();
        fixture.scope();
        fixture.childLink(Optional.empty());
        assertEquals(HttpStatus.NOT_FOUND, assertThrows(ResponseStatusException.class, fixture::page).getStatusCode());
        fixture.done();

        fixture.scope();
        fixture.expect(List.of("c.school_id=:school and c.year_id=:year and c.term_id=:term",
                        "c.student_id=:child and exists(select 1 from guardian_relationship a",
                        "a.school_id=c.school_id and a.student_id=c.student_id and a.subject=:actor and a.revoked_at is null",
                        "m.subject=:actor and m.active", "r.released_version is not null"),
                Map.of("school", SCHOOL, "year", YEAR, "term", TERM, "actor", GUARDIAN, "child", CHILD),
                CardReleaseIdentity.class, "optional", Optional.empty());
        assertEquals(HttpStatus.NOT_FOUND, assertThrows(ResponseStatusException.class, fixture::detail).getStatusCode());
        fixture.done();
    }

    private static final class Fixture {
        record Step(List<String> mustContain, Map<String, Object> expected, Class<?> projection, String resultMethod, Object result) {}
        private final ArrayDeque<Step> steps = new ArrayDeque<>();
        private final JdbcClient db = this::statement;
        private final ReportCardReleaseService service = new ReportCardReleaseService(db, new SchoolService(db), null, null);

        List<FamilyReportSummary> page() { return service.listReleased(GUARDIAN, SCHOOL, CHILD, 11, AFTER); }
        FamilyReportCard detail() { return service.released(GUARDIAN, SCHOOL, YEAR, TERM, CHILD); }

        void reportPage(List<FamilyReportSummary> rows) {
            scope();
            childLink(Optional.of(CHILD));
            for (String module : List.of("attendance", "exams")) {
                expect(List.of("as module_lock"), Map.of("key", "eduverse:school-module:" + SCHOOL + ":" + module),
                        Integer.class, "single", 1);
                expect(List.of("from school_module_catalog"), Map.of("school", SCHOOL, "module", module),
                        Boolean.class, "single", true);
            }
            expect(List.of("revision.version=review.released_version",
                            "member.school_id=card.school_id and member.subject=:actor and member.active",
                            "where card.school_id=:school and card.student_id=:student",
                            "and exists(select 1 from guardian_relationship link",
                            "link.school_id=card.school_id and link.student_id=card.student_id",
                            "link.subject=:actor and link.revoked_at is null",
                            "delivery.school_id=card.school_id and delivery.student_id=card.student_id",
                            "e.year_id=card.year_id and e.term_id=card.term_id and e.class_id=card.class_id",
                            "and card.id>:after order by card.id limit :limit"),
                    Map.of("school", SCHOOL, "student", CHILD, "actor", GUARDIAN, "attendance", true,
                            "exams", true, "after", AFTER, "limit", 11), FamilyReportSummary.class, "list", rows);
        }

        void scope() {
            expect(List.of("select set_config('eduverse.school_id', :school, true)"),
                    Map.of("school", SCHOOL.toString()), String.class, "single", SCHOOL.toString());
        }

        void childLink(Optional<UUID> row) {
            expect(List.of("select relation.student_id from guardian_relationship relation",
                            "member.school_id=relation.school_id and member.subject=:actor and member.active",
                            "relation.school_id=:school and relation.subject=:actor and relation.revoked_at is null",
                            "relation.student_id=:child"),
                    Map.of("school", SCHOOL, "actor", GUARDIAN, "child", CHILD), UUID.class, "optional", row);
        }

        void expect(List<String> sql, Map<String, Object> bound, Class<?> type, String method, Object value) {
            steps.add(new Step(sql, bound, type, method, value));
        }

        JdbcClient.StatementSpec statement(String source) {
            var step = steps.pollFirst();
            assertNotNull(step, "unexpected report state/source read or write");
            var sql = source.strip().replaceAll("\\s+", " ");
            assertTrue(step.mustContain().stream().allMatch(sql::contains), "report read predicate or selection diverged");
            var params = new HashMap<String, Object>();
            Class<JdbcClient.StatementSpec> type = JdbcClient.StatementSpec.class;
            return type.cast(Proxy.newProxyInstance(type.getClassLoader(), new Class<?>[]{type}, (self, method, args) ->
                    switch (method.getName()) {
                        case "param" -> {
                            assertEquals(2, args.length);
                            assertFalse(params.containsKey((String) args[0]));
                            params.put((String) args[0], args[1]);
                            yield self;
                        }
                        case "query" -> {
                            assertEquals(step.expected(), params);
                            assertEquals(step.projection(), args[0]);
                            Class<JdbcClient.MappedQuerySpec> readType = JdbcClient.MappedQuerySpec.class;
                            yield Proxy.newProxyInstance(readType.getClassLoader(), new Class<?>[]{readType},
                                    (result, handler, ignored) -> {
                                        assertEquals(step.resultMethod(), handler.getName());
                                        return step.result();
                                    });
                        }
                        default -> throw new AssertionError("Report continuity fixture permits only expected reads");
                    }));
        }

        void done() { assertTrue(steps.isEmpty(), "expected exact current-link reads did not run"); }
    }
}
