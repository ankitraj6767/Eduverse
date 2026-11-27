package com.eduverse;

import java.util.UUID;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.transaction.support.TransactionSynchronizationManager;
import org.springframework.web.server.ResponseStatusException;

/**
 * Internal ordering primitive for placement-domain writers, not an enrollment policy.
 * Call after school scope and existing permission checks. A promotion takes this key
 * before its unchanged exact V24 source key. The nested placement uses the same JDBC
 * transaction and may retake this xact advisory key. Do not acquire after the V24 key.
 */
final class PlacementWriterLock {
    private PlacementWriterLock() {}

    static void acquire(JdbcClient db,UUID school,UUID student) {
        if(!TransactionSynchronizationManager.isActualTransactionActive()||
            TransactionSynchronizationManager.isCurrentTransactionReadOnly())
            throw new IllegalStateException("Placement writer scope requires a writable transaction");
        // Do not hold an advisory key for an unbound learner or a foreign-tenant guess.
        if(!db.sql("select exists(select 1 from student where school_id=:school and id=:student)")
            .param("school",school).param("student",student).query(Boolean.class).single())
            throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        db.sql("select 1 from (select pg_advisory_xact_lock(hashtextextended(:key,0))) as placement_writer_lock")
            .param("key","eduverse:placement-writer:"+school+":"+student).query(Integer.class).single();
    }
}
