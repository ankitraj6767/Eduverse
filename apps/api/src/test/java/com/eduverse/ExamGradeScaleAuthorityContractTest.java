package com.eduverse;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import java.lang.reflect.Proxy;
import java.math.BigDecimal;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.stream.Stream;
import org.junit.jupiter.api.Test;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.web.server.ResponseStatusException;

/** Exercises the real grading scale create entry point, with no database connection or auth runtime. */
final class ExamGradeScaleAuthorityContractTest {
    private static final UUID SCHOOL = new UUID(0, 21);
    private static final String ACTOR = "synthetic-grading-staff", KEY = "middle-school";
    private static final SaveExamGradeScale INPUT = new SaveExamGradeScale(KEY, "Standard scale", 6L,
        List.of(new ExamGradeBand(BigDecimal.ZERO, "Ungraded")));

    @Test void denialAfterAcquiringTheScaleLockStopsBeforeReadingOrWritingAVersion() {
        var fixture = new RecordedFixture(true);
        var failure = assertThrows(ResponseStatusException.class, () -> fixture.service.create(ACTOR, SCHOOL, INPUT));
        assertEquals(HttpStatus.FORBIDDEN, failure.getStatusCode());
        assertEquals(List.of("scope", "require", "module lock", "require", "scale lock", "require"), fixture.trace);
    }

    @Test void stillAuthorizedVersionConflictKeepsTheExistingSemantics() {
        var fixture = new RecordedFixture(false);
        var failure = assertThrows(ResponseStatusException.class, () -> fixture.service.create(ACTOR, SCHOOL, INPUT));
        assertEquals(HttpStatus.CONFLICT, failure.getStatusCode());
        assertEquals(List.of("scope", "require", "module lock", "require", "scale lock", "require", "read revision", "require"),
            fixture.trace);
    }

    private static final class RecordedFixture {
        private final List<String> trace = new ArrayList<>();
        private final ExamGradingScaleService service;

        private RecordedFixture(boolean rejectAfterWait) {
            JdbcClient db = sql -> {
                var spec = JdbcClient.StatementSpec.class;
                var binds = new HashMap<String, Object>();
                return spec.cast(Proxy.newProxyInstance(spec.getClassLoader(), new Class<?>[]{spec},
                    (proxy, method, args) -> {
                        if (method.getName().equals("param") && args != null && args.length == 2
                                && args[0] instanceof String name) {
                            if (args[1] == null || binds.putIfAbsent(name, args[1]) != null)
                                throw new AssertionError("Unexpected bind");
                            return proxy;
                        }
                        if (method.getName().equals("query") && args != null && args.length == 1)
                            return complete(sql, binds, args[0]);
                        throw new AssertionError("Unexpected JDBC action: " + method.getName());
                    }));
            };
            var schools = new SchoolService(db) {
                @Override void scope(UUID school) {
                    assertEquals(SCHOOL, school);
                    trace.add("scope");
                }
                @Override void require(String subject, UUID school, String permission) {
                    assertEquals(ACTOR, subject);
                    assertEquals(SCHOOL, school);
                    assertEquals("exams.manage", permission);
                    trace.add("require");
                    if (rejectAfterWait && trace.contains("scale lock"))
                        throw new ResponseStatusException(HttpStatus.FORBIDDEN);
                }
            };
            service = new ExamGradingScaleService(db, schools);
        }

        private JdbcClient.MappedQuerySpec<?> complete(String sql, Map<String, Object> binds, Object result) {
            if (sql.contains("pg_advisory_xact_lock_shared(hashtextextended(:key,0))") && result == Integer.class) {
                assertEquals(Map.of("key", "eduverse:school-module:" + SCHOOL + ":exams"), binds);
                return record("module lock", 1);
            }
            if (sql.contains("pg_advisory_xact_lock(hashtextextended(:key,0))") && result == Integer.class) {
                assertEquals(Map.of("key", "eduverse:grade-scale:" + SCHOOL + ":" + KEY), binds);
                return record("scale lock", 1);
            }
            if (sql.contains("select coalesce(max(version),0)") && result == Long.class) {
                assertEquals(Map.of("school", SCHOOL, "key", KEY), binds);
                return record("read revision", 7L);
            }
            throw new AssertionError("Unexpected query in no-write fixture");
        }

        private <T> JdbcClient.MappedQuerySpec<T> record(String call, T result) {
            return new JdbcClient.MappedQuerySpec<>() {
                @Override public T single() { trace.add(call); return result; }
                @Override public Stream<T> stream() { throw new AssertionError("Unexpected stream"); }
                @Override public List<T> list() { throw new AssertionError("Unexpected list"); }
            };
        }
    }
}
