package com.eduverse;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.time.ZoneId;
import org.junit.jupiter.api.Test;
import org.springframework.http.HttpStatus;
import org.springframework.web.server.ResponseStatusException;

final class FacilityReservationDurationContractTest {
    private static final ZoneId SCHOOL_ZONE = ZoneId.of("Asia/Kolkata");
    private static final OffsetDateTime START = OffsetDateTime.parse("2026-12-01T09:00:00+05:30");
    private static final LocalDate TODAY = START.toLocalDate();

    @Test void exactBoundsAccepted() {
        validate(START.plusMinutes(15));
        validate(START.plusHours(8));
    }

    @Test void durationOutsideDatabaseIntervalIsRejectedBeforeBooking() {
        for (var end : new OffsetDateTime[]{
                START.plusMinutes(15).minusSeconds(1), START.plusHours(8).plusSeconds(1),
                START.plusHours(8).plusNanos(1000)}) {
            var error = assertThrows(ResponseStatusException.class, () -> validate(end));
            assertEquals(HttpStatus.BAD_REQUEST, error.getStatusCode());
        }
    }

    @Test void durationUsesElapsedTimeAcrossOffsetChanges() {
        var ny = ZoneId.of("America/New_York");
        var start = OffsetDateTime.parse("2030-11-03T01:45:00-04:00");
        var end = OffsetDateTime.parse("2030-11-03T01:00:00-05:00");
        SchoolFacilityService.validateTime(start, end, ny, start.toLocalDate());
    }

    private static void validate(OffsetDateTime end) {
        SchoolFacilityService.validateTime(START, end, SCHOOL_ZONE, TODAY);
    }
}
