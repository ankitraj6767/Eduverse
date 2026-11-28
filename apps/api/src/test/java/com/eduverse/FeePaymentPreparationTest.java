package com.eduverse;

import static com.eduverse.FeePaymentPreparation.*;
import static org.junit.jupiter.api.Assertions.*;

import java.math.BigInteger;
import java.time.Instant;
import java.util.Optional;
import java.util.UUID;
import org.junit.jupiter.api.Test;

final class FeePaymentPreparationTest {
    private static UUID id(long value) { return new UUID(0, value); }

    private static final Scope SCOPE = new Scope(id(1), id(2));
    private static final UUID OPERATION = id(3);
    private static final UUID ATTEMPT = id(4);
    private static final Unit KWD = new Unit("KWD", 3);
    private static final String ACTOR = "synthetic-operator";
    private static final Instant START = Instant.parse("2026-11-28T02:03:04Z");
    private static final Instant END = START.plusSeconds(600);

    private static Review review() { return new Review(SCOPE, ACTOR, OPERATION, 1, KWD, "733", "833"); }
    private static AuthorizedInvoice invoice() { return new AuthorizedInvoice(SCOPE, ACTOR, 1, KWD, "1000", "167"); }

    private static Stored existing(State state) {
        return new Stored(ATTEMPT, review(), state, state == State.PREPARED ? 0 : 1, START, END);
    }

    @Test void exactAmountsAndRealCurrencyPrecisionRejectSignsFractionsOverflowAndMalformedInputs() {
        assertEquals(BigInteger.ZERO, parseMinor("0"));
        assertEquals(new BigInteger("200000000000"), parseMinor("200000000000"));
        for (String raw : new String[] {null, "", "00", "01", "-1", "+1", "1.0", "1e3", " 1", "1\n", "１", "200000000001", "9007199254740991"}) {
            assertThrows(IllegalArgumentException.class, () -> parseMinor(raw));
        }
        assertEquals(new Unit("JPY", 0), new Unit("JPY", 0));
        assertEquals(new Unit("INR", 2), new Unit("INR", 2));
        assertThrows(IllegalArgumentException.class, () -> new Unit("kwd", 3));
        assertThrows(IllegalArgumentException.class, () -> new Unit("KWD", 2));
        assertThrows(IllegalArgumentException.class, () -> new Unit("XXX", 0));
        assertThrows(IllegalArgumentException.class, () -> new Unit("CLF", 4));
        assertThrows(IllegalArgumentException.class, () -> new Review(SCOPE, ACTOR, OPERATION, 1, KWD, "0", "833"));
        assertThrows(IllegalArgumentException.class, () -> new Review(SCOPE, ACTOR, OPERATION, 1, KWD, "834", "833"));
        assertThrows(IllegalArgumentException.class, () -> new AuthorizedInvoice(SCOPE, ACTOR, 1, KWD, "1000", "1001"));
    }

    @Test void unavailableOrDifferentActorInvoiceSchoolNeverCreatesOrReplays() {
        assertEquals(Prepare.UNAVAILABLE, prepare(Optional.empty(), review(), Optional.empty(), false));
        assertEquals(Prepare.UNAVAILABLE, prepare(Optional.empty(), review(), Optional.of(existing(State.PREPARED)), false));
        for (AuthorizedInvoice wrong : new AuthorizedInvoice[] {
            new AuthorizedInvoice(new Scope(id(9), SCOPE.invoice()), ACTOR, 1, KWD, "1000", "167"),
            new AuthorizedInvoice(new Scope(SCOPE.school(), id(9)), ACTOR, 1, KWD, "1000", "167"),
            new AuthorizedInvoice(SCOPE, "other-operator", 1, KWD, "1000", "167"),
        }) {
            assertEquals(Prepare.UNAVAILABLE, prepare(Optional.of(wrong), review(), Optional.empty(), false));
        }
    }

    @Test void freshPreparationIsOnlyAPlanBoundToReviewedRemainingRevisionAndCurrency() {
        assertEquals("833", invoice().remainingMinor());
        assertEquals(Prepare.CREATE, prepare(Optional.of(invoice()), review(), Optional.empty(), false));
        assertEquals(Prepare.CONFLICT, prepare(Optional.of(invoice()), review(), Optional.empty(), true));
        for (AuthorizedInvoice changed : new AuthorizedInvoice[] {
            new AuthorizedInvoice(SCOPE, ACTOR, 2, KWD, "1000", "167"),
            new AuthorizedInvoice(SCOPE, ACTOR, 1, KWD, "1000", "168"),
            new AuthorizedInvoice(SCOPE, ACTOR, 1, new Unit("INR",2), "1000", "167"),
            new AuthorizedInvoice(SCOPE, ACTOR, 1, KWD, "1000", "1000"),
        }) {
            assertEquals(Prepare.CONFLICT, prepare(Optional.of(changed), review(), Optional.empty(), false));
        }
    }

