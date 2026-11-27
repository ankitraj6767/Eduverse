package com.eduverse;

import java.time.OffsetDateTime;
import java.util.List;
import java.util.Optional;
import java.util.UUID;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.support.TransactionSynchronizationManager;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/v1/schools/{school}/my-report-card-availability")
class ReportCardAvailability {
    private final ReportCardAvailabilityService signals;
    ReportCardAvailability(ReportCardAvailabilityService signals) {this.signals=signals;}

    @GetMapping
    ResponseEntity<List<ReportAvailabilityNotice>> own(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school) {
        return result(signals.available(SchoolDirectory.subject(jwt),school,null));
    }

    @GetMapping("/children/{child}")
    ResponseEntity<List<ReportAvailabilityNotice>> child(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID child) {
        return result(signals.available(SchoolDirectory.subject(jwt),school,child));
    }

    private static <T> ResponseEntity<T> result(T value) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(value);
    }
}

record ReportAvailabilityNotice(UUID yearId,UUID termId,long version) {}
record ReportAvailabilityLink(UUID studentId,OffsetDateTime linkAt) {}

@Service
class ReportCardAvailabilityService {
    private static final String MODULE="report_availability";
    private static final String ENABLED_REVISION="""
        select revision from school_module_setting where school_id=:school and module_key='report_availability' and enabled and revision>0
        """;
    private final JdbcClient db;
    private final SchoolService schools;
    ReportCardAvailabilityService(JdbcClient db,SchoolService schools) {this.db=db;this.schools=schools;}

    // Only called after exact legacy approval/source checks and FOR UPDATE on this card, in that transaction.
    Long captureFirstRelease(UUID school,UUID card,UUID student,long version) {
        if(!TransactionSynchronizationManager.isActualTransactionActive()||
            TransactionSynchronizationManager.isCurrentTransactionReadOnly())
            throw new IllegalStateException("Report availability capture requires the exact release transaction");
        if(!key("""
            select exists(select 1 from school_report_card_revision v
                where v.school_id=:school and v.card_id=:card and v.version=:version and v.signal_eligible
                and not exists(select 1 from school_report_release_signal prior where prior.school_id=v.school_id
                   and prior.card_id=v.card_id and prior.report_version=v.version))
            """,school,card,version).query(Boolean.class).single())return null;

        // New setting comes after attendance / exams and before no other locks from the service.
        SchoolModuleService.lock(db,school,MODULE,true);
        var activeRevision=optInRevision(school);
        if(activeRevision.isEmpty()) {
            key("""
                insert into school_report_release_signal(school_id,card_id,report_version,captured_at)
                values(:school,:card,:version,statement_timestamp()) on conflict do nothing
                """,school,card,version).update();
            return null;
        }
        // Both kinds come from the same MVCC snapshot. A not-yet-committed link is not
        // a recipient regardless of its timestamp. Overflow is an all-or-none suppression.
        boolean visible=key("""
            with guardians as materialized (
                select g.subject,g.verified_at link_at from guardian_relationship g
                  join school_membership m on m.school_id=g.school_id and m.subject=g.subject and m.active
                  join school s on s.id=g.school_id and s.active
                where g.school_id=:school and g.student_id=:student and g.revoked_at is null
                order by g.subject limit 17
            ), learners as materialized (
                select a.subject,a.linked_at link_at from student_account a
                  join school_membership m on m.school_id=a.school_id and m.subject=a.subject and m.active
                  join school s on s.id=a.school_id and s.active
                where a.school_id=:school and a.student_id=:student and a.revoked_at is null
            ), event as (
                insert into school_report_release_signal(school_id,card_id,report_version,opt_in_revision,captured_at)
                select :school,:card,:version,
                  case when (select count(*) from guardians)<=16
                         and (exists(select 1 from guardians) or exists(select 1 from learners)) then :setting end,
                  statement_timestamp()
                on conflict do nothing returning opt_in_revision
            ), recipients as (
                insert into school_report_signal_recipient(school_id,card_id,report_version,recipient_kind,recipient_subject,link_at)
                select :school,:card,:version,r.kind,r.subject,r.link_at from event cross join (
                    select 'GUARDIAN' kind,subject,link_at from guardians
                    union all select 'LEARNER',subject,link_at from learners
                ) r where event.opt_in_revision is not null
            )
            select coalesce((select opt_in_revision is not null from event),false)
            """,school,card,version).param("student",student).param("setting",activeRevision.get()).query(Boolean.class).single();
        return visible?version:null;
    }

