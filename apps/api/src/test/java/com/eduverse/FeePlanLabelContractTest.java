package com.eduverse;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import java.lang.reflect.Proxy;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;
import java.util.stream.Stream;
import org.junit.jupiter.api.Test;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.web.server.ResponseStatusException;

/** Exercises the production create service without HTTP, a driver connection or stored data. */
final class FeePlanLabelContractTest {
    private static final UUID SCHOOL = new UUID(0, 51), YEAR = new UUID(0, 52);
    private static final String ACTOR = "synthetic-staff";
    private static final LocalDate DAY = LocalDate.of(2026, 11, 28);
    private static final String PLAN_LABEL = "शिक्षा शुल्क", LINE_LABEL = "क्\u200Dष 🪴";

    @Test void rejectsUnstoreablePlanNameBeforeReadingOrWritingPlanData() {
        var fixture = new RecordedPlan(false);
        var failure = assertThrows(ResponseStatusException.class,
            () -> fixture.create("Autumn\0fees", List.of(line(LINE_LABEL, 700))));
        assertEquals(HttpStatus.BAD_REQUEST, failure.getStatusCode());
        assertEquals(List.of("authority", "scope"), fixture.trace);
    }

    @Test void rejectsInvalidLaterInstallmentBeforeWritingEitherLineOrPlan() {
        var fixture = new RecordedPlan(false);
        for (String malformed : List.of("part\0two", "part \uD800two", "part \uDC00two", "  ")) {
            var failure = assertThrows(ResponseStatusException.class,
                () -> fixture.create(PLAN_LABEL, List.of(line(LINE_LABEL, 700), line(malformed, 300))));
            assertEquals(HttpStatus.BAD_REQUEST, failure.getStatusCode());
        }
        assertEquals(List.of("authority", "scope", "authority", "scope", "authority", "scope", "authority", "scope"),
            fixture.trace);
    }

    @Test void preservesLocalizedTextAndMoneyWhileTrimmingAsBefore() {
        var fixture = new RecordedPlan(true);
        var view = fixture.create(" \t" + PLAN_LABEL + " ", List.of(line(" " + LINE_LABEL + "  ", 700), line(" Part two ", 300)));
        assertEquals(PLAN_LABEL, view.plan().label());
        assertEquals(List.of(line(LINE_LABEL, 700), line("Part two", 300)), view.lines());
        assertEquals(1000, view.totalMinor());
        assertEquals(List.of("authority", "scope", "academic year", "create draft", "add line", "add line", "audit",
            "read plan", "read lines"), fixture.trace);
    }

    private static FeeLine line(String label, long amount) { return new FeeLine(label, amount, DAY); }

    private static final class RecordedPlan {
        final List<String> trace = new ArrayList<>();
        final List<FeeLine> stored = new ArrayList<>();
        final FeePlanService service;
        String label;
        UUID planId;

        RecordedPlan(boolean expectQueries) {
            JdbcClient db = sql -> {
                if (!expectQueries) throw new AssertionError("Unexpected domain SQL before local validation");
                var spec = JdbcClient.StatementSpec.class;
                var binds = new HashMap<String, Object>();
                return spec.cast(Proxy.newProxyInstance(spec.getClassLoader(), new Class<?>[]{spec},
                    (proxy, method, args) -> {
                        if (method.getName().equals("param") && args != null && args.length == 2
                                && args[0] instanceof String name) {
                            if (binds.containsKey(name)) throw new AssertionError("Repeated bind");
                            binds.put(name, args[1]);
                            return proxy;
                        }
                        if (method.getName().equals("query") && args != null && args.length == 1)
                            return read(sql, binds, args[0]);
                        if (method.getName().equals("update") && args == null) return write(sql, binds);
                        throw new AssertionError("Unexpected JDBC action");
                    }));
            };
            var schools = new SchoolService(db) {
                @Override void scope(UUID school) {
                    assertEquals(SCHOOL, school);
                    trace.add("scope");
                }
                @Override void require(String actor, UUID school, String permission) {
                    assertEquals(SCHOOL, school);
                    assertEquals(ACTOR, actor);
                    assertEquals("fees.manage", permission);
                    trace.add("authority");
                }
            };
            service = new FeePlanService(db, schools);
        }

        FeePlanView create(String label, List<FeeLine> lines) {
            return service.create(ACTOR, SCHOOL, new NewFeePlan(YEAR, null, label, "INR", lines));
        }

        private JdbcClient.MappedQuerySpec<?> read(String sql, Map<String, Object> binds, Object result) {
            if (sql.contains("from academic_year") && result == AcademicYear.class) {
                assertEquals(Map.of("school", SCHOOL, "year", YEAR), binds);
                trace.add("academic year");
                return rows(List.of(new AcademicYear(YEAR, "Synthetic year", DAY.minusDays(1), DAY.plusDays(1))));
            }
            if (sql.contains("from fee_plan where") && result == FeePlanSummary.class) {
                assertEquals(Map.of("school", SCHOOL, "id", planId), binds);
                trace.add("read plan");
                return rows(List.of(new FeePlanSummary(planId, YEAR, null, label, "INR", false, 0)));
            }
            if (sql.contains("from fee_plan_line") && result == FeeLine.class) {
                assertEquals(Map.of("school", SCHOOL, "id", planId), binds);
                trace.add("read lines");
                return rows(List.copyOf(stored));
            }
            throw new AssertionError("Unexpected query");
        }

        private int write(String sql, Map<String, Object> binds) {
            assertEquals(SCHOOL, binds.get("school"));
            if (sql.contains("insert into fee_plan(")) {
                assertEquals(YEAR, binds.get("year"));
                assertEquals("INR", binds.get("currency"));
                label = (String) binds.get("label");
                planId = (UUID) binds.get("id");
                trace.add("create draft");
            } else if (sql.contains("insert into fee_plan_line(")) {
                assertEquals(planId, binds.get("id"));
                assertEquals(stored.size() + 1, binds.get("position"));
                stored.add(new FeeLine((String) binds.get("label"), (Long) binds.get("amount"),
                    (LocalDate) binds.get("due")));
                trace.add("add line");
            } else if (sql.contains("insert into audit_event(")) {
                assertEquals(planId, binds.get("id"));
                assertEquals("fees.plan.created", binds.get("action"));
                assertEquals(ACTOR, binds.get("actor"));
                trace.add("audit");
            } else throw new AssertionError("Unexpected write");
            return 1;
        }

        private static <T> JdbcClient.MappedQuerySpec<T> rows(List<T> rows) {
            return new JdbcClient.MappedQuerySpec<>() {
                @Override public Stream<T> stream() { return rows.stream(); }
                @Override public List<T> list() { return rows; }
                @Override public Optional<T> optional() { return rows.stream().findFirst(); }
            };
        }
    }
}
