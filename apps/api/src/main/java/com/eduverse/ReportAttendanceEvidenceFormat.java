package com.eduverse;

/** V93 immutable v1 byte format. Call only with an already authorized exact single evidence_basis. */
final class ReportAttendanceEvidenceFormat {
    private ReportAttendanceEvidenceFormat() {}

    // Whole original term, not today, a roster, all class records, or the current configured cutoff.
    static final String ROWS="""
        select a.session_date,a.status,a.revision from evidence_basis basis
        join class_attendance a on a.school_id=basis.school_id and a.year_id=basis.year_id
            and a.class_id=basis.class_id and a.student_id=basis.student_id
            and a.session_date between basis.term_start and basis.term_end
        """;

    // Canonical UTF-8 bytes same as V93 inline capture. These fields and digest never enter an API response.
    static final String DIGEST="""
        sha256(convert_to(
            'eduverse.report-card.attendance/v1|' || cast(basis.school_id as text) || '|' || cast(basis.year_id as text)
            || '|' || cast(basis.term_id as text) || '|' || cast(basis.class_id as text) || '|' || cast(basis.student_id as text)
            || '|' || to_char(basis.term_start,'YYYY-MM-DD') || '|' || to_char(basis.term_end,'YYYY-MM-DD')
            || '|' || cast(basis.salt as text) || chr(10)
            || coalesce((select string_agg(to_char(session_date,'YYYY-MM-DD') || ':' || status || ':' || cast(revision as text),
                             chr(10) order by session_date) from attendance_rows),''),
            'UTF8'))
        """;
}
