package com.eduverse;

import com.fasterxml.jackson.annotation.JsonInclude;
import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import jakarta.servlet.http.HttpServletRequest;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.time.LocalDate;
import java.time.LocalTime;
import java.util.HashSet;
import java.util.HexFormat;
import java.util.Locale;
import java.util.UUID;
import org.springframework.dao.DuplicateKeyException;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Isolation;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/v1/schools/{school}/academic-years/{year}/classes/{cls}/terms/{term}/timetable/reviewed-placement")
class ReviewedManualTimetablePlacements {
    private final ReviewedManualTimetablePlacementService service;
    ReviewedManualTimetablePlacements(ReviewedManualTimetablePlacementService service){this.service=service;}

    @PostMapping(value="/review",consumes=MediaType.APPLICATION_JSON_VALUE)
    ResponseEntity<ManualTimetableReview> review(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,
            @PathVariable String year,@PathVariable String cls,@PathVariable String term,
            @RequestBody ManualTimetableRequest body,HttpServletRequest request){
        noQuery(request);
        if(body.operationId()!=null||body.expectedFingerprint()!=null)throw invalid();
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(service.review(actor(jwt),scope(school,year,cls,term),body.input()));
    }
    @PostMapping(value="/confirm",consumes=MediaType.APPLICATION_JSON_VALUE)
    ResponseEntity<ManualTimetableReceipt> confirm(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,
            @PathVariable String year,@PathVariable String cls,@PathVariable String term,
            @RequestBody ManualTimetableRequest body,HttpServletRequest request){
        noQuery(request);
        if(body.operationId()==null||body.expectedFingerprint()==null)throw invalid();
        var result=service.confirm(actor(jwt),scope(school,year,cls,term),body);
        return ResponseEntity.status(result.created()?HttpStatus.CREATED:HttpStatus.OK).cacheControl(CacheControl.noStore()).body(result.receipt());
    }
    @GetMapping("/receipts/{operation}")
    ResponseEntity<ManualTimetableReceipt> receipt(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,
            @PathVariable String year,@PathVariable String cls,@PathVariable String term,
            @PathVariable String operation,HttpServletRequest request){
        noQuery(request);
        if(request.getContentLengthLong()>0||request.getHeader("Transfer-Encoding")!=null)throw invalid();
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(service.receipt(actor(jwt),scope(school,year,cls,term),nonce(operation)));
    }
    private static void noQuery(HttpServletRequest request){
        if(request.getQueryString()!=null||!request.getParameterMap().isEmpty())throw invalid();
    }
    private static ManualTimetableScope scope(String school,String year,String clazz,String term){
        return new ManualTimetableScope(id(school),id(year),id(clazz),id(term));
    }
    private static String actor(Jwt jwt){
        String actor=SchoolDirectory.subject(jwt);
        if(actor.codePoints().anyMatch(cp->cp==0||Character.getType(cp)==Character.SURROGATE))
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED);
        return actor;
    }
    static UUID id(String raw){
        if(raw==null||raw.length()!=36)throw invalid();
        try{
            UUID result=UUID.fromString(raw);
            if(!result.toString().equals(raw)||(result.getMostSignificantBits()==0&&result.getLeastSignificantBits()==0))throw invalid();
            return result;
        }catch(IllegalArgumentException bad){throw invalid();}
    }
    static UUID nonce(String raw){
        UUID id=id(raw);
        if(id.version()!=4||id.variant()!=2)throw invalid();
        return id;
    }
    static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST);}
}

