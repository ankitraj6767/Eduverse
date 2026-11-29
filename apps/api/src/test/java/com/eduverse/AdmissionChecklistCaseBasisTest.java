package com.eduverse;

import static com.eduverse.AdmissionChecklistCaseBasis.*;
import static com.eduverse.AdmissionDocumentReviewPolicy.Status.*;
import static org.junit.jupiter.api.Assertions.*;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.Set;
import java.util.UUID;
import java.util.stream.IntStream;
import org.junit.jupiter.api.Test;

final class AdmissionChecklistCaseBasisTest {
    private static UUID id(int n) { return new UUID(0, n); }

    private static final UUID SCHOOL = id(1), CASE = id(2), PIPELINE = id(3), FORM = id(4), REQUIREMENT = id(5);
    private static final UUID OTHER = id(10);
    private static final AdmissionDocumentReviewPolicy.Scope SCOPE =
        new AdmissionDocumentReviewPolicy.Scope(SCHOOL, CASE, PIPELINE, 2);
    private static final Pin PIN = new Pin(SCOPE, FORM);
    private static final CurrentCase CURRENT = new CurrentCase(SCHOOL, CASE, PIPELINE);
    private static final OriginalSubmission ORIGINAL = new OriginalSubmission(SCHOOL, CASE, FORM);
    private static final FormDefinition DEFINITION = new FormDefinition(SCHOOL, FORM, PIPELINE);
    private static final PublishedRequirements PUBLISHED = new PublishedRequirements(SCHOOL, PIPELINE, 2, List.of(REQUIREMENT));

    private static AdmissionDocumentReviewPolicy.Selected selection(AdmissionDocumentReviewPolicy.Scope scope,
            AdmissionDocumentReviewPolicy.Scan scan, AdmissionDocumentReviewPolicy.Decision verdict) {
        var version = new AdmissionDocumentReviewPolicy.DocumentVersion(id(6), "opaque-v1", "a".repeat(64));
        var review = verdict == null ? null : new AdmissionDocumentReviewPolicy.Review(scope, REQUIREMENT, version, verdict);
        return new AdmissionDocumentReviewPolicy.Selected(scope, REQUIREMENT, version, scan, review);
    }
    private static final AdmissionDocumentReviewPolicy.Selected VERIFIED = selection(SCOPE,
        AdmissionDocumentReviewPolicy.Scan.CLEAN, AdmissionDocumentReviewPolicy.Decision.VERIFIED);

    @Test void onlyTheExactPinnedBasisFeedsAllIndependentDocumentReviewRules() {
        assertEquals(COMPLETE, assess(PIN, CURRENT, ORIGINAL, DEFINITION, PUBLISHED, List.of(VERIFIED)));
        assertEquals(INCOMPLETE, assess(PIN, CURRENT, ORIGINAL, DEFINITION, PUBLISHED, List.of()));
        for (var slot : List.of(
                selection(SCOPE, AdmissionDocumentReviewPolicy.Scan.CLEAN, null),
                selection(SCOPE, AdmissionDocumentReviewPolicy.Scan.QUARANTINED, AdmissionDocumentReviewPolicy.Decision.VERIFIED),
                selection(SCOPE, AdmissionDocumentReviewPolicy.Scan.CLEAN, AdmissionDocumentReviewPolicy.Decision.REVOKED))) {
            assertEquals(INCOMPLETE, assess(PIN, CURRENT, ORIGINAL, DEFINITION, PUBLISHED, List.of(slot)));
        }
        var anotherChecklist = new AdmissionDocumentReviewPolicy.Scope(SCHOOL, CASE, PIPELINE, 3);
        assertEquals(INCONSISTENT, assess(PIN, CURRENT, ORIGINAL, DEFINITION, PUBLISHED, List.of(
            selection(anotherChecklist, AdmissionDocumentReviewPolicy.Scan.CLEAN, AdmissionDocumentReviewPolicy.Decision.VERIFIED))));
    }

    @Test void missingEvidenceNeverCompletesAFullyReviewedLookingCase() {
        // The original slot-only predicate has no original-form/publication inputs.
        assertEquals(COMPLETE, AdmissionDocumentReviewPolicy.assess(
            new AdmissionDocumentReviewPolicy.Checklist(SCOPE, Set.of(REQUIREMENT)), List.of(VERIFIED)));
        assertEquals(INCONSISTENT, assess(null, CURRENT, ORIGINAL, DEFINITION, PUBLISHED, List.of(VERIFIED)));
        assertEquals(INCONSISTENT, assess(new Pin(SCOPE, id(0)), CURRENT, ORIGINAL, DEFINITION, PUBLISHED, List.of(VERIFIED)));
        assertEquals(INCONSISTENT, assess(PIN, null, ORIGINAL, DEFINITION, PUBLISHED, List.of(VERIFIED)));
        assertEquals(INCONSISTENT, assess(PIN, CURRENT, null, DEFINITION, PUBLISHED, List.of(VERIFIED)));
        assertEquals(INCONSISTENT, assess(PIN, CURRENT, ORIGINAL, null, PUBLISHED, List.of(VERIFIED)));
        assertEquals(INCONSISTENT, assess(PIN, CURRENT, ORIGINAL, DEFINITION, null, List.of(VERIFIED)));
        assertEquals(INCONSISTENT, assess(PIN, CURRENT, ORIGINAL, DEFINITION, PUBLISHED, null));
        assertEquals(INCONSISTENT, assess(PIN, CURRENT, ORIGINAL, DEFINITION, PUBLISHED, Arrays.asList((AdmissionDocumentReviewPolicy.Selected) null)));
    }

