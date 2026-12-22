package com.eduverse;

import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.HexFormat;

/**
 * Exact current reviewer proof, not an authorization token. All immutable
 * evidence fields are bound including the hidden original author/recorded
 * instant. UUIDs and instants are canonical, nullable scope fields are
 * distinct from empty strings, and malformed text is never UTF-8-substituted.
 */
final class WithdrawalReviewFingerprint {
    private WithdrawalReviewFingerprint(){}
    static String fingerprint(String reviewer,WithdrawalReview review){
        var digest=sha256();
        part(digest,"eduverse-withdrawal-review-v1");
        part(digest,reviewer);
        var scope=review.scope();
        part(digest,scope.school().toString());
        part(digest,scope.student().toString());
        part(digest,scope.kind().name());
        part(digest,scope.year()==null?null:scope.year().toString());
        part(digest,scope.clazz()==null?null:scope.clazz().toString());
        part(digest,review.intentId().toString());
        part(digest,Long.toString(review.revision()));
        part(digest,review.authorSubject());
        part(digest,review.reviewedOn().toString());
        part(digest,review.reviewedTimezone());
        part(digest,review.recordedAt().toInstant().toString());
        part(digest,review.effectiveOn().toString());
        part(digest,review.effectiveOnset().toInstant().toString());
        return HexFormat.of().formatHex(digest.digest());
    }
    static boolean matches(String reviewer,WithdrawalReview review,String expected){
        if(expected==null||!expected.matches("[0-9a-f]{64}"))return false;
        try{
            return MessageDigest.isEqual(HexFormat.of().parseHex(fingerprint(reviewer,review)),HexFormat.of().parseHex(expected));
        }catch(IllegalArgumentException invalid){return false;}
    }
    private static void part(MessageDigest digest,String value){
        if(value==null){
            digest.update(ByteBuffer.allocate(4).putInt(-1).array());return;
        }
        if(value.codePoints().anyMatch(cp->cp==0||Character.getType(cp)==Character.SURROGATE))
            throw new IllegalArgumentException("Malformed exact review text");
        byte[] bytes=value.getBytes(StandardCharsets.UTF_8);
        digest.update(ByteBuffer.allocate(4).putInt(bytes.length).array());
        digest.update(bytes);
    }
    private static MessageDigest sha256(){
        try{return MessageDigest.getInstance("SHA-256");}
        catch(NoSuchAlgorithmException impossible){throw new IllegalStateException(impossible);}
    }
}
