package com.eduverse;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.fasterxml.jackson.annotation.JsonInclude;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.json.JsonMapper;
import com.fasterxml.jackson.datatype.jsr310.JavaTimeModule;
import java.lang.reflect.Proxy;
import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import java.util.stream.Stream;
import org.junit.jupiter.api.Test;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.web.server.ResponseStatusException;

final class RecordedInvoiceIntegrityContractTest {
    private static final UUID SCHOOL = new UUID(0, 31), INVOICE = new UUID(0, 32);
    private static final String ACTOR = "synthetic-fee-reader";
    private static final LocalDate DATE = LocalDate.of(2026, 11, 28);
    private static final List<String> COMPLETE_TRACE = List.of("scope", "fees.read", "snapshot", "scope", "fees.read");

    @Test void exactReversedTotalsBeyondLongStayDecimalStringsOnTheExistingWireModel() {
        var fixture = new ReadOnlySnapshot(row(false, "99999999999999999999", "99999999999999998999", "1000"), 0);
        var report = fixture.read();
        assertEquals(RecordedIntegrityStatus.PARTIALLY_RECORDED, report.status());
        assertEquals(3, report.currencyMinorDigits());
        assertEquals("1000", report.remainingMinor());
        assertEquals(List.of(), report.discrepancies());
        var wire = mapper().valueToTree(report);
        assertTrue(wire.get("grossRecordedMinor").isTextual());
        assertEquals("99999999999999999999", wire.get("grossRecordedMinor").textValue());
        assertEquals("99999999999999998999", wire.get("reversedMinor").textValue());
        assertEquals("900", wire.get("scheduledThroughTodayMinor").textValue());
        var fields = new HashSet<String>();
        wire.fieldNames().forEachRemaining(fields::add);
        assertEquals(Set.of("currency","currencyMinorDigits","schoolToday","invoiceMinor","scheduledThroughTodayMinor",
            "grossRecordedMinor","reversedMinor","activeRecordedMinor","remainingMinor","status","discrepancies"), fields);
        assertEquals(COMPLETE_TRACE, fixture.calls);
    }

    @Test void disagreeingReceiptPartitionsNeverImplyFullPaymentOrAUsableBalance() {
        // Represents a diagnostic inconsistency, not rows inserted into or reachable through the database.
        var fixture = new ReadOnlySnapshot(row(false, "2500", "400", "2000"), 0);
        var report = fixture.read();
        assertEquals(RecordedIntegrityStatus.NEEDS_REVIEW, report.status());
        assertEquals(List.of(RecordedIntegrityIssue.RECEIPT_PARTITION_MISMATCH), report.discrepancies());
        var wire = mapper().valueToTree(report);
        assertTrue(wire.get("remainingMinor").isNull());
        assertEquals("900", wire.get("scheduledThroughTodayMinor").textValue());
        assertEquals(COMPLETE_TRACE, fixture.calls);
    }

    @Test void invalidScheduleSuppressesDerivedAmountsWithoutHidingTheStoredReceiptTotals() {
        var fixture = new ReadOnlySnapshot(row(true, "2100", "100", "2000"), 0);
        var report = fixture.read();
        assertEquals(RecordedIntegrityStatus.NEEDS_REVIEW, report.status());
        assertEquals(List.of(RecordedIntegrityIssue.INVALID_LINE_SCHEDULE), report.discrepancies());
        var wire = mapper().valueToTree(report);
        assertTrue(wire.get("remainingMinor").isNull());
        assertTrue(wire.get("scheduledThroughTodayMinor").isNull());
        assertEquals("2000", wire.get("activeRecordedMinor").textValue());
        assertEquals(COMPLETE_TRACE, fixture.calls);
    }

    @Test void deniedReaderDoesNotQueryAndPostReadDenialDoesNotReturnThePreview() {
        var before = new ReadOnlySnapshot(row(false, "0", "0", "0"), 1);
        var after = new ReadOnlySnapshot(row(false, "0", "0", "0"), 2);
        assertEquals(HttpStatus.FORBIDDEN, assertThrows(ResponseStatusException.class, before::read).getStatusCode());
        assertEquals(List.of("scope", "fees.read"), before.calls);
        assertEquals(HttpStatus.FORBIDDEN, assertThrows(ResponseStatusException.class, after::read).getStatusCode());
        assertEquals(COMPLETE_TRACE, after.calls);
    }

