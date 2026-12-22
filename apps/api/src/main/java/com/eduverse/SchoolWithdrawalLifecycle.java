package com.eduverse;

import com.fasterxml.jackson.annotation.JsonInclude;
import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.databind.ObjectMapper;
import jakarta.servlet.http.HttpServletRequest;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.charset.CodingErrorAction;
import java.nio.charset.StandardCharsets;
import java.time.DateTimeException;
import java.time.LocalDate;
import java.util.HashMap;
import java.util.Map;
import java.util.UUID;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.ProblemDetail;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

/**
 * Separate opt-in route only. No new catalog grant, module setting, V127 ACL
 * or deployment activation. The internal service independently requires its
 * lifecycle and cross-domain assertions and current exact action authority.
 */
@RestController
@ConditionalOnProperty(name="eduverse.withdrawal.lifecycle-routes-enabled",havingValue="true")
@RequestMapping({
    "/api/v1/schools/{school}/students/{student}/withdrawal-intents",
    "/api/v1/schools/{school}/academic-years/{year}/classes/{classId}/students/{student}/withdrawal-intents"
})
class SchoolWithdrawalLifecycle {
    private final SchoolWithdrawalLifecycleService service;
    private final ObjectMapper json;
    SchoolWithdrawalLifecycle(SchoolWithdrawalLifecycleService service,ObjectMapper json){this.service=service;this.json=json;}

    @PostMapping(consumes=MediaType.APPLICATION_JSON_VALUE,produces=MediaType.APPLICATION_JSON_VALUE)
    ResponseEntity<WithdrawalIntentView> draft(@AuthenticationPrincipal Jwt jwt,@PathVariable("school") String school,
            @PathVariable("student") String student,@PathVariable(name="year",required=false) String year,
            @PathVariable(name="classId",required=false) String clazz,HttpServletRequest request){
        var actor=actor(jwt);
        var scope=scope(school,student,year,clazz);
        var body=WithdrawalRequest.read(json,request,Map.of("effectiveOn",JsonToken.VALUE_STRING));
        return response(HttpStatus.CREATED,WithdrawalIntentView.of(service.draft(actor,scope,date((String)body.get("effectiveOn")))));
    }

    @PostMapping(path="/{intent}/revisions",consumes=MediaType.APPLICATION_JSON_VALUE,produces=MediaType.APPLICATION_JSON_VALUE)
    ResponseEntity<WithdrawalIntentView> revise(@AuthenticationPrincipal Jwt jwt,@PathVariable("school") String school,
            @PathVariable("student") String student,@PathVariable(name="year",required=false) String year,
            @PathVariable(name="classId",required=false) String clazz,@PathVariable("intent") String intent,HttpServletRequest request){
        var actor=actor(jwt);
        var scope=scope(school,student,year,clazz);
        UUID id=id(intent);
        var body=WithdrawalRequest.read(json,request,Map.of("effectiveOn",JsonToken.VALUE_STRING,"expectedRevision",JsonToken.VALUE_NUMBER_INT));
        long revision=(Long)body.get("expectedRevision");
        if(revision>=WithdrawalRequest.MAX_REVISION)throw invalid();
        return response(HttpStatus.CREATED,WithdrawalIntentView.of(service.revise(actor,scope,id,revision,date((String)body.get("effectiveOn")))));
    }

    @GetMapping(path="/{intent}/review",produces=MediaType.APPLICATION_JSON_VALUE)
    ResponseEntity<WithdrawalReviewerView> review(@AuthenticationPrincipal Jwt jwt,@PathVariable("school") String school,
            @PathVariable("student") String student,@PathVariable(name="year",required=false) String year,
            @PathVariable(name="classId",required=false) String clazz,@PathVariable("intent") String intent,HttpServletRequest request){
        var actor=actor(jwt);
        WithdrawalRequest.noQuery(request);
        if(request.getContentLengthLong()>0||request.getHeader("Transfer-Encoding")!=null)throw invalid();
        // Reviewer only, exact known intent. The service returns no approved,
        // stale, self-authored or unresolved scope as a fresh proof.
        var review=service.reviewForApproval(actor,scope(school,student,year,clazz),id(intent));
        return response(HttpStatus.OK,new WithdrawalReviewerView(WithdrawalIntentView.of(review),
            WithdrawalReviewFingerprint.fingerprint(actor,review)));
    }

    @PostMapping(path="/{intent}/approval",consumes=MediaType.APPLICATION_JSON_VALUE,produces=MediaType.APPLICATION_JSON_VALUE)
    ResponseEntity<WithdrawalReceiptView> approve(@AuthenticationPrincipal Jwt jwt,@PathVariable("school") String school,
            @PathVariable("student") String student,@PathVariable(name="year",required=false) String year,
            @PathVariable(name="classId",required=false) String clazz,@PathVariable("intent") String intent,HttpServletRequest request){
        var actor=actor(jwt);
        var scope=scope(school,student,year,clazz);
        UUID id=id(intent);
        var body=WithdrawalRequest.read(json,request,Map.of("expectedRevision",JsonToken.VALUE_NUMBER_INT,
            "fingerprint",JsonToken.VALUE_STRING,"confirmed",JsonToken.VALUE_TRUE));
        String fingerprint=(String)body.get("fingerprint");
        if(!fingerprint.matches("[0-9a-f]{64}"))throw invalid();
        var result=service.approveReviewed(actor,scope,id,(Long)body.get("expectedRevision"),fingerprint,true);
        var receipt=result.receipt();
        return response(result.created()?HttpStatus.CREATED:HttpStatus.OK,
            new WithdrawalReceiptView(WithdrawalIntentView.of(receipt.review()),receipt.approvalId(),receipt.approvedAt().toInstant().toString()));
    }

