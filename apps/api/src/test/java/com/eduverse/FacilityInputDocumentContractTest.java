package com.eduverse;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.time.OffsetDateTime;
import java.util.UUID;
import org.junit.jupiter.api.Test;

final class FacilityInputDocumentContractTest {
    private static final ObjectMapper JSON = new ObjectMapper();
    private static final String BOOK = """
        {"startsAt":"2026-11-28T10:00:00+05:30","endsAt":"2026-11-28T10:30:00+05:30",
         "operationId":"00000000-0000-0000-0000-000000000051"}
        """;
    private static final String REPORT = """
        {"kind":"LIGHTING","summary":"Replace reading lamp","operationId":"00000000-0000-0000-0000-000000000052"}
        """;

    @Test void validReservationStillDecodesWithTrailingWhitespace() throws Exception {
        var body = JSON.readValue(BOOK + " \t\r\n", FacilityInput.class);
        body.exact("startsAt", "endsAt", "operationId");
        assertEquals(OffsetDateTime.parse("2026-11-28T10:00:00+05:30"), body.offset("startsAt"));
        assertEquals(OffsetDateTime.parse("2026-11-28T10:30:00+05:30"), body.offset("endsAt"));
        assertEquals(UUID.fromString("00000000-0000-0000-0000-000000000051"), body.operation());
    }

    @Test void validMaintenanceBodyPreservesExistingValues() throws Exception {
        var body = JSON.readValue(REPORT, FacilityInput.class);
        body.exact("kind", "summary", "operationId");
        assertEquals("LIGHTING", body.string("kind"));
        assertEquals("Replace reading lamp", body.text("summary"));
    }

    @Test void concatenatedObjectsAreNotAnExactStandaloneRequest() {
        assertThrows(JsonProcessingException.class, () -> JSON.readValue(BOOK + REPORT, FacilityInput.class));
    }

    @Test void trailingScalarOrUnparsedGarbageIsNotIgnored() {
        for (var tail : new String[]{"null", "true", "42", "[]", "!", "{\n"}) {
            assertThrows(JsonProcessingException.class, () -> JSON.readValue(REPORT + tail, FacilityInput.class));
        }
    }

    @Test void duplicateAndNestedFirstObjectFieldsRemainRejected() {
        for (var body : new String[]{
                "{\"expectedRevision\":1,\"expectedRevision\":2}",
                "{\"expectedRevision\":{\"hidden\":1}}", "[{\"expectedRevision\":1}]"}) {
            assertThrows(JsonProcessingException.class, () -> JSON.readValue(body, FacilityInput.class));
        }
    }
}
