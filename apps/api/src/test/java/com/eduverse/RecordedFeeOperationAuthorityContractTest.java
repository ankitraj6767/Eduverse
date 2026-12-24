package com.eduverse;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.io.IOException;
import java.lang.reflect.Proxy;
import java.math.BigDecimal;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.util.ArrayDeque;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;
import java.util.function.Consumer;
import java.util.function.Supplier;
import org.junit.jupiter.api.Test;
import org.postgresql.core.Encoding;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.web.server.ResponseStatusException;

/** Ordinary authority, receipt replay and audit binding contracts without a database. */
final class RecordedFeeOperationAuthorityContractTest {
    private static UUID id(int n) { return new UUID(0, n); }
    private static final UUID SCHOOL = id(1), INVOICE = id(2), OPERATION = id(3), RECEIPT = id(4);
    private static final String ACTOR = "synthetic-fee-registrar";
    private static final String READ = "fees.read", RECORD = "fees.payments.record", REVERSE = "fees.payments.reverse";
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
        fixture.authority(true,true);
        var original = new RecordedFeePayment(RECEIPT, "RCPT-SYNTHETIC", "CASH", RECEIVED, 45,
                ISSUED.plusDays(2), false, null);
        fixture.expect("p.school_id=:school and p.invoice_id=:invoice and p.id=:payment",
                Map.of("school", SCHOOL, "invoice", INVOICE, "payment", RECEIPT), RecordedFeePayment.class, "optional",
                Optional.of(original));
        fixture.authority(true,true);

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

    @Test void newOfflineReceiptAuditIdentifiesTheExactReceiptAndInvoice() {
        var fixture = new Fixture();
        fixture.invoiceLockCheck();
        fixture.authority(true, true);
        fixture.operationLock();
        fixture.authority(true, true);
        fixture.expect("from fee_recorded_payment where school_id=:school and operation_id=:operation",
                Map.of("school", SCHOOL, "operation", OPERATION), FeeOperation.class, "optional", Optional.empty());
        fixture.authority(true,true);
        fixture.expect("sum(amount_minor),0) from fee_invoice_line", Map.of("school", SCHOOL, "invoice", INVOICE),
                Long.class, "single", 100L);
        fixture.expect("sum(p.amount_minor),0) from fee_recorded_payment p", Map.of("school", SCHOOL, "invoice", INVOICE),
                BigDecimal.class, "single", BigDecimal.ZERO);
        fixture.authority(true,true);
        var captured = new java.util.concurrent.atomic.AtomicReference<RecordedFeePayment>();
        fixture.write("insert into fee_recorded_payment(school_id,invoice_id,id,operation_id,receipt_reference,method,received_on,amount_minor)",
                bindings -> {
                    var payment = (UUID) bindings.get("id");
                    var reference = "RCPT-" + payment.toString().replace("-", "").toUpperCase(java.util.Locale.ROOT);
                    assertEquals(Map.of("school", SCHOOL, "invoice", INVOICE, "id", payment, "operation", OPERATION,
                            "reference", reference, "method", "CASH", "day", RECEIVED, "amount", 45L), bindings);
                    captured.set(new RecordedFeePayment(payment, reference, "CASH", RECEIVED, 45L, ISSUED, false, null));
                });
        fixture.authority(true,true);
        fixture.audit("fees.payment.offline-recorded", () -> captured.get().id());
        fixture.readReceipt(captured::get);
        fixture.authority(true,true);

        var response = fixture.record();
        assertNotNull(captured.get());
        assertEquals(new RecordedPaymentResult(captured.get(), true), response);
        fixture.done();
    }

