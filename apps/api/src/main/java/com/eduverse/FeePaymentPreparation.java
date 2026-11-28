package com.eduverse;

import java.math.BigInteger;
import java.time.Duration;
import java.time.Instant;
import java.util.Currency;
import java.util.Objects;
import java.util.Optional;
import java.util.UUID;
import java.util.regex.Pattern;

/**
 * Internal, unconnected value policy for non-payable invoice preparation.
 * No endpoint, storage, provider, account, ledger effect or authority lookup.
 * A future transactional caller must obtain the current, independently
 * authorized issued-invoice projection while holding the actual invoice lock.
 */
final class FeePaymentPreparation {
    // V23 supports 20 issued invoice lines at up to 10^10 minor units each.
    private static final BigInteger MAX_INVOICE_MINOR = new BigInteger("200000000000");
    private static final Duration MAX_WINDOW = Duration.ofMinutes(15);
    private static final long MAX_REVISION = 9_007_199_254_740_991L;
    private static final UUID NIL = new UUID(0, 0);
    private static final Pattern MINOR = Pattern.compile("0|[1-9][0-9]{0,11}");
    private static final Pattern CURRENCY = Pattern.compile("[A-Z]{3}");

    private FeePaymentPreparation() {}

    enum State { PREPARED, CANCELLED, EXPIRED }
    enum Prepare { CREATE, EXACT_REPLAY, CONFLICT, UNAVAILABLE }
    enum Cancel { APPLY, NO_CHANGE, CONFLICT, UNAVAILABLE }

    record Scope(UUID school, UUID invoice) {
        Scope {
            requireId(school);
            requireId(invoice);
        }
    }

    record Unit(String code, int digits) {
        Unit {
            if (code == null || !CURRENCY.matcher(code).matches() || digits < 0 || digits > 3
                || Currency.getInstance(code).getDefaultFractionDigits() != digits) {
                throw new IllegalArgumentException("Unsupported currency precision");
            }
        }
    }

    record Review(Scope scope, String actor, UUID operation, long invoiceRevision,
                  Unit unit, String amountMinor, String expectedRemainingMinor) {
        Review {
            Objects.requireNonNull(scope);
            requireActor(actor);
            requireId(operation);
            requireRevision(invoiceRevision);
            Objects.requireNonNull(unit);
            BigInteger amount = parseMinor(amountMinor);
            BigInteger expected = parseMinor(expectedRemainingMinor);
            if (amount.signum() <= 0 || amount.compareTo(expected) > 0) {
                throw new IllegalArgumentException("Invalid reviewed amount");
            }
        }
    }

    /**
     * This projection is not an authorization credential. It is supplied
     * explicitly only after the in-process caller's current authorization and
     * issued-invoice checks. An empty projection always denies.
     */
    record AuthorizedInvoice(Scope scope, String actor, long invoiceRevision,
                             Unit unit, String invoiceMinor, String activeRecordedMinor) {
        AuthorizedInvoice {
            Objects.requireNonNull(scope);
            requireActor(actor);
            requireRevision(invoiceRevision);
            Objects.requireNonNull(unit);
            BigInteger invoice = parseMinor(invoiceMinor);
            BigInteger recorded = parseMinor(activeRecordedMinor);
            if (invoice.signum() <= 0 || recorded.compareTo(invoice) > 0) {
                throw new IllegalArgumentException("Inconsistent invoice snapshot");
            }
        }

        String remainingMinor() { return parseMinor(invoiceMinor).subtract(parseMinor(activeRecordedMinor)).toString(); }

        boolean owns(Review review) {
            return scope.equals(review.scope()) && actor.equals(review.actor());
        }
    }

    record Stored(UUID attempt, Review review, State state, long revision, Instant preparedAt, Instant expiresAt) {
        Stored {
            requireId(attempt);
            Objects.requireNonNull(review);
            Objects.requireNonNull(state);
            Objects.requireNonNull(preparedAt);
            Objects.requireNonNull(expiresAt);
            if (revision != (state == State.PREPARED ? 0 : 1) || !expiresAt.isAfter(preparedAt)
                    || Duration.between(preparedAt, expiresAt).compareTo(MAX_WINDOW) > 0) {
                throw new IllegalArgumentException("Inconsistent preparation state");
            }
        }

        State observedAt(Instant databaseNow) {
            Objects.requireNonNull(databaseNow);
            return state == State.PREPARED && !expiresAt.isAfter(databaseNow) ? State.EXPIRED : state;
        }
    }

    /**
     * Prior operation lookup is domain-unique for the school, not just this
     * invoice. The caller must also determine whether another live preparation
     * exists for the exact invoice, serialize both checks and enforce DB uniqueness.
     * Exact historical replays never recreate, reactivate, or reserve anything.
     */
    static Prepare prepare(Optional<AuthorizedInvoice> current, Review review,
                           Optional<Stored> priorOperation, boolean anotherLivePreparation) {
        if (current.isEmpty() || !current.get().owns(review)) return Prepare.UNAVAILABLE;
        if (priorOperation.isPresent()) {
            return priorOperation.get().review().equals(review) ? Prepare.EXACT_REPLAY : Prepare.CONFLICT;
        }
        var invoice = current.get();
        return anotherLivePreparation || invoice.invoiceRevision() != review.invoiceRevision()
            || !invoice.unit().equals(review.unit())
            || !invoice.remainingMinor().equals(review.expectedRemainingMinor())
            ? Prepare.CONFLICT : Prepare.CREATE;
    }

    /** Cancel an exact reviewed local attempt. It is not a refund or external cancellation. */
    static Cancel cancel(Optional<AuthorizedInvoice> current, UUID exactAttempt,
                         Stored stored, long expectedRevision, Instant databaseNow) {
        requireId(exactAttempt);
        requireRevision(expectedRevision);
        Objects.requireNonNull(databaseNow);
        if (current.isEmpty() || !current.get().owns(stored.review()) || !exactAttempt.equals(stored.attempt())) {
            return Cancel.UNAVAILABLE;
        }
        // A rewound clock must not authorize a terminal write before the original preparation.
        if (databaseNow.isBefore(stored.preparedAt())) return Cancel.CONFLICT;
        State observed = stored.observedAt(databaseNow);
        if (observed == State.CANCELLED && (expectedRevision == stored.revision() || expectedRevision == 0)) {
            return Cancel.NO_CHANGE;
        }
        if (observed != State.PREPARED || expectedRevision != stored.revision()) return Cancel.CONFLICT;
        return Cancel.APPLY;
    }

    /** Supported canonical wire form for future DTOs; no decimal, floating point, sign, or whitespace. */
    static BigInteger parseMinor(String value) {
        if (value == null || !MINOR.matcher(value).matches()) throw new IllegalArgumentException("Invalid minor amount");
        BigInteger signed = new BigInteger(value);
        if (signed.compareTo(MAX_INVOICE_MINOR) > 0) throw new IllegalArgumentException("Minor amount exceeds invoice bound");
        return signed;
    }

    private static void requireId(UUID id) {
        if (id == null || NIL.equals(id)) throw new IllegalArgumentException("Exact identifier required");
    }

    private static void requireActor(String actor) {
        if (actor == null || actor.isBlank() || actor.length() > 255 || !actor.equals(actor.strip())
            || actor.codePoints().anyMatch(ch -> Character.isISOControl(ch) || Character.getType(ch) == Character.FORMAT)) {
            throw new IllegalArgumentException("Exact in-process actor required");
        }
    }

    private static void requireRevision(long revision) {
        if (revision < 0 || revision > MAX_REVISION) throw new IllegalArgumentException("Invalid revision");
    }
}
