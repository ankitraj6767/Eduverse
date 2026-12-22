package com.eduverse;

import jakarta.servlet.http.HttpServletRequest;
import java.io.ByteArrayOutputStream;
import java.io.DataOutputStream;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.time.LocalDate;
import java.util.HexFormat;
import java.util.UUID;
import org.springframework.dao.DuplicateKeyException;
import org.springframework.beans.factory.annotation.Value;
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

/** Replace an exact, never-published, unconfigured future exam draft.
 * Existing schedules, mark policy, published records and reports are not edited. */
@RestController
@RequestMapping("/api/v1/schools/{school}/exam-sessions/{original}")
class ReviewedExamDraftReplacements{
    private final ReviewedExamDraftReplacementService replacements;
    ReviewedExamDraftReplacements(ReviewedExamDraftReplacementService replacements){this.replacements=replacements;}
    @PostMapping("/replacement-review")
    ResponseEntity<ExamDraftReplacementReview> review(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,
        @PathVariable String original,@RequestBody ExamReplacementReviewInput input,HttpServletRequest request){
        ExamReplacementCodec.noQuery(request);
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(replacements.review(
            SchoolDirectory.subject(jwt),ExamReplacementCodec.id(school),ExamReplacementCodec.id(original),input.target()));
    }
    @PostMapping("/reviewed-replacement")
    ResponseEntity<ExamDraftReplacementReceipt> replace(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,
        @PathVariable String original,@RequestBody ExamReplacementConfirmInput input,HttpServletRequest request){
        ExamReplacementCodec.noQuery(request);
        try{
            var result=replacements.replace(SchoolDirectory.subject(jwt),ExamReplacementCodec.id(school),ExamReplacementCodec.id(original),input);
            return ResponseEntity.status(result.created()?HttpStatus.CREATED:HttpStatus.OK).cacheControl(CacheControl.noStore()).body(result.receipt());
        }catch(DuplicateKeyException conflict){throw new ResponseStatusException(HttpStatus.CONFLICT);}
    }
    @GetMapping("/replacement-receipt/{operation}")
    ResponseEntity<ExamDraftReplacementReceipt> receipt(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,
        @PathVariable String original,@PathVariable String operation,HttpServletRequest request){
        var input=ExamReplacementCodec.receipt(operation,request);
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(replacements.receipt(
            SchoolDirectory.subject(jwt),ExamReplacementCodec.id(school),ExamReplacementCodec.id(original),input));
    }
}

record ExamDraftScope(UUID yearId,UUID termId,UUID classId,UUID subjectId,String title,String room){}
record ExamDraftInterval(LocalDate examOn,String startsAt,String endsAt){}
record ExamDraftClock(String timezone,LocalDate schoolDay){}
record ExamDraftReplacementReview(UUID schoolId,UUID originalId,ExamDraftScope scope,ExamDraftInterval source,ExamDraftInterval target,
    String reviewedTimezone,LocalDate reviewedSchoolDay,String fingerprint,UUID operationId){}
record ExamDraftReplacementReceipt(UUID schoolId,UUID originalId,UUID replacementId,ExamDraftScope scope,ExamDraftInterval source,ExamDraftInterval target,
    String reviewedTimezone,LocalDate reviewedSchoolDay,String fingerprint,UUID operationId){}
record ExamDraftReplacementResult(boolean created,ExamDraftReplacementReceipt receipt){}

