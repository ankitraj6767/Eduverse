package com.eduverse;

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
import java.time.DateTimeException;
import java.time.LocalDate;
import java.util.HashSet;
import java.util.HexFormat;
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
@RequestMapping("/api/v1/schools/{school}/academic-years/{year}/classes/{cls}/homework/reviewed-creation")
class ReviewedHomeworkCreations {
    private final ReviewedHomeworkCreationService service;
    ReviewedHomeworkCreations(ReviewedHomeworkCreationService service){this.service=service;}

    @PostMapping(value="/review",consumes=MediaType.APPLICATION_JSON_VALUE)
    ResponseEntity<HomeworkCreationReview> review(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,
        @PathVariable String year,@PathVariable String cls,@RequestBody HomeworkCreationRequest body,HttpServletRequest request){
        noQuery(request);
        if(body.operationId()!=null||body.expectedFingerprint()!=null)throw invalid();
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(service.review(actor(jwt),scope(school,year,cls),body.input()));
    }

    @PostMapping(value="/confirm",consumes=MediaType.APPLICATION_JSON_VALUE)
    ResponseEntity<HomeworkCreationReceipt> confirm(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,
        @PathVariable String year,@PathVariable String cls,@RequestBody HomeworkCreationRequest body,HttpServletRequest request){
        noQuery(request);
        if(body.operationId()==null||body.expectedFingerprint()==null)throw invalid();
        var result=service.confirm(actor(jwt),scope(school,year,cls),body);
        return ResponseEntity.status(result.created()?HttpStatus.CREATED:HttpStatus.OK).cacheControl(CacheControl.noStore()).body(result.receipt());
    }

    @GetMapping("/receipts/{operation}")
    ResponseEntity<HomeworkCreationReceipt> receipt(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,
        @PathVariable String year,@PathVariable String cls,@PathVariable String operation,HttpServletRequest request){
        noQuery(request);
        if(request.getContentLengthLong()>0||request.getHeader("Transfer-Encoding")!=null)throw invalid();
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(service.receipt(actor(jwt),scope(school,year,cls),nonce(operation)));
    }

    private static void noQuery(HttpServletRequest request){
        if(request.getQueryString()!=null||!request.getParameterMap().isEmpty())throw invalid();
    }
    private static HomeworkCreationScope scope(String school,String year,String cls){
        return new HomeworkCreationScope(id(school),id(year),id(cls));
    }
    private static String actor(Jwt jwt){
        String actor=SchoolDirectory.subject(jwt);
        if(actor.codePoints().anyMatch(cp->cp==0||Character.getType(cp)==Character.SURROGATE))
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED);
        return actor;
    }
    static UUID id(String value){
        if(value==null||value.length()!=36)throw invalid();
        try{
            UUID result=UUID.fromString(value);
            if(!result.toString().equals(value)||(result.getMostSignificantBits()==0&&result.getLeastSignificantBits()==0))throw invalid();
            return result;
        }catch(IllegalArgumentException malformed){throw invalid();}
    }
    static UUID nonce(String value){
        UUID id=id(value);if(id.version()!=4||id.variant()!=2)throw invalid();return id;
    }
    private static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST);}
}

