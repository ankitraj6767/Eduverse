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

/** Replace only an exact never-published future class-bound EVENT draft.
 * Published events, closures, school-wide events and registration history are not edited. */
@RestController
@RequestMapping("/api/v1/schools/{school}/calendar-events/{original}")
class ReviewedCalendarDraftReplacements{
    private final ReviewedCalendarDraftReplacementService replacements;
    ReviewedCalendarDraftReplacements(ReviewedCalendarDraftReplacementService replacements){this.replacements=replacements;}
    @PostMapping("/replacement-review")
    ResponseEntity<CalendarDraftReplacementReview> review(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,
        @PathVariable String original,@RequestBody CalendarReplacementReviewInput input,HttpServletRequest request){
        CalendarReplacementCodec.noQuery(request);
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(replacements.review(
            SchoolDirectory.subject(jwt),CalendarReplacementCodec.id(school),CalendarReplacementCodec.id(original),input.target()));
    }
    @PostMapping("/reviewed-replacement")
    ResponseEntity<CalendarDraftReplacementReceipt> replace(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,
        @PathVariable String original,@RequestBody CalendarReplacementConfirmInput input,HttpServletRequest request){
        CalendarReplacementCodec.noQuery(request);
        try{
            var result=replacements.replace(SchoolDirectory.subject(jwt),CalendarReplacementCodec.id(school),CalendarReplacementCodec.id(original),input);
            return ResponseEntity.status(result.created()?HttpStatus.CREATED:HttpStatus.OK).cacheControl(CacheControl.noStore()).body(result.receipt());
        }catch(DuplicateKeyException conflict){throw new ResponseStatusException(HttpStatus.CONFLICT);}
    }
    @GetMapping("/replacement-receipt/{operation}")
    ResponseEntity<CalendarDraftReplacementReceipt> receipt(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,
        @PathVariable String original,@PathVariable String operation,HttpServletRequest request){
        var input=CalendarReplacementCodec.receipt(operation,request);
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(replacements.receipt(
            SchoolDirectory.subject(jwt),CalendarReplacementCodec.id(school),CalendarReplacementCodec.id(original),input));
    }
}

record CalendarDraftScope(UUID yearId,UUID classId,String title,String kind){}
record CalendarDraftInterval(LocalDate startsOn,LocalDate endsOn){}
record CalendarDraftClock(String timezone,LocalDate schoolDay){}
record CalendarDraftReplacementReview(UUID schoolId,UUID originalId,CalendarDraftScope scope,CalendarDraftInterval source,CalendarDraftInterval target,
    String reviewedTimezone,LocalDate reviewedSchoolDay,String fingerprint,UUID operationId){}
record CalendarDraftReplacementReceipt(UUID schoolId,UUID originalId,UUID replacementId,CalendarDraftScope scope,CalendarDraftInterval source,CalendarDraftInterval target,
    String reviewedTimezone,LocalDate reviewedSchoolDay,String fingerprint,UUID operationId){}
record CalendarDraftReplacementResult(boolean created,CalendarDraftReplacementReceipt receipt){}