    @Test void unpairedSurrogateInReversalReasonDoesNotWriteAnAlteredExplanation() throws IOException {
        for (char unpaired : new char[]{(char)0xd83d, (char)0xde42}) {
            var fixture = new Fixture();
            fixture.operation = REVERSE;
            fixture.invoiceLockCheck();
            fixture.authority(true, true);
            fixture.readReceipt(() -> new RecordedFeePayment(RECEIPT, "RCPT-SYNTHETIC", "CASH", RECEIVED, 45,
                ISSUED.plusDays(2), false, null));
            fixture.authority(true,true);
            var reason = "Duplicate entry " + unpaired + " to review";
            assertFalse(reason.equals(storageRoundTrip(reason)));
            assertEquals(HttpStatus.BAD_REQUEST, assertThrows(ResponseStatusException.class,
                () -> fixture.reverse(reason)).getStatusCode());
            fixture.done();
        }
    }

    @Test void originalAndExactRetriedReversalUseOneAuditEventForTheSameReceipt() throws IOException {
        String reason = "Duplicate entry / दोहरा रिकॉर्ड " + new String(Character.toChars(0x1f642));
        assertEquals(reason, storageRoundTrip(reason));
        var fixture = new Fixture();
        fixture.operation = REVERSE;
        var original = new RecordedFeePayment(RECEIPT, "RCPT-SYNTHETIC", "CASH", RECEIVED, 45,
                ISSUED.plusDays(2), false, null);
        var reversed = new RecordedFeePayment(RECEIPT, original.receiptReference(), original.method(), RECEIVED, 45,
                original.createdAt(), true, ISSUED.plusDays(3));
        fixture.invoiceLockCheck();
        fixture.authority(true, true);
        fixture.readReceipt(() -> original);
        fixture.authority(true,true);
        fixture.write("insert into fee_recorded_payment_reversal(school_id,invoice_id,payment_id,reason)",
                bindings -> assertEquals(Map.of("school", SCHOOL, "invoice", INVOICE,
                        "payment", RECEIPT, "reason", reason), bindings));
        fixture.authority(true,true);
        fixture.audit("fees.payment.offline-reversed", () -> RECEIPT);
        fixture.authority(true,true);
        fixture.readReceipt(() -> reversed);
        fixture.authority(true,true);
        assertEquals(reversed, fixture.reverse("  " + reason + "  "));
        fixture.done();

        fixture.invoiceLockCheck();
        fixture.authority(true, true);
        fixture.readReceipt(() -> reversed);
        fixture.authority(true,true);
        fixture.expect("from fee_recorded_payment_reversal where school_id=:school and invoice_id=:invoice and payment_id=:payment",
                Map.of("school", SCHOOL, "invoice", INVOICE, "payment", RECEIPT), String.class, "single", reason);
        fixture.authority(true,true);
        assertEquals(reversed, fixture.reverse(reason));
        fixture.done();
    }

    @Test void reversalWithLateReadbackAuthorityLossDoesNotDeliverReceipt() {
        var fixture=new Fixture();
        fixture.operation=REVERSE;
        var original=new RecordedFeePayment(RECEIPT,"RCPT-SYNTHETIC","CASH",RECEIVED,45,ISSUED,false,null);
        var reversed=new RecordedFeePayment(RECEIPT,original.receiptReference(),original.method(),RECEIVED,45,ISSUED,true,ISSUED.plusDays(3));
        fixture.invoiceLockCheck();
        fixture.authority(true,true);
        fixture.readReceipt(()->original);
        fixture.authority(true,true);
        fixture.write("insert into fee_recorded_payment_reversal(school_id,invoice_id,payment_id,reason)",
            bindings->assertEquals(Map.of("school",SCHOOL,"invoice",INVOICE,"payment",RECEIPT,"reason","Correction"),bindings));
        fixture.authority(true,true);
        fixture.audit("fees.payment.offline-reversed",()->RECEIPT);
        fixture.authority(true,true);
        fixture.readReceipt(()->reversed);
        fixture.authority(true,false);
        assertEquals(HttpStatus.FORBIDDEN,assertThrows(ResponseStatusException.class,()->fixture.reverse("Correction")).getStatusCode());
        fixture.done();
    }

