package com.eduverse;

import java.util.Optional;
import java.util.UUID;
import java.util.regex.Pattern;

/**
 * Inactive comparison seam for a future exact officer transaction. These inputs are
 * independent server-side projections, not request fields or evidence of a lock.
 * The caller must acquire and hold the relevant locks, check purpose/retention,
 * establish the provenance of the pre-delivery capture and completion, and commit
 * the comparison and any write atomically. There are no I/O or authorization APIs.
 */
final class AdmissionReviewLockedBasis {
    private static final long MAX_VERSION = 9_007_199_254_740_991L;
    private static final UUID NIL = new UUID(0, 0);
    private static final Pattern FINGERPRINT = Pattern.compile("[a-f0-9]{64}");

    private AdmissionReviewLockedBasis() {}

    record CaseAtRevision(AdmissionChecklistCaseBasis.CurrentCase identity, long revision) {}
    record CasePin(AdmissionChecklistCaseBasis.CurrentCase identity, UUID originalForm, long choiceRevision) {}
    record FormChoice(AdmissionChecklistCaseBasis.FormDefinition form, long revision, long checklistVersion) {}
    record Requirement(AdmissionDocumentReviewPolicy.Scope scope, UUID id) {}

    // The slot's fingerprint and the current document's fingerprint are independently
    // projected. Compute the latter in PostgreSQL using the exact V123 expression.
    record SlotHead(Requirement requirement, long generation, UUID document, String fingerprint) {}
    record ExactDocument(UUID school, UUID admissionCase, AdmissionDocumentReviewPolicy.DocumentVersion object,
            String databaseFingerprint) {}

    record Observation(CaseAtRevision currentCase, AdmissionChecklistCaseBasis.OriginalSubmission original,
            CasePin pin, FormChoice choice, Requirement publishedRequirement, SlotHead head, ExactDocument document) {}

    // Capture revision and generation before delivery. A future trusted issuer must
    // bind these same facts to independent completion, never recapture them afterward.
    record Capture(UUID originalForm, long choiceRevision, AdmissionHumanReviewAction.Binding binding) {}

    static Optional<AdmissionHumanReviewAction.Prepared> prepare(
            AdmissionHumanReviewAction.Action action, AdmissionHumanReviewAction.Current current,
            Observation rows, Capture capture) {
        if (action == null || current == null || rows == null || capture == null
                || capture.binding() == null || !capture.binding().equals(action.expected())
                || !capture.binding().equals(current.binding())) return Optional.empty();
        var binding = capture.binding();
        var scope = binding.scope();
        if (scope == null || !version(scope.checklistVersion()) || !id(capture.originalForm())
                || !version(capture.choiceRevision()) || !id(binding.requirement())
                || binding.caseRevision() < 0 || binding.caseRevision() > MAX_VERSION
                || !version(binding.selectionRevision()) || binding.object() == null) return Optional.empty();

        var identity = new AdmissionChecklistCaseBasis.CurrentCase(scope.school(), scope.admissionCase(),
                scope.pipeline());
        var original = new AdmissionChecklistCaseBasis.OriginalSubmission(scope.school(), scope.admissionCase(),
                capture.originalForm());
        var form = new AdmissionChecklistCaseBasis.FormDefinition(scope.school(), capture.originalForm(),
                scope.pipeline());
        var requirement = new Requirement(scope, binding.requirement());
        if (!new CaseAtRevision(identity, binding.caseRevision()).equals(rows.currentCase())
                || !original.equals(rows.original())
                || !new CasePin(identity, capture.originalForm(), capture.choiceRevision()).equals(rows.pin())
                || !new FormChoice(form, capture.choiceRevision(), scope.checklistVersion()).equals(rows.choice())
                || !requirement.equals(rows.publishedRequirement())) return Optional.empty();

        var document = rows.document();
        if (document == null || !scope.school().equals(document.school())
                || !scope.admissionCase().equals(document.admissionCase()) || !binding.object().equals(document.object())
                || document.databaseFingerprint() == null
                || !FINGERPRINT.matcher(document.databaseFingerprint()).matches()
                || !new SlotHead(requirement, binding.selectionRevision(), binding.object().document(),
                        document.databaseFingerprint()).equals(rows.head())) return Optional.empty();

        return AdmissionHumanReviewAction.prepare(action, current);
    }

    private static boolean version(long value) {
        return value > 0 && value <= MAX_VERSION;
    }

    private static boolean id(UUID value) {
        return value != null && !NIL.equals(value);
    }
}
