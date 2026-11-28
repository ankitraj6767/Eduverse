package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.SerializationFeature;
import com.fasterxml.jackson.databind.json.JsonMapper;
import com.fasterxml.jackson.datatype.jsr310.JavaTimeModule;
import java.lang.reflect.Method;
import java.math.BigDecimal;
import java.time.LocalDate;
import org.junit.jupiter.api.Test;

import static com.eduverse.RecordedIntegrityIssue.*;
import static com.eduverse.RecordedIntegrityStatus.*;
import static org.junit.jupiter.api.Assertions.*;

/**
 * Pure defensive projection checks; no Spring context, SQL, authorization,
 * payment provider, receipt mutation or settlement proof.
 */
final class RecordedInvoiceIntegrityProjectionTest {
    private static final LocalDate TODAY = LocalDate.of(2026, 11, 28);
    private static final JsonMapper JSON = JsonMapper.builder().addModule(new JavaTimeModule())
        .disable(SerializationFeature.WRITE_DATES_AS_TIMESTAMPS).build();

    @Test void inconsistentReceiptPartitionCannotDeclareAnOtherwiseFullyRecordedInvoicePaid() throws Exception {
        var view = project(new RecordedInvoiceSums("INR", TODAY, 2, 1, 2, false,
            amount("1000"), amount("750"), amount("1099"), amount("300"), amount("100"), amount("1000")));

        // Active == invoice alone cannot establish an authoritative remaining amount.
        assertEquals(NEEDS_REVIEW, view.status());
        assertEquals(java.util.List.of(RECEIPT_PARTITION_MISMATCH), view.discrepancies());
        assertNull(view.remainingMinor());
        var payload = wire(view);
        assertEquals("NEEDS_REVIEW", payload.path("status").textValue());
        assertEquals("RECEIPT_PARTITION_MISMATCH", payload.path("discrepancies").get(0).textValue());
        assertTrue(payload.has("remainingMinor") && payload.get("remainingMinor").isNull());
        assertText(payload, "invoiceMinor", "1000");
        assertText(payload, "scheduledThroughTodayMinor", "750");
        assertText(payload, "grossRecordedMinor", "1099");
        assertText(payload, "reversedMinor", "100");
        assertText(payload, "activeRecordedMinor", "1000");
    }

    @Test void multipleIntegrityIssuesKeepBothUnavailableAmountsExplicitlyNull() throws Exception {
        var view = project(new RecordedInvoiceSums("ZZZ", TODAY, 2, 1, 2, true,
            amount("1000"), amount("750"), amount("1499"), amount("1001"), amount("300"), amount("1200")));

        assertEquals(NEEDS_REVIEW, view.status());
        assertEquals(java.util.List.of(INVALID_LINE_SCHEDULE, UNSUPPORTED_CURRENCY, RECEIPT_PARTITION_MISMATCH,
            RECEIPT_EXCEEDS_INVOICE, ACTIVE_EXCEEDS_INVOICE), view.discrepancies());
        var payload = wire(view);
        for (var field : java.util.List.of("currencyMinorDigits", "scheduledThroughTodayMinor", "remainingMinor")) {
            assertTrue(payload.has(field) && payload.get(field).isNull(), field);
        }
        assertText(payload, "schoolToday", "2026-11-28");
        assertText(payload, "grossRecordedMinor", "1499");
        assertText(payload, "reversedMinor", "300");
        assertText(payload, "activeRecordedMinor", "1200");
    }

    @Test void validFullyReversedHistoryRetainsExactLargeTotalsAndDoesNotImplyZeroHistory() throws Exception {
        // Each underlying receipt could be within the invoice bound. Only the
        // complete, fully reversed history exceeds a signed 64-bit aggregate.
        var total = amount("20000000000000000000");
        var view = project(new RecordedInvoiceSums("INR", TODAY, 20, 1, 20, false,
            amount("200000000000"), amount("100000000000"), total,
            amount("200000000000"), total, amount("0")));

        assertEquals(UNRECORDED, view.status()); // no currently active receipt
        assertTrue(view.discrepancies().isEmpty());
        var payload = wire(view);
        assertText(payload, "grossRecordedMinor", total.toPlainString());
        assertText(payload, "reversedMinor", total.toPlainString());
        assertText(payload, "activeRecordedMinor", "0");
        assertText(payload, "remainingMinor", "200000000000");
        assertText(payload, "scheduledThroughTodayMinor", "100000000000");
    }

    private static RecordedInvoiceIntegrity project(RecordedInvoiceSums sums) throws ReflectiveOperationException {
        // Bind to the actual pure private projection without expanding its API.
        Method method = FeeRecordedPaymentService.class.getDeclaredMethod("integrityView", RecordedInvoiceSums.class);
        assertTrue(method.trySetAccessible(), "internal offline test seam was unavailable");
        return (RecordedInvoiceIntegrity) method.invoke(null, sums);
    }

    private static JsonNode wire(RecordedInvoiceIntegrity view) throws java.io.IOException {
        return JSON.readTree(JSON.writeValueAsBytes(view));
    }

    private static BigDecimal amount(String minor) { return new BigDecimal(minor); }

    private static void assertText(JsonNode payload, String field, String value) {
        assertTrue(payload.path(field).isTextual(), field);
        assertEquals(value, payload.path(field).textValue(), field);
    }
}
