package com.eduverse;

import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

class WithdrawalReviewFingerprintTest {
    private static final UUID SCHOOL=id(1),STUDENT=id(2),YEAR=id(3),CLASS=id(4),INTENT=id(5);
    private static final String REVIEWER="synthetic-reviewer",AUTHOR="synthetic-author";
    private static final LocalDate DAY=LocalDate.of(2031,3,8),EFFECTIVE=DAY.plusDays(2);
    private static final OffsetDateTime RECORDED=OffsetDateTime.parse("2031-03-08T15:00:00.123456Z"),
        ONSET=OffsetDateTime.parse("2031-03-10T04:00:00Z");
    private static final WithdrawalScope SCOPE=new WithdrawalScope(SCHOOL,STUDENT,WithdrawalScopeKind.PLACEMENT,YEAR,CLASS);
    @Test void exactImmutableProofBindsReviewerScopeAuthorRevisionAndReviewedClock(){
        var base=review(SCOPE,INTENT,3,AUTHOR,DAY,"America/New_York",RECORDED,EFFECTIVE,ONSET);
        String proof=WithdrawalReviewFingerprint.fingerprint(REVIEWER,base);
        assertThat(proof).matches("[0-9a-f]{64}");
        assertThat(WithdrawalReviewFingerprint.matches(REVIEWER,base,proof)).isTrue();
        assertThat(WithdrawalReviewFingerprint.matches(REVIEWER+"-other",base,proof)).isFalse();
        for(var changed:java.util.List.of(
                review(new WithdrawalScope(id(11),STUDENT,WithdrawalScopeKind.PLACEMENT,YEAR,CLASS),INTENT,3,AUTHOR,DAY,"America/New_York",RECORDED,EFFECTIVE,ONSET),
                review(new WithdrawalScope(SCHOOL,id(12),WithdrawalScopeKind.PLACEMENT,YEAR,CLASS),INTENT,3,AUTHOR,DAY,"America/New_York",RECORDED,EFFECTIVE,ONSET),
                review(new WithdrawalScope(SCHOOL,STUDENT,WithdrawalScopeKind.PLACEMENT,YEAR,id(13)),INTENT,3,AUTHOR,DAY,"America/New_York",RECORDED,EFFECTIVE,ONSET),
                review(new WithdrawalScope(SCHOOL,STUDENT,WithdrawalScopeKind.SCHOOL,null,null),INTENT,3,AUTHOR,DAY,"America/New_York",RECORDED,EFFECTIVE,ONSET),
                review(SCOPE,id(14),3,AUTHOR,DAY,"America/New_York",RECORDED,EFFECTIVE,ONSET),
                review(SCOPE,INTENT,4,AUTHOR,DAY,"America/New_York",RECORDED,EFFECTIVE,ONSET),
                review(SCOPE,INTENT,3,AUTHOR+"-other",DAY,"America/New_York",RECORDED,EFFECTIVE,ONSET),
                review(SCOPE,INTENT,3,AUTHOR,DAY.plusDays(1),"America/New_York",RECORDED,EFFECTIVE,ONSET),
                review(SCOPE,INTENT,3,AUTHOR,DAY,"UTC",RECORDED,EFFECTIVE,ONSET),
                review(SCOPE,INTENT,3,AUTHOR,DAY,"America/New_York",RECORDED.plusNanos(1000),EFFECTIVE,ONSET),
                review(SCOPE,INTENT,3,AUTHOR,DAY,"America/New_York",RECORDED,EFFECTIVE.plusDays(1),ONSET),
                review(SCOPE,INTENT,3,AUTHOR,DAY,"America/New_York",RECORDED,EFFECTIVE,ONSET.plusSeconds(1))))
            assertThat(WithdrawalReviewFingerprint.matches(REVIEWER,changed,proof)).isFalse();
        // Instants use canonical UTC identity, not an offset spelling.
        var equivalent=review(SCOPE,INTENT,3,AUTHOR,DAY,"America/New_York",RECORDED.withOffsetSameInstant(java.time.ZoneOffset.ofHours(-5)),
            EFFECTIVE,ONSET.withOffsetSameInstant(java.time.ZoneOffset.ofHours(-4)));
        assertThat(WithdrawalReviewFingerprint.fingerprint(REVIEWER,equivalent)).isEqualTo(proof);
    }
    @Test void malformedUtf16CannotAliasLiteralReplacementAndValidPairedTextRemainsDistinct(){
        var base=review(SCOPE,INTENT,3,AUTHOR,DAY,"America/New_York",RECORDED,EFFECTIVE,ONSET);
        String alias=WithdrawalReviewFingerprint.fingerprint(REVIEWER+"?",base);
        assertThatThrownBy(()->WithdrawalReviewFingerprint.fingerprint(REVIEWER+(char)0xd800,base))
            .isInstanceOf(IllegalArgumentException.class);
        assertThat(WithdrawalReviewFingerprint.matches(REVIEWER+(char)0xd800,base,alias)).isFalse();
        assertThat(WithdrawalReviewFingerprint.fingerprint(REVIEWER+"🙂",base)).isNotEqualTo(alias);
    }
    private static WithdrawalReview review(WithdrawalScope scope,UUID intent,long revision,String author,LocalDate day,
        String zone,OffsetDateTime recorded,LocalDate effective,OffsetDateTime onset){
        return new WithdrawalReview(scope,intent,revision,author,day,zone,recorded,effective,onset);
    }
    private static UUID id(int n){return new UUID(0x7e77000000004000L,0x8000000000000000L+n);}
}
