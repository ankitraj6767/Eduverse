package com.eduverse;

import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import jakarta.servlet.http.HttpServletRequest;
import java.io.IOException;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.util.HashMap;
import java.util.Set;
import java.util.UUID;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Isolation;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

/**
 * One explicitly confirmed exact caller action, not independent reviewer
 * approval, a bulk rollover, configurable promotion policy or replay endpoint.
 */
@RestController
@RequestMapping("/api/v1/schools/{school}/academic-years/{source}/classes/{sourceClass}/rollover-review/students/{student}/apply")
class SchoolAcademicRolloverApply {
    private final SchoolAcademicRolloverApplyService service;
    SchoolAcademicRolloverApply(SchoolAcademicRolloverApplyService service){this.service=service;}

    @PostMapping
    ResponseEntity<ReviewedRolloverReceipt> apply(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,
        @PathVariable String source,@PathVariable String sourceClass,@PathVariable String student,
        @RequestBody ReviewedRolloverInput input,HttpServletRequest request){
        if(!request.getParameterMap().isEmpty())throw invalid();
        var path=new AcademicRolloverPath(id(school),id(source),id(sourceClass),input.targetYearId(),input.targetClassId());
        return ResponseEntity.status(HttpStatus.CREATED).cacheControl(CacheControl.noStore()).body(
            service.apply(SchoolDirectory.subject(jwt),path,id(student),input.fingerprint()));
    }

    static UUID id(String raw){
        if(raw==null||raw.length()!=36)throw invalid();
        try {
            UUID value=UUID.fromString(raw);
            if(!value.toString().equals(raw)||(value.getMostSignificantBits()==0&&value.getLeastSignificantBits()==0))
                throw invalid();
            return value;
        }catch(IllegalArgumentException bad){throw invalid();}
    }
    private static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST);}
}

@JsonDeserialize(using=ReviewedRolloverInput.Input.class)
record ReviewedRolloverInput(UUID targetYearId,UUID targetClassId,String fingerprint) {
    static final class Input extends JsonDeserializer<ReviewedRolloverInput> {
        private static final Set<String> FIELDS=Set.of("targetYearId","targetClassId","fingerprint","confirmed");
        @Override public ReviewedRolloverInput deserialize(JsonParser p,DeserializationContext c)throws IOException{
            if(p.currentToken()!=JsonToken.START_OBJECT)return bad(c);
            var values=new HashMap<String,String>();
            while(p.nextToken()!=JsonToken.END_OBJECT){
                if(p.currentToken()!=JsonToken.FIELD_NAME)return bad(c);
                String key=p.currentName();
                if(!FIELDS.contains(key)||values.containsKey(key))return bad(c);
                JsonToken token=p.nextToken();
                if(key.equals("confirmed")){
                    if(token!=JsonToken.VALUE_TRUE)return bad(c);
                    values.put(key,"true");
                }else{
                    if(token!=JsonToken.VALUE_STRING)return bad(c);
                    String value=p.getText();
                    if(value.length()>(key.equals("fingerprint")?64:36))return bad(c);
                    values.put(key,value);
                }
            }
            if(values.size()!=FIELDS.size()||p.nextToken()!=null||
                !values.get("fingerprint").matches("[0-9a-f]{64}"))return bad(c);
            return new ReviewedRolloverInput(SchoolAcademicRolloverApply.id(values.get("targetYearId")),
                SchoolAcademicRolloverApply.id(values.get("targetClassId")),values.get("fingerprint"));
        }
        private static <T>T bad(DeserializationContext c)throws IOException{
            return c.reportInputMismatch(ReviewedRolloverInput.class,"Expected one confirmed exact reviewed rollover");
        }
    }
}

record ReviewedRolloverReceipt(UUID schoolId,UUID studentId,UUID sourceYearId,UUID sourceClassId,
    UUID targetYearId,UUID targetClassId,OffsetDateTime promotedAt) {}
record RolloverApplyClock(LocalDate schoolDay,String schoolTimezone,long brandRevision) {}

