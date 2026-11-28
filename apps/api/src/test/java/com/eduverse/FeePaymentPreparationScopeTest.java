package com.eduverse;

import static com.eduverse.FeePaymentPreparation.*;
import static org.junit.jupiter.api.Assertions.assertEquals;

import java.time.Instant;
import java.util.List;
import java.util.Optional;
import java.util.UUID;
import org.junit.jupiter.api.Test;

/**
 * Disabled, in-process value policy only. No route, roles, new finance state,
 * receipt query, or provider authorization is exercised.
 */
final class FeePaymentPreparationScopeTest {
    private static final Scope EXACT = new Scope(id(1), id(2));
    private static final Unit INR = new Unit("INR", 2);
    private static final String OWNER = "synthetic-review-owner";
    private static final UUID ATTEMPT = id(4);
    private static final Instant BEGINS = Instant.parse("2026-11-28T03:04:05Z");
    private static final Instant ENDS = BEGINS.plusSeconds(120);

    @Test void knownExactAttemptDoesNotRevealItsStateOutsideTheCurrentActorAndInvoice() {
        var review = new Review(EXACT, OWNER, id(3), 1, INR, "500", "1000");
        var prepared = new Stored(ATTEMPT, review, State.PREPARED, 0, BEGINS, ENDS);
        var cancelled = new Stored(ATTEMPT, review, State.CANCELLED, 1, BEGINS, ENDS);
        var expired = new Stored(ATTEMPT, review, State.EXPIRED, 1, BEGINS, ENDS);
        var owner = projection(EXACT, OWNER);

        // The exact owner's results really distinguish outcomes; denial must
        // therefore take precedence over checking state, time or revision.
        assertEquals(Cancel.APPLY, cancel(owner, ATTEMPT, prepared, 0, BEGINS));
        assertEquals(Cancel.NO_CHANGE, cancel(owner, ATTEMPT, cancelled, 0, ENDS));
        assertEquals(Cancel.CONFLICT, cancel(owner, ATTEMPT, prepared, 0, ENDS));
        assertEquals(Cancel.CONFLICT, cancel(owner, ATTEMPT, expired, 1, ENDS));

        List<Optional<AuthorizedInvoice>> wrong = List.of(
            projection(EXACT, "another-synthetic-reviewer"),
            projection(new Scope(EXACT.school(), id(5)), OWNER),
            projection(new Scope(id(6), EXACT.invoice()), OWNER),
            Optional.empty());
        for (var current : wrong) {
            for (var stored : List.of(prepared, cancelled, expired)) {
                for (var now : List.of(BEGINS.minusNanos(1), BEGINS, ENDS)) {
                    for (long revision : new long[]{0, 1}) {
                        assertEquals(Cancel.UNAVAILABLE, cancel(current, ATTEMPT, stored, revision, now),
                            "unrelated current projection cannot distinguish a known exact attempt's state");
                    }
                }
            }
        }
    }

    private static Optional<AuthorizedInvoice> projection(Scope scope, String actor) {
        return Optional.of(new AuthorizedInvoice(scope, actor, 1, INR, "1000", "0"));
    }

    private static UUID id(long n) { return new UUID(0, n); }
}
