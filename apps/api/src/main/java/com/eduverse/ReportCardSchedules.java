package com.eduverse;

import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import java.time.Clock;
import java.time.OffsetDateTime;
import java.time.temporal.ChronoUnit;
import java.util.List;
import java.util.Locale;
import java.util.UUID;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.context.annotation.Configuration;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.scheduling.annotation.EnableScheduling;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@ConditionalOnProperty(name="eduverse.scheduled-report-release",havingValue="true")
@RequestMapping("/api/v1/schools/{school}/academic-years/{year}/terms/{term}/students/{student}/report-card/schedule")
class ReportCardSchedules {
    private final ReportCardScheduleService schedules;
    ReportCardSchedules(ReportCardScheduleService schedules) { this.schedules=schedules; }

    @GetMapping("/availability")
    ResponseEntity<ReportScheduleAvailable> availability(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable UUID year,@PathVariable UUID term,@PathVariable UUID student) {
        return privateResponse(schedules.availability(SchoolDirectory.subject(jwt),school,year,term,student));
    }

    @GetMapping
    ResponseEntity<ReportSchedule> read(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable UUID year,@PathVariable UUID term,@PathVariable UUID student) {
        return privateResponse(schedules.read(SchoolDirectory.subject(jwt),school,year,term,student));
    }

    @PutMapping
    ResponseEntity<ReportSchedule> schedule(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable UUID year,@PathVariable UUID term,@PathVariable UUID student,@Valid @RequestBody SaveReportSchedule body) {
        return privateResponse(schedules.schedule(SchoolDirectory.subject(jwt),school,year,term,student,body));
    }

    @PutMapping("/cancel")
    ResponseEntity<ReportSchedule> cancel(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable UUID year,@PathVariable UUID term,@PathVariable UUID student,@Valid @RequestBody CancelReportSchedule body) {
        return privateResponse(schedules.cancel(SchoolDirectory.subject(jwt),school,year,term,student,body));
    }

    private static <T> ResponseEntity<T> privateResponse(T body) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(body);
    }
}

record SaveReportSchedule(@NotNull OffsetDateTime publishAt,
                          @NotNull @Min(1) @Max(9007199254740991L) Long version,
                          @NotNull @Min(0) @Max(9007199254740990L) Long expectedReviewRevision,
                          @NotNull @Min(0) @Max(9007199254740990L) Long expectedScheduleRevision) {}
record CancelReportSchedule(@NotNull @Min(1) @Max(9007199254740990L) Long expectedScheduleRevision) {}
record ReportScheduleAvailable(boolean enabled) {}
record ReportSchedule(long scheduleRevision,long cardVersion,OffsetDateTime publishAt,String state,OffsetDateTime processedAt) {}
record DueReport(UUID cardId,long scheduleRevision,long cardVersion,long expectedReviewRevision,String authorSubject,
                 UUID yearId,UUID termId,UUID studentId) {}
record ReportScheduleBlock(UUID school,UUID card,long revision) {}

@Service
class ReportCardScheduleService {
    private static final String PUBLISH="reports.cards.publish";
    private static final String RETURNING="schedule_revision,card_version,publish_at,state,processed_at";
    private final JdbcClient db;
    private final SchoolService schools;
    private final ReportCardDraftService drafts;
    private final ReportCardReleaseService releases;
    ReportCardScheduleService(JdbcClient db,SchoolService schools,ReportCardDraftService drafts,ReportCardReleaseService releases) {
        this.db=db; this.schools=schools; this.drafts=drafts; this.releases=releases;
    }

    @Transactional
    ReportScheduleAvailable availability(String actor,UUID school,UUID year,UUID term,UUID student) {
        card(actor,school,year,term,student);
        return new ReportScheduleAvailable(true);
    }

    @Transactional
    ReportSchedule read(String actor,UUID school,UUID year,UUID term,UUID student) {
        var card=card(actor,school,year,term,student);
        return statement("select "+RETURNING+" from school_report_card_schedule where school_id=:school and card_id=:card",school,card.id())
            .query(ReportSchedule.class).optional().orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
    }