@Service
class ReviewedCalendarDraftReplacementService{
    private static final String MANAGE="calendar.manage",CREATED="calendar.event.created",CANCELLED="calendar.event.cancelled";
    private final JdbcClient db;
    private final SchoolService schools;
    private final SchoolCalendarService calendar;
    @Value("${eduverse.calendar.reviewed-draft-replacement-enabled:false}") private boolean enabled;
    ReviewedCalendarDraftReplacementService(JdbcClient db,SchoolService schools,SchoolCalendarService calendar){
        this.db=db;this.schools=schools;this.calendar=calendar;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    CalendarDraftReplacementReview review(String actor,UUID school,UUID original,CalendarDraftInterval target){
        access(actor,school,original);
        var initial=calendar.view(school,original);
        var clock=clock(school);
        requireNew(initial,target,clock);
        var body=body(initial,target);
        calendar.validateDraft(school,body);
        lockOriginal(school,original);
        schools.require(actor,school,MANAGE);
        var exact=calendar.view(school,original);
        requireSame(initial,exact);
        requireNew(exact,target,clock(school));
        calendar.validateDraft(school,body(exact,interval(exact)));
        calendar.validateDraft(school,body(exact,target));
        schools.require(actor,school,MANAGE);
        requireNoRegistration(school,original);
        var proof=proof(actor,school,exact,target,clock);
        if(!clock.equals(clock(school)))throw conflict();
        schools.require(actor,school,MANAGE);
        return proof;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    CalendarDraftReplacementResult replace(String actor,UUID school,UUID original,CalendarReplacementConfirmInput input){
        access(actor,school,original);
        var initial=calendar.view(school,original);
        requireClassEvent(initial);
        var reviewed=new CalendarDraftClock(input.reviewedTimezone(),input.reviewedSchoolDay());
        var expected=proof(actor,school,initial,input.target(),reviewed);
        requireInput(expected,input);
        var destination=derived("destination",actor,school,original,input.operationId());
        var createMarker=derived("creation",actor,school,original,input.operationId());
        var cancelMarker=derived("cancellation",actor,school,original,input.operationId());
        if(initial.state().equals("CANCELLED")||exists(school,destination)||
            auditAction(school,createMarker).isPresent()||auditAction(school,cancelMarker).isPresent()){
            return new CalendarDraftReplacementResult(false,recorded(actor,school,initial,input,expected,destination,createMarker,cancelMarker));
        }
        var currentClock=clock(school);
        if(!currentClock.equals(reviewed))throw conflict();
        requireNew(initial,input.target(),currentClock);
        var body=body(initial,input.target());
        // Native calendar module precedes the original EVENT row. The
        // registration writers lock that same event row and require PUBLISHED;
        // never acquire a registration module gate after holding this row.
        calendar.validateDraft(school,body);
        lockOriginal(school,original);
        schools.require(actor,school,MANAGE);
        var exact=calendar.view(school,original);
        requireSame(initial,exact);
        var freshClock=clock(school);
        if(!reviewed.equals(freshClock))throw conflict();
        requireNew(exact,input.target(),freshClock);
        schools.require(actor,school,MANAGE);
        requireNoRegistration(school,original);
        int changed=db.sql("""
            update school_calendar_event e set state='CANCELLED',revision=1
            where e.school_id=:school and e.id=:id and e.state='DRAFT' and e.revision=0
                and e.event_kind='EVENT' and e.class_id is not null
                and not exists(select 1 from school_event_seat_config p where p.school_id=e.school_id and p.event_id=e.id)
                and not exists(select 1 from school_event_registration_seat seat where seat.school_id=e.school_id and seat.event_id=e.id)
            """).param("school",school).param("id",original).update();
        if(changed!=1)throw conflict();
        calendar.auditWithId(actor,school,original,CANCELLED,cancelMarker);
        schools.require(actor,school,MANAGE);
        var created=calendar.createWithId(actor,school,body,destination,createMarker);
        schools.require(actor,school,MANAGE);
        var old=calendar.view(school,original);
        var after=calendar.view(school,destination);
        if(!sameImmutable(initial,old)||!old.state().equals("CANCELLED")||old.revision()!=1||
            !created.equals(after)||!after.state().equals("DRAFT")||after.revision()!=0||
            !sameTarget(initial,after,input.target())||!reviewed.equals(clock(school)))throw conflict();
        calendar.validateDraft(school,body(old,interval(old)));
        calendar.validateDraft(school,body(old,input.target()));
        requireNoRegistration(school,original);
        requireNoRegistration(school,destination);
        schools.require(actor,school,MANAGE);
        return new CalendarDraftReplacementResult(true,receiptValue(expected,destination));
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    CalendarDraftReplacementReceipt receipt(String actor,UUID school,UUID original,CalendarReplacementConfirmInput input){
        access(actor,school,original);
        var old=calendar.view(school,original);
        requireClassEvent(old);
        var expected=proof(actor,school,old,input.target(),new CalendarDraftClock(input.reviewedTimezone(),input.reviewedSchoolDay()));
        if(!expected.fingerprint().equals(input.expectedFingerprint())||!expected.operationId().equals(input.operationId()))throw notFound();
        UUID destination=derived("destination",actor,school,original,input.operationId());
        UUID createMarker=derived("creation",actor,school,original,input.operationId());
        UUID cancelMarker=derived("cancellation",actor,school,original,input.operationId());
        if(!exists(school,destination)&&auditAction(school,createMarker).isEmpty()&&auditAction(school,cancelMarker).isEmpty())throw notFound();
        return recorded(actor,school,old,input,expected,destination,createMarker,cancelMarker);
    }

    private CalendarDraftReplacementReceipt recorded(String actor,UUID school,CalendarEvent old,CalendarReplacementConfirmInput input,
        CalendarDraftReplacementReview expected,UUID destination,UUID createMarker,UUID cancelMarker){
        // Never require today's zone, future date or current destination
        // state for historical replay. The original reviewed clock is bound
        // by the operation, and later publication/cancellation is separate.
        schools.require(actor,school,MANAGE);
        if(!old.state().equals("CANCELLED")||old.revision()!=1||
            !auditAction(school,createMarker).filter(CREATED::equals).isPresent()||
            !auditAction(school,cancelMarker).filter(CANCELLED::equals).isPresent()||!exists(school,destination))throw conflict();
        requireNoRegistration(school,old.id());
        var target=calendar.view(school,destination);
        if(!sameTarget(old,target,input.target()))throw conflict();
        schools.require(actor,school,MANAGE);
        return receiptValue(expected,destination);
    }

    private void access(String actor,UUID school,UUID original){
        if(!enabled)throw notFound();
        if(actor==null||actor.isBlank()||actor.length()>255||actor.codePoints().anyMatch(cp->cp==0||Character.getType(cp)==Character.SURROGATE))
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED);
        calendar.authorize(actor,school,true);
        db.sql("select 1 from (select pg_advisory_xact_lock(hashtextextended(:key,0))) as calendar_replacement_lock")
            .param("key","eduverse:calendar-draft-replacement:"+school+":"+original).query(Integer.class).single();
        db.sql("select id from school where id=:school and active for share").param("school",school).query(UUID.class).optional()
            .orElseThrow(ReviewedCalendarDraftReplacementService::notFound);
        schools.require(actor,school,MANAGE);
    }
    private CalendarDraftClock clock(UUID school){
        return db.sql("""
            with tick as materialized(select clock_timestamp() as observed_at)
            select s.timezone,(tick.observed_at at time zone s.timezone)::date as school_day
            from school s cross join tick where s.id=:school and s.active
            """).param("school",school).query(CalendarDraftClock.class).optional().orElseThrow(ReviewedCalendarDraftReplacementService::notFound);
    }
    private void lockOriginal(UUID school,UUID original){
        db.sql("select id from school_calendar_event where school_id=:school and id=:id for update")
            .param("school",school).param("id",original).query(UUID.class).optional().orElseThrow(ReviewedCalendarDraftReplacementService::notFound);
    }
    private void requireNoRegistration(UUID school,UUID id){
        if(db.sql("""
            select exists(select 1 from school_event_seat_config where school_id=:school and event_id=:id)
                or exists(select 1 from school_event_registration_seat where school_id=:school and event_id=:id)
            """).param("school",school).param("id",id).query(Boolean.class).single())throw conflict();
    }
    private static void requireClassEvent(CalendarEvent source){
        if(source.classId()==null||!source.kind().equals("EVENT")||!exactText(source.title(),120))throw conflict();
    }
    private static void requireNew(CalendarEvent source,CalendarDraftInterval target,CalendarDraftClock clock){
        requireClassEvent(source);
        if(!source.state().equals("DRAFT")||source.revision()!=0||!source.startsOn().isAfter(clock.schoolDay())||
            !target.startsOn().isAfter(clock.schoolDay())||interval(source).equals(target))throw conflict();
    }
    private static boolean exactText(String value,int max){
        return value!=null&&!value.isBlank()&&value.length()<=max&&value.equals(value.strip())&&
            value.codePoints().noneMatch(cp->Character.isISOControl(cp)||Character.getType(cp)==Character.SURROGATE||Character.getType(cp)==Character.FORMAT);
    }
    private static void requireSame(CalendarEvent initial,CalendarEvent current){
        if(!initial.equals(current))throw conflict();
    }
    private static boolean sameImmutable(CalendarEvent a,CalendarEvent b){
        return a.id().equals(b.id())&&scope(a).equals(scope(b))&&interval(a).equals(interval(b));
    }
    private static boolean sameTarget(CalendarEvent old,CalendarEvent target,CalendarDraftInterval interval){
        return !old.id().equals(target.id())&&scope(old).equals(scope(target))&&interval(target).equals(interval);
    }
    private static CalendarDraftScope scope(CalendarEvent s){return new CalendarDraftScope(s.yearId(),s.classId(),s.title(),s.kind());}
    private static CalendarDraftInterval interval(CalendarEvent s){return new CalendarDraftInterval(s.startsOn(),s.endsOn());}
    private static NewCalendarEvent body(CalendarEvent source,CalendarDraftInterval target){
        return new NewCalendarEvent(source.yearId(),source.classId(),source.title(),source.kind(),target.startsOn(),target.endsOn());
    }
    private boolean exists(UUID school,UUID id){
        return db.sql("select exists(select 1 from school_calendar_event where school_id=:school and id=:id)")
            .param("school",school).param("id",id).query(Boolean.class).single();
    }
    private java.util.Optional<String> auditAction(UUID school,UUID id){
        return db.sql("select action from audit_event where school_id=:school and id=:id")
            .param("school",school).param("id",id).query(String.class).optional();
    }
    private static CalendarDraftReplacementReview proof(String actor,UUID school,CalendarEvent old,CalendarDraftInterval target,CalendarDraftClock clock){
        String fp=fingerprint(actor,school,old,target,clock);
        return new CalendarDraftReplacementReview(school,old.id(),scope(old),interval(old),target,clock.timezone(),clock.schoolDay(),fp,operation(actor,school,old.id(),fp));
    }
    private static void requireInput(CalendarDraftReplacementReview r,CalendarReplacementConfirmInput input){
        if(!r.fingerprint().equals(input.expectedFingerprint())||!r.operationId().equals(input.operationId()))throw conflict();
    }
    private static CalendarDraftReplacementReceipt receiptValue(CalendarDraftReplacementReview r,UUID destination){
        return new CalendarDraftReplacementReceipt(r.schoolId(),r.originalId(),destination,r.scope(),r.source(),r.target(),r.reviewedTimezone(),r.reviewedSchoolDay(),r.fingerprint(),r.operationId());
    }
    static String fingerprint(String actor,UUID school,CalendarEvent old,CalendarDraftInterval target,CalendarDraftClock clock){
        try{
            var bytes=new ByteArrayOutputStream();
            try(var out=new DataOutputStream(bytes)){
                var scope=scope(old);var source=interval(old);
                for(String field:new String[]{"eduverse-calendar-draft-replacement-v1",actor,school.toString(),old.id().toString(),
                    scope.yearId().toString(),scope.classId().toString(),scope.title(),scope.kind(),
                    source.startsOn().toString(),source.endsOn().toString(),target.startsOn().toString(),target.endsOn().toString(),
                    clock.timezone(),clock.schoolDay().toString()})field(out,field);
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
                for(String value:new String[]{"eduverse-calendar-draft-replacement-"+kind+"-v1",actor,school.toString(),source.toString(),payload})field(out,value);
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
