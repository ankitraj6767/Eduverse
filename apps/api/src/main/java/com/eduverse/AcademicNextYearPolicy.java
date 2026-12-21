package com.eduverse;

import java.time.LocalDate;
import java.util.UUID;
import org.springframework.jdbc.core.simple.JdbcClient;

/** Calendar predicate only. The caller owns authority, scope and transaction ordering. */
final class AcademicNextYearPolicy {
    private AcademicNextYearPolicy() {}

    static boolean permits(JdbcClient db,UUID school,LocalDate sourceEnd,UUID targetYear) {
        // Every year tied at the first start strictly after the source end is valid.
        // Without a later start, the scalar minimum is NULL and no candidate matches.
        return db.sql("""
            select exists (
                select 1 from academic_year candidate
                where candidate.school_id=:school and candidate.id=:target and candidate.starts_on=(
                    select min(starts_on) from academic_year
                    where school_id=:school and starts_on>:sourceEnd
                )
            )
            """).param("school",school).param("target",targetYear).param("sourceEnd",sourceEnd)
            .query(Boolean.class).single();
    }
}
