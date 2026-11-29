package com.eduverse;

import static com.eduverse.AdmissionDocumentReviewPolicy.Status.INCONSISTENT;

import java.util.HashSet;
import java.util.List;
import java.util.Objects;
import java.util.UUID;

/**
 * Pure prerequisite for an independently opted-in admissions gate. A future
 * transactional caller must read these rows under the exact authorized case
 * scope. They are not request fields, authority, or proof of database immutability.
 */
final class AdmissionChecklistCaseBasis {
    private static final UUID NIL = new UUID(0, 0);
    private static final long MAX_VERSION = 9_007_199_254_740_991L;
    private static final int MAX_REQUIREMENTS = 50;

    private AdmissionChecklistCaseBasis() {}

    record Pin(AdmissionDocumentReviewPolicy.Scope scope, UUID originalForm) {}
    record CurrentCase(UUID school, UUID admissionCase, UUID pipeline) {}
    record OriginalSubmission(UUID school, UUID admissionCase, UUID form) {}
    record FormDefinition(UUID school, UUID form, UUID pipeline) {}

    /** A committed checklist definition projected from storage, not a form's open/close revision. */
    record PublishedRequirements(UUID school, UUID pipeline, long version, List<UUID> requirementIds) {
        PublishedRequirements {
            requirementIds = List.copyOf(requirementIds);
        }
    }

    static AdmissionDocumentReviewPolicy.Status assess(Pin pin, CurrentCase current, OriginalSubmission submission,
            FormDefinition form, PublishedRequirements published, List<AdmissionDocumentReviewPolicy.Selected> slots) {
        // Absence or mismatch is inconsistent for this opted-in contract; it
        // cannot disable enforcement or infer a basis for a legacy case.
        if (pin == null || current == null || submission == null || form == null || published == null || slots == null
                || pin.scope() == null || pin.originalForm() == null || NIL.equals(pin.originalForm())) return INCONSISTENT;

        var scope = pin.scope();
        if (!current.equals(new CurrentCase(scope.school(), scope.admissionCase(), scope.pipeline()))
                || !submission.equals(new OriginalSubmission(scope.school(), scope.admissionCase(), pin.originalForm()))
                || !form.equals(new FormDefinition(scope.school(), pin.originalForm(), scope.pipeline()))
                || !scope.school().equals(published.school()) || !scope.pipeline().equals(published.pipeline())
                || scope.checklistVersion() != published.version() || published.version() > MAX_VERSION) return INCONSISTENT;

        var requirements = published.requirementIds();
        if (requirements.isEmpty() || requirements.size() > MAX_REQUIREMENTS || requirements.contains(NIL)
                || slots.size() > requirements.size() || slots.stream().anyMatch(Objects::isNull)) return INCONSISTENT;
        var unique = new HashSet<>(requirements);
        if (unique.size() != requirements.size()) return INCONSISTENT;

        return AdmissionDocumentReviewPolicy.assess(new AdmissionDocumentReviewPolicy.Checklist(scope, unique), slots);
    }
}