record ManualTimetableScope(UUID school,UUID year,UUID clazz,UUID term){}
@JsonDeserialize(using=ManualTimetableRequest.Decode.class)
record ManualTimetableRequest(SchedulePeriod input,UUID operationId,String expectedFingerprint){
    @Override public String toString(){return "ManualTimetableRequest";}
    static class Decode extends JsonDeserializer<ManualTimetableRequest>{
        @Override public ManualTimetableRequest deserialize(JsonParser p,DeserializationContext c)throws IOException{
            if(p.currentToken()!=JsonToken.START_OBJECT)return bad(c);
            UUID subject=null,operation=null;
            Integer weekday=null;
            String start=null,end=null,room=null,teacher=null,fingerprint=null;
            var seen=new HashSet<String>();
            while(p.nextToken()!=JsonToken.END_OBJECT){
                if(p.currentToken()!=JsonToken.FIELD_NAME)return bad(c);
                String field=p.currentName();if(!seen.add(field)||seen.size()>8)return bad(c);
                JsonToken token=p.nextToken();
                switch(field){
                    case "subjectId" -> {if(token!=JsonToken.VALUE_STRING)return bad(c);subject=ReviewedManualTimetablePlacements.id(p.getText());}
                    case "weekday" -> {if(token!=JsonToken.VALUE_NUMBER_INT||p.getTextLength()!=1)return bad(c);weekday=p.getIntValue();if(weekday<1||weekday>7)return bad(c);}
                    case "startsAt" -> {if(token!=JsonToken.VALUE_STRING||!wall(p.getText()))return bad(c);start=p.getText();}
                    case "endsAt" -> {if(token!=JsonToken.VALUE_STRING||!wall(p.getText()))return bad(c);end=p.getText();}
                    case "room","teacherSubject" -> {
                        if(token!=JsonToken.VALUE_NULL&&token!=JsonToken.VALUE_STRING)return bad(c);
                        String value=token==JsonToken.VALUE_NULL?null:p.getText();
                        if(value!=null&&(value.length()>(field.equals("room")?100:255)||
                            value.codePoints().anyMatch(cp->cp==0||Character.getType(cp)==Character.SURROGATE)))return bad(c);
                        if(field.equals("room"))room=value;else teacher=value;
                    }
                    case "operationId" -> {if(token!=JsonToken.VALUE_STRING)return bad(c);operation=ReviewedManualTimetablePlacements.nonce(p.getText());}
                    case "expectedFingerprint" -> {if(token!=JsonToken.VALUE_STRING||!p.getText().matches("[0-9a-f]{64}"))return bad(c);fingerprint=p.getText();}
                    default -> {return bad(c);}
                }
            }
            if(subject==null||weekday==null||start==null||end==null||end.compareTo(start)<=0||
                (operation==null)!=(fingerprint==null)||p.nextToken()!=null)return bad(c);
            return new ManualTimetableRequest(new SchedulePeriod(subject,weekday,start,end,room,teacher),operation,fingerprint);
        }
        private static boolean wall(String value){return value.matches("([01][0-9]|2[0-3]):[0-5][0-9]");}
        private static <T>T bad(DeserializationContext c)throws IOException{
            return c.reportInputMismatch(ManualTimetableRequest.class,"Expected exact reviewed timetable input");
        }
    }
}
@JsonInclude(JsonInclude.Include.ALWAYS)
record ManualTimetableReview(UUID schoolId,UUID yearId,UUID classId,UUID termId,LocalDate termStartsOn,LocalDate termEndsOn,
    UUID subjectId,int weekday,String startsAt,String endsAt,String room,boolean teacherSelected,
    UUID operationId,String expectedFingerprint,String observation){}
record ManualTimetableReceipt(UUID schoolId,UUID yearId,UUID classId,UUID termId,UUID operationId,UUID periodId){}
record ManualTimetableResult(boolean created,ManualTimetableReceipt receipt){}