    @Test void reversedReceiptReplayReprovesAuthorityAfterExactSavedReason() {
        var fixture=new Fixture();
        fixture.operation=REVERSE;
        var reversed=new RecordedFeePayment(RECEIPT,"RCPT-SYNTHETIC","CASH",RECEIVED,45,ISSUED,true,ISSUED.plusDays(3));
        fixture.invoiceLockCheck();
        fixture.authority(true,true);
        fixture.readReceipt(()->reversed);
        fixture.authority(true,true);
        fixture.expect("from fee_recorded_payment_reversal where school_id=:school and invoice_id=:invoice and payment_id=:payment",
            Map.of("school",SCHOOL,"invoice",INVOICE,"payment",RECEIPT),String.class,"single","Correction");
        fixture.authority(false,true);
        assertEquals(HttpStatus.FORBIDDEN,assertThrows(ResponseStatusException.class,()->fixture.reverse("Correction")).getStatusCode());
        fixture.done();
    }

    @Test void standardLedgerRejectsAnExactActiveSumBeyondItsInvoiceBeforeLongConversion() {
        var fixture=new Fixture();
        fixture.ledgerReview();
        var huge=BigDecimal.valueOf(9_007_199_254_740_991L).multiply(BigDecimal.valueOf(1025));
        assertTrue(huge.compareTo(BigDecimal.valueOf(Long.MAX_VALUE))>0);
        fixture.expect("p.school_id=:school and p.invoice_id=:invoice order by p.id limit :limit",
            Map.of("school",SCHOOL,"invoice",INVOICE,"limit",10),null,"must not execute",null);
        fixture.exactBalance(200_000_000_000L,huge);

        var denied=assertThrows(ResponseStatusException.class,fixture::ledger);
        assertEquals(HttpStatus.CONFLICT,denied.getStatusCode());
        fixture.done();
    }

    @Test void standardLedgerStillProjectsAnExactPartialBalanceAndTheSameReceiptPage() {
        var fixture=new Fixture();
        fixture.ledgerReview();
        var receipt=new RecordedFeePayment(RECEIPT,"RCPT-SYNTHETIC","CASH",RECEIVED,45,ISSUED,false,null);
        fixture.expect("p.school_id=:school and p.invoice_id=:invoice order by p.id limit :limit",
            Map.of("school",SCHOOL,"invoice",INVOICE,"limit",10),RecordedFeePayment.class,"list",List.of(receipt));
        fixture.exactBalance(100L,BigDecimal.valueOf(45));
        fixture.permission(READ,true);

        assertEquals(new RecordedFeeLedger(new RecordedFeeBalance("INR",100,45,55),List.of(receipt)),fixture.ledger());
        fixture.done();
    }

    @Test void staffReceiptDeliveryRequiresCurrentReadGrantAfterSelectingTheExactPage() {
        var fixture=new Fixture();
        fixture.ledgerReview();
        var receipt=new RecordedFeePayment(RECEIPT,"RCPT-SYNTHETIC","CASH",RECEIVED,45,ISSUED,false,null);
        fixture.expect("p.school_id=:school and p.invoice_id=:invoice order by p.id limit :limit",
            Map.of("school",SCHOOL,"invoice",INVOICE,"limit",10),RecordedFeePayment.class,"list",List.of(receipt));
        fixture.exactBalance(100L,BigDecimal.valueOf(45));
        fixture.permission(READ,false);

        assertEquals(HttpStatus.FORBIDDEN,assertThrows(ResponseStatusException.class,fixture::ledger).getStatusCode());
        fixture.done();
    }

    @Test void issuedHeaderWithoutLineBasisIsNotAZeroBalanceForStaffOrFamily() {
        for (boolean family : List.of(false, true)) {
            var fixture=new Fixture();
            if(family) fixture.familyReview(); else fixture.ledgerReview();
            fixture.prepareReceiptPage();
            fixture.invoiceLineTotal(0L);

            var failure=assertThrows(ResponseStatusException.class, family?fixture::familyLedger:fixture::ledger);
            assertEquals(HttpStatus.CONFLICT,failure.getStatusCode());
            fixture.done();
        }
    }