@Service
class ReviewedExamDraftReplacementService{
    private static final String MANAGE="exams.manage",CREATED="exams.session.created",CANCELLED="exams.session.cancelled";
    private final JdbcClient db;
    private final SchoolService schools;
    private final ExamCalendarService calendar;
    @Value("${eduverse.exams.reviewed-draft-replacement-enabled:false}") private boolean enabled;
    ReviewedExamDraftReplacementService(JdbcClient db,SchoolService schools,ExamCalendarService calendar){
        this.db=db;this.schools=schools;this.calendar=calendar;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    ExamDraftReplacementReview review(String actor,UUID school,UUID original,ExamDraftInterval target){
        access(actor,school,original);
        var initial=calendar.find(school,original);
        var clock=clock(school);
        requireNew(initial,target,clock);
        var body=body(initial,target);
        calendar.validateReplacementTarget(school,body,original);
        lockOriginal(school,original);
        var exact=calendar.find(school,original);
        requireSame(initial,exact);
        requireNew(exact,target,clock(school));
        requireUnconfigured(school,original);
        var proof=proof(actor,school,exact,target,clock);
        if(!clock.equals(clock(school)))throw conflict();
        schools.require(actor,school,MANAGE);
        return proof;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    ExamDraftReplacementResult replace(String actor,UUID school,UUID original,ExamReplacementConfirmInput input){
        access(actor,school,original);
        var initial=calendar.find(school,original);
        var reviewed=new ExamDraftClock(input.reviewedTimezone(),input.reviewedSchoolDay());
        var expected=proof(actor,school,initial,input.target(),reviewed);
        requireInput(expected,input);
        var destination=derived("destination",actor,school,original,input.operationId());
        var createMarker=derived("creation",actor,school,original,input.operationId());
        var cancelMarker=derived("cancellation",actor,school,original,input.operationId());
        if(initial.state().equals("CANCELLED")||exists(school,destination)||
            auditAction(school,createMarker).isPresent()||auditAction(school,cancelMarker).isPresent()){
            return new ExamDraftReplacementResult(false,recorded(actor,school,initial,input,expected,destination,createMarker,cancelMarker));
        }
        var currentClock=clock(school);
        if(!currentClock.equals(reviewed))throw conflict();
        requireNew(initial,input.target(),currentClock);
        var body=body(initial,input.target());
        // Common native lock order: exams module, calendar module/year,
        // target class/day then room/day, then the exact original exam row.
        // Mark policy and mark writers hold this same original row SHARE.
        calendar.validateReplacementTarget(school,body,original);
        lockOriginal(school,original);
        var exact=calendar.find(school,original);
        requireSame(initial,exact);
        var freshClock=clock(school);
        if(!reviewed.equals(freshClock))throw conflict();
        requireNew(exact,input.target(),freshClock);
        requireUnconfigured(school,original);
        schools.require(actor,school,MANAGE);
        int changed=db.sql("""
            update exam_session e set state='CANCELLED',revision=1
            where e.school_id=:school and e.id=:id and e.state='DRAFT' and e.revision=0
                and not exists(select 1 from exam_mark_policy p where p.school_id=e.school_id and p.exam_id=e.id)
                and not exists(select 1 from exam_mark m where m.school_id=e.school_id and m.exam_id=e.id)
            """).param("school",school).param("id",original).update();
        if(changed!=1)throw conflict();
        calendar.auditWithId(actor,school,original,CANCELLED,cancelMarker);
        var created=calendar.createWithId(actor,school,body,destination,createMarker);
        var old=calendar.find(school,original);
        var after=calendar.find(school,destination);
        if(!sameImmutable(initial,old)||!old.state().equals("CANCELLED")||old.revision()!=1||
            !created.equals(after)||!after.state().equals("DRAFT")||after.revision()!=0||
            !sameTarget(initial,after,input.target())||!reviewed.equals(clock(school)))throw conflict();
        requireUnconfigured(school,original);
        requireUnconfigured(school,destination);
        schools.require(actor,school,MANAGE);
        return new ExamDraftReplacementResult(true,receiptValue(expected,destination));
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    ExamDraftReplacementReceipt receipt(String actor,UUID school,UUID original,ExamReplacementConfirmInput input){
        access(actor,school,original);
        var old=calendar.find(school,original);
        var expected=proof(actor,school,old,input.target(),new ExamDraftClock(input.reviewedTimezone(),input.reviewedSchoolDay()));
        if(!expected.fingerprint().equals(input.expectedFingerprint())||!expected.operationId().equals(input.operationId()))throw notFound();
        UUID destination=derived("destination",actor,school,original,input.operationId());
        UUID createMarker=derived("creation",actor,school,original,input.operationId());
        UUID cancelMarker=derived("cancellation",actor,school,original,input.operationId());
        if(!exists(school,destination)&&auditAction(school,createMarker).isEmpty()&&auditAction(school,cancelMarker).isEmpty())throw notFound();
        return recorded(actor,school,old,input,expected,destination,createMarker,cancelMarker);
    }

    private ExamDraftReplacementReceipt recorded(String actor,UUID school,ExamSession old,ExamReplacementConfirmInput input,
        ExamDraftReplacementReview expected,UUID destination,UUID createMarker,UUID cancelMarker){
        // Never require today's zone, future date or current destination
        // state for historical replay. The original reviewed clock is bound
        // by the operation, and later publication/cancellation is separate.
        if(!old.state().equals("CANCELLED")||old.revision()!=1||
            !auditAction(school,createMarker).filter(CREATED::equals).isPresent()||
            !auditAction(school,cancelMarker).filter(CANCELLED::equals).isPresent()||!exists(school,destination))throw conflict();
        requireUnconfigured(school,old.id());
        var target=calendar.find(school,destination);
        if(!sameTarget(old,target,input.target()))throw conflict();
        schools.require(actor,school,MANAGE);
        return receiptValue(expected,destination);
    }

    private void access(String actor,UUID school,UUID original){
        if(!enabled)throw notFound();
        if(actor.codePoints().anyMatch(cp->cp==0||Character.getType(cp)==Character.SURROGATE))
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED);
        calendar.access(actor,school,true);
        db.sql("select 1 from (select pg_advisory_xact_lock(hashtextextended(:key,0))) as exam_replacement_lock")
            .param("key","eduverse:exam-draft-replacement:"+school+":"+original).query(Integer.class).single();
        db.sql("select id from school where id=:school and active for share").param("school",school).query(UUID.class).optional()
            .orElseThrow(ReviewedExamDraftReplacementService::notFound);
        schools.require(actor,school,MANAGE);
    }
    private ExamDraftClock clock(UUID school){
        return db.sql("""
            with tick as materialized(select clock_timestamp() as observed_at)
            select s.timezone,(tick.observed_at at time zone s.timezone)::date as school_day
            from school s cross join tick where s.id=:school and s.active
            """).param("school",school).query(ExamDraftClock.class).optional().orElseThrow(ReviewedExamDraftReplacementService::notFound);
    }
    private void lockOriginal(UUID school,UUID original){
        db.sql("select id from exam_session where school_id=:school and id=:id for update")
            .param("school",school).param("id",original).query(UUID.class).optional().orElseThrow(ReviewedExamDraftReplacementService::notFound);
    }
    private void requireUnconfigured(UUID school,UUID id){
        if(db.sql("""
            select exists(select 1 from exam_mark_policy where school_id=:school and exam_id=:id)
                or exists(select 1 from exam_mark where school_id=:school and exam_id=:id)
            """).param("school",school).param("id",id).query(Boolean.class).single())throw conflict();
    }
    private static void requireNew(ExamSession source,ExamDraftInterval target,ExamDraftClock clock){
        if(!source.state().equals("DRAFT")||source.revision()!=0||!source.examOn().isAfter(clock.schoolDay())||
            !target.examOn().isAfter(clock.schoolDay())||interval(source).equals(target)||
            !exactText(source.title(),140)||(source.room()!=null&&!exactText(source.room(),100)))throw conflict();
    }
    private static boolean exactText(String value,int max){
        return value!=null&&!value.isBlank()&&value.length()<=max&&value.equals(value.strip())&&
            value.codePoints().noneMatch(cp->Character.isISOControl(cp)||Character.getType(cp)==Character.SURROGATE);
    }
    private static void requireSame(ExamSession initial,ExamSession current){
        if(!initial.equals(current))throw conflict();
    }
    private static boolean sameImmutable(ExamSession a,ExamSession b){
        return a.id().equals(b.id())&&scope(a).equals(scope(b))&&interval(a).equals(interval(b));
    }
    private static boolean sameTarget(ExamSession old,ExamSession target,ExamDraftInterval interval){
        return !old.id().equals(target.id())&&scope(old).equals(scope(target))&&interval(target).equals(interval);
    }
    private static ExamDraftScope scope(ExamSession s){return new ExamDraftScope(s.yearId(),s.termId(),s.classId(),s.subjectId(),s.title(),s.room());}
    private static ExamDraftInterval interval(ExamSession s){return new ExamDraftInterval(s.examOn(),s.startsAt(),s.endsAt());}
    private static NewExam body(ExamSession source,ExamDraftInterval target){
        return new NewExam(source.yearId(),source.termId(),source.classId(),source.subjectId(),source.title(),target.examOn(),target.startsAt(),target.endsAt(),source.room());
    }
    private boolean exists(UUID school,UUID id){
        return db.sql("select exists(select 1 from exam_session where school_id=:school and id=:id)")
            .param("school",school).param("id",id).query(Boolean.class).single();
    }
    private java.util.Optional<String> auditAction(UUID school,UUID id){
        return db.sql("select action from audit_event where school_id=:school and id=:id")
            .param("school",school).param("id",id).query(String.class).optional();
    }
    private static ExamDraftReplacementReview proof(String actor,UUID school,ExamSession old,ExamDraftInterval target,ExamDraftClock clock){
        String fp=fingerprint(actor,school,old,target,clock);
        return new ExamDraftReplacementReview(school,old.id(),scope(old),interval(old),target,clock.timezone(),clock.schoolDay(),fp,operation(actor,school,old.id(),fp));
    }
    private static void requireInput(ExamDraftReplacementReview r,ExamReplacementConfirmInput input){
        if(!r.fingerprint().equals(input.expectedFingerprint())||!r.operationId().equals(input.operationId()))throw conflict();
    }
    private static ExamDraftReplacementReceipt receiptValue(ExamDraftReplacementReview r,UUID destination){
        return new ExamDraftReplacementReceipt(r.schoolId(),r.originalId(),destination,r.scope(),r.source(),r.target(),r.reviewedTimezone(),r.reviewedSchoolDay(),r.fingerprint(),r.operationId());
    }
    static String fingerprint(String actor,UUID school,ExamSession old,ExamDraftInterval target,ExamDraftClock clock){
        try{
            var bytes=new ByteArrayOutputStream();
            try(var out=new DataOutputStream(bytes)){
                var scope=scope(old);var source=interval(old);
                for(String field:new String[]{"eduverse-exam-draft-replacement-v1",actor,school.toString(),old.id().toString(),
                    scope.yearId().toString(),scope.termId().toString(),scope.classId().toString(),scope.subjectId().toString(),
                    scope.title(),source.examOn().toString(),source.startsAt(),source.endsAt(),target.examOn().toString(),target.startsAt(),target.endsAt(),
                    clock.timezone(),clock.schoolDay().toString()})field(out,field);
                out.writeBoolean(scope.room()!=null);if(scope.room()!=null)field(out,scope.room());
                out.writeLong(0L);
            }
            return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(bytes.toByteArray()));
        }catch(java.io.IOException|java.security.NoSuchAlgorithmException impossible){throw new IllegalStateException(impossible);}
    }
    static UUID operation(String actor,UUID school,UUID source,String fingerprint){return id("operation",actor,school,source,fingerprint);}
    static UUID derived(String kind,String actor,UUID school,UUID source,UUID operation){return id(kind,actor,school,source,operation.toString());}
    private static UUID id(String kind,String actor,UUID school,UUID source,String payload){
        try{
            var bytes=new ByteArrayOutputStream();
            try(var out=new DataOutputStream(bytes)){
                for(String value:new String[]{"eduverse-exam-draft-replacement-"+kind+"-v1",actor,school.toString(),source.toString(),payload})field(out,value);
            }
            byte[] d=MessageDigest.getInstance("SHA-256").digest(bytes.toByteArray());
            d[6]=(byte)((d[6]&15)|128);d[8]=(byte)((d[8]&63)|128);var b=ByteBuffer.wrap(d);
            return new UUID(b.getLong(),b.getLong());
        }catch(java.io.IOException|java.security.NoSuchAlgorithmException impossible){throw new IllegalStateException(impossible);}
    }
    private static void field(DataOutputStream out,String value)throws java.io.IOException{
        byte[] b=value.getBytes(StandardCharsets.UTF_8);out.writeInt(b.length);out.write(b);
    }
    private static ResponseStatusException conflict(){return new ResponseStatusException(HttpStatus.CONFLICT);}
    private static ResponseStatusException notFound(){return new ResponseStatusException(HttpStatus.NOT_FOUND);}
}