    @GetMapping(path="/current",produces=MediaType.APPLICATION_JSON_VALUE)
    ResponseEntity<WithdrawalIntentView> current(@AuthenticationPrincipal Jwt jwt,@PathVariable("school") String school,
            @PathVariable("student") String student,@PathVariable(name="year",required=false) String year,
            @PathVariable(name="classId",required=false) String clazz,HttpServletRequest request){
        var actor=actor(jwt);
        noGetInput(request);
        return response(HttpStatus.OK,WithdrawalIntentView.of(service.currentAuthoredIntent(actor,scope(school,student,year,clazz))));
    }

    @GetMapping(path="/{intent}/approval/{revision}",produces=MediaType.APPLICATION_JSON_VALUE)
    ResponseEntity<WithdrawalReceiptView> receipt(@AuthenticationPrincipal Jwt jwt,@PathVariable("school") String school,
            @PathVariable("student") String student,@PathVariable(name="year",required=false) String year,
            @PathVariable(name="classId",required=false) String clazz,@PathVariable("intent") String intent,
            @PathVariable("revision") String revision,HttpServletRequest request){
        var actor=actor(jwt);
        noGetInput(request);
        if(revision==null||!revision.matches("[1-9][0-9]{0,15}"))throw invalid();
        long value=Long.parseLong(revision);
        if(value>WithdrawalRequest.MAX_REVISION)throw invalid();
        var receipt=service.recordedApproval(actor,scope(school,student,year,clazz),id(intent),value);
        return response(HttpStatus.OK,new WithdrawalReceiptView(WithdrawalIntentView.of(receipt.review()),
            receipt.approvalId(),receipt.approvedAt().toInstant().toString()));
    }

    @GetMapping(path="/draft-availability")
    ResponseEntity<Void> availability(@AuthenticationPrincipal Jwt jwt,@PathVariable("school") String school,
            @PathVariable("student") String student,@PathVariable(name="year",required=false) String year,
            @PathVariable(name="classId",required=false) String clazz,HttpServletRequest request){
        var actor=actor(jwt);
        noGetInput(request);
        service.draftAvailability(actor,scope(school,student,year,clazz));
        return ResponseEntity.noContent().cacheControl(CacheControl.noStore()).build();
    }

    @GetMapping(path="/review-availability")
    ResponseEntity<Void> reviewAvailability(@AuthenticationPrincipal Jwt jwt,@PathVariable("school") String school,
            @PathVariable("student") String student,@PathVariable(name="year",required=false) String year,
            @PathVariable(name="classId",required=false) String clazz,HttpServletRequest request){
        var actor=actor(jwt);
        noGetInput(request);
        service.reviewAvailability(actor,scope(school,student,year,clazz));
        return ResponseEntity.noContent().cacheControl(CacheControl.noStore()).build();
    }

    private static void noGetInput(HttpServletRequest request){
        WithdrawalRequest.noQuery(request);
        if(request.getContentLengthLong()>0||request.getHeader("Transfer-Encoding")!=null)throw invalid();
    }

    private static String actor(Jwt jwt){
        if(jwt==null)throw new ResponseStatusException(HttpStatus.UNAUTHORIZED);
        var subject=SchoolDirectory.subject(jwt);
        if(subject.codePoints().anyMatch(cp->cp==0||Character.getType(cp)==Character.SURROGATE||Character.isISOControl(cp)))
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED);
        return subject;
    }
    private static WithdrawalScope scope(String school,String student,String year,String clazz){
        if((year==null)!=(clazz==null))throw invalid();
        return new WithdrawalScope(id(school),id(student),year==null?WithdrawalScopeKind.SCHOOL:WithdrawalScopeKind.PLACEMENT,
            year==null?null:id(year),clazz==null?null:id(clazz));
    }
    private static UUID id(String raw){
        if(raw==null||raw.length()!=36)throw invalid();
        try{
            UUID value=UUID.fromString(raw);
            if(!WithdrawalScope.validId(value)||!raw.equals(value.toString()))throw invalid();
            return value;
        }catch(IllegalArgumentException bad){throw invalid();}
    }
    private static LocalDate date(String raw){
        if(raw==null||!raw.matches("[0-9]{4}-[0-9]{2}-[0-9]{2}"))throw invalid();
        try{
            var value=LocalDate.parse(raw);
            if(value.getYear()<1||!value.toString().equals(raw))throw invalid();
            return value;
        }catch(DateTimeException bad){throw invalid();}
    }
    private static <T>ResponseEntity<T> response(HttpStatus status,T body){
        return ResponseEntity.status(status).cacheControl(CacheControl.noStore()).body(body);
    }
    @ExceptionHandler(ResponseStatusException.class)
    ResponseEntity<ProblemDetail> rejected(ResponseStatusException error){
        // Same generic status semantics as ApiErrors, with explicit private
        // no-store on mapped-action failures. Never include proof or input.
        return ResponseEntity.status(error.getStatusCode()).cacheControl(CacheControl.noStore())
            .body(ProblemDetail.forStatus(error.getStatusCode()));
    }
    static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST);}
}

