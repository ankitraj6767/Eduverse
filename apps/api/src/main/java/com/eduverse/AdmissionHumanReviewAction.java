package com.eduverse;

import java.util.Optional;
import java.util.UUID;
import java.util.regex.Pattern;

/**
 * Prepares one proposed human review action, not the checklist completeness
 * decision. Only a future authorized transaction may construct the current
 * projection; this class proves neither protected byte delivery nor a write.
 */
final class AdmissionHumanReviewAction {
    private static final UUID NIL = new UUID(0, 0);
    private static final Pattern EVENT_ID = Pattern.compile("[A-Za-z0-9._:-]{1,128}");

    private AdmissionHumanReviewAction() {}

    enum Policy { ENABLED, PAUSED, DISABLED }
    enum Authority { CURRENT, REVOKED, UNAVAILABLE }
    enum ScanVerdict { CLEAN, UNSAFE, UNAVAILABLE }
    enum Outcome { VERIFIED, REJECTED }

    // selectionRevision comes from the prospective authoritative selection and
    // changes even if the same exact bytes are selected again. It is not the
    // legacy V20 document row, nor the form's open/close revision.
    record Binding(AdmissionDocumentReviewPolicy.Scope scope, long caseRevision, UUID requirement,
            long selectionRevision, AdmissionDocumentReviewPolicy.DocumentVersion object, String scannerEvent) {}

    record Participants(String opener, String applicant, String uploader) {}

    // CURRENT means the dedicated review authority for this exact school/case
    // was rechecked by the transaction, not that the subject can manage files.
    record ReviewAuthority(UUID school, UUID admissionCase, String subject, Authority state) {}

    // Read from exact attributed immutable scanner evidence; a document label,
    // CLEAN on the materialized row, or download request alone is insufficient.
    record ScanEvidence(UUID school, AdmissionDocumentReviewPolicy.DocumentVersion object, String event,
            String subject, ScanVerdict verdict) {}

    record Current(Binding binding, Policy policy, AdmissionDocumentReviewPolicy.Scan materializedScan,
            Participants participants, ReviewAuthority reviewAuthority, ScanEvidence scanEvidence) {}

    // The actor must come from verified authentication, never from a form field.
    record Action(String authenticatedActor, Binding expected, Outcome outcome) {}

    // Deliberately package-private and not a standing permit for later reuse.
    record Prepared(Binding binding, String officer, String scanner, Outcome outcome) {}

    static Optional<Prepared> prepare(Action action, Current current) {
        if (action == null || current == null || current.policy() != Policy.ENABLED
                || current.materializedScan() != AdmissionDocumentReviewPolicy.Scan.CLEAN
                || action.outcome() == null || !subject(action.authenticatedActor())
                || !exact(current.binding()) || !current.binding().equals(action.expected())) return Optional.empty();

        var binding = current.binding();
        var actor = action.authenticatedActor();
        var grant = current.reviewAuthority();
        if (grant == null || grant.state() != Authority.CURRENT || !actor.equals(grant.subject())
                || !binding.scope().school().equals(grant.school())
                || !binding.scope().admissionCase().equals(grant.admissionCase())) return Optional.empty();

        var scan = current.scanEvidence();
        if (scan == null || scan.verdict() != ScanVerdict.CLEAN || !subject(scan.subject())
                || !binding.scope().school().equals(scan.school())
                || !binding.object().equals(scan.object()) || !binding.scannerEvent().equals(scan.event())
                || actor.equals(scan.subject())) return Optional.empty();

        var participants = current.participants();
        if (participants == null || !subject(participants.opener()) || !subject(participants.applicant())
                || !subject(participants.uploader()) || actor.equals(participants.opener())
                || actor.equals(participants.applicant()) || actor.equals(participants.uploader())) return Optional.empty();

        return Optional.of(new Prepared(binding, actor, scan.subject(), action.outcome()));
    }

    private static boolean exact(Binding binding) {
        return binding != null && binding.scope() != null && binding.caseRevision() >= 0
                && binding.requirement() != null && !NIL.equals(binding.requirement()) && binding.selectionRevision() > 0
                && binding.object() != null && representedInUtf8(binding.object().version())
                && binding.scannerEvent() != null && EVENT_ID.matcher(binding.scannerEvent()).matches();
    }

    private static boolean subject(String subject) {
        return subject != null && !subject.isBlank() && subject.equals(subject.strip()) && representedInUtf8(subject)
                && subject.codePoints().noneMatch(Character::isISOControl);
    }

    private static boolean representedInUtf8(String value) {
        return value.codePoints().noneMatch(cp -> cp == 0 || Character.getType(cp) == Character.SURROGATE);
    }
}
