package com.eduverse;

import java.time.LocalDate;
import java.time.format.DateTimeParseException;
import java.util.regex.Pattern;

/** Optional date half of an exact advisory V74 learner recheck. No policy or write semantics. */
final class AcademicRolloverReviewDay {
    private static final Pattern DATE = Pattern.compile("(?!0000)[0-9]{4}-[0-9]{2}-[0-9]{2}");
    private static final Pattern SNAPSHOT = Pattern.compile("[0-9a-f]{64}");

    private AcademicRolloverReviewDay() {}

    enum Result { MATCH_OR_ABSENT, INVALID, STALE }

    static Result check(String[] days, String[] snapshots, LocalDate schoolToday) {
        if (days == null) return Result.MATCH_OR_ABSENT; // Do not change existing snapshot-only callers.
        if (!oneMatch(days, DATE) || !oneMatch(snapshots, SNAPSHOT)) return Result.INVALID;
        try {
            return LocalDate.parse(days[0]).equals(schoolToday) ? Result.MATCH_OR_ABSENT : Result.STALE;
        } catch (DateTimeParseException invalid) {
            return Result.INVALID;
        }
    }

    private static boolean oneMatch(String[] values, Pattern pattern) {
        return values != null && values.length == 1 && values[0] != null && pattern.matcher(values[0]).matches();
    }
}
