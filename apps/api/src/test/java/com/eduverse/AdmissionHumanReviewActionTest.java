package com.eduverse;

import static com.eduverse.AdmissionHumanReviewAction.*;
import static com.eduverse.AdmissionDocumentReviewPolicy.Scan;

import java.util.UUID;
import org.junit.jupiter.api.Test;

class AdmissionHumanReviewActionTest {
    private static final UUID SCHOOL = id(1);
    private static final UUID CASE = id(2);
    private static final UUID PIPELINE = id(3);
    private static final UUID REQUIREMENT = id(4);
    private static final UUID DOC = id(5);
    private static final String OFFICER = "officer-01";
    private static final String SCANNER = "scanner-01";
    private static final AdmissionDocumentReviewPolicy.Scope SCOPE = new AdmissionDocumentReviewPolicy.Scope(
            SCHOOL, CASE, PIPELINE, 8);
    private static final AdmissionDocumentReviewPolicy.DocumentVersion OBJECT = version(DOC, "provider v3", "ab");
    private static final Binding BINDING = new Binding(SCOPE, 11, REQUIREMENT, 3, OBJECT, "event-1");
    private static final Participants PARTICIPANTS = new Participants("registrar-01", "applicant-01", "uploader-01");
    private static final ReviewAuthority GRANT = new ReviewAuthority(SCHOOL, CASE, OFFICER, Authority.CURRENT);
    private static final ScanEvidence CLEAN = new ScanEvidence(SCHOOL, OBJECT, "event-1", SCANNER, ScanVerdict.CLEAN);

    @Test
    void preparesOnlyTheExactUnchangedOutcomeAndEvidence() {
        for (var outcome : Outcome.values()) {
            var result = prepare(new Action(OFFICER, BINDING, outcome), current()).orElseThrow();
            require(result.equals(new Prepared(BINDING, OFFICER, SCANNER, outcome)));
        }
        var firstCaseRevision = binding(SCOPE, 0, REQUIREMENT, 3, OBJECT, "event-1");
        var current = new Current(firstCaseRevision, Policy.ENABLED, Scan.CLEAN, PARTICIPANTS, GRANT, CLEAN);
        require(prepare(new Action(OFFICER, firstCaseRevision, Outcome.VERIFIED), current).isPresent());
    }

    @Test
    void allKnownConflictsDenyEvenWithCurrentCaseAuthority() {
        for (var actor : new String[] { PARTICIPANTS.opener(), PARTICIPANTS.applicant(), PARTICIPANTS.uploader(), SCANNER }) {
            denied(new Action(actor, BINDING, Outcome.VERIFIED), full(Policy.ENABLED, Scan.CLEAN,
                    PARTICIPANTS, new ReviewAuthority(SCHOOL, CASE, actor, Authority.CURRENT), CLEAN));
        }
    }

    @Test
    void changedCaseChecklistSelectionOrVersionCannotReuseExpectedEvidence() {
        var staleBindings = new Binding[] {
            binding(new AdmissionDocumentReviewPolicy.Scope(id(10), CASE, PIPELINE, 8), 11, REQUIREMENT, 3, OBJECT, "event-1"),
            binding(new AdmissionDocumentReviewPolicy.Scope(SCHOOL, id(10), PIPELINE, 8), 11, REQUIREMENT, 3, OBJECT, "event-1"),
            binding(new AdmissionDocumentReviewPolicy.Scope(SCHOOL, CASE, id(10), 8), 11, REQUIREMENT, 3, OBJECT, "event-1"),
            binding(new AdmissionDocumentReviewPolicy.Scope(SCHOOL, CASE, PIPELINE, 7), 11, REQUIREMENT, 3, OBJECT, "event-1"),
            binding(SCOPE, 10, REQUIREMENT, 3, OBJECT, "event-1"),
            binding(SCOPE, 11, id(10), 3, OBJECT, "event-1"),
            binding(SCOPE, 11, REQUIREMENT, 2, OBJECT, "event-1"),
            binding(SCOPE, 11, REQUIREMENT, 3, version(id(10), "provider v3", "ab"), "event-1"),
            binding(SCOPE, 11, REQUIREMENT, 3, version(DOC, "Provider v3", "ab"), "event-1"),
            binding(SCOPE, 11, REQUIREMENT, 3, version(DOC, "provider v3", "bc"), "event-1"),
            binding(SCOPE, 11, REQUIREMENT, 3, OBJECT, "event-2")
        };
        for (var expected : staleBindings) denied(new Action(OFFICER, expected, Outcome.VERIFIED), current());
    }

    @Test
    void disabledPausedUnavailableAndUnsafeStatesDeny() {
        for (var policy : new Policy[] {Policy.DISABLED, Policy.PAUSED, null}) {
            denied(full(policy, Scan.CLEAN, PARTICIPANTS, GRANT, CLEAN));
        }
        for (var scan : new Scan[] {Scan.PENDING, Scan.QUARANTINED, null}) {
            denied(full(Policy.ENABLED, scan, PARTICIPANTS, GRANT, CLEAN));
        }
        denied(null);
        denied(null, current());
        denied(new Action(OFFICER, BINDING, null), current());
        denied(new Action(OFFICER, null, Outcome.VERIFIED), current());
    }

