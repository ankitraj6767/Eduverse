package com.eduverse;

import java.util.HashSet;
import java.util.List;
import java.util.Objects;
import java.util.Set;
import java.util.UUID;
import java.util.regex.Pattern;

/**
 * Internal, unconnected decision policy for a versioned, opted-in checklist.
 * The input must be reconstructed by a future authorized transactional caller
 * from the current case, selected document versions, and their durable staff
 * reviews. It is never a request payload or permission grant.
 */
final class AdmissionDocumentReviewPolicy {
    private static final UUID NIL = new UUID(0, 0);
    private static final Pattern DIGEST = Pattern.compile("[a-f0-9]{64}");
    private static final int MAX_ITEMS = 50;

    private AdmissionDocumentReviewPolicy() {}

    enum Scan { PENDING, CLEAN, QUARANTINED }
    enum Decision { VERIFIED, REJECTED, REVOKED }
    enum Status { COMPLETE, INCOMPLETE, INCONSISTENT }

    record Scope(UUID school, UUID admissionCase, UUID pipeline, long checklistVersion) {
        Scope {
            requireId(school);
            requireId(admissionCase);
            requireId(pipeline);
            if (checklistVersion < 1) throw new IllegalArgumentException("Exact checklist version required");
        }
    }

    record Checklist(Scope scope, Set<UUID> requirements) {
        Checklist {
            Objects.requireNonNull(scope);
            requirements = Set.copyOf(requirements);
            if (requirements.isEmpty() || requirements.size() > MAX_ITEMS) {
                throw new IllegalArgumentException("An enabled checklist needs 1 to 50 requirements");
            }
            requirements.forEach(AdmissionDocumentReviewPolicy::requireId);
        }
    }

    record DocumentVersion(UUID document, String version, String digest) {
        DocumentVersion {
            requireId(document);
            // An opaque version may contain spaces. Preserve exactly what custody recorded.
            if (version == null || version.isBlank() || version.length() > 256
                    || version.codePoints().anyMatch(Character::isISOControl)
                    || digest == null || !DIGEST.matcher(digest).matches()) {
                throw new IllegalArgumentException("Exact immutable document version required");
            }
        }
    }

    record Review(Scope scope, UUID requirement, DocumentVersion version, Decision decision) {
        Review {
            Objects.requireNonNull(scope);
            requireId(requirement);
            Objects.requireNonNull(version);
            Objects.requireNonNull(decision);
        }
    }

    /** A slot is the current authoritative selection, not historical versions or free-text labels. */
    record Selected(Scope scope, UUID requirement, DocumentVersion version, Scan scan, Review review) {
        Selected {
            Objects.requireNonNull(scope);
            requireId(requirement);
            Objects.requireNonNull(version);
            Objects.requireNonNull(scan);
        }
    }

    static Status assess(Checklist checklist, List<Selected> currentSlots) {
        Objects.requireNonNull(checklist);
        var slots = List.copyOf(currentSlots);
        if (slots.size() > checklist.requirements().size()) return Status.INCONSISTENT;
        var covered = new HashSet<UUID>();
        var documents = new HashSet<UUID>();
        boolean reviewed = true;
        for (var slot : slots) {
            if (!checklist.scope().equals(slot.scope()) || !checklist.requirements().contains(slot.requirement())
                    || !covered.add(slot.requirement()) || !documents.add(slot.version().document())) {
                return Status.INCONSISTENT;
            }
            var review = slot.review();
            if (review != null && (!slot.scope().equals(review.scope()) || !slot.requirement().equals(review.requirement()))) {
                return Status.INCONSISTENT;
            }
            if (slot.scan() != Scan.CLEAN || review == null || review.decision() != Decision.VERIFIED
                    || !slot.version().equals(review.version())) reviewed = false;
        }
        return reviewed && covered.equals(checklist.requirements()) ? Status.COMPLETE : Status.INCOMPLETE;
    }

    private static void requireId(UUID id) {
        if (id == null || NIL.equals(id)) throw new IllegalArgumentException("Exact identifier required");
    }
}
