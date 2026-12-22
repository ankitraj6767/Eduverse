package com.eduverse;

import java.util.Objects;
import java.util.UUID;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.transaction.support.TransactionSynchronizationManager;

/**
 * Inactive coordination primitive for a future enrollment cutover. Not authority,
 * enrollment state, eligibility or a runtime withdrawal action.
 *
 * Callers must establish tenant scope and initial authority without acquiring
 * domain locks, then take this gate before module, role, catalogue, learner,
 * source-year or domain row locks. Reprove authority and eligibility in fresh
 * statements after waiting. Never upgrade shared to exclusive in one transaction.
 * Shared ordinary writers can coexist; only a future transition needs exclusive.
 */
final class EnrollmentCutoverLock {
    private EnrollmentCutoverLock() {}

    static void prospectiveWriter(JdbcClient db,UUID school) { acquire(db,school,true); }

    static void transitionWriter(JdbcClient db,UUID school) { acquire(db,school,false); }

    private static void acquire(JdbcClient db,UUID school,boolean shared) {
        Objects.requireNonNull(school,"school");
        if(!TransactionSynchronizationManager.isActualTransactionActive() ||
            TransactionSynchronizationManager.isCurrentTransactionReadOnly() ||
            !"off".equals(db.sql("show transaction_read_only").query(String.class).single()) ||
            !"read committed".equals(db.sql("show transaction_isolation").query(String.class).single()))
            throw new IllegalStateException("Enrollment cutover gate requires a writable READ COMMITTED transaction");
        var function=shared?"pg_advisory_xact_lock_shared":"pg_advisory_xact_lock";
        db.sql("select 1 from (select "+function+"(hashtextextended(:key,0))) as enrollment_cutover_lock")
            .param("key","eduverse:enrollment-cutover:"+school).query(Integer.class).single();
    }
}