record HomeworkCreationScope(UUID school,UUID year,UUID cls){}
@JsonDeserialize(using=HomeworkCreationRequest.Decode.class)
record HomeworkCreationRequest(NewHomework input,UUID operationId,String expectedFingerprint){
    @Override public String toString(){return "HomeworkCreationRequest";}
    static class Decode extends JsonDeserializer<HomeworkCreationRequest>{
        @Override public HomeworkCreationRequest deserialize(JsonParser parser,DeserializationContext context)throws IOException{
            if(parser.currentToken()!=JsonToken.START_OBJECT)return bad(context);
            UUID term=null,subject=null,operation=null;
            String title=null,instructions=null,fingerprint=null;
            LocalDate due=null;
            var seen=new HashSet<String>();
            while(parser.nextToken()!=JsonToken.END_OBJECT){
                if(parser.currentToken()!=JsonToken.FIELD_NAME)return bad(context);
                String key=parser.currentName();
                if(!seen.add(key)||seen.size()>7||parser.nextToken()!=JsonToken.VALUE_STRING)return bad(context);
                String value=parser.getText();
                switch(key){
                    case "termId" -> term=ReviewedHomeworkCreations.id(value);
                    case "subjectId" -> subject=ReviewedHomeworkCreations.id(value);
                    case "title","instructions" -> {
                        if(value.length()>(key.equals("title")?140:4000)||value.isBlank()||
                            value.codePoints().anyMatch(cp->cp==0||Character.getType(cp)==Character.SURROGATE))return bad(context);
                        if(key.equals("title"))title=value.strip();else instructions=value.strip();
                    }
                    case "dueOn" -> {
                        if(!value.matches("[0-9]{4}-[0-9]{2}-[0-9]{2}"))return bad(context);
                        try{due=LocalDate.parse(value);if(due.getYear()<1)return bad(context);}
                        catch(DateTimeException malformed){return bad(context);}
                    }
                    case "operationId" -> operation=ReviewedHomeworkCreations.nonce(value);
                    case "expectedFingerprint" -> {
                        if(!value.matches("[0-9a-f]{64}"))return bad(context);fingerprint=value;
                    }
                    default -> {return bad(context);}
                }
            }
            if(term==null||subject==null||title==null||instructions==null||due==null||
                (operation==null)!=(fingerprint==null)||parser.nextToken()!=null)return bad(context);
            return new HomeworkCreationRequest(new NewHomework(term,subject,title,instructions,due),operation,fingerprint);
        }
        private static <T>T bad(DeserializationContext context)throws IOException{
            return context.reportInputMismatch(HomeworkCreationRequest.class,"Expected exact reviewed homework draft inputs");
        }
    }
}

record HomeworkCreationReview(UUID schoolId,UUID yearId,UUID classId,UUID termId,UUID subjectId,
    LocalDate termStartsOn,LocalDate termEndsOn,LocalDate dueOn,String title,String instructions,
    UUID operationId,String expectedFingerprint){
    @Override public String toString(){return "HomeworkCreationReview";}
}
record HomeworkCreationReceipt(UUID schoolId,UUID yearId,UUID classId,UUID operationId,UUID homeworkId,String intentFingerprint){}
record HomeworkCreationResult(boolean created,HomeworkCreationReceipt receipt){}

@Service
class ReviewedHomeworkCreationService {
    private static final String ACTION="academic.homework.created";
    private final JdbcClient db;
    private final HomeworkService homework;
    ReviewedHomeworkCreationService(JdbcClient db,HomeworkService homework){this.db=db;this.homework=homework;}

