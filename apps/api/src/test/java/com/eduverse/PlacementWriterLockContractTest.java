package com.eduverse;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import java.lang.reflect.Proxy;
import java.util.ArrayList;
import java.util.List;
import java.util.Set;
import java.util.UUID;
import java.util.stream.Stream;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.transaction.support.TransactionSynchronizationManager;
import org.springframework.web.server.ResponseStatusException;

/** No database or Spring context: exercises the current transaction and exact-key contract. */
final class PlacementWriterLockContractTest {
    private static final UUID SCHOOL = new UUID(0, 41), OTHER_SCHOOL = new UUID(0, 42);
    private static final UUID STUDENT = new UUID(0, 43);
    private boolean previousReadOnly, previousActive;

    @BeforeEach void rememberThreadFlags() {
        previousReadOnly = TransactionSynchronizationManager.isCurrentTransactionReadOnly();
        previousActive = TransactionSynchronizationManager.isActualTransactionActive();
    }

    @AfterEach void restoreThreadFlags() {
        transaction(previousActive, previousReadOnly);
    }

    @Test void noActiveTransactionDoesNotQueryOrAcquireALock() {
        transaction(false, false);
        var fixture = new RecordedJdbc(Set.of(SCHOOL));
        assertThrows(IllegalStateException.class, () -> PlacementWriterLock.acquire(fixture.client, SCHOOL, STUDENT));
        assertEquals(List.of(), fixture.calls);
    }

    @Test void readOnlyTransactionDoesNotQueryOrAcquireALock() {
        transaction(true, true);
        var fixture = new RecordedJdbc(Set.of(SCHOOL));
        assertThrows(IllegalStateException.class, () -> PlacementWriterLock.acquire(fixture.client, SCHOOL, STUDENT));
        assertEquals(List.of(), fixture.calls);
    }

    @Test void missingOrOutOfScopeLearnerDoesNotAllocateAnAdvisoryKey() {
        transaction(true, false);
        var fixture = new RecordedJdbc(Set.of(OTHER_SCHOOL));
        var failure = assertThrows(ResponseStatusException.class, () -> PlacementWriterLock.acquire(fixture.client, SCHOOL, STUDENT));
        assertEquals(HttpStatus.NOT_FOUND, failure.getStatusCode());
        assertEquals(List.of("read " + SCHOOL + " " + STUDENT), fixture.calls);
    }

    @Test void oneExactLearnerUsesDistinctServerBoundKeysInDifferentSchools() {
        transaction(true, false);
        var fixture = new RecordedJdbc(Set.of(SCHOOL, OTHER_SCHOOL));
        PlacementWriterLock.acquire(fixture.client, SCHOOL, STUDENT);
        PlacementWriterLock.acquire(fixture.client, OTHER_SCHOOL, STUDENT);
        assertEquals(List.of("read " + SCHOOL + " " + STUDENT, "lock " + expectedKey(SCHOOL),
            "read " + OTHER_SCHOOL + " " + STUDENT, "lock " + expectedKey(OTHER_SCHOOL)), fixture.calls);
    }

    private static String expectedKey(UUID school) {
        return "eduverse:placement-writer:" + school + ":" + STUDENT;
    }

    private static void transaction(boolean active, boolean readOnly) {
        TransactionSynchronizationManager.setActualTransactionActive(active);
        TransactionSynchronizationManager.setCurrentTransactionReadOnly(readOnly);
    }

    // A deliberately strict fixture records only an exact bound existence query or transaction lock.
    // It does not claim to simulate PostgreSQL lock acquisition, RLS or Spring transaction proxying.
    private static final class RecordedJdbc {
        private final List<String> calls = new ArrayList<>();
        private final JdbcClient client;

        private RecordedJdbc(Set<UUID> schoolsWithStudent) {
            client = sql -> {
                boolean exactProof = sql.contains("from student where school_id=:school and id=:student");
                boolean transactionLock = sql.contains("pg_advisory_xact_lock(hashtextextended(:key,0))");
                if (exactProof == transactionLock) throw new AssertionError("Unexpected statement: " + sql);
                var parameters = new java.util.HashMap<String, Object>();
                Class<JdbcClient.StatementSpec> spec = JdbcClient.StatementSpec.class;
                return spec.cast(Proxy.newProxyInstance(spec.getClassLoader(), new Class<?>[]{spec},
                    (proxy, method, args) -> {
                        if (method.getName().equals("param") && args != null && args.length == 2
                                && args[0] instanceof String name) {
                            if (args[1] == null || parameters.putIfAbsent(name, args[1]) != null)
                                throw new AssertionError("Invalid or repeated bind parameter: " + name);
                            return proxy;
                        }
                        if (method.getName().equals("query") && args != null && args.length == 1) {
                            if (exactProof && args[0] == Boolean.class
                                    && parameters.keySet().equals(Set.of("school", "student"))) {
                                return single(() -> {
                                    var school = parameters.get("school");
                                    var student = parameters.get("student");
                                    calls.add("read " + school + " " + student);
                                    return schoolsWithStudent.contains(school) && STUDENT.equals(student);
                                });
                            }
                            if (transactionLock && args[0] == Integer.class && parameters.keySet().equals(Set.of("key"))) {
                                return single(() -> {
                                    calls.add("lock " + parameters.get("key"));
                                    return 1;
                                });
                            }
                        }
                        throw new AssertionError("Unexpected JDBC call: " + method.getName());
                    }));
            };
        }

        private static <T> JdbcClient.MappedQuerySpec<T> single(java.util.function.Supplier<T> result) {
            return new JdbcClient.MappedQuerySpec<>() {
                @Override public T single() { return result.get(); }
                @Override public Stream<T> stream() { throw new AssertionError("Unexpected stream"); }
                @Override public List<T> list() { throw new AssertionError("Unexpected list"); }
            };
        }
    }
}