    @Transactional
    ReportSchedule schedule(String actor,UUID school,UUID year,UUID term,UUID student,SaveReportSchedule body) {
        var card=card(actor,school,year,term,student);
        var now=OffsetDateTime.now(Clock.systemUTC());
        var publishAt=body.publishAt();
        // The due worker reads a PostgreSQL timestamp. Reject sub-microsecond values rather than
        // schedule a silently rounded instant different from the one the publisher reviewed.
        if(publishAt.getNano()%1_000!=0||!publishAt.isAfter(now)||publishAt.isAfter(now.plus(365,ChronoUnit.DAYS)))
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        // V37 bounds the stored revision. Saving a pending revision must leave room
        // for its required terminal RELEASED, BLOCKED or CANCELLED transition.
        if(body.expectedScheduleRevision()>9007199254740989L) throw conflict();
        var review=releases.review(actor,school,year,term,student);
        if(card.revision()!=body.version()||review.current().version()!=body.version()||!body.version().equals(review.review().approvedVersion())
            ||review.review().reviewRevision()!=body.expectedReviewRevision()||body.version().equals(review.review().releasedVersion()))
            throw conflict();
        // The review may take time. Reject at the write if the scheduled instant is no longer future.
        var change=body.expectedScheduleRevision()==0?"""
            insert into school_report_card_schedule(school_id,card_id,card_version,expected_review_revision,publish_at,author_subject)
            select :school,:card,:version,:review,cast(:at as timestamptz),:actor
            where cast(:at as timestamptz)>clock_timestamp() on conflict do nothing
            """:"""
            update school_report_card_schedule
            set card_version=:version,expected_review_revision=:review,publish_at=:at,author_subject=:actor,
                state='PENDING',processed_at=null,schedule_revision=schedule_revision+1
            where school_id=:school and card_id=:card and schedule_revision=:expected
                and cast(:at as timestamptz)>clock_timestamp()
            """;
        var sql=statement(change+" returning "+RETURNING,school,card.id()).param("version",body.version())
            .param("review",body.expectedReviewRevision()).param("at",publishAt).param("actor",actor);
        if(body.expectedScheduleRevision()!=0) sql.param("expected",body.expectedScheduleRevision());
        var scheduled=sql.query(ReportSchedule.class).optional().orElseThrow(ReportCardScheduleService::conflict);
        audit(actor,school,card.id(),student,"reports.cards.release-scheduled");
        return scheduled;
    }

    @Transactional
    ReportSchedule cancel(String actor,UUID school,UUID year,UUID term,UUID student,CancelReportSchedule body) {
        var card=card(actor,school,year,term,student);
        var cancelled=statement("""
            update school_report_card_schedule set state='CANCELLED',processed_at=now(),schedule_revision=schedule_revision+1
            where school_id=:school and card_id=:card and schedule_revision=:expected and state='PENDING'
            returning
            """+RETURNING,school,card.id()).param("expected",body.expectedScheduleRevision()).query(ReportSchedule.class)
            .optional().orElseThrow(ReportCardScheduleService::conflict);
        audit(actor,school,card.id(),student,"reports.cards.release-schedule-cancelled");
        return cancelled;
    }

    List<UUID> activeSchools(UUID after) {
        var query=db.sql("select id from school where active"+(after==null?"":" and id>:after")+" order by id limit 32");
        if(after!=null) query.param("after",after);
        return query.query(UUID.class).list();
    }

    @Transactional
    boolean next(UUID school) {
        schools.scope(school);
        var due=db.sql("""
            select q.card_id,q.schedule_revision,q.card_version,q.expected_review_revision,q.author_subject,c.year_id,c.term_id,c.student_id
            from school_report_card_schedule q join school_report_card c on c.school_id=q.school_id and c.id=q.card_id
            where q.school_id=:school and q.state='PENDING' and q.publish_at<=now()
            order by q.publish_at,q.card_id limit 1 for update of q skip locked
            """).param("school",school).query(DueReport.class).optional();
        if(due.isEmpty()) return false;
        var request=due.get();
        try {
            releases.change(request.authorSubject(),school,request.yearId(),request.termId(),request.studentId(),
                new ReviewReportCard("RELEASE",request.expectedReviewRevision(),request.cardVersion()));
        } catch(ResponseStatusException rejected) {
            if(rejected.getStatusCode().is4xxClientError()) throw new ScheduledReleaseRejected(
                new ReportScheduleBlock(school,request.cardId(),request.scheduleRevision()));
            throw rejected;
        }
        terminal(new ReportScheduleBlock(school,request.cardId(),request.scheduleRevision()),"RELEASED");
        return true;
    }

