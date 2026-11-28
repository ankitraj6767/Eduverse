package com.eduverse;

import static com.eduverse.AdmissionDocumentReviewPolicy.*;
import static org.junit.jupiter.api.Assertions.*;

import java.util.List;
import java.util.Set;
import java.util.UUID;
import org.junit.jupiter.api.Test;

final class AdmissionDocumentReviewPolicyTest {
    private static UUID id(int n) { return new UUID(0, n); }
    private static final Scope CASE = new Scope(id(1), id(2), id(3), 1);
    private static final UUID IDENTITY = id(4);
    private static final UUID TRANSCRIPT = id(5);
    private static final DocumentVersion FIRST = new DocumentVersion(id(6), "v1", "a".repeat(64));
    private static final DocumentVersion SECOND = new DocumentVersion(id(7), "v1", "b".repeat(64));
    private static final Checklist CHECKLIST = new Checklist(CASE, Set.of(IDENTITY, TRANSCRIPT));

    private static Selected approved(UUID requirement, DocumentVersion version) {
        return new Selected(CASE, requirement, version, Scan.CLEAN, new Review(CASE, requirement, version, Decision.VERIFIED));
    }

    @Test void bothConfiguredExactReviewsAreRequiredAndOrderDoesNotMatter() {
        var first = approved(IDENTITY, FIRST);
        var second = approved(TRANSCRIPT, SECOND);
        assertEquals(Status.INCOMPLETE, assess(CHECKLIST, List.of()));
        assertEquals(Status.INCOMPLETE, assess(CHECKLIST, List.of(first)));
        assertEquals(Status.COMPLETE, assess(CHECKLIST, List.of(first, second)));
        assertEquals(Status.COMPLETE, assess(CHECKLIST, List.of(second, first)));
    }

    @Test void cleanIsNotReviewAndBlockedScansNeverSatisfyAnOldApproval() {
        var good = approved(TRANSCRIPT, SECOND);
        assertEquals(Status.INCOMPLETE, assess(CHECKLIST, List.of(new Selected(CASE, IDENTITY, FIRST, Scan.CLEAN, null), good)));
        for (Scan scan : List.of(Scan.PENDING, Scan.QUARANTINED)) {
            var verified = new Review(CASE, IDENTITY, FIRST, Decision.VERIFIED);
            assertEquals(Status.INCOMPLETE, assess(CHECKLIST, List.of(new Selected(CASE, IDENTITY, FIRST, scan, verified), good)));
        }
        for (Decision decision : List.of(Decision.REJECTED, Decision.REVOKED)) {
            var notApproved = new Review(CASE, IDENTITY, FIRST, decision);
            assertEquals(Status.INCOMPLETE, assess(CHECKLIST, List.of(new Selected(CASE, IDENTITY, FIRST, Scan.CLEAN, notApproved), good)));
        }
    }

    @Test void replacementBytesOrVersionsRequireFreshReview() {
        var review = new Review(CASE, IDENTITY, FIRST, Decision.VERIFIED);
        var good = approved(TRANSCRIPT, SECOND);
        for (DocumentVersion replacement : List.of(new DocumentVersion(FIRST.document(), "v2", FIRST.digest()),
                new DocumentVersion(FIRST.document(), FIRST.version(), "c".repeat(64)),
                new DocumentVersion(id(8), FIRST.version(), FIRST.digest()))) {
            assertEquals(Status.INCOMPLETE, assess(CHECKLIST, List.of(new Selected(CASE, IDENTITY, replacement, Scan.CLEAN, review), good)));
            assertEquals(Status.COMPLETE, assess(CHECKLIST, List.of(approved(IDENTITY, replacement), good)));
        }
    }

    @Test void staleOrDifferentCasePolicyReviewIsNotEligibleEvidence() {
        for (Scope other : List.of(new Scope(id(9), CASE.admissionCase(), CASE.pipeline(), 1),
                new Scope(CASE.school(), id(9), CASE.pipeline(), 1),
                new Scope(CASE.school(), CASE.admissionCase(), id(9), 1),
                new Scope(CASE.school(), CASE.admissionCase(), CASE.pipeline(), 2))) {
            var review = new Review(other, IDENTITY, FIRST, Decision.VERIFIED);
            assertEquals(Status.INCONSISTENT, assess(CHECKLIST, List.of(new Selected(CASE, IDENTITY, FIRST, Scan.CLEAN, review))));
            assertEquals(Status.INCONSISTENT, assess(CHECKLIST, List.of(new Selected(other, IDENTITY, FIRST, Scan.CLEAN, review))));
        }
    }

    @Test void duplicateDocumentOrRequirementAndUnknownRequirementsFailClosed() {
        assertEquals(Status.INCONSISTENT, assess(CHECKLIST, List.of(approved(IDENTITY, FIRST), approved(TRANSCRIPT, FIRST))));
        assertEquals(Status.INCONSISTENT, assess(CHECKLIST, List.of(approved(IDENTITY, FIRST), approved(IDENTITY, SECOND))));
        assertEquals(Status.INCONSISTENT, assess(CHECKLIST, List.of(approved(id(10), FIRST))));
        assertEquals(Status.INCONSISTENT, assess(CHECKLIST, List.of(new Selected(CASE, IDENTITY, FIRST, Scan.CLEAN,
                new Review(CASE, TRANSCRIPT, FIRST, Decision.VERIFIED)))));
    }

    @Test void invalidSnapshotsDoNotGetDefaultPermissiveValues() {
        assertThrows(IllegalArgumentException.class, () -> new Checklist(CASE, Set.of()));
        assertThrows(IllegalArgumentException.class, () -> new Scope(CASE.school(), CASE.admissionCase(), CASE.pipeline(), 0));
        assertThrows(IllegalArgumentException.class, () -> new DocumentVersion(id(6), "v1", "A".repeat(64)));
        assertThrows(IllegalArgumentException.class, () -> new DocumentVersion(id(6), "v\n1", FIRST.digest()));
    }
}
