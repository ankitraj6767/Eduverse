package com.eduverse;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.lang.reflect.Proxy;
import java.time.LocalDate;
import java.time.OffsetDateTime;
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

/** Ordinary authority decisions and receipt replay ordering, with no database or concurrency simulation. */
final class RecordedFeeOperationAuthorityContractTest {
    private static UUID id(int n) { return new UUID(0, n); }
    private static final UUID SCHOOL = id(1), INVOICE = id(2), OPERATION = id(3), RECEIPT = id(4);
    private static final String ACTOR = "synthetic-fee-registrar";
    private static final String READ = "fees.read", RECORD = "fees.payments.record";
    private static final OffsetDateTime ISSUED = OffsetDateTime.parse("2026-11-23T09:00:00Z");
    private static final LocalDate RECEIVED = LocalDate.of(2026, 11, 25);
    private static final NewRecordedFeePayment RETRY = new NewRecordedFeePayment(OPERATION, "CASH", 45L, RECEIVED);

    @Test void finalAuthorityDecisionPrecedesAnyExistingReceiptReadOrWrite() {
        for (boolean canRead : List.of(true, false)) {
            var fixture = new Fixture();
            fixture.invoiceLockCheck();
            fixture.authority(true, true);
            fixture.operationLock();
            fixture.authority(canRead, false);

            var denied = assertThrows(ResponseStatusException.class, fixture::record);
            assertEquals(HttpStatus.FORBIDDEN, denied.getStatusCode());
            fixture.done();
        }
    }

    @Test void authorizedExactRetryReturnsStoredReceiptWithoutAdditionalLedgerWrites() {
        var fixture = new Fixture();
        fixture.invoiceLockCheck();
        fixture.authority(true, true);
        fixture.operationLock();
        fixture.authority(true, true);
        fixture.expect("from fee_recorded_payment where school_id=:school and operation_id=:operation",
                Map.of("school", SCHOOL, "operation", OPERATION), FeeOperation.class, "optional",
                Optional.of(new FeeOperation(RECEIPT, INVOICE, "CASH", RECEIVED, 45)));
        var original = new RecordedFeePayment(RECEIPT, "RCPT-SYNTHETIC", "CASH", RECEIVED, 45,
                ISSUED.plusDays(2), false, null);
        fixture.expect("p.school_id=:school and p.invoice_id=:invoice and p.id=:payment",
                Map.of("school", SCHOOL, "invoice", INVOICE, "payment", RECEIPT), RecordedFeePayment.class, "optional",
                Optional.of(original));

        assertEquals(new RecordedPaymentResult(original, false), fixture.record());
        fixture.done();
    }

    @Test void deniedAfterInvoiceCheckDoesNotContinueToOperationLock() {
        var fixture = new Fixture();
        fixture.invoiceLockCheck();
        fixture.authority(true, false);

        assertEquals(HttpStatus.FORBIDDEN, assertThrows(ResponseStatusException.class, fixture::record).getStatusCode());
        fixture.done();
    }

    private static final class Fixture {
        record Step(String sql, Map<String, Object> bindings, Class<?> projection, String resultMethod, Object result) {}
        final ArrayDeque<Step> steps = new ArrayDeque<>();
        final JdbcClient db = this::statement;
        final FeeRecordedPaymentService service = new FeeRecordedPaymentService(db, new SchoolService(db), null);

        RecordedPaymentResult record() { return service.record(ACTOR, SCHOOL, INVOICE, RETRY); }

        void invoiceLockCheck() {
            authority(true, true);
            expect("f.school_id=:school and f.id=:invoice and f.state='ISSUED' for update of f",
                    Map.of("school", SCHOOL, "invoice", INVOICE), RecordedFeeInvoice.class,
                    "optional", Optional.of(new RecordedFeeInvoice("INR", ISSUED, "Asia/Kolkata")));
        }

        void operationLock() {
            expect("as fee_record_lock", Map.of("key", "eduverse:fee-record-operation:" + SCHOOL + ":" + OPERATION),
                    Integer.class, "single", 1);
        }

        void authority(boolean canRead, boolean canRecord) {
            expect("select set_config('eduverse.school_id', :school, true)",
                    Map.of("school", SCHOOL.toString()), String.class, "single", SCHOOL.toString());
            permission(READ, canRead);
            if (canRead) permission(RECORD, canRecord);
        }

        void permission(String permission, boolean allowed) {
            expect("m.school_id=:school and m.subject=:subject and m.active and rp.permission=:permission",
                    Map.of("school", SCHOOL, "subject", ACTOR, "permission", permission, "ignoreAvailability", false),
                    Boolean.class, "single", allowed);
        }

        void expect(String sql, Map<String, Object> bindings, Class<?> projection, String method, Object result) {
            steps.add(new Step(sql, bindings, projection, method, result));
        }

        JdbcClient.StatementSpec statement(String source) {
            var step = steps.pollFirst();
            assertNotNull(step, "unexpected receipt source or write");
            assertTrue(source.strip().replaceAll("\\s+", " ").contains(step.sql()), "fee authority/read order changed");
            var bindings = new HashMap<String, Object>();
            var type = JdbcClient.StatementSpec.class;
            return type.cast(Proxy.newProxyInstance(type.getClassLoader(), new Class<?>[]{type}, (self, method, args) ->
                    switch (method.getName()) {
                        case "param" -> {
                            assertEquals(2, args.length);
                            assertFalse(bindings.containsKey((String) args[0]));
                            bindings.put((String) args[0], args[1]);
                            yield self;
                        }
                        case "query" -> {
                            assertEquals(step.bindings(), bindings);
                            assertEquals(step.projection(), args[0]);
                            var resultType = JdbcClient.MappedQuerySpec.class;
                            yield Proxy.newProxyInstance(resultType.getClassLoader(), new Class<?>[]{resultType},
                                    (result, handle, unused) -> {
                                        assertEquals(step.resultMethod(), handle.getName());
                                        return step.result();
                                    });
                        }
                        default -> throw new AssertionError("The authority contract permits no ledger or audit writes");
                    }));
        }

        void done() { assertTrue(steps.isEmpty(), "expected authority or receipt reads not completed"); }
    }
}
