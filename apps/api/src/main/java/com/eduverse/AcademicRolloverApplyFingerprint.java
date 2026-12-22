package com.eduverse;

import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.time.LocalDate;
import java.util.HexFormat;
import java.util.Objects;
import java.util.UUID;

/**
 * Inactive single-learner review fingerprint for a future reviewed apply.
 * Not an authentication token, reservation, authorization or proof that a learner
 * remains eligible. Callers must derive every value from current scoped rows,
 * under the reviewed application's READ COMMITTED transaction guards; the
 * client supplies only the returned fingerprint. No cohort hash is consumed.
 */
final class AcademicRolloverApplyFingerprint {
    private static final String DOMAIN = "eduverse:reviewed-single-learner-rollover:v1";
    private AcademicRolloverApplyFingerprint() {}

    record Review(String actor,AcademicRolloverPath path,UUID student,
                  AcademicRolloverClass source,AcademicRolloverClass target,
                  UUID actualSourceClass,UUID actualTargetClass,
                  boolean targetIsNextYear,boolean hasPriorPromotion,
                  LocalDate schoolDay,String schoolTimezone,long brandRevision) {
        Review {
            Objects.requireNonNull(actor);
            Objects.requireNonNull(path);
            Objects.requireNonNull(student);
            Objects.requireNonNull(source);
            Objects.requireNonNull(target);
            Objects.requireNonNull(schoolDay);
            Objects.requireNonNull(schoolTimezone);
            if(actor.isBlank()||actor.length()>255||schoolTimezone.isBlank()||
                schoolTimezone.length()>64||brandRevision<0)throw new IllegalArgumentException("Invalid review scope");
        }

        boolean ready() {
            return source.yearId().equals(path.source())&&source.classId().equals(path.sourceClass())&&
                target.yearId().equals(path.targetYear())&&target.classId().equals(path.targetClass())&&
                !path.source().equals(path.targetYear())&&
                target.startsOn().isAfter(source.endsOn())&&path.sourceClass().equals(actualSourceClass)&&
                (actualTargetClass==null||path.targetClass().equals(actualTargetClass))&&
                targetIsNextYear&&!hasPriorPromotion;
        }
    }

    static String fingerprint(Review review) {
        if(!review.ready())throw new IllegalArgumentException("Learner is not ready for reviewed apply");
        try {
            var digest=MessageDigest.getInstance("SHA-256");
            part(digest,DOMAIN);part(digest,review.actor());
            var path=review.path();
            part(digest,path.school().toString());part(digest,review.student().toString());
            part(digest,path.source().toString());part(digest,path.sourceClass().toString());
            part(digest,path.targetYear().toString());part(digest,path.targetClass().toString());
            offering(digest,review.source());offering(digest,review.target());
            part(digest,review.actualSourceClass().toString());
            part(digest,review.actualTargetClass()==null?"NEW_TARGET_PLACEMENT":"EXISTING_TARGET_PLACEMENT");
            if(review.actualTargetClass()!=null)part(digest,review.actualTargetClass().toString());
            part(digest,review.schoolDay().toString());part(digest,review.schoolTimezone());
            part(digest,Long.toString(review.brandRevision()));
            return HexFormat.of().formatHex(digest.digest());
        } catch(NoSuchAlgorithmException impossible){throw new IllegalStateException("SHA-256 unavailable",impossible);}
    }

    static boolean matches(Review current,String submitted) {
        if(!current.ready()||submitted==null||!submitted.matches("[0-9a-f]{64}"))return false;
        try {
            return MessageDigest.isEqual(HexFormat.of().parseHex(fingerprint(current)),HexFormat.of().parseHex(submitted));
        } catch(IllegalArgumentException malformedCurrentValue){return false;}
    }

    private static void offering(MessageDigest digest,AcademicRolloverClass offering) {
        part(digest,offering.yearId().toString());part(digest,offering.classId().toString());
        part(digest,offering.startsOn().toString());part(digest,offering.endsOn().toString());
        part(digest,offering.yearLabel());part(digest,offering.classLabel());part(digest,offering.section());
    }

    private static void part(MessageDigest digest,String value) {
        // UTF-8 replacement would collapse malformed UTF-16 and a literal '?'.
        // Valid paired supplementary characters are one non-surrogate code point.
        if(value.codePoints().anyMatch(cp->cp==0||Character.getType(cp)==Character.SURROGATE))
            throw new IllegalArgumentException("Malformed review text");
        byte[] bytes=value.getBytes(StandardCharsets.UTF_8);
        digest.update(ByteBuffer.allocate(Integer.BYTES).putInt(bytes.length).array());
        digest.update(bytes);
    }
}