@Service
class SchoolAcademicRolloverApplyService {
    private static final String APPLY="academic_rollover.apply";
    private final JdbcClient db;
    private final SchoolService schools;
    private final SchoolAcademicRolloverReviewService review;
    private final StudentPromotionService promotions;
    SchoolAcademicRolloverApplyService(JdbcClient db,SchoolService schools,SchoolAcademicRolloverReviewService review,
        StudentPromotionService promotions){this.db=db;this.schools=schools;this.review=review;this.promotions=promotions;}

    @Transactional(isolation=Isolation.READ_COMMITTED)
    ReviewedRolloverReceipt apply(String actor,AcademicRolloverPath path,UUID student,String fingerprint){
        if(actor.codePoints().anyMatch(cp->cp==0||Character.getType(cp)==Character.SURROGATE))
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED);
        schools.scope(path.school());
        require(actor,path.school());
        // The future school-wide cutover gate is outermost. It remains
        // prospective/shared here; no withdrawal behavior is enabled.
        EnrollmentCutoverLock.prospectiveWriter(db,path.school());
        db.sql("select 1 from (select pg_advisory_xact_lock_shared(hashtextextended(:key,0))) as rollover_role_lock")
            .param("key","roles:"+path.school()).query(Integer.class).single();
        SchoolModuleService.lock(db,path.school(),"academic_rollover",true);
        AcademicCatalogueLock.sharedReadCommitted(db,path.school());
        require(actor,path.school());
        // Legacy placement/promotion and graduation paths serialize on these
        // same exact learner and V24 source-year keys. Do not invert order.
        PlacementWriterLock.acquire(db,path.school(),student);
        db.sql("select 1 from (select pg_advisory_xact_lock(hashtextextended(:key,0))) as rollover_promotion_lock")
            .param("key","eduverse:promotion:"+path.school()+":"+path.source()+":"+student).query(Integer.class).single();
        // Branding changes conflict with this row after catalogue/learner/source
        // waits. Read the civil day in a new statement after acquiring it.
        if(db.sql("select id from school where id=:school and active for share").param("school",path.school())
            .query(UUID.class).optional().isEmpty())throw forbidden();
        require(actor,path.school());
        var exact=review.observe(actor,path,student).orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
        if(!AcademicRolloverApplyFingerprint.matches(exact,fingerprint))throw conflict();
        // Only one ready exact learner. A prior promotion, including an exact
        // matching one, has already failed the freshness predicate above.
        // Reuse the existing V24 transaction (reentrant existing lock keys)
        // and unchanged audit behavior instead of duplicating domain writes.
        var promotion=promotions.promote(actor,path.school(),path.source(),student,new PromotionInput(path.targetYear(),path.targetClass()));
        // Domain writes may have waited for row/FK locks. A stale grant or
        // school day now rolls back both placement/promotion and their audits.
        require(actor,path.school());
        var clock=db.sql("""
            select (clock_timestamp() at time zone timezone)::date school_day,timezone school_timezone,brand_revision
            from school where id=:school and active
            """).param("school",path.school()).query(RolloverApplyClock.class).optional().orElseThrow(SchoolAcademicRolloverApplyService::forbidden);
        if(!clock.schoolDay().equals(exact.schoolDay())||!clock.schoolTimezone().equals(exact.schoolTimezone())||
            clock.brandRevision()!=exact.brandRevision()||!promotion.studentId().equals(student)||
            !promotion.sourceYearId().equals(path.source())||!promotion.targetYearId().equals(path.targetYear())||
            !promotion.targetClassId().equals(path.targetClass()))throw conflict();
        return new ReviewedRolloverReceipt(path.school(),student,path.source(),path.sourceClass(),
            path.targetYear(),path.targetClass(),promotion.promotedAt());
    }

    private void require(String actor,UUID school){
        schools.require(actor,school,APPLY);
        schools.require(actor,school,"academic_rollover.preview");
        schools.require(actor,school,"academics.manage");
        schools.require(actor,school,"students.read");
    }

    private static ResponseStatusException forbidden(){return new ResponseStatusException(HttpStatus.FORBIDDEN);}
    private static ResponseStatusException conflict(){return new ResponseStatusException(HttpStatus.CONFLICT);}
}