@Service
class ReviewedManualTimetablePlacementService {
    private static final String ACTION="academic.timetable.period-created";
    private final JdbcClient db;
    private final SchoolService schools;
    private final TimetableService timetable;
    ReviewedManualTimetablePlacementService(JdbcClient db,SchoolService schools,TimetableService timetable){
        this.db=db;this.schools=schools;this.timetable=timetable;
    }
    private record Proposal(UUID subject,int weekday,int start,int end,String teacher,String room,String roomKey,LocalDate first,LocalDate last){
        @Override public String toString(){return "Proposal";}
    }

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    ManualTimetableReview review(String actor,ManualTimetableScope scope,SchedulePeriod input){
        start(actor,scope);
        var basis=inspect(actor,scope,input);
        Proposal proposal=proposal(input,basis.window().startsOn(),basis.window().endsOn());
        UUID nonce=UUID.randomUUID();
        return new ManualTimetableReview(scope.school(),scope.year(),scope.clazz(),scope.term(),proposal.first(),proposal.last(),
            proposal.subject(),proposal.weekday(),input.startsAt(),input.endsAt(),proposal.room(),proposal.teacher()!=null,
            nonce,fingerprint(actor,scope,nonce,proposal),basis.clashes()?"CLASH":"NO_RECORDED_CLASH");
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    ManualTimetableResult confirm(String actor,ManualTimetableScope scope,ManualTimetableRequest input){
        start(actor,scope);
        UUID operation=input.operationId(),period=periodId(actor,scope,operation),audit=auditId(actor,scope,operation);
        lock(period,false);
        requireManager(actor,scope);
        var prior=recorded(actor,scope,period,audit);
        if(prior!=null){
            // Recorded replay is historical; never re-run eligibility/clash
            // against the period itself or expose the hidden teacher binding.
            match(actor,scope,input,prior);
            requireManager(actor,scope);
            return new ManualTimetableResult(false,receipt(scope,operation,period));
        }
        var basis=inspect(actor,scope,input.input());
        var proposed=proposal(input.input(),basis.window().startsOn(),basis.window().endsOn());
        match(actor,scope,input,proposed);
        if(basis.clashes())throw conflict();
        try{
            // Reuses the existing native write, lock order, clash rules and
            // canonical creation audit; deterministic audit ID only here.
            timetable.scheduleWithIds(actor,scope.school(),scope.year(),scope.clazz(),scope.term(),input.input(),period,audit);
        }catch(DuplicateKeyException collision){throw conflict();}
        catch(ResponseStatusException denied){requireManager(actor,scope);throw denied;}
        var saved=recorded(actor,scope,period,audit);
        if(saved==null||!saved.equals(proposed))throw conflict();
        // Even active teacher membership can change independently of its
        // class-staff advisory key. Recheck exact scope, grant and assignment
        // after all native insert and audit waits before the commit.
        timetable.requirePreviewBasis(actor,scope.school(),scope.year(),scope.clazz(),scope.term(),basis);
        return new ManualTimetableResult(true,receipt(scope,operation,period));
    }

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    ManualTimetableReceipt receipt(String actor,ManualTimetableScope scope,UUID operation){
        start(actor,scope);
        UUID period=periodId(actor,scope,operation);
        lock(period,true);
        requireManager(actor,scope);
        if(recorded(actor,scope,period,auditId(actor,scope,operation))==null)
            throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        return receipt(scope,operation,period);
    }

    private void start(String actor,ManualTimetableScope scope){
        schools.scope(scope.school());requireManager(actor,scope);
    }
    private void requireManager(String actor,ManualTimetableScope scope){
        schools.require(actor,scope.school(),"academics.manage");
    }
    private TimetablePlacementBasis inspect(String actor,ManualTimetableScope scope,SchedulePeriod input){
        final TimetablePlacementBasis basis;
        try{basis=timetable.inspectPlacement(actor,scope.school(),scope.year(),scope.clazz(),scope.term(),input);}
        catch(ResponseStatusException denied){requireManager(actor,scope);throw denied;}
        timetable.requirePreviewBasis(actor,scope.school(),scope.year(),scope.clazz(),scope.term(),basis);
        return basis;
    }
    private void lock(UUID period,boolean shared){
        // New operation key is outermost; no legacy writer takes this key.
        String fn=shared?"pg_advisory_xact_lock_shared":"pg_advisory_xact_lock";
        db.sql("select 1 from (select "+fn+"(hashtextextended(:key,0))) as manual_operation_lock")
            .param("key","eduverse:manual-timetable-operation:"+period).query(Integer.class).single();
    }

    private Proposal recorded(String actor,ManualTimetableScope scope,UUID period,UUID audit){
        var row=db.sql("""
            select p.subject_id,p.weekday,p.starts_minute,p.ends_minute,p.teacher_subject,p.room,p.room_key,t.starts_on,t.ends_on
            from class_timetable_period p
            join academic_term t on t.school_id=p.school_id and t.year_id=p.year_id and t.id=p.term_id
            where p.school_id=:school and p.year_id=:year and p.class_id=:class and p.term_id=:term and p.id=:period
            """).param("school",scope.school()).param("year",scope.year()).param("class",scope.clazz()).param("term",scope.term()).param("period",period)
            .query((r,n)->new Proposal(r.getObject("subject_id",UUID.class),r.getInt("weekday"),r.getInt("starts_minute"),r.getInt("ends_minute"),
                r.getString("teacher_subject"),r.getString("room"),r.getString("room_key"),r.getObject("starts_on",LocalDate.class),r.getObject("ends_on",LocalDate.class))).optional();
        // V43 exposes only the approved minimal audit fields. The separate
        // deterministic UUID namespace binds this marker to actor/scope/nonce.
        var event=db.sql("select action from audit_event where school_id=:school and id=:id")
            .param("school",scope.school()).param("id",audit).query(String.class).optional();
        requireManager(actor,scope);
        if(row.isEmpty()&&event.isEmpty())return null;
        if(row.isEmpty()||event.isEmpty()||!ACTION.equals(event.get()))throw conflict();
        return row.get();
    }
    private static Proposal proposal(SchedulePeriod input,LocalDate first,LocalDate last){
        String teacher=input.teacherSubject()==null||input.teacherSubject().isBlank()?null:input.teacherSubject();
        String room=input.room()==null||input.room().isBlank()?null:input.room().strip();
        String key=room==null?null:room.toLowerCase(Locale.ROOT);
        if(key!=null&&key.length()>100)throw ReviewedManualTimetablePlacements.invalid();
        return new Proposal(input.subjectId(),input.weekday(),LocalTime.parse(input.startsAt()).toSecondOfDay()/60,
            LocalTime.parse(input.endsAt()).toSecondOfDay()/60,teacher,room,key,first,last);
    }
    private static void match(String actor,ManualTimetableScope scope,ManualTimetableRequest input,Proposal recorded){
        var expected=proposal(input.input(),recorded.first(),recorded.last());
        if(!recorded.equals(expected)||!fingerprint(actor,scope,input.operationId(),expected).equals(input.expectedFingerprint()))throw conflict();
    }
    private static ManualTimetableReceipt receipt(ManualTimetableScope scope,UUID operation,UUID period){
        return new ManualTimetableReceipt(scope.school(),scope.year(),scope.clazz(),scope.term(),operation,period);
    }
    private static MessageDigest framed(String domain,String actor,ManualTimetableScope scope,UUID nonce){
        try{
            MessageDigest digest=MessageDigest.getInstance("SHA-256");
            for(String value:new String[]{domain,actor,scope.school().toString(),scope.year().toString(),scope.clazz().toString(),
                scope.term().toString(),nonce.toString()})frame(digest,value);
            return digest;
        }catch(java.security.NoSuchAlgorithmException e){throw new IllegalStateException(e);}
    }
    private static void frame(MessageDigest digest,String value){
        if(value==null){digest.update(ByteBuffer.allocate(4).putInt(-1).array());return;}
        byte[] bytes=value.getBytes(StandardCharsets.UTF_8);
        digest.update(ByteBuffer.allocate(4).putInt(bytes.length).array());digest.update(bytes);
    }
    private static String fingerprint(String actor,ManualTimetableScope scope,UUID nonce,Proposal p){
        var digest=framed("eduverse:manual-timetable-review-v1",actor,scope,nonce);
        for(String value:new String[]{p.first().toString(),p.last().toString(),p.subject().toString(),Integer.toString(p.weekday()),
            Integer.toString(p.start()),Integer.toString(p.end()),p.teacher(),p.room(),p.roomKey()})frame(digest,value);
        return HexFormat.of().formatHex(digest.digest());
    }
    private static UUID derived(String domain,String actor,ManualTimetableScope scope,UUID nonce){
        byte[] hash=framed(domain,actor,scope,nonce).digest();
        hash[6]=(byte)((hash[6]&0x0f)|0x80);hash[8]=(byte)((hash[8]&0x3f)|0x80);
        var buffer=ByteBuffer.wrap(hash);return new UUID(buffer.getLong(),buffer.getLong());
    }
    static UUID periodId(String actor,ManualTimetableScope scope,UUID nonce){return derived("eduverse:manual-timetable-period-v1",actor,scope,nonce);}
    static UUID auditId(String actor,ManualTimetableScope scope,UUID nonce){return derived("eduverse:manual-timetable-audit-v1",actor,scope,nonce);}
    private static ResponseStatusException conflict(){return new ResponseStatusException(HttpStatus.CONFLICT);}
}
