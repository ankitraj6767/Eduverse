package com.eduverse;

import static com.eduverse.AdmissionReviewLockedBasis.prepare;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.util.UUID;
import org.junit.jupiter.api.Test;

class AdmissionReviewLockedBasisTest {
    private final UUID school = id(1), admissionCase = id(2), pipeline = id(3), form = id(4), requirement = id(5);
    private final UUID doc = id(6);
    private final String fingerprint = "a".repeat(64);
    private final AdmissionDocumentReviewPolicy.Scope scope =
            new AdmissionDocumentReviewPolicy.Scope(school, admissionCase, pipeline, 9);
    private final AdmissionDocumentReviewPolicy.DocumentVersion object =
            new AdmissionDocumentReviewPolicy.DocumentVersion(doc, "Opaque Version", "1".repeat(64));
    private final AdmissionHumanReviewAction.Binding binding =
            new AdmissionHumanReviewAction.Binding(scope, 11, requirement, 7, object, "scan.original");
    private final AdmissionHumanReviewAction.Action action = new AdmissionHumanReviewAction.Action(
            "officer", binding, AdmissionHumanReviewAction.Outcome.VERIFIED);
    private final AdmissionHumanReviewAction.Current current = new AdmissionHumanReviewAction.Current(binding,
            AdmissionHumanReviewAction.Policy.ENABLED, AdmissionDocumentReviewPolicy.Scan.CLEAN,
            new AdmissionHumanReviewAction.Participants("opener", "applicant", "uploader"),
            new AdmissionHumanReviewAction.ReviewAuthority(school, admissionCase, "officer",
                    AdmissionHumanReviewAction.Authority.CURRENT),
            new AdmissionHumanReviewAction.ScanEvidence(school, object, "scan.original", "scanner",
                    AdmissionHumanReviewAction.ScanVerdict.CLEAN));
    private final AdmissionReviewLockedBasis.Capture capture =
            new AdmissionReviewLockedBasis.Capture(form, 4, binding);
    private final AdmissionChecklistCaseBasis.CurrentCase identity =
            new AdmissionChecklistCaseBasis.CurrentCase(school, admissionCase, pipeline);
    private final AdmissionReviewLockedBasis.CaseAtRevision atRevision =
            new AdmissionReviewLockedBasis.CaseAtRevision(identity, 11);
    private final AdmissionChecklistCaseBasis.OriginalSubmission original =
            new AdmissionChecklistCaseBasis.OriginalSubmission(school, admissionCase, form);
    private final AdmissionReviewLockedBasis.CasePin pin = new AdmissionReviewLockedBasis.CasePin(identity, form, 4);
    private final AdmissionChecklistCaseBasis.FormDefinition formDefinition =
            new AdmissionChecklistCaseBasis.FormDefinition(school, form, pipeline);
    private final AdmissionReviewLockedBasis.FormChoice choice =
            new AdmissionReviewLockedBasis.FormChoice(formDefinition, 4, 9);
    private final AdmissionReviewLockedBasis.Requirement member =
            new AdmissionReviewLockedBasis.Requirement(scope, requirement);
    private final AdmissionReviewLockedBasis.SlotHead head =
            new AdmissionReviewLockedBasis.SlotHead(member, 7, doc, fingerprint);
    private final AdmissionReviewLockedBasis.ExactDocument live =
            new AdmissionReviewLockedBasis.ExactDocument(school, admissionCase, object, fingerprint);

    @Test
    void exactIndependentProjectionsPreserveThePriorActionDecision() {
        var decision = prepare(action, current, rows(atRevision, original, pin, choice, member, head, live), capture);
        assertEquals(AdmissionHumanReviewAction.prepare(action, current), decision);
        assertEquals(new AdmissionHumanReviewAction.Prepared(binding, "officer", "scanner",
                AdmissionHumanReviewAction.Outcome.VERIFIED), decision.orElseThrow());
    }

    @Test
    void earlierOrLaterChoiceCannotStandInForTheCasePinEvenWithSameChecklist() {
        denied(atRevision, original, pin, new AdmissionReviewLockedBasis.FormChoice(formDefinition, 3, 9), member,
                head, live);
        denied(atRevision, original, pin, new AdmissionReviewLockedBasis.FormChoice(formDefinition, 5, 9), member,
                head, live);
        denied(atRevision, original, pin, new AdmissionReviewLockedBasis.FormChoice(formDefinition, 4, 8), member,
                head, live);
        denied(atRevision, original, new AdmissionReviewLockedBasis.CasePin(identity, form, 3), choice, member,
                head, live);
        denied(atRevision, original, null, choice, member, head, live);
    }