    @Test void currentCaseSubmissionAndFormMustMatchEveryFieldEvenIfReviewsAreComplete() {
        var reviewed = List.of(VERIFIED);
        for (var row : List.of(new CurrentCase(OTHER, CASE, PIPELINE), new CurrentCase(SCHOOL, OTHER, PIPELINE),
                new CurrentCase(SCHOOL, CASE, OTHER))) {
            assertEquals(INCONSISTENT, assess(PIN, row, ORIGINAL, DEFINITION, PUBLISHED, reviewed));
        }
        for (var row : List.of(new OriginalSubmission(OTHER, CASE, FORM), new OriginalSubmission(SCHOOL, OTHER, FORM),
                new OriginalSubmission(SCHOOL, CASE, OTHER))) {
            assertEquals(INCONSISTENT, assess(PIN, CURRENT, row, DEFINITION, PUBLISHED, reviewed));
        }
        for (var row : List.of(new FormDefinition(OTHER, FORM, PIPELINE), new FormDefinition(SCHOOL, OTHER, PIPELINE),
                new FormDefinition(SCHOOL, FORM, OTHER))) {
            assertEquals(INCONSISTENT, assess(PIN, CURRENT, ORIGINAL, row, PUBLISHED, reviewed));
        }
    }

    @Test void publishedChecklistIdentityAndRequirementCardinalityAreExact() {
        var covered = List.of(REQUIREMENT);
        for (var row : List.of(new PublishedRequirements(OTHER, PIPELINE, 2, covered),
                new PublishedRequirements(SCHOOL, OTHER, 2, covered), new PublishedRequirements(SCHOOL, PIPELINE, 1, covered),
                new PublishedRequirements(SCHOOL, PIPELINE, 3, covered),
                new PublishedRequirements(SCHOOL, PIPELINE, 2, List.of()),
                new PublishedRequirements(SCHOOL, PIPELINE, 2, List.of(REQUIREMENT, REQUIREMENT)),
                new PublishedRequirements(SCHOOL, PIPELINE, 2, List.of(id(0))),
                new PublishedRequirements(SCHOOL, PIPELINE, 2, IntStream.range(100, 151).mapToObj(AdmissionChecklistCaseBasisTest::id).toList()))) {
            assertEquals(INCONSISTENT, assess(PIN, CURRENT, ORIGINAL, DEFINITION, row, List.of(VERIFIED)));
        }
        long beyondSafe = 9_007_199_254_740_992L;
        var upper = new AdmissionDocumentReviewPolicy.Scope(SCHOOL, CASE, PIPELINE, beyondSafe - 1);
        assertEquals(INCOMPLETE, assess(new Pin(upper, FORM), CURRENT, ORIGINAL, DEFINITION,
            new PublishedRequirements(SCHOOL, PIPELINE, beyondSafe - 1, covered), List.of()));
        var invalid = new Pin(new AdmissionDocumentReviewPolicy.Scope(SCHOOL, CASE, PIPELINE, beyondSafe), FORM);
        assertEquals(INCONSISTENT, assess(invalid, CURRENT, ORIGINAL, DEFINITION,
            new PublishedRequirements(SCHOOL, PIPELINE, beyondSafe, covered), List.of()));
    }

    @Test void capturedPublishedRequirementsCannotBeEditedThroughTheProjection() {
        var input = new ArrayList<>(List.of(REQUIREMENT));
        var published = new PublishedRequirements(SCHOOL, PIPELINE, 2, input);
        input.set(0, OTHER);
        assertThrows(UnsupportedOperationException.class, () -> published.requirementIds().set(0, OTHER));
        assertEquals(COMPLETE, assess(PIN, CURRENT, ORIGINAL, DEFINITION, published, List.of(VERIFIED)));
        assertEquals(INCOMPLETE, assess(PIN, CURRENT, ORIGINAL, DEFINITION,
            new PublishedRequirements(SCHOOL, PIPELINE, 2, List.of(REQUIREMENT, OTHER)), List.of(VERIFIED)));
    }
}
