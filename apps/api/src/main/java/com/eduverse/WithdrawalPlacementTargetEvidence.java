package com.eduverse;

import java.time.DateTimeException;
import java.time.Instant;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.time.ZoneId;
import java.util.Objects;
import java.util.UUID;
import org.springframework.jdbc.core.simple.JdbcClient;

/**
 * Inactive target observation for a prospective placement writer.
 * Unlike an existing-placement observation, this can see school-wide
 * evidence even if no target placement has been recorded. It never grants
 * authority, establishes enrollment/eligibility, or authorizes re-entry.
 * A future writer must prove its own authority and exact target conditions,
 * set tenant scope, and hold the coordinated cutover and learner locks.
 */
final class WithdrawalPlacementTargetEvidence {
    private WithdrawalPlacementTargetEvidence() {}

    enum Observation {
        SCOPE_ABSENT, INCOMPATIBLE_EXISTING_PLACEMENT, UNVERIFIED_RECORDED_EVIDENCE,
        NO_RECORDED_CUTOFF, BEFORE_RECORDED_CUTOFF, EXCLUDED_BY_CUTOFF
    }

    // One exact tenant snapshot. A candidate academic class must exist even
    // when no placement does; never reuse another class/year's evidence.
    // Placement-specific evidence requires the exact existing target FK.
    private static final String OBSERVE="""
        with target as materialized (
            select l.school_id,l.id student_id,y.id year_id,c.id class_id,y.starts_on,y.ends_on,
                   p.class_id existing_class
            from student l
            join school s on s.id=l.school_id and s.active
            join academic_year y on y.school_id=l.school_id and y.id=:year
            join academic_class c on c.school_id=y.school_id and c.year_id=y.id and c.id=:class
            left join student_placement p on p.school_id=l.school_id and p.student_id=l.id and p.year_id=y.id
            where l.school_id=:school and l.id=:student
              and current_setting('eduverse.school_id',true)=cast(l.school_id as text)
        ), approved as (
            select a.id approval_id,r.effective_on,r.effective_onset,r.reviewed_timezone,
                (a.approved_at<r.effective_onset and
                 (i.scope='SCHOOL' or r.effective_on between x.starts_on and x.ends_on) and
                 not exists(select 1 from school_withdrawal_intent_revision newer
                    where newer.school_id=a.school_id and newer.student_id=a.student_id
                      and newer.intent_id=a.intent_id and newer.revision>a.intent_revision)) verified
            from target x
            join school_withdrawal_approval_evidence a on a.school_id=x.school_id and a.student_id=x.student_id
            join school_withdrawal_intent i on i.school_id=a.school_id and i.student_id=a.student_id
                and i.id=a.intent_id and i.scope=a.scope and i.scope_key=a.scope_key
            join school_withdrawal_intent_revision r on r.school_id=a.school_id and r.student_id=a.student_id
                and r.intent_id=a.intent_id and r.revision=a.intent_revision
                and r.author_subject=a.author_subject and r.reviewed_on=a.reviewed_on
                and r.reviewed_timezone=a.reviewed_timezone and r.recorded_at=a.intent_recorded_at
            where (x.existing_class is null or x.existing_class=x.class_id)
              and ((i.scope='SCHOOL' and i.scope_key=x.student_id)
               or (x.existing_class=x.class_id and i.scope='PLACEMENT' and i.scope_key=x.year_id
                   and i.year_id=x.year_id and i.class_id=x.class_id))
        )
        select exists(select 1 from target) scope_exists,
            exists(select 1 from target where existing_class<>class_id) incompatible,
            a.approval_id,a.effective_on,a.effective_onset,a.reviewed_timezone,a.verified
        from (select 1) basis left join approved a on true
        limit 3
        """;

    private record Evidence(boolean scopeExists,boolean incompatible,UUID approvalId,LocalDate effectiveOn,
                            OffsetDateTime effectiveOnset,String reviewedTimezone,Boolean verified){}

    static Observation atInstant(JdbcClient db,WithdrawalParticipationEvidence.Scope target,Instant observedAt){
        Objects.requireNonNull(target);
        Objects.requireNonNull(observedAt);
        var rows=db.sql(OBSERVE).param("school",target.school()).param("student",target.student())
            .param("year",target.year()).param("class",target.clazz())
            .query((row,n)->new Evidence(row.getBoolean("scope_exists"),row.getBoolean("incompatible"),
                row.getObject("approval_id",UUID.class),row.getObject("effective_on",LocalDate.class),
                row.getObject("effective_onset",OffsetDateTime.class),row.getString("reviewed_timezone"),
                row.getObject("verified",Boolean.class))).list();
        if(rows.isEmpty()||rows.size()>2)return Observation.UNVERIFIED_RECORDED_EVIDENCE;
        if(rows.size()==1&&rows.getFirst().approvalId()==null){
            var sentinel=rows.getFirst();
            if(!sentinel.scopeExists()&&!sentinel.incompatible())return Observation.SCOPE_ABSENT;
            if(sentinel.scopeExists()&&sentinel.incompatible())return Observation.INCOMPATIBLE_EXISTING_PLACEMENT;
            if(sentinel.scopeExists())return Observation.NO_RECORDED_CUTOFF;
        }
        if(rows.stream().anyMatch(row->!row.scopeExists()||row.incompatible()||row.approvalId()==null||!validOnset(row)))
            return Observation.UNVERIFIED_RECORDED_EVIDENCE;
        return rows.stream().anyMatch(row->!observedAt.isBefore(row.effectiveOnset().toInstant()))
            ?Observation.EXCLUDED_BY_CUTOFF:Observation.BEFORE_RECORDED_CUTOFF;
    }

    private static boolean validOnset(Evidence row){
        if(!Boolean.TRUE.equals(row.verified())||row.effectiveOn()==null||row.effectiveOnset()==null||
            row.reviewedTimezone()==null)return false;
        try{
            var first=row.effectiveOn().atStartOfDay(ZoneId.of(row.reviewedTimezone()));
            return first.toLocalDate().equals(row.effectiveOn())&&first.toInstant().equals(row.effectiveOnset().toInstant());
        }catch(DateTimeException invalid){return false;}
    }
}
