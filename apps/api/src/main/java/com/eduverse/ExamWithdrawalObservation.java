package com.eduverse;

import java.time.LocalDate;
import java.util.Objects;
import java.util.UUID;
import org.springframework.jdbc.core.simple.JdbcClient;

/**
 * Inactive exam-specific binding of a stored session date to withdrawal
 * evidence. No actor authority, guardian audience, participation proof,
 * grade validity, report approval or new write is established here.
 *
 * A future authorized caller must prove its exact domain scope and hold
 * appropriate coordination locks before a fresh observation; this helper
 * is not permission to expose a session or change a grade. The scheduled
 * day is taken from the exact session, never a mark entry timestamp,
 * supplied grading date or date of viewing a historic result.
 */
final class ExamWithdrawalObservation{
    private ExamWithdrawalObservation(){}
    record Scope(UUID school,UUID year,UUID clazz,UUID student,UUID exam){
        Scope{
            Objects.requireNonNull(school);Objects.requireNonNull(year);Objects.requireNonNull(clazz);
            Objects.requireNonNull(student);Objects.requireNonNull(exam);
        }
    }
    enum SessionState{DRAFT,PUBLISHED,CANCELLED}
    record ScheduledSession(LocalDate scheduledOn,SessionState state){}
    record Evidence(ScheduledSession session,WithdrawalParticipationEvidence.Observation cutoff){}
    static Evidence inspect(JdbcClient db,Scope scope){
        Objects.requireNonNull(scope);
        var session=db.sql("""
            select e.exam_on,e.state from exam_session e
            join school sc on sc.id=e.school_id and sc.active
            join student_placement p on p.school_id=e.school_id and p.year_id=e.year_id
                and p.class_id=e.class_id and p.student_id=:student
            join academic_year y on y.school_id=e.school_id and y.id=e.year_id
            join academic_term t on t.school_id=e.school_id and t.year_id=e.year_id and t.id=e.term_id
            where e.school_id=:school and e.id=:exam and e.year_id=:year and e.class_id=:class
                and current_setting('eduverse.school_id',true)=cast(e.school_id as text)
                and e.exam_on between y.starts_on and y.ends_on
                and e.exam_on between t.starts_on and t.ends_on
            """).param("school",scope.school()).param("year",scope.year()).param("class",scope.clazz())
            .param("student",scope.student()).param("exam",scope.exam())
            .query((rs,n)->new ScheduledSession(rs.getObject("exam_on",LocalDate.class),
                SessionState.valueOf(rs.getString("state")))).optional();
        if(session.isEmpty())return new Evidence(null,WithdrawalParticipationEvidence.Observation.SCOPE_ABSENT);
        var exact=new WithdrawalParticipationEvidence.Scope(scope.school(),scope.student(),scope.year(),scope.clazz());
        return new Evidence(session.get(),WithdrawalParticipationEvidence.onSchoolDate(db,exact,session.get().scheduledOn()));
    }
}