    @Transactional
    void blocked(ReportScheduleBlock failed) {
        schools.scope(failed.school());
        terminal(failed,"BLOCKED");
    }

    private void terminal(ReportScheduleBlock version,String state) {
        if(!List.of("RELEASED","BLOCKED").contains(state)) throw new IllegalArgumentException();
        var row=statement("""
            update school_report_card_schedule q set state=:state,processed_at=now(),schedule_revision=q.schedule_revision+1
            from school_report_card c where q.school_id=:school and q.card_id=:card and q.schedule_revision=:revision
                and q.state='PENDING' and c.school_id=q.school_id and c.id=q.card_id
            returning c.student_id,q.author_subject
            """,version.school(),version.card()).param("state",state).param("revision",version.revision())
            .query((r,n)->new ScheduledAudit(r.getObject("student_id",UUID.class),r.getString("author_subject"))).optional();
        row.ifPresent(record->audit(record.actor(),version.school(),version.card(),record.studentId(),
            "reports.cards.scheduled-release-"+state.toLowerCase(Locale.ROOT)));
    }

    private ReportCardIdentity card(String actor,UUID school,UUID year,UUID term,UUID student) {
        drafts.scope(actor,school,year,term,student,PUBLISH);
        return drafts.card(school,year,term,student,false);
    }

    private JdbcClient.StatementSpec statement(String sql,UUID school,UUID card) {
        return db.sql(sql).param("school",school).param("card",card);
    }

    private void audit(String actor,UUID school,UUID card,UUID student,String action) {
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id)
            values(:audit,:school,:actor,:action,:card,:student)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor).param("action",action)
            .param("card",card).param("student",student).update();
    }

    private static ResponseStatusException conflict() { return new ResponseStatusException(HttpStatus.CONFLICT); }
    private record ScheduledAudit(UUID studentId,String actor) {}
}

class ScheduledReleaseRejected extends RuntimeException {
    private final ReportScheduleBlock target;
    ScheduledReleaseRejected(ReportScheduleBlock target) { this.target=target; }
    ReportScheduleBlock target() { return target; }
}

@Configuration(proxyBeanMethods=false)
@EnableScheduling
@ConditionalOnProperty(name="eduverse.scheduled-report-release",havingValue="true")
class ReportScheduleWorker {
    private static final org.slf4j.Logger LOG=org.slf4j.LoggerFactory.getLogger(ReportScheduleWorker.class);
    private final ReportCardScheduleService service;
    private UUID tenantCursor;
    ReportScheduleWorker(ReportCardScheduleService service) { this.service=service; }

    @Scheduled(fixedDelayString="${eduverse.scheduled-report-release-delay-ms:30000}")
    public void tick() {
        var schools=service.activeSchools(tenantCursor);
        for(UUID school:schools) {
            for(int i=0;i<4;i++) {
                try {
                    if(!service.next(school)) break;
                } catch(ScheduledReleaseRejected rejected) {
                    try { service.blocked(rejected.target()); }
                    catch(RuntimeException transientFailure) {
                        LOG.warn("A report release rejection could not be persisted; it will retry ({})",transientFailure.getClass().getSimpleName());
                        break;
                    }
                } catch(RuntimeException transientFailure) {
                    LOG.warn("A report release could not be processed; it remains pending ({})",transientFailure.getClass().getSimpleName());
                    break;
                }
            }
        }
        tenantCursor=schools.size()<32?null:schools.getLast();
    }
}