    @Test void sameOperationOnlyReplaysIdenticalActorScopeAndMinorAmountNeverReactivates() {
        var later = new AuthorizedInvoice(SCOPE, ACTOR, 2, KWD, "1000", "999");
        for (State state : State.values()) {
            var old = existing(state);
            assertEquals(Prepare.EXACT_REPLAY, prepare(Optional.of(later), review(), Optional.of(old), true));
            assertEquals(state, old.state());
        }
        var old = Optional.of(existing(State.PREPARED));
        assertEquals(Prepare.CONFLICT, prepare(Optional.of(invoice()), new Review(SCOPE, ACTOR, OPERATION, 1, KWD, "734", "833"), old, false));
        var differentScope = new Scope(SCOPE.school(), id(12));
        var otherInvoice = new AuthorizedInvoice(differentScope, ACTOR, 1, KWD, "1000", "167");
        assertEquals(Prepare.CONFLICT, prepare(Optional.of(otherInvoice), new Review(differentScope, ACTOR, OPERATION, 1, KWD, "733", "833"), old, false));
        var otherActor = new AuthorizedInvoice(SCOPE, "another-operator", 1, KWD, "1000", "167");
        assertEquals(Prepare.CONFLICT, prepare(Optional.of(otherActor), new Review(SCOPE, "another-operator", OPERATION, 1, KWD, "733", "833"), old, false));
    }

    @Test void deadlineIsExclusiveAndReadNeverMutatesOrAssumesSettlement() {
        var old = existing(State.PREPARED);
        assertEquals(State.PREPARED, old.observedAt(END.minusNanos(1)));
        assertEquals(State.EXPIRED, old.observedAt(END));
        assertEquals(State.PREPARED, old.state());
        assertEquals(0, old.revision());
        assertEquals(State.CANCELLED, existing(State.CANCELLED).observedAt(END.plusSeconds(1)));
    }

    @Test void preparationWindowIsPositiveAndAtMostFifteenMinutes() {
        assertDoesNotThrow(() -> new Stored(ATTEMPT, review(), State.PREPARED, 0, START, START.plusNanos(1)));
        assertDoesNotThrow(() -> new Stored(ATTEMPT, review(), State.PREPARED, 0, START, START.plusSeconds(900)));
        for (Instant deadline : new Instant[] {START.minusNanos(1), START, START.plusSeconds(900).plusNanos(1)}) {
            assertThrows(IllegalArgumentException.class,
                         () -> new Stored(ATTEMPT, review(), State.PREPARED, 0, START, deadline));
        }
    }

    @Test void databaseTimeBeforePreparationDoesNotAllowCancellation() {
        var authority = Optional.of(invoice());
        assertEquals(Cancel.CONFLICT, cancel(authority, ATTEMPT, existing(State.PREPARED), 0, START.minusNanos(1)));
        assertEquals(Cancel.APPLY, cancel(authority, ATTEMPT, existing(State.PREPARED), 0, START));
        assertEquals(Cancel.UNAVAILABLE, cancel(Optional.empty(), ATTEMPT, existing(State.PREPARED), 0, START.minusNanos(1)));
    }

    @Test void onlyExactCurrentPreparedRevisionCancelsAndTerminalExactRetryIsNoChange() {
        var authority = Optional.of(invoice());
        assertEquals(Cancel.APPLY, cancel(authority, ATTEMPT, existing(State.PREPARED), 0, END.minusNanos(1)));
        assertEquals(Cancel.UNAVAILABLE, cancel(Optional.empty(), ATTEMPT, existing(State.PREPARED), 0, START));
        assertEquals(Cancel.UNAVAILABLE, cancel(authority, id(99), existing(State.PREPARED), 0, START));
        assertEquals(Cancel.CONFLICT, cancel(authority, ATTEMPT, existing(State.PREPARED), 1, START));
        assertEquals(Cancel.CONFLICT, cancel(authority, ATTEMPT, existing(State.PREPARED), 0, END));
        assertEquals(Cancel.CONFLICT, cancel(authority, ATTEMPT, existing(State.EXPIRED), 0, END));
        assertEquals(Cancel.NO_CHANGE, cancel(authority, ATTEMPT, existing(State.CANCELLED), 0, END));
        assertEquals(Cancel.NO_CHANGE, cancel(authority, ATTEMPT, existing(State.CANCELLED), 1, END));
        assertEquals(Cancel.CONFLICT, cancel(authority, ATTEMPT, existing(State.CANCELLED), 2, END));
        assertThrows(IllegalArgumentException.class, () -> new Stored(ATTEMPT, review(), State.CANCELLED, 0, START, END));
    }
}
