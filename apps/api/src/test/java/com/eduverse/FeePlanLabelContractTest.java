package com.eduverse;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;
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
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.security.oauth2.server.resource.authentication.JwtAuthenticationToken;
import org.springframework.security.web.method.annotation.AuthenticationPrincipalArgumentResolver;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;
import org.springframework.web.server.ResponseStatusException;

/** Isolated create route and service contracts without a driver connection or stored data. */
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
        assertEquals(List.of("authority", "scope", "academic year", "authority", "create draft", "authority", "add line", "add line", "authority", "audit",
            "authority", "read plan", "read lines", "authority"), fixture.trace);
    }

    @Test void fractionalAmountInLaterInstallmentCannotQuantizeOrWriteAnyLine() throws Exception {
        var fixture=new RecordedPlan(true);
        request(fixture,"123.5").andExpect(status().isBadRequest());
        assertTrue(fixture.trace.isEmpty());
        assertTrue(fixture.stored.isEmpty());
    }

    @Test void nonIntegerRepresentationAndExistingBoundsRejectBeforeAnyWrite() throws Exception {
        for(String amount:List.of("\"123\"","1.23e2","null","0","10000000001")) {
            var fixture=new RecordedPlan(true);
            request(fixture,amount).andExpect(status().isBadRequest());
            assertTrue(fixture.trace.isEmpty());
        }
    }

    @Test void boundaryIntegerAmountsReachTheActualPlanWriterAndInvoiceLineShapeUnchanged() throws Exception {
        var fixture=new RecordedPlan(true);
        request(fixture,"10000000000").andExpect(status().isCreated())
            .andExpect(org.springframework.test.web.servlet.result.MockMvcResultMatchers.header().string("Cache-Control","no-store"))
            .andExpect(org.springframework.test.web.servlet.result.MockMvcResultMatchers.content().contentTypeCompatibleWith(MediaType.APPLICATION_JSON))
            .andExpect(jsonPath("$.lines[0].amountMinor").value(1))
            .andExpect(jsonPath("$.lines[1].amountMinor").value(10000000000L));
        assertEquals(List.of(line("First installment",1),line("Second installment",10000000000L)),fixture.stored);
        assertEquals(List.of("authority","scope","academic year","authority","create draft","authority","add line","add line","authority","audit","authority","read plan",
            "read lines","authority"),fixture.trace);
    }

    private static ResultActions request(RecordedPlan fixture,String amount) throws Exception {
        var mvc=MockMvcBuilders.standaloneSetup(new FeePlans(fixture.service))
            .setCustomArgumentResolvers(new AuthenticationPrincipalArgumentResolver()).build();
        var jwt=Jwt.withTokenValue("synthetic-not-a-credential").header("alg","none").subject(ACTOR).build();
        SecurityContextHolder.getContext().setAuthentication(new JwtAuthenticationToken(jwt));
        try {
            return mvc.perform(post("/api/v1/schools/"+SCHOOL+"/fee-plans").contentType(MediaType.APPLICATION_JSON).content("""
                {"yearId":"%s","label":"Synthetic plan","currency":"INR","lines":[
                  {"label":"First installment","amountMinor":1,"dueOn":"%s"},
                  {"label":"Second installment","amountMinor":%s,"dueOn":"%s"}
                ]}
                """.formatted(YEAR,DAY,amount,DAY)));
        } finally { SecurityContextHolder.clearContext(); }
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