    @Test void familyStillSeesAnExactlySettledPositiveInvoiceAndItsReceipt() {
        var fixture=new Fixture();
        var receipt=new RecordedFeePayment(RECEIPT,"RCPT-SYNTHETIC","CASH",RECEIVED,100,ISSUED,false,null);
        fixture.familyReview();
        fixture.expect("p.school_id=:school and p.invoice_id=:invoice order by p.id limit :limit",
            Map.of("school",SCHOOL,"invoice",INVOICE,"limit",10),RecordedFeePayment.class,"list",List.of(receipt));
        fixture.exactBalance(100L,BigDecimal.valueOf(100));
        fixture.familyAccess();

        assertEquals(new RecordedFeeLedger(new RecordedFeeBalance("INR",100,100,0),List.of(receipt)),fixture.familyLedger());
        fixture.done();
    }

    private static String storageRoundTrip(String reason) throws IOException {
        var utf8=Encoding.getDatabaseEncoding("UTF8");
        return utf8.decode(utf8.encode(reason));
    }

    private static final class Fixture {
        record Step(String sql, Consumer<Map<String, Object>> verifyBindings, Class<?> projection,
                    String resultMethod, Supplier<?> result) {}
        final ArrayDeque<Step> steps = new ArrayDeque<>();
        String operation = RECORD;
        final JdbcClient db = this::statement;
        final SchoolService schools = new SchoolService(db);
        final FeeRecordedPaymentService service = new FeeRecordedPaymentService(db, schools, new FamilyFeeService(db,schools));

        RecordedPaymentResult record() { return service.record(ACTOR, SCHOOL, INVOICE, RETRY); }

        RecordedFeePayment reverse(String explanation) {
            return service.reverse(ACTOR, SCHOOL, INVOICE, RECEIPT, new ReverseRecordedFeePayment(explanation));
        }

        void audit(String action, Supplier<UUID> payment) {
            write("insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id) "
                    + "values(:audit,:school,:actor,:action,:payment,:invoice)", bindings -> {
                var audit = (UUID) bindings.get("audit");
                assertNotNull(audit);
                assertFalse(audit.equals(payment.get()));
                assertEquals(Map.of("audit", audit, "school", SCHOOL, "actor", ACTOR, "action", action,
                        "payment", payment.get(), "invoice", INVOICE), bindings);
            });
        }

        void readReceipt(Supplier<RecordedFeePayment> value) {
            steps.add(new Step("p.school_id=:school and p.invoice_id=:invoice and p.id=:payment",
                    bindings -> assertEquals(Map.of("school", SCHOOL, "invoice", INVOICE, "payment", value.get().id()), bindings),
                    RecordedFeePayment.class, "optional", () -> Optional.of(value.get())));
        }

        void write(String sql, Consumer<Map<String, Object>> verifyBindings) {
            steps.add(new Step(sql, verifyBindings, null, "update", () -> 1));
        }

        void invoiceLockCheck() {
            schoolScope();
            authority(true, true);
            expect("f.school_id=:school and f.id=:invoice and f.state='ISSUED' for update of f",
                    Map.of("school", SCHOOL, "invoice", INVOICE), RecordedFeeInvoice.class,
                    "optional", Optional.of(new RecordedFeeInvoice("INR", ISSUED, "Asia/Kolkata")));
        }

        RecordedFeeLedger ledger() { return service.list(ACTOR,SCHOOL,INVOICE,10,null); }

        void ledgerReview() {
            schoolScope();
            permission(READ,true);
            sharedIssuedInvoice();
        }

        void familyReview() {
            familyAccess();
            sharedIssuedInvoice();
        }

        RecordedFeeLedger familyLedger() { return service.familyLedger(ACTOR,SCHOOL,INVOICE,10,null); }

