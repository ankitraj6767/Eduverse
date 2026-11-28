package com.eduverse;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;

import java.time.OffsetDateTime;
import java.time.ZoneOffset;
import java.util.ArrayList;
import java.util.List;
import java.util.TimeZone;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.postgresql.jdbc.TimestampUtils;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.web.server.ResponseStatusException;

final class ReportSchedulePrecisionContractTest {
    private static final UUID SCHOOL = new UUID(0, 61), YEAR = new UUID(0, 62), TERM = new UUID(0, 63),
        STUDENT = new UUID(0, 64), CARD = new UUID(0, 65);
    private static final String ACTOR = "synthetic-report-publisher";

    @Test void unrepresentableDueInstantIsDeniedBeforeReviewOrScheduleWrite() {
        var fixture = new ReviewFixture();
        var time = OffsetDateTime.now(ZoneOffset.UTC).plusDays(1).withNano(123_456_789)
            .withOffsetSameInstant(ZoneOffset.ofHoursMinutes(5,30));
        var failure = assertThrows(ResponseStatusException.class, () -> fixture.schedule(time));
        assertEquals(HttpStatus.BAD_REQUEST, failure.getStatusCode());
        assertEquals(List.of("scope","card"),fixture.calls);
    }

    @Test void exactlyRepresentableScheduleWithEquivalentExplicitOffsetsUsesExistingReviewRules() {
        var instant = OffsetDateTime.now(ZoneOffset.UTC).plusDays(1).withNano(123_456_000);
        for (var time : List.of(instant, instant.withOffsetSameInstant(ZoneOffset.ofHoursMinutes(5,30)),
                instant.withOffsetSameInstant(ZoneOffset.ofHours(-4)))) {
            var fixture = new ReviewFixture();
            var failure = assertThrows(ResponseStatusException.class, () -> fixture.schedule(time));
            assertEquals(HttpStatus.CONFLICT,failure.getStatusCode());
            assertEquals(List.of("scope","card","review"),fixture.calls);
        }
    }

    @Test void pinnedTimestampBindingProvesWhichFractionalInstantsAreChangedWithoutConnecting() throws Exception {
        var driver=new TimestampUtils(false,()->TimeZone.getTimeZone("UTC"));
        var exact=OffsetDateTime.parse("2027-01-15T09:15:30.123456+05:30");
        assertEquals(exact.toInstant(),driver.toOffsetDateTime(driver.toString(exact)).toInstant());
        var inexact=exact.plusNanos(700);
        var storageInstant=driver.toOffsetDateTime(driver.toString(inexact)).toInstant();
        assertFalse(inexact.toInstant().equals(storageInstant));
        assertEquals(exact.plusNanos(1_000).toInstant(),storageInstant);
    }

    private static final class ReviewFixture {
        final List<String> calls=new ArrayList<>();
        final ReportCardScheduleService service;

        ReviewFixture() {
            JdbcClient db = sql -> { throw new AssertionError("Neither denied schedule nor stale review may reach a write"); };
            var schools=new SchoolService(db);
            var drafts=new ReportCardDraftService(db,schools,null,null,null) {
                @Override ReportCardScope scope(String actor,UUID school,UUID year,UUID term,UUID student,String permission) {
                    assertEquals(ACTOR,actor);
                    assertEquals(List.of(SCHOOL,YEAR,TERM,STUDENT),List.of(school,year,term,student));
                    assertEquals("reports.cards.publish",permission);
                    calls.add("scope");
                    return null; // Schedule only needs the established scope, not the cohort projection.
                }
                @Override ReportCardIdentity card(UUID school,UUID year,UUID term,UUID student,boolean lock) {
                    assertEquals(List.of(SCHOOL,YEAR,TERM,STUDENT),List.of(school,year,term,student));
                    assertFalse(lock);
                    calls.add("card");
                    return new ReportCardIdentity(CARD,4);
                }
            };
            var releases=new ReportCardReleaseService(db,schools,drafts,null) {
                @Override ReviewedReportCard review(String actor,UUID school,UUID year,UUID term,UUID student) {
                    assertEquals(ACTOR,actor);
                    assertEquals(List.of(SCHOOL,YEAR,TERM,STUDENT),List.of(school,year,term,student));
                    calls.add("review");
                    return new ReviewedReportCard(new ReportReviewStatus(6,4L,null),
                        new ReportCardDraft(CARD,new UUID(0,66),4,4,null));
                }
            };
            service=new ReportCardScheduleService(db,schools,drafts,releases);
        }

        ReportSchedule schedule(OffsetDateTime time) {
            return service.schedule(ACTOR,SCHOOL,YEAR,TERM,STUDENT,new SaveReportSchedule(time,5L,6L,0L));
        }
    }
}
