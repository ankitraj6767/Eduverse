package com.eduverse;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertInstanceOf;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.junit.jupiter.api.Assertions.assertThrows;

import java.lang.reflect.Proxy;
import java.time.OffsetDateTime;
import java.time.ZoneOffset;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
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

    @Test void rescheduleCannotUseTheLastStorableRevisionForAPendingState() {
        var fixture=new ReviewFixture();
        var instant=OffsetDateTime.now(ZoneOffset.UTC).plusDays(1).withNano(123_456_000);
        var failure=assertThrows(ResponseStatusException.class,() -> fixture.schedule(instant,4L,9_007_199_254_740_990L));
        assertEquals(HttpStatus.CONFLICT,failure.getStatusCode());
        assertEquals(List.of("scope","card"),fixture.calls);
    }

    @Test void nextLowerRevisionCanStillBeScheduledWithRoomForOneTerminalUpdate() {
        var instant=OffsetDateTime.now(ZoneOffset.UTC).plusDays(1).withNano(123_456_000);
        var fixture=new ReviewFixture(instant);
        assertEquals(new ReportSchedule(9_007_199_254_740_990L,4L,instant,"PENDING",null),
            fixture.schedule(instant,4L,9_007_199_254_740_989L));
        assertEquals(List.of("scope","card","review","schedule update","audit"),fixture.calls);
    }

    @Test void firstScheduleCanSaveAnExactFutureInstantAfterReview() {
        var instant=OffsetDateTime.now(ZoneOffset.UTC).plusDays(1).withNano(123_456_000);
        var fixture=new ReviewFixture(instant);
        assertEquals(new ReportSchedule(1,4L,instant,"PENDING",null),fixture.schedule(instant,4L,0L));
        assertEquals(List.of("scope","card","review","schedule insert","audit"),fixture.calls);
    }

    @Test void reviewedTimeNotFutureAtWriteCannotCreateOrOverwriteASchedule() {
        var instant=OffsetDateTime.now(ZoneOffset.UTC).plusDays(1).withNano(123_456_000);
        for(long revision:new long[]{0,2}) {
            var fixture=new ReviewFixture(instant);
            fixture.futureAtWrite=false;
            var denied=assertThrows(ResponseStatusException.class,()->fixture.schedule(instant,4L,revision));
            assertEquals(HttpStatus.CONFLICT,denied.getStatusCode());
            assertEquals(List.of("scope","card","review",revision==0?"schedule insert":"schedule update"),fixture.calls);
        }
    }

    private static final class ReviewFixture {
        final List<String> calls=new ArrayList<>();
        final ReportCardScheduleService service;
        private long expectedSchedule;
        boolean futureAtWrite=true;

        ReviewFixture() { this(null); }

        ReviewFixture(OffsetDateTime validInstant) {
            JdbcClient db = source -> statement(source,validInstant);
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

        ReportSchedule schedule(OffsetDateTime time) { return schedule(time,5L,0L); }

        ReportSchedule schedule(OffsetDateTime time, long version, long expectedSchedule) {
            this.expectedSchedule=expectedSchedule;
            return service.schedule(ACTOR,SCHOOL,YEAR,TERM,STUDENT,new SaveReportSchedule(time,version,6L,expectedSchedule));
        }

        JdbcClient.StatementSpec statement(String source,OffsetDateTime time) {
            if(time==null) throw new AssertionError("Neither denied schedule nor stale review may reach a write");
            var sql=source.strip().replaceAll("\\s+"," ");
            boolean update=sql.startsWith("update school_report_card_schedule");
            boolean insert=sql.startsWith("insert into school_report_card_schedule");
            if(update) {
                assertTrue(sql.contains("state='PENDING',processed_at=null,schedule_revision=schedule_revision+1"));
                assertTrue(sql.contains("where school_id=:school and card_id=:card and schedule_revision=:expected "
                    +"and cast(:at as timestamptz)>clock_timestamp()"));
            } else if(insert){
                assertTrue(sql.contains("select :school,:card,:version,:review,cast(:at as timestamptz),:actor "
                    +"where cast(:at as timestamptz)>clock_timestamp() on conflict do nothing"));
            } else assertTrue(sql.contains("values(:audit,:school,:actor,:action,:card,:student)"));
            var values=new HashMap<String,Object>();
            var type=JdbcClient.StatementSpec.class;
            return type.cast(Proxy.newProxyInstance(type.getClassLoader(),new Class<?>[]{type},(self,method,args) ->
                switch(method.getName()) {
                    case "param" -> {
                        assertEquals(2,args.length);
                        assertFalse(values.containsKey(args[0]));
                        values.put((String)args[0],args[1]);
                        yield self;
                    }
                    case "query" -> {
                        assertTrue(update||insert);
                        assertEquals(ReportSchedule.class,args[0]);
                        var wanted=new HashMap<String,Object>(Map.of("school",SCHOOL,"card",CARD,"version",4L,
                            "review",6L,"at",time,"actor",ACTOR));
                        if(update)wanted.put("expected",expectedSchedule);
                        assertEquals(wanted,values);
                        calls.add(update?"schedule update":"schedule insert");
                        var projection=JdbcClient.MappedQuerySpec.class;
                        yield Proxy.newProxyInstance(projection.getClassLoader(),new Class<?>[]{projection},(r,complete,unused) -> {
                            assertEquals("optional",complete.getName());
                            return futureAtWrite?Optional.of(new ReportSchedule(expectedSchedule+1,4L,time,"PENDING",null))
                                :Optional.empty();
                        });
                    }
                    case "update" -> {
                        assertFalse(update||insert);
                        assertInstanceOf(UUID.class,values.get("audit"));
                        assertEquals(Map.of("audit",values.get("audit"),"school",SCHOOL,"actor",ACTOR,
                            "action","reports.cards.release-scheduled","card",CARD,"student",STUDENT),values);
                        calls.add("audit");
                        yield 1;
                    }
                    default -> throw new AssertionError("Unexpected JDBC method");
                }));
        }
    }
}
