package com.eduverse;

import java.util.UUID;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.transaction.support.TransactionSynchronizationManager;

/** Orders application year/class writers; it does not authorize or make a rollover executable. */
final class AcademicCatalogueLock {
    private AcademicCatalogueLock() {}

    static void writer(JdbcClient db,UUID school) { acquire(db,school,false); }

    /** A future caller must take its review snapshot in a new statement after this returns. */
    static void sharedReadCommitted(JdbcClient db,UUID school) { acquire(db,school,true); }

    private static void acquire(JdbcClient db,UUID school,boolean shared) {
        if(!TransactionSynchronizationManager.isActualTransactionActive() ||
            !"read committed".equals(db.sql("show transaction_isolation").query(String.class).single()))
            throw new IllegalStateException("Academic catalogue guard requires a READ COMMITTED transaction");
        var function=shared?"pg_advisory_xact_lock_shared":"pg_advisory_xact_lock";
        db.sql("select 1 from (select "+function+"(hashtextextended(:key,0))) as academic_catalogue_lock")
            .param("key","eduverse:academic-catalogue:"+school).query(Integer.class).single();
    }
}
