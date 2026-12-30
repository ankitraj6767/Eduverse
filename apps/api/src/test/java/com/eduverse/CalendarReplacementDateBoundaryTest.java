package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.io.IOException;
import java.time.LocalDate;
import org.junit.jupiter.api.Test;
import org.springframework.http.HttpStatus;
import org.springframework.web.server.ResponseStatusException;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

final class CalendarReplacementDateBoundaryTest {
    private final ObjectMapper json = new ObjectMapper();

    private CalendarDraftInterval review(String start, String end) throws IOException {
        String body = """
            {"targetStartsOn":"%s","targetEndsOn":"%s"}
            """.formatted(start, end);
        try (var parser = json.getFactory().createParser(body)) {
            parser.nextToken();
            // Only the reviewed interval's existing business date bounds are exercised.
            return new CalendarReplacementCodec.Review().deserialize(parser, null).target();
        }
    }

    @Test void exactMaximumDurationIsAcceptedAndOneDayLongerIsRejected() throws IOException {
        LocalDate start = LocalDate.of(2024, 1, 1);
        LocalDate end = start.plusDays(366);
        assertEquals(new CalendarDraftInterval(start, end), review(start.toString(), end.toString()));
        rejected(start.toString(), end.plusDays(1).toString());
    }

    @Test void firstAndLastSupportedCalendarYearsAreInclusive() throws IOException {
        assertEquals(new CalendarDraftInterval(LocalDate.of(1900, 1, 1), LocalDate.of(1900, 1, 1)),
            review("1900-01-01", "1900-01-01"));
        assertEquals(new CalendarDraftInterval(LocalDate.of(9999, 12, 31), LocalDate.of(9999, 12, 31)),
            review("9999-12-31", "9999-12-31"));
        rejected("1899-12-31", "1900-01-01");
    }

    @Test void leapDayIsAcceptedAndReverseDatesAreRejected() throws IOException {
        assertEquals(new CalendarDraftInterval(LocalDate.of(2024, 2, 29), LocalDate.of(2024, 2, 29)),
            review("2024-02-29", "2024-02-29"));
        rejected("2023-02-29", "2023-03-01");
        rejected("2024-03-01", "2024-02-29");
    }

    private void rejected(String start, String end) {
        var failure = assertThrows(ResponseStatusException.class, () -> review(start, end));
        assertEquals(HttpStatus.BAD_REQUEST, failure.getStatusCode());
    }
}