    @Test
    void revokedUnknownWrongCaseAndWrongActorGrantsDeny() {
        for (var grant : new ReviewAuthority[] {null,
                new ReviewAuthority(SCHOOL, CASE, OFFICER, null),
                new ReviewAuthority(SCHOOL, CASE, OFFICER, Authority.REVOKED),
                new ReviewAuthority(SCHOOL, CASE, OFFICER, Authority.UNAVAILABLE),
                new ReviewAuthority(SCHOOL, id(10), OFFICER, Authority.CURRENT),
                new ReviewAuthority(id(10), CASE, OFFICER, Authority.CURRENT),
                new ReviewAuthority(SCHOOL, CASE, "other", Authority.CURRENT)}) {
            denied(full(Policy.ENABLED, Scan.CLEAN, PARTICIPANTS, grant, CLEAN));
        }
    }

    @Test
    void cleanSummaryDoesNotReplaceAttributedCurrentScannerEvidence() {
        for (var scan : new ScanEvidence[] {null,
                new ScanEvidence(SCHOOL, OBJECT, "event-1", SCANNER, ScanVerdict.UNSAFE),
                new ScanEvidence(SCHOOL, OBJECT, "event-1", SCANNER, ScanVerdict.UNAVAILABLE),
                new ScanEvidence(SCHOOL, OBJECT, "event-1", SCANNER, null),
                new ScanEvidence(SCHOOL, OBJECT, "event-1", null, ScanVerdict.CLEAN),
                new ScanEvidence(SCHOOL, OBJECT, "event-1", "", ScanVerdict.CLEAN),
                new ScanEvidence(SCHOOL, OBJECT, "event-2", SCANNER, ScanVerdict.CLEAN),
                new ScanEvidence(id(10), OBJECT, "event-1", SCANNER, ScanVerdict.CLEAN),
                new ScanEvidence(SCHOOL, version(id(10), "provider v3", "ab"), "event-1", SCANNER, ScanVerdict.CLEAN),
                new ScanEvidence(SCHOOL, version(DOC, "provider v3 ", "ab"), "event-1", SCANNER, ScanVerdict.CLEAN),
                new ScanEvidence(SCHOOL, version(DOC, "provider v3", "bc"), "event-1", SCANNER, ScanVerdict.CLEAN)}) {
            denied(full(Policy.ENABLED, Scan.CLEAN, PARTICIPANTS, GRANT, scan));
        }
    }

    @Test
    void unknownParticipantsAndMalformedProjectionDenyWithoutGuessing() {
        for (var participants : new Participants[] {null, new Participants(null, "applicant-01", "uploader-01"),
                new Participants("registrar-01", null, "uploader-01"), new Participants("registrar-01", "applicant-01", null),
                new Participants("registrar-01", "applicant-01", " uploader-01 ")}) {
            denied(full(Policy.ENABLED, Scan.CLEAN, participants, GRANT, CLEAN));
        }
        for (var malformed : new Binding[] {null, binding(null, 11, REQUIREMENT, 3, OBJECT, "event-1"),
                binding(SCOPE, -1, REQUIREMENT, 3, OBJECT, "event-1"),
                binding(SCOPE, 11, id(0), 3, OBJECT, "event-1"),
                binding(SCOPE, 11, REQUIREMENT, 0, OBJECT, "event-1"),
                binding(SCOPE, 11, REQUIREMENT, 3, null, "event-1"),
                binding(SCOPE, 11, REQUIREMENT, 3, version(DOC, "\ud800", "ab"), "event-1"),
                binding(SCOPE, 11, REQUIREMENT, 3, OBJECT, "event with spaces")}) {
            var current = new Current(malformed, Policy.ENABLED, Scan.CLEAN, PARTICIPANTS, GRANT, CLEAN);
            denied(new Action(OFFICER, malformed, Outcome.VERIFIED), current);
        }
    }

    private static Current current() {
        return full(Policy.ENABLED, Scan.CLEAN, PARTICIPANTS, GRANT, CLEAN);
    }

    private static Current full(Policy policy, Scan scan, Participants participants, ReviewAuthority grant,
            ScanEvidence evidence) {
        return new Current(BINDING, policy, scan, participants, grant, evidence);
    }

    private static Binding binding(AdmissionDocumentReviewPolicy.Scope scope, long revision, UUID requirement,
            long selection, AdmissionDocumentReviewPolicy.DocumentVersion object, String event) {
        return new Binding(scope, revision, requirement, selection, object, event);
    }

    private static void denied(Current current) {
        denied(new Action(OFFICER, BINDING, Outcome.VERIFIED), current);
    }

    private static void denied(Action action, Current current) {
        require(prepare(action, current).isEmpty());
    }

    private static void require(boolean condition) {
        if (!condition) throw new AssertionError("Unexpected human review eligibility");
    }

    private static UUID id(long suffix) {
        return new UUID(0, suffix);
    }

    private static AdmissionDocumentReviewPolicy.DocumentVersion version(UUID document, String version, String digestPair) {
        return new AdmissionDocumentReviewPolicy.DocumentVersion(document, version, digestPair.repeat(32));
    }
}