    @Test void noMatchingIssuedInvoiceIsNotSynthesizedIntoAZeroBalance() {
        var fixture = new ReadOnlySnapshot(null, 0);
        assertEquals(HttpStatus.NOT_FOUND, assertThrows(ResponseStatusException.class, fixture::read).getStatusCode());
        assertEquals(COMPLETE_TRACE, fixture.calls);
    }

    private static ObjectMapper mapper() {
        return JsonMapper.builder().addModule(new JavaTimeModule())
            .defaultPropertyInclusion(JsonInclude.Value.construct(JsonInclude.Include.NON_NULL, JsonInclude.Include.NON_NULL))
            .build();
    }

    private static RecordedInvoiceSums row(boolean invalidSchedule, String gross, String reversed, String active) {
        return new RecordedInvoiceSums("KWD", DATE, 2, 1, 2, invalidSchedule,
            new BigDecimal("2000"), new BigDecimal("900"), new BigDecimal(gross), new BigDecimal("1000"),
            new BigDecimal(reversed), new BigDecimal(active));
    }

    private static final class ReadOnlySnapshot {
        final List<String> calls = new ArrayList<>();
        final FeeRecordedPaymentService service;
        int checks;

        ReadOnlySnapshot(RecordedInvoiceSums snapshot, int denyOnCheck) {
            JdbcClient db = sql -> {
                // Only the exact issued, same-tenant, same-invoice aggregate read is permitted.
                assertTrue(sql.contains("where f.school_id=:school and f.id=:invoice and f.state='ISSUED'"));
                assertFalse(sql.contains("insert into") || sql.contains("update ") || sql.contains("for share"));
                var spec = JdbcClient.StatementSpec.class;
                var binds = new HashMap<String, Object>();
                return spec.cast(Proxy.newProxyInstance(spec.getClassLoader(), new Class<?>[]{spec},
                    (proxy, method, args) -> {
                        if (method.getName().equals("param") && args != null && args.length == 2
                                && args[0] instanceof String name) {
                            if (args[1] == null || binds.putIfAbsent(name, args[1]) != null)
                                throw new AssertionError("Unexpected parameter");
                            return proxy;
                        }
                        if (method.getName().equals("query") && args != null && args.length == 1
                                && args[0] == RecordedInvoiceSums.class) {
                            assertEquals(Map.of("school", SCHOOL, "invoice", INVOICE), binds);
                            return new JdbcClient.MappedQuerySpec<RecordedInvoiceSums>() {
                                @Override public Stream<RecordedInvoiceSums> stream() { throw new AssertionError("Unexpected stream"); }
                                @Override public List<RecordedInvoiceSums> list() { throw new AssertionError("Unexpected list"); }
                                @Override public java.util.Optional<RecordedInvoiceSums> optional() {
                                    calls.add("snapshot");
                                    return java.util.Optional.ofNullable(snapshot);
                                }
                            };
                        }
                        throw new AssertionError("Unexpected JDBC action: " + method.getName());
                    }));
            };
            var schools = new SchoolService(db) {
                @Override void scope(UUID school) {
                    assertEquals(SCHOOL, school);
                    calls.add("scope");
                }
                @Override void require(String actor, UUID school, String permission) {
                    assertEquals(ACTOR, actor);
                    assertEquals(SCHOOL, school);
                    assertEquals("fees.read", permission);
                    calls.add(permission);
                    if (++checks == denyOnCheck) throw new ResponseStatusException(HttpStatus.FORBIDDEN);
                }
            };
            service = new FeeRecordedPaymentService(db, schools, new FamilyFeeService(db, schools));
        }

        RecordedInvoiceIntegrity read() { return service.integrity(ACTOR, SCHOOL, INVOICE); }
    }
}
