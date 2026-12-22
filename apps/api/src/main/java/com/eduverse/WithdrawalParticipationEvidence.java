package com.eduverse;

import java.time.DateTimeException;
import java.time.Instant;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.time.ZoneId;
import java.util.List;
import java.util.Objects;
import java.util.UUID;
import org.springframework.jdbc.core.simple.JdbcClient;

/**
 * Inactive observation helper over V127 evidence. No runtime callers or grants.
 *
 * This is NOT participation eligibility, authentication, membership status,
 * authority to read a learner, or a guard for historical/obligation access.
 * A future authorized prospective caller must prove its own exact domain
 * conditions, set tenant scope and hold the applicable coordination guards
 * before reading a fresh snapshot. Never use a missing or unverified scope
 * as permission to participate. No new write or audit is made here.
 */
final class WithdrawalParticipationEvidence {
    private WithdrawalParticipationEvidence() {}

    record Scope(UUID school,UUID student,UUID year,UUID clazz){
        Scope {
            Objects.requireNonNull(school);
            Objects.requireNonNull(student);
            Objects.requireNonNull(year);
            Objects.requireNonNull(clazz);
        }
    }

    enum Observation {
        SCOPE_ABSENT,
        UNVERIFIED_RECORDED_EVIDENCE,
        NO_RECORDED_CUTOFF,
        BEFORE_RECORDED_CUTOFF,
        EXCLUDED_BY_CUTOFF
    }

    // Only an existing exact placement can establish the observation scope.
    // The date window is used to check placement evidence, not to assert
    // active enrollment, participation eligibility or an existing promotion.
    private static final String OBSERVE="""
        with exact_scope as materialized (
            select p.school_id,p.student_id,p.year_id,p.class_id,y.starts_on,y.ends_on
            from student_placement p
            join school s on s.id=p.school_id and s.active
            join academic_year y on y.school_id=p.school_id and y.id=p.year_id
            join academic_class c on c.school_id=p.school_id and c.year_id=p.year_id and c.id=p.class_id
            where p.school_id=:school and p.student_id=:student and p.year_id=:year and p.class_id=:class
              and current_setting('eduverse.school_id',true)=cast(p.school_id as text)
        ), approved as (
            select a.id approval_id,r.effective_on,r.effective_onset,r.reviewed_timezone,
                (a.approved_at<r.effective_onset and
                 (i.scope='SCHOOL' or r.effective_on between x.starts_on and x.ends_on) and
                 not exists(select 1 from school_withdrawal_intent_revision newer
                    where newer.school_id=a.school_id and newer.student_id=a.student_id
                      and newer.intent_id=a.intent_id and newer.revision>a.intent_revision)) verified
            from exact_scope x
            join school_withdrawal_approval_evidence a
                on a.school_id=x.school_id and a.student_id=x.student_id
            join school_withdrawal_intent i on i.school_id=a.school_id and i.student_id=a.student_id
                and i.id=a.intent_id and i.scope=a.scope and i.scope_key=a.scope_key
            join school_withdrawal_intent_revision r on r.school_id=a.school_id and r.student_id=a.student_id
                and r.intent_id=a.intent_id and r.revision=a.intent_revision
                and r.author_subject=a.author_subject and r.reviewed_on=a.reviewed_on
                and r.reviewed_timezone=a.reviewed_timezone and r.recorded_at=a.intent_recorded_at
            where (i.scope='SCHOOL' and i.scope_key=x.student_id)
               or (i.scope='PLACEMENT' and i.scope_key=x.year_id and i.year_id=x.year_id and i.class_id=x.class_id)
        )
        select exists(select 1 from exact_scope) as scope_exists,
            a.approval_id,a.effective_on,a.effective_onset,a.reviewed_timezone,a.verified
        from (select 1) basis left join approved a on true
        limit 3
        """;

    private record Evidence(boolean scopeExists,UUID approvalId,LocalDate effectiveOn,
                            OffsetDateTime effectiveOnset,String reviewedTimezone,Boolean verified){}

    /** Compare a domain's exact school-local participation date, first excluded day inclusive. */
    static Observation onSchoolDate(JdbcClient db,Scope scope,LocalDate date){
        Objects.requireNonNull(date);
        return classify(read(db,scope),row->!date.isBefore(row.effectiveOn()));
    }