    @Transactional(readOnly=true)
    List<ReportAvailabilityNotice> available(String actor,UUID school,UUID child) {
        schools.scope(school);
        boolean guardian=child!=null;
        String table=guardian?"guardian_relationship":"student_account";
        String birth=guardian?"verified_at":"linked_at";
        var link=link(actor,school,child,table,birth);
        // Off normally means no report-source work. An on transition after this check
        // may wait for the next open; the authoritative enabled epoch is checked under its lock.
        if(optInRevision(school).isEmpty())return List.of();
        boolean attendance=sourceEnabled(school,"attendance");
        boolean exams=sourceEnabled(school,"exams");
        SchoolModuleService.lock(db,school,MODULE,true);
        var epoch=optInRevision(school);
        if(epoch.isEmpty()){
            link(actor,school,child,table,birth);
            return List.of();
        }
        db.sql("select set_config('eduverse.report_signal_subject',:actor,true)").param("actor",actor).query(String.class).single();
        var result=db.sql("""
            select card.year_id,card.term_id,signal.report_version as version
            from school_report_signal_recipient receiver
            join school_report_release_signal signal on signal.school_id=receiver.school_id and signal.card_id=receiver.card_id
                and signal.report_version=receiver.report_version
            join school_report_card card on card.school_id=signal.school_id and card.id=signal.card_id
            join school_report_card_review review on review.school_id=card.school_id and review.card_id=card.id
                and review.released_version=signal.report_version and review.signal_version=signal.report_version
            join school_report_card_revision revision on revision.school_id=card.school_id and revision.card_id=card.id
                and revision.version=review.released_version
            join school s on s.id=card.school_id and s.active
            join school_membership current_member on current_member.school_id=card.school_id
                and current_member.subject=:actor and current_member.active
            join
            """+table+" current_link on current_link.school_id=card.school_id and current_link.student_id=card.student_id"
                    +" and current_link.subject=:actor and current_link.revoked_at is null and current_link."+birth+"=receiver.link_at\n"+"""
            where card.school_id=:school and card.student_id=:student and receiver.recipient_subject=:actor
                and receiver.recipient_kind=:kind and signal.opt_in_revision=:epoch
            """+ReportCardReleaseService.FAMILY_LIST_DELIVERY+"""
            order by signal.captured_at desc,card.id limit 20
            """).param("school",school).param("student",link.studentId()).param("actor",actor)
            .param("kind",guardian?"GUARDIAN":"LEARNER").param("epoch",epoch.get())
            .param("attendance",attendance).param("exams",exams).query(ReportAvailabilityNotice.class).list();
        if(!link.equals(link(actor,school,child,table,birth)))throw notFound();
        return result;
    }

    private ReportAvailabilityLink link(String actor,UUID school,UUID child,String table,String birth) {
        var query=db.sql("select a.student_id,a."+birth+" as link_at from "+table+" "+"""
             a join school_membership m on m.school_id=a.school_id and m.subject=a.subject and m.active
             join school s on s.id=a.school_id and s.active
             where a.school_id=:school and a.subject=:actor and a.revoked_at is null
            """+(child==null?"":" and a.student_id=:child")).param("actor",actor).param("school",school);
        if(child!=null)query.param("child",child);
        return query.query(ReportAvailabilityLink.class).optional().orElseThrow(ReportCardAvailabilityService::notFound);
    }
    private Optional<Long> optInRevision(UUID school){return db.sql(ENABLED_REVISION).param("school",school).query(Long.class).optional();}
    private boolean sourceEnabled(UUID school,String module){
        SchoolModuleService.lock(db,school,module,true);
        return db.sql("""
            select coalesce(setting.enabled,catalog.default_enabled) from school_module_catalog catalog
            left join school_module_setting setting on setting.school_id=:school and setting.module_key=catalog.module_key
            where catalog.module_key=:module
            """).param("school",school).param("module",module).query(Boolean.class).single();
    }
    private JdbcClient.StatementSpec key(String sql,UUID school,UUID card,long version) {
        return db.sql(sql).param("school",school).param("card",card).param("version",version);
    }
    private static ResponseStatusException notFound(){return new ResponseStatusException(HttpStatus.NOT_FOUND);}
}