/** Bounded exact request grammar; no generic DTO coercion or posted actor/scope. */
final class WithdrawalRequest {
    static final int MAX_BODY_BYTES=512;
    static final long MAX_REVISION=9007199254740991L;
    private WithdrawalRequest(){}
    static void noQuery(HttpServletRequest request){
        if(!request.getParameterMap().isEmpty())throw SchoolWithdrawalLifecycle.invalid();
    }
    static Map<String,Object> read(ObjectMapper json,HttpServletRequest request,Map<String,JsonToken> fields){
        noQuery(request);
        if(request.getContentLengthLong()>MAX_BODY_BYTES)throw tooLarge();
        if(request.getContentType()==null)throw new ResponseStatusException(HttpStatus.UNSUPPORTED_MEDIA_TYPE);
        try{
            var charset=MediaType.parseMediaType(request.getContentType()).getCharset();
            if(charset!=null&&!charset.equals(StandardCharsets.UTF_8))throw new ResponseStatusException(HttpStatus.UNSUPPORTED_MEDIA_TYPE);
        }catch(IllegalArgumentException bad){throw new ResponseStatusException(HttpStatus.UNSUPPORTED_MEDIA_TYPE);}
        try{
            byte[] raw=request.getInputStream().readNBytes(MAX_BODY_BYTES+1);
            if(raw.length>MAX_BODY_BYTES)throw tooLarge();
            String input=StandardCharsets.UTF_8.newDecoder().onMalformedInput(CodingErrorAction.REPORT)
                .onUnmappableCharacter(CodingErrorAction.REPORT).decode(ByteBuffer.wrap(raw)).toString();
            var values=new HashMap<String,Object>();
            try(JsonParser p=json.getFactory().createParser(input)){
                if(p.nextToken()!=JsonToken.START_OBJECT)throw SchoolWithdrawalLifecycle.invalid();
                while(p.nextToken()!=JsonToken.END_OBJECT){
                    if(p.currentToken()!=JsonToken.FIELD_NAME)throw SchoolWithdrawalLifecycle.invalid();
                    String field=p.currentName();
                    if(!fields.containsKey(field)||values.containsKey(field)||p.nextToken()!=fields.get(field))
                        throw SchoolWithdrawalLifecycle.invalid();
                    switch(p.currentToken()){
                        case VALUE_NUMBER_INT -> {
                            long value=p.getLongValue();
                            if(value<1||value>MAX_REVISION)throw SchoolWithdrawalLifecycle.invalid();
                            values.put(field,value);
                        }
                        case VALUE_STRING -> {
                            String value=p.getText();
                            if(value.length()>(field.equals("effectiveOn")?10:64))throw SchoolWithdrawalLifecycle.invalid();
                            values.put(field,value);
                        }
                        case VALUE_TRUE -> values.put(field,Boolean.TRUE);
                        default -> throw SchoolWithdrawalLifecycle.invalid();
                    }
                }
                if(!values.keySet().equals(fields.keySet())||p.nextToken()!=null)throw SchoolWithdrawalLifecycle.invalid();
            }
            return Map.copyOf(values);
        }catch(IOException bad){throw SchoolWithdrawalLifecycle.invalid();}
    }
    private static ResponseStatusException tooLarge(){return new ResponseStatusException(HttpStatus.PAYLOAD_TOO_LARGE);}
}

// Deliberately omit raw author/reviewer subjects, original recording time,
// unrelated learner records, and any "currently enrolled/withdrawn" assertion.
@JsonInclude(JsonInclude.Include.ALWAYS)
record WithdrawalIntentView(UUID schoolId,UUID studentId,WithdrawalScopeKind scope,UUID yearId,UUID classId,
        UUID intentId,long revision,String reviewedOn,String reviewedTimezone,String effectiveOn,String effectiveOnset){
    static WithdrawalIntentView of(WithdrawalReview review){
        var scope=review.scope();
        return new WithdrawalIntentView(scope.school(),scope.student(),scope.kind(),scope.year(),scope.clazz(),
            review.intentId(),review.revision(),review.reviewedOn().toString(),review.reviewedTimezone(),
            review.effectiveOn().toString(),review.effectiveOnset().toInstant().toString());
    }
}
record WithdrawalReviewerView(WithdrawalIntentView intent,String fingerprint){}
record WithdrawalReceiptView(WithdrawalIntentView intent,UUID approvalId,String approvedAt){}
