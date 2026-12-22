package com.eduverse;

import java.time.LocalDate;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

class AcademicRolloverApplyFingerprintTest {
    private static final UUID SCHOOL=id(1),SOURCE=id(2),SOURCE_CLASS=id(3),TARGET=id(4),TARGET_CLASS=id(5),STUDENT=id(6);
    private static final LocalDate DAY=LocalDate.of(2030,12,30);
    private static final AcademicRolloverPath PATH=new AcademicRolloverPath(SCHOOL,SOURCE,SOURCE_CLASS,TARGET,TARGET_CLASS);
    private static final AcademicRolloverClass FROM=new AcademicRolloverClass(SOURCE,"2030",DAY.minusMonths(11),DAY,
        SOURCE_CLASS,"Class","A");
    private static final AcademicRolloverClass TO=new AcademicRolloverClass(TARGET,"2031",DAY.plusDays(2),DAY.plusYears(1),
        TARGET_CLASS,"Next","B");

    @Test void bindsExactActorLearnerSchoolDayTimezoneAndBrandRevision() {
        var original=review("actor",PATH,STUDENT,FROM,TO,SOURCE_CLASS,null,true,false,DAY,"Asia/Kolkata",8);
        var digest=AcademicRolloverApplyFingerprint.fingerprint(original);
        assertThat(digest).matches("[0-9a-f]{64}");
        assertThat(AcademicRolloverApplyFingerprint.matches(original,digest)).isTrue();
        for(var replacement:new AcademicRolloverApplyFingerprint.Review[]{
            review("other",PATH,STUDENT,FROM,TO,SOURCE_CLASS,null,true,false,DAY,"Asia/Kolkata",8),
            review("actor",PATH,id(9),FROM,TO,SOURCE_CLASS,null,true,false,DAY,"Asia/Kolkata",8),
            review("actor",new AcademicRolloverPath(id(9),SOURCE,SOURCE_CLASS,TARGET,TARGET_CLASS),STUDENT,FROM,TO,SOURCE_CLASS,null,true,false,DAY,"Asia/Kolkata",8),
            review("actor",PATH,STUDENT,FROM,TO,SOURCE_CLASS,null,true,false,DAY.plusDays(1),"Asia/Kolkata",8),
            review("actor",PATH,STUDENT,FROM,TO,SOURCE_CLASS,null,true,false,DAY,"UTC",8),
            review("actor",PATH,STUDENT,FROM,TO,SOURCE_CLASS,null,true,false,DAY,"Asia/Kolkata",9),
            review("actor",PATH,STUDENT,FROM,TO,SOURCE_CLASS,TARGET_CLASS,true,false,DAY,"Asia/Kolkata",8),
            review("actor",PATH,STUDENT,FROM,new AcademicRolloverClass(TARGET,"2031",DAY.plusDays(3),DAY.plusYears(1),TARGET_CLASS,"Next","B"),
                SOURCE_CLASS,null,true,false,DAY,"Asia/Kolkata",8)
        }) {
            assertThat(replacement.ready()).isTrue();
            assertThat(AcademicRolloverApplyFingerprint.matches(replacement,digest)).isFalse();
        }
        for(String malformed:new String[]{null,"",digest.toUpperCase(),digest.substring(1),"x".repeat(64)})
            assertThat(AcademicRolloverApplyFingerprint.matches(original,malformed)).isFalse();
    }

