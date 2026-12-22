package com.eduverse;

import java.time.OffsetDateTime;
import java.util.UUID;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.web.server.ResponseStatusException;

/** Staged prospective own-learner writer checks; never a read filter or grant. */
final class LearnerWithdrawalWriterGuard {
    private LearnerWithdrawalWriterGuard(){}
    static void require(JdbcClient db,boolean crossDomainApproved,UUID school,UUID student,UUID year,UUID clazz,OffsetDateTime observedAt){
        if(!crossDomainApproved||!db.sql("""
            select has_table_privilege(current_user,'school_withdrawal_intent','SELECT')
               and has_table_privilege(current_user,'school_withdrawal_intent_revision','SELECT')
               and has_table_privilege(current_user,'school_withdrawal_approval_evidence','SELECT')
            """).query(Boolean.class).single())throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE);
        var observation=WithdrawalParticipationEvidence.atInstant(db,
            new WithdrawalParticipationEvidence.Scope(school,student,year,clazz),observedAt.toInstant());
        switch(observation){
            case NO_RECORDED_CUTOFF,BEFORE_RECORDED_CUTOFF -> {}
            case SCOPE_ABSENT -> throw new ResponseStatusException(HttpStatus.NOT_FOUND);
            case UNVERIFIED_RECORDED_EVIDENCE,EXCLUDED_BY_CUTOFF -> throw new ResponseStatusException(HttpStatus.CONFLICT);
        }
    }
}