    /** For an undated prospective action, compare the fixed stored onset, not a recalculated school day. */
    static Observation atInstant(JdbcClient db,Scope scope,Instant observedAt){
        Objects.requireNonNull(observedAt);
        return classify(read(db,scope),row->!observedAt.isBefore(row.effectiveOnset().toInstant()));
    }

    /**
     * Compare the exact exclusive end of a half-open scheduled interval.
     * An interval ending at the frozen onset contains no excluded instant.
     * Strict comparison, not truncation, rounding or calendar-day arithmetic.
     */
    static Observation onExclusiveIntervalEnd(JdbcClient db,Scope scope,Instant endExclusive){
        Objects.requireNonNull(endExclusive);
        return classify(read(db,scope),row->endExclusive.isAfter(row.effectiveOnset().toInstant()));
    }

    /**
     * Internal upcoming-session boundary for an already authorized exact
     * placement. Does not disclose evidence or establish an entitlement.
     * Both the earliest validated local cutoff and exclusion at the fixed
     * instant are derived from the same evidence observation.
     */
    record ScheduleWindow(Observation observation,LocalDate firstExcludedDay){}
    static ScheduleWindow scheduleWindow(JdbcClient db,Scope scope,Instant observedAt){
        Objects.requireNonNull(observedAt);
        var rows=read(db,scope);
        var observation=classify(rows,row->!observedAt.isBefore(row.effectiveOnset().toInstant()));
        if(observation!=Observation.BEFORE_RECORDED_CUTOFF&&observation!=Observation.EXCLUDED_BY_CUTOFF)
            return new ScheduleWindow(observation,null);
        var first=rows.stream().map(Evidence::effectiveOn).min(LocalDate::compareTo).orElseThrow();
        return new ScheduleWindow(observation,first);
    }

    private static List<Evidence> read(JdbcClient db,Scope scope){
        Objects.requireNonNull(scope);
        return db.sql(OBSERVE).param("school",scope.school()).param("student",scope.student())
            .param("year",scope.year()).param("class",scope.clazz())
            .query((row,n)->new Evidence(row.getBoolean("scope_exists"),row.getObject("approval_id",UUID.class),
                row.getObject("effective_on",LocalDate.class),row.getObject("effective_onset",OffsetDateTime.class),
                row.getString("reviewed_timezone"),row.getObject("verified",Boolean.class))).list();
    }

    private static Observation classify(List<Evidence> rows,java.util.function.Predicate<Evidence> passedCutoff){
        // V127 allows at most one approved school and one approved placement
        // scope in this observation. The sentinel row distinguishes absence.
        if(rows.isEmpty()||rows.size()>2)return Observation.UNVERIFIED_RECORDED_EVIDENCE;
        if(rows.size()==1&&!rows.getFirst().scopeExists()&&rows.getFirst().approvalId()==null)
            return Observation.SCOPE_ABSENT;
        if(rows.stream().anyMatch(row->!row.scopeExists()))return Observation.UNVERIFIED_RECORDED_EVIDENCE;
        if(rows.size()==1&&rows.getFirst().approvalId()==null)return Observation.NO_RECORDED_CUTOFF;
        if(rows.stream().anyMatch(row->row.approvalId()==null||!validRecordedOnset(row)))
            return Observation.UNVERIFIED_RECORDED_EVIDENCE;
        return rows.stream().anyMatch(passedCutoff)?Observation.EXCLUDED_BY_CUTOFF:Observation.BEFORE_RECORDED_CUTOFF;
    }

    private static boolean validRecordedOnset(Evidence row){
        if(!Boolean.TRUE.equals(row.verified())||row.effectiveOn()==null||row.effectiveOnset()==null||
            row.reviewedTimezone()==null)return false;
        try{
            // V127 owner-only storage permits a later hour on the same date.
            // Check the first possible instant in the IMMUTABLE reviewed zone,
            // not the school's current zone. Java handles DST overlaps and
            // midnight gaps; a wholly skipped local date cannot be approved.
            var first=row.effectiveOn().atStartOfDay(ZoneId.of(row.reviewedTimezone()));
            return first.toLocalDate().equals(row.effectiveOn())&&
                first.toInstant().equals(row.effectiveOnset().toInstant());
        }catch(DateTimeException invalid){return false;}
    }
}