    @Test void refusesIneligibleLearnerEvenWithValidFingerprint() {
        var digest=AcademicRolloverApplyFingerprint.fingerprint(review("actor",PATH,STUDENT,FROM,TO,SOURCE_CLASS,null,true,false,DAY,"UTC",0));
        for(var wrong:new AcademicRolloverApplyFingerprint.Review[]{
            review("actor",PATH,STUDENT,FROM,TO,null,null,true,false,DAY,"UTC",0),
            review("actor",PATH,STUDENT,FROM,TO,id(7),null,true,false,DAY,"UTC",0),
            review("actor",PATH,STUDENT,FROM,TO,SOURCE_CLASS,id(7),true,false,DAY,"UTC",0),
            review("actor",PATH,STUDENT,FROM,TO,SOURCE_CLASS,null,false,false,DAY,"UTC",0),
            review("actor",PATH,STUDENT,FROM,TO,SOURCE_CLASS,null,true,true,DAY,"UTC",0),
            review("actor",PATH,STUDENT,FROM,new AcademicRolloverClass(TARGET,"2031",DAY,DAY.plusYears(1),TARGET_CLASS,"Next","B"),
                SOURCE_CLASS,null,true,false,DAY,"UTC",0),
            review("actor",PATH,STUDENT,FROM,new AcademicRolloverClass(TARGET,"2031",DAY.plusDays(2),DAY.plusYears(1),id(7),"Next","B"),
                SOURCE_CLASS,null,true,false,DAY,"UTC",0)
        }) {
            assertThat(wrong.ready()).isFalse();
            assertThat(AcademicRolloverApplyFingerprint.matches(wrong,digest)).isFalse();
            assertThatThrownBy(()->AcademicRolloverApplyFingerprint.fingerprint(wrong)).isInstanceOf(IllegalArgumentException.class);
        }
    }

    @Test void lengthPrefixesSeparateAdjacentUnicodeLabels() {
        var a=new AcademicRolloverClass(TARGET,"2031",DAY.plusDays(2),DAY.plusYears(1),TARGET_CLASS,"α","βγ");
        var b=new AcademicRolloverClass(TARGET,"2031",DAY.plusDays(2),DAY.plusYears(1),TARGET_CLASS,"αβ","γ");
        var first=review("actor",PATH,STUDENT,FROM,a,SOURCE_CLASS,null,true,false,DAY,"UTC",0);
        var second=review("actor",PATH,STUDENT,FROM,b,SOURCE_CLASS,null,true,false,DAY,"UTC",0);
        assertThat(AcademicRolloverApplyFingerprint.matches(second,AcademicRolloverApplyFingerprint.fingerprint(first))).isFalse();
    }

    @Test void rejectsMalformedUtf16RatherThanHashingAReplacementCharacter() {
        var question=review("x?",PATH,STUDENT,FROM,TO,SOURCE_CLASS,null,true,false,DAY,"UTC",0);
        var digest=AcademicRolloverApplyFingerprint.fingerprint(question);
        for(String malformed:new String[]{new String(new char[]{'x',(char)0xd800}),
            new String(new char[]{'x',(char)0xdc00}),new String(new char[]{'x',(char)0})}) {
            var badActor=review(malformed,PATH,STUDENT,FROM,TO,SOURCE_CLASS,null,true,false,DAY,"UTC",0);
            assertThatThrownBy(()->AcademicRolloverApplyFingerprint.fingerprint(badActor)).isInstanceOf(IllegalArgumentException.class);
            assertThat(AcademicRolloverApplyFingerprint.matches(badActor,digest)).isFalse();
        }
        var paired=review("x"+new String(Character.toChars(0x20000)),PATH,STUDENT,FROM,TO,SOURCE_CLASS,null,true,false,DAY,"UTC",0);
        var pairedDigest=AcademicRolloverApplyFingerprint.fingerprint(paired);
        assertThat(pairedDigest).isNotEqualTo(digest);
        assertThat(AcademicRolloverApplyFingerprint.matches(paired,pairedDigest)).isTrue();
    }

    private static AcademicRolloverApplyFingerprint.Review review(String actor,AcademicRolloverPath path,UUID student,
        AcademicRolloverClass source,AcademicRolloverClass target,UUID actualSource,UUID actualTarget,
        boolean next,boolean prior,LocalDate day,String zone,long brandRevision) {
        return new AcademicRolloverApplyFingerprint.Review(actor,path,student,source,target,actualSource,actualTarget,next,prior,day,zone,brandRevision);
    }

    private static UUID id(int value){return new UUID(0,value);}
}