        void familyAccess() {
            expect("m.school_id=:school and m.subject=:actor and m.active",
                Map.of("school",SCHOOL,"actor",ACTOR),Boolean.class,"single",true);
            schoolScope();
            expect("where i.school_id=:school and i.id=:invoice and i.state='ISSUED'",
                Map.of("school",SCHOOL,"actor",ACTOR,"invoice",INVOICE),Boolean.class,"single",true);
        }

        void prepareReceiptPage() {
            expect("p.school_id=:school and p.invoice_id=:invoice order by p.id limit :limit",
                Map.of("school",SCHOOL,"invoice",INVOICE,"limit",10),null,"must not execute",null);
        }

        void sharedIssuedInvoice() {
            expect("f.school_id=:school and f.id=:invoice and f.state='ISSUED' for share of f",
                Map.of("school",SCHOOL,"invoice",INVOICE),RecordedFeeInvoice.class,"optional",
                Optional.of(new RecordedFeeInvoice("INR",ISSUED,"Asia/Kolkata")));
        }

        void invoiceLineTotal(long invoice) {
            expect("sum(amount_minor),0) from fee_invoice_line where school_id=:school and invoice_id=:invoice",
                Map.of("school",SCHOOL,"invoice",INVOICE),Long.class,"single",invoice);
        }

        void exactBalance(long invoice,BigDecimal active) {
            invoiceLineTotal(invoice);
            expect("sum(p.amount_minor),0) from fee_recorded_payment p where p.school_id=:school and p.invoice_id=:invoice "
                + "and not exists ( select 1 from fee_recorded_payment_reversal r where r.school_id=p.school_id and r.payment_id=p.id)",
                Map.of("school",SCHOOL,"invoice",INVOICE),BigDecimal.class,"single",active);
        }

        void operationLock() {
            expect("as fee_record_lock", Map.of("key", "eduverse:fee-record-operation:" + SCHOOL + ":" + OPERATION),
                    Integer.class, "single", 1);
        }

        void schoolScope() {
            expect("select set_config('eduverse.school_id', :school, true)",
                Map.of("school", SCHOOL.toString()), String.class, "single", SCHOOL.toString());
        }

        void authority(boolean canRead, boolean canRecord) {
            if(operation.equals(RECORD)){
                expect("select count(distinct rp.permission)=2",Map.of("school",SCHOOL,"actor",ACTOR),
                    Boolean.class,"single",canRead&&canRecord);
            }else{
                expect("rp.permission in ('fees.read','fees.payments.reverse')",Map.of("school",SCHOOL,"actor",ACTOR),
                    Boolean.class,"single",canRead&&canRecord);
            }
        }

        void permission(String permission, boolean allowed) {
            expect("m.school_id=:school and m.subject=:subject and m.active and rp.permission=:permission",
                    Map.of("school", SCHOOL, "subject", ACTOR, "permission", permission, "ignoreAvailability", false),
                    Boolean.class, "single", allowed);
        }

        void expect(String sql, Map<String, Object> bindings, Class<?> projection, String method, Object result) {
            steps.add(new Step(sql, actual -> assertEquals(bindings, actual), projection, method, () -> result));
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
                            assertFalse(step.resultMethod().equals("update"));
                            step.verifyBindings().accept(bindings);
                            assertEquals(step.projection(), args[0]);
                            var resultType = JdbcClient.MappedQuerySpec.class;
                            yield Proxy.newProxyInstance(resultType.getClassLoader(), new Class<?>[]{resultType},
                                    (result, handle, unused) -> {
                                        assertEquals(step.resultMethod(), handle.getName());
                                        return step.result().get();
                                    });
                        }
                        case "update" -> {
                            assertEquals("update", step.resultMethod());
                            step.verifyBindings().accept(bindings);
                            yield step.result().get();
                        }
                        default -> throw new AssertionError("Unsupported database interaction");
                    }));
        }

        void done() { assertTrue(steps.isEmpty(), "expected authority or receipt reads not completed"); }
    }
}
