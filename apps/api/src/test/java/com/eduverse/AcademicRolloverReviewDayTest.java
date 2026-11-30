package com.eduverse;

import static com.eduverse.AcademicRolloverReviewDay.Result.INVALID;
import static com.eduverse.AcademicRolloverReviewDay.Result.MATCH_OR_ABSENT;
import static com.eduverse.AcademicRolloverReviewDay.Result.STALE;
import static com.eduverse.AcademicRolloverReviewDay.check;
import static org.junit.jupiter.api.Assertions.assertEquals;

import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import org.junit.jupiter.api.Test;

class AcademicRolloverReviewDayTest {
    private static final String SNAPSHOT = "1".repeat(64);
    private static final String[] TOKEN = {SNAPSHOT};
    private static final LocalDate UTC_DATE = LocalDate.parse("2027-01-01");

    @Test
    void legacyUnpairedSnapshotIsUnchanged() {
        assertEquals(MATCH_OR_ABSENT, check(null, null, UTC_DATE));
        assertEquals(MATCH_OR_ABSENT, check(null, TOKEN, UTC_DATE));
    }

    @Test
    void utcMidnightDoesNotChooseTheDateInEverySchoolZone() {
        Instant midnight = Instant.parse("2027-01-01T00:00:00Z");
        var west = LocalDate.ofInstant(midnight, ZoneId.of("America/Los_Angeles"));
        var east = LocalDate.ofInstant(midnight, ZoneId.of("Asia/Kolkata"));
        assertEquals(MATCH_OR_ABSENT, check(new String[]{"2026-12-31"}, TOKEN, west));
        assertEquals(STALE, check(new String[]{"2027-01-01"}, TOKEN, west));
        assertEquals(MATCH_OR_ABSENT, check(new String[]{"2027-01-01"}, TOKEN, east));
        assertEquals(STALE, check(new String[]{"2026-12-31"}, TOKEN, east));
    }

    @Test
    void onlyOneCanonicalDateAndOneCanonicalSnapshotAreAccepted() {
        for (var date : new String[]{"", "2027-1-01", "2027-02-29", "0000-01-01", "2027-01-01T00:00:00Z", "2027-01-01 "}) {
            assertEquals(INVALID, check(new String[]{date}, TOKEN, UTC_DATE));
        }
        assertEquals(INVALID, check(new String[]{"2027-01-01", "2027-01-01"}, TOKEN, UTC_DATE));
        assertEquals(INVALID, check(new String[]{"2027-01-01"}, new String[]{SNAPSHOT,SNAPSHOT}, UTC_DATE));
        assertEquals(INVALID, check(new String[]{"2027-01-01"}, null, UTC_DATE));
    }
}