    private record Proposal(UUID term,UUID subject,LocalDate due,String title,String instructions){
        @Override public String toString(){return "HomeworkCreationProposal";}
        static Proposal of(NewHomework input){return new Proposal(input.termId(),input.subjectId(),input.dueOn(),input.title().strip(),input.instructions().strip());}
    }

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    HomeworkCreationReview review(String actor,HomeworkCreationScope scope,NewHomework input){
        begin(actor,scope);
        var term=homework.reviewCreateContext(actor,scope.school(),scope.year(),scope.cls(),input);
        var intent=Proposal.of(input);UUID operation=UUID.randomUUID();
        // The term window is an observation, not part of immutable intent
        // or a claim that a later confirmation still has the same dates.
        require(actor,scope);
        return new HomeworkCreationReview(scope.school(),scope.year(),scope.cls(),intent.term(),intent.subject(),
            term.startsOn(),term.endsOn(),intent.due(),intent.title(),intent.instructions(),
            operation,fingerprint(actor,scope,operation,intent));
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    HomeworkCreationResult confirm(String actor,HomeworkCreationScope scope,HomeworkCreationRequest request){
        require(actor,scope);
        UUID operation=request.operationId(),id=homeworkId(actor,scope,operation),audit=auditId(actor,scope,operation);
        // Operation lock precedes any class key or homework row access.
        lock(id,false);
        begin(actor,scope);
        var intent=Proposal.of(request.input());
        String proof=fingerprint(actor,scope,operation,intent);
        if(!proof.equals(request.expectedFingerprint()))throw conflict();
        var prior=recorded(actor,scope,id,audit);
        if(prior!=null){
            // Replays concern the exact immutable recorded creation only,
            // independent of later publication state or term-date changes.
            if(!prior.equals(intent))throw conflict();
            return new HomeworkCreationResult(false,receipt(scope,operation,id,proof));
        }
        try{
            homework.createWithIds(actor,scope.school(),scope.year(),scope.cls(),request.input(),id,audit);
        }catch(DuplicateKeyException collision){throw conflict();}
        var saved=recorded(actor,scope,id,audit);
        if(saved==null||!saved.equals(intent))throw conflict();
        homework.observeCreateContext(actor,scope.school(),scope.year(),scope.cls(),request.input());
        return new HomeworkCreationResult(true,receipt(scope,operation,id,proof));
    }

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    HomeworkCreationReceipt receipt(String actor,HomeworkCreationScope scope,UUID operation){
        require(actor,scope);
        UUID id=homeworkId(actor,scope,operation);
        lock(id,true);
        begin(actor,scope);
        var saved=recorded(actor,scope,id,auditId(actor,scope,operation));
        if(saved==null)throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        return receipt(scope,operation,id,fingerprint(actor,scope,operation,saved));
    }

    private void require(String actor,HomeworkCreationScope scope){homework.requireCreateEntry(actor,scope.school(),scope.year(),scope.cls());}
    private void begin(String actor,HomeworkCreationScope scope){homework.beginCreate(actor,scope.school(),scope.year(),scope.cls());}
    private void lock(UUID item,boolean shared){
        String operation=shared?"pg_advisory_xact_lock_shared":"pg_advisory_xact_lock";
        db.sql("select 1 from (select "+operation+"(hashtextextended(:key,0))) as homework_creation_lock")
            .param("key","eduverse:homework-creation-operation:"+item).query(Integer.class).single();
    }
    private Proposal recorded(String actor,HomeworkCreationScope scope,UUID item,UUID audit){
        var row=db.sql("""
            select term_id,subject_id,due_on,title,instructions from class_homework
            where school_id=:school and year_id=:year and class_id=:class and id=:item
            """).param("school",scope.school()).param("year",scope.year()).param("class",scope.cls()).param("item",item)
            .query((r,n)->new Proposal(r.getObject("term_id",UUID.class),r.getObject("subject_id",UUID.class),
                r.getObject("due_on",LocalDate.class),r.getString("title"),r.getString("instructions"))).optional();
        // Existing V43 grants expose only action, not arbitrary audit payload.
        var marker=db.sql("select action from audit_event where school_id=:school and id=:audit")
            .param("school",scope.school()).param("audit",audit).query(String.class).optional();
        require(actor,scope);
        if(row.isEmpty()&&marker.isEmpty())return null;
        if(row.isEmpty()||marker.isEmpty()||!ACTION.equals(marker.get()))throw conflict();
        return row.get();
    }
    private static HomeworkCreationReceipt receipt(HomeworkCreationScope scope,UUID operation,UUID item,String fingerprint){
        return new HomeworkCreationReceipt(scope.school(),scope.year(),scope.cls(),operation,item,fingerprint);
    }
    private static MessageDigest framed(String domain,String actor,HomeworkCreationScope scope,UUID operation){
        try{
            var digest=MessageDigest.getInstance("SHA-256");
            for(String value:new String[]{domain,actor,scope.school().toString(),scope.year().toString(),scope.cls().toString(),operation.toString()})
                frame(digest,value);
            return digest;
        }catch(java.security.NoSuchAlgorithmException unavailable){throw new IllegalStateException(unavailable);}
    }
    private static void frame(MessageDigest digest,String value){
        byte[] bytes=value.getBytes(StandardCharsets.UTF_8);
        digest.update(ByteBuffer.allocate(4).putInt(bytes.length).array());digest.update(bytes);
    }
    private static String fingerprint(String actor,HomeworkCreationScope scope,UUID operation,Proposal intent){
        var digest=framed("eduverse:homework-creation-intent-v1",actor,scope,operation);
        for(String value:new String[]{intent.term().toString(),intent.subject().toString(),intent.due().toString(),intent.title(),intent.instructions()})
            frame(digest,value);
        return HexFormat.of().formatHex(digest.digest());
    }
    private static UUID derived(String domain,String actor,HomeworkCreationScope scope,UUID operation){
        byte[] hash=framed(domain,actor,scope,operation).digest();
        hash[6]=(byte)((hash[6]&0x0f)|0x80);hash[8]=(byte)((hash[8]&0x3f)|0x80);
        var buffer=ByteBuffer.wrap(hash);return new UUID(buffer.getLong(),buffer.getLong());
    }
    static UUID homeworkId(String actor,HomeworkCreationScope scope,UUID operation){return derived("eduverse:homework-creation-row-v1",actor,scope,operation);}
    static UUID auditId(String actor,HomeworkCreationScope scope,UUID operation){return derived("eduverse:homework-creation-audit-v1",actor,scope,operation);}
    private static ResponseStatusException conflict(){return new ResponseStatusException(HttpStatus.CONFLICT);}
}