    @Test
    void requiresOriginalSubmissionAndExactPublishedRequirement() {
        denied(atRevision, new AdmissionChecklistCaseBasis.OriginalSubmission(id(90), admissionCase, form),
                pin, choice, member, head, live);
        denied(atRevision, new AdmissionChecklistCaseBasis.OriginalSubmission(school, admissionCase, id(91)),
                pin, choice, member, head, live);
        denied(atRevision, original, pin, choice, new AdmissionReviewLockedBasis.Requirement(scope, id(92)),
                head, live);
        denied(atRevision, original, pin, choice, null, head, live);
    }

    @Test
    void changedCaseOrSelectionCannotReuseEarlierCompleteBytes() {
        denied(new AdmissionReviewLockedBasis.CaseAtRevision(identity, 12), original, pin, choice, member, head,
                live);
        denied(atRevision, original, pin, choice, member,
                new AdmissionReviewLockedBasis.SlotHead(member, 8, doc, fingerprint), live);
        denied(atRevision, original, pin, choice, member,
                new AdmissionReviewLockedBasis.SlotHead(member, 6, doc, fingerprint), live);
        denied(atRevision, original, pin, choice, member,
                new AdmissionReviewLockedBasis.SlotHead(member, 8, null, null), live);
    }

    @Test
    void exactLiveScopeVersionDigestAndSlotFingerprintAreAllRequired() {
        denied(atRevision, original, pin, choice, member, head,
                new AdmissionReviewLockedBasis.ExactDocument(school, id(95), object, fingerprint));
        denied(atRevision, original, pin, choice, member, head,
                new AdmissionReviewLockedBasis.ExactDocument(school, admissionCase,
                        new AdmissionDocumentReviewPolicy.DocumentVersion(doc, "other version", object.digest()),
                        fingerprint));
        denied(atRevision, original, pin, choice, member, head,
                new AdmissionReviewLockedBasis.ExactDocument(school, admissionCase,
                        new AdmissionDocumentReviewPolicy.DocumentVersion(doc, object.version(), "2".repeat(64)),
                        fingerprint));
        denied(atRevision, original, pin, choice, member, head,
                new AdmissionReviewLockedBasis.ExactDocument(school, admissionCase, object, "b".repeat(64)));
        denied(atRevision, original, pin, choice, member,
                new AdmissionReviewLockedBasis.SlotHead(member, 7, doc, "unknown"),
                new AdmissionReviewLockedBasis.ExactDocument(school, admissionCase, object, "unknown"));
    }

    @Test
    void priorAuthorityAndTrustedCaptureRemainIndependent() {
        var known = rows(atRevision, original, pin, choice, member, head, live);
        assertTrue(prepare(action, current, known, null).isEmpty());
        assertTrue(prepare(action, current, known,
                new AdmissionReviewLockedBasis.Capture(form, 0, binding)).isEmpty());
        assertTrue(prepare(action, current, known,
                new AdmissionReviewLockedBasis.Capture(form, 3, binding)).isEmpty());
        var revoked = new AdmissionHumanReviewAction.ReviewAuthority(school, admissionCase, "officer",
                AdmissionHumanReviewAction.Authority.REVOKED);
        var unauthorised = new AdmissionHumanReviewAction.Current(binding, current.policy(), current.materializedScan(),
                current.participants(), revoked, current.scanEvidence());
        assertTrue(prepare(action, unauthorised, known, capture).isEmpty());
        var paused = new AdmissionHumanReviewAction.Current(binding, AdmissionHumanReviewAction.Policy.PAUSED,
                current.materializedScan(), current.participants(), current.reviewAuthority(), current.scanEvidence());
        assertTrue(prepare(action, paused, known, capture).isEmpty());
    }

    private void denied(AdmissionReviewLockedBasis.CaseAtRevision c, AdmissionChecklistCaseBasis.OriginalSubmission s,
            AdmissionReviewLockedBasis.CasePin p, AdmissionReviewLockedBasis.FormChoice f,
            AdmissionReviewLockedBasis.Requirement m, AdmissionReviewLockedBasis.SlotHead h,
            AdmissionReviewLockedBasis.ExactDocument d) {
        // Existing action preparation alone cannot see these independent row mismatches.
        assertTrue(AdmissionHumanReviewAction.prepare(action, current).isPresent());
        assertTrue(prepare(action, current, rows(c, s, p, f, m, h, d), capture).isEmpty());
    }

    private static AdmissionReviewLockedBasis.Observation rows(AdmissionReviewLockedBasis.CaseAtRevision c,
            AdmissionChecklistCaseBasis.OriginalSubmission s, AdmissionReviewLockedBasis.CasePin p,
            AdmissionReviewLockedBasis.FormChoice f, AdmissionReviewLockedBasis.Requirement m,
            AdmissionReviewLockedBasis.SlotHead h, AdmissionReviewLockedBasis.ExactDocument d) {
        return new AdmissionReviewLockedBasis.Observation(c, s, p, f, m, h, d);
    }

    private static UUID id(long value) {
        return new UUID(0, value);
    }
}
