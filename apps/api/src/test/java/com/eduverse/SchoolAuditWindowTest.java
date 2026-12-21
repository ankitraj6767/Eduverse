package com.eduverse;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.time.OffsetDateTime;
import java.time.ZoneOffset;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.springframework.http.HttpStatus;
import org.springframework.web.server.ResponseStatusException;

class SchoolAuditWindowTest {
    private static final OffsetDateTime FROM = OffsetDateTime.parse("2025-04-01T00:00:00Z");
    private static final OffsetDateTime TO = FROM.plusDays(1);
    private static final UUID ID = UUID.fromString("fd42df7d-e5e7-4a93-aa3b-7cdd0eb14430");

    @Test
    void normalizesOffsetsWithoutChangingInstantsAndAllowsAnExactInclusiveCursor() {
        var result = SchoolAuditWindow.parse(FROM.withOffsetSameInstant(ZoneOffset.ofHoursMinutes(5, 30)),
            TO.withOffsetSameInstant(ZoneOffset.ofHours(-8)), cursor(FROM));
        assertThat(result.from()).isEqualTo(FROM);
        assertThat(result.to()).isEqualTo(TO);
        assertThat(result.cursor()).isEqualTo(new SchoolAuditCursor(FROM, ID));
        assertThat(SchoolAuditWindow.parse(FROM, FROM.plusDays(31), null).cursor()).isNull();
        assertThat(SchoolAuditWindow.parse(FROM, TO, cursor(TO.minusNanos(1_000))).cursor()).isNotNull();
    }

    @Test
    void rejectsReversedWideExtremeAndUnrepresentableWindows() {
        bad(TO, FROM, null);
        bad(FROM, FROM, null);
        bad(FROM, FROM.plusDays(31).plusNanos(1_000), null);
        bad(FROM, TO.plusNanos(1), null);
        bad(FROM.withYear(20_000), TO.withYear(20_000), null);
        bad(FROM.withYear(0), TO.withYear(0), null);
    }

    @Test
    void rejectsMalformedOrOutOfWindowCursorBeforeQueryingStorage() {
        bad(FROM, TO, "invalid--token");
        bad(FROM, TO, cursor(FROM.minusNanos(1_000)));
        bad(FROM, TO, cursor(TO));
        bad(FROM, TO, cursor(FROM.plusNanos(1)));
    }

    private static String cursor(OffsetDateTime time) {
        return new SchoolAuditCursor(time, ID).encode();
    }

    private static void bad(OffsetDateTime from, OffsetDateTime to, String after) {
        assertThatThrownBy(() -> SchoolAuditWindow.parse(from, to, after))
            .isInstanceOfSatisfying(ResponseStatusException.class,
                exception -> assertThat(exception.getStatusCode()).isEqualTo(HttpStatus.BAD_REQUEST));
    }
}
