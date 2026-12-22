package com.eduverse;

import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import jakarta.servlet.http.HttpServletRequest;
import java.io.ByteArrayOutputStream;
import java.io.DataOutputStream;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.time.OffsetDateTime;
import java.util.HashMap;
import java.util.HexFormat;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.dao.DuplicateKeyException;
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

/** Explicitly reviewed, recoverable staff intake; not a public form submission or enrollment. */
@RestController
@RequestMapping("/api/v1/schools/{school}/admission-pipelines/{pipeline}/staff-intake")
class ReviewedAdmissionIntakes {
    private final ReviewedAdmissionIntakeService intake;
    ReviewedAdmissionIntakes(ReviewedAdmissionIntakeService intake){this.intake=intake;}

    @GetMapping("/availability")
    ResponseEntity<ReviewedAdmissionIntakeAvailability> availability(@AuthenticationPrincipal Jwt jwt,
        @PathVariable String school,@PathVariable String pipeline,HttpServletRequest request){
        ReviewedAdmissionIntakeCodec.noQuery(request);
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(intake.availability(SchoolDirectory.subject(jwt),
            ReviewedAdmissionIntakeCodec.id(school),ReviewedAdmissionIntakeCodec.id(pipeline)));
    }
    @PostMapping("/review")
    ResponseEntity<ReviewedAdmissionIntakeReview> review(@AuthenticationPrincipal Jwt jwt,
        @PathVariable String school,@PathVariable String pipeline,@RequestBody ReviewedAdmissionIntakeInput input,HttpServletRequest request){
        ReviewedAdmissionIntakeCodec.noQuery(request);
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(intake.review(SchoolDirectory.subject(jwt),
            ReviewedAdmissionIntakeCodec.id(school),ReviewedAdmissionIntakeCodec.id(pipeline),input));
    }
    @PostMapping("/confirm")
    ResponseEntity<ReviewedAdmissionIntakeReceipt> confirm(@AuthenticationPrincipal Jwt jwt,
        @PathVariable String school,@PathVariable String pipeline,@RequestBody ReviewedAdmissionIntakeConfirmation input,HttpServletRequest request){
        ReviewedAdmissionIntakeCodec.noQuery(request);
        try{
            var result=intake.confirm(SchoolDirectory.subject(jwt),ReviewedAdmissionIntakeCodec.id(school),
                ReviewedAdmissionIntakeCodec.id(pipeline),input);
            return ResponseEntity.status(result.created()?HttpStatus.CREATED:HttpStatus.OK).cacheControl(CacheControl.noStore()).body(result.receipt());
        }catch(DuplicateKeyException conflict){throw new ResponseStatusException(HttpStatus.CONFLICT);}
    }
    @GetMapping("/receipts/{operation}")
    ResponseEntity<ReviewedAdmissionIntakeReceipt> receipt(@AuthenticationPrincipal Jwt jwt,
        @PathVariable String school,@PathVariable String pipeline,@PathVariable String operation,HttpServletRequest request){
        ReviewedAdmissionIntakeCodec.noQuery(request);
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(intake.receipt(SchoolDirectory.subject(jwt),
            ReviewedAdmissionIntakeCodec.id(school),ReviewedAdmissionIntakeCodec.id(pipeline),ReviewedAdmissionIntakeCodec.operation(operation)));
    }
}
@JsonDeserialize(using=ReviewedAdmissionIntakeCodec.Review.class)
record ReviewedAdmissionIntakeInput(String reference,String applicantName){}
@JsonDeserialize(using=ReviewedAdmissionIntakeCodec.Confirm.class)
record ReviewedAdmissionIntakeConfirmation(String reference,String applicantName,String expectedFingerprint,UUID operationId){}
record ReviewedAdmissionIntakeAvailability(UUID schoolId,UUID pipelineId,String entryStage,String entryStageLabel){}
record ReviewedAdmissionIntakeReview(UUID schoolId,UUID pipelineId,String pipelineLabel,String entryStage,String entryStageLabel,
    String reference,String applicantName,String expectedFingerprint,UUID operationId){}
record ReviewedAdmissionIntakeReceipt(UUID schoolId,UUID pipelineId,UUID caseId,String recordedEntryStage,long recordedRevision,UUID operationId){}
record ReviewedAdmissionIntakeResult(boolean created,ReviewedAdmissionIntakeReceipt receipt){}

final class ReviewedAdmissionIntakeCodec{
    private ReviewedAdmissionIntakeCodec(){}
    private static final Set<String> REVIEW=Set.of("reference","applicantName");
    private static final Set<String> CONFIRM=Set.of("reference","applicantName","expectedFingerprint","operationId");
    static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST);}
    static UUID id(String raw){
        if(raw==null||raw.length()!=36)throw invalid();
        try{UUID id=UUID.fromString(raw);if(!id.toString().equals(raw)||id.equals(new UUID(0,0)))throw invalid();return id;}
        catch(IllegalArgumentException bad){throw invalid();}
    }
    static UUID operation(String raw){
        UUID nonce=id(raw);
        if(nonce.version()!=4||nonce.variant()!=2)throw invalid();
        return nonce;
    }
    static ReviewedAdmissionIntakeInput input(String reference,String name){
        if(reference==null||!reference.matches("[A-Za-z0-9][A-Za-z0-9._-]{0,39}")||name==null||name.length()>160||
            name.codePoints().anyMatch(cp->Character.isISOControl(cp)||Character.getType(cp)==Character.SURROGATE))throw invalid();
        String normalized=name.strip();
        if(normalized.isBlank())throw invalid();
        return new ReviewedAdmissionIntakeInput(reference,normalized);
    }
    static void noQuery(HttpServletRequest request){
        if(request.getQueryString()!=null||!request.getParameterMap().isEmpty())throw invalid();
    }
    private static Map<String,String> fields(JsonParser p,DeserializationContext c,Set<String> expected)throws IOException{
        if(p.currentToken()!=JsonToken.START_OBJECT)return malformed(c);
        var f=new HashMap<String,String>();
        while(p.nextToken()!=JsonToken.END_OBJECT){
            if(p.currentToken()!=JsonToken.FIELD_NAME||f.size()>=expected.size())return malformed(c);
            String key=p.currentName();
            if(!expected.contains(key)||f.containsKey(key)||p.nextToken()!=JsonToken.VALUE_STRING)return malformed(c);
            f.put(key,p.getText());
        }
        if(!f.keySet().equals(expected)||p.nextToken()!=null)return malformed(c);
        return f;
    }
    static class Review extends JsonDeserializer<ReviewedAdmissionIntakeInput>{
        @Override public ReviewedAdmissionIntakeInput deserialize(JsonParser p,DeserializationContext c)throws IOException{
            var f=fields(p,c,REVIEW);return input(f.get("reference"),f.get("applicantName"));
        }
    }
    static class Confirm extends JsonDeserializer<ReviewedAdmissionIntakeConfirmation>{
        @Override public ReviewedAdmissionIntakeConfirmation deserialize(JsonParser p,DeserializationContext c)throws IOException{
            var f=fields(p,c,CONFIRM);var input=input(f.get("reference"),f.get("applicantName"));
            if(!f.get("expectedFingerprint").matches("[a-f0-9]{64}"))return malformed(c);
            return new ReviewedAdmissionIntakeConfirmation(input.reference(),input.applicantName(),f.get("expectedFingerprint"),operation(f.get("operationId")));
        }
    }
    private static <T>T malformed(DeserializationContext c)throws IOException{
        return c.reportInputMismatch(ReviewedAdmissionIntakeConfirmation.class,"Expected exact reviewed staff intake");
    }
}

@Service
class ReviewedAdmissionIntakeService {
    static final String ACTION="admissions.case.created";
    @Value("${eduverse.admissions.reviewed-intake-enabled:false}") private boolean enabled;
    private final JdbcClient db;
    private final SchoolService schools;
    ReviewedAdmissionIntakeService(JdbcClient db,SchoolService schools){this.db=db;this.schools=schools;}
    private record Entry(UUID pipelineId,String pipelineLabel,OffsetDateTime createdAt,String stageKey,String stageLabel,int sortOrder){}
    private record StoredCase(UUID id,UUID pipelineId,String reference,String applicantName,String stageKey,long revision){}

    @Transactional(isolation=Isolation.READ_COMMITTED)
    ReviewedAdmissionIntakeAvailability availability(String actor,UUID school,UUID pipeline){
        authority(actor,school);
        var exact=entry(school,pipeline);
        if(!entry(school,pipeline).equals(exact))throw conflict();
        authority(actor,school);
        return new ReviewedAdmissionIntakeAvailability(school,pipeline,exact.stageKey(),exact.stageLabel());
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    ReviewedAdmissionIntakeReview review(String actor,UUID school,UUID pipeline,ReviewedAdmissionIntakeInput input){
        authority(actor,school);
        var exact=ReviewedAdmissionIntakeCodec.input(input.reference(),input.applicantName());
        lockReference(school,exact.reference());
        authority(actor,school);
        var entry=entry(school,pipeline);
        if(referenceExists(school,exact.reference()))throw conflict();
        // The opaque operation is independent of applicant fields: visible
        // redacted audit IDs must not act as offline PII-guess verifiers.
        UUID operation=UUID.randomUUID();
        String fingerprint=fingerprint(actor,school,entry,exact,operation);
        var proof=new ReviewedAdmissionIntakeReview(school,pipeline,entry.pipelineLabel(),entry.stageKey(),entry.stageLabel(),
            exact.reference(),exact.applicantName(),fingerprint,operation);
        if(!entry(school,pipeline).equals(entry)||referenceExists(school,exact.reference()))throw conflict();
        authority(actor,school);
        return proof;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    ReviewedAdmissionIntakeResult confirm(String actor,UUID school,UUID pipeline,ReviewedAdmissionIntakeConfirmation input){
        authority(actor,school);
        var exact=ReviewedAdmissionIntakeCodec.input(input.reference(),input.applicantName());
        lockReference(school,exact.reference());
        authority(actor,school);
        var entry=entry(school,pipeline);
        UUID operation=ReviewedAdmissionIntakeCodec.operation(input.operationId().toString());
        String fingerprint=fingerprint(actor,school,entry,exact,operation);
        if(!fingerprint.equals(input.expectedFingerprint()))throw conflict();
        UUID destination=destination(actor,school,pipeline,operation),marker=marker(actor,school,pipeline,operation);
        boolean hasCase=stored(school,destination).isPresent(),hasMarker=auditAction(school,marker).isPresent();
        if(hasCase||hasMarker){
            if(!hasCase||!hasMarker)throw conflict();
            return new ReviewedAdmissionIntakeResult(false,recorded(actor,school,pipeline,operation,entry,exact));
        }
        if(referenceExists(school,exact.reference()))throw conflict();
        // Same immutable entry, reference validation and native inserts as
        // AdmissionCaseService.create. No public form submission, applicant
        // account, document, decision, enrollment or other side effect.
        db.sql("""
            insert into admission_case(school_id,id,pipeline_id,reference,applicant_name,stage_key)
            values(:school,:id,:pipeline,:reference,:name,:stage)
            """).param("school",school).param("id",destination).param("pipeline",pipeline)
            .param("reference",exact.reference()).param("name",exact.applicantName()).param("stage",entry.stageKey()).update();
        db.sql("""
            insert into admission_case_history(school_id,case_id,revision,actor_subject,previous_stage,next_stage)
            values(:school,:case,0,:actor,null,:stage)
            """).param("school",school).param("case",destination).param("actor",actor).param("stage",entry.stageKey()).update();
        db.sql("insert into audit_event(id,school_id,actor_subject,action,resource_id) values(:id,:school,:actor,:action,:case)")
            .param("id",marker).param("school",school).param("actor",actor).param("action",ACTION).param("case",destination).update();
        var current=stored(school,destination).orElseThrow(ReviewedAdmissionIntakeService::conflict);
        if(current.revision()!=0||!current.stageKey().equals(entry.stageKey()))throw conflict();
        // All waits (entry FK, reference uniqueness, history and creation
        // audit) occurred before the current-authority/immutable proof.
        return new ReviewedAdmissionIntakeResult(true,recorded(actor,school,pipeline,operation,entry,exact));
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    ReviewedAdmissionIntakeReceipt receipt(String actor,UUID school,UUID pipeline,UUID operation){
        authority(actor,school);
        var entry=entry(school,pipeline);
        ReviewedAdmissionIntakeCodec.operation(operation.toString());
        UUID destination=destination(actor,school,pipeline,operation),marker=marker(actor,school,pipeline,operation);
        boolean hasCase=stored(school,destination).isPresent(),hasMarker=auditAction(school,marker).isPresent();
        if(!hasCase&&!hasMarker)throw notFound();
        if(!hasCase||!hasMarker)throw conflict();
        return recorded(actor,school,pipeline,operation,entry,null);
    }

    private ReviewedAdmissionIntakeReceipt recorded(String actor,UUID school,UUID pipeline,UUID operation,Entry entry,ReviewedAdmissionIntakeInput expectedInput){
        UUID destination=destination(actor,school,pipeline,operation),marker=marker(actor,school,pipeline,operation);
        var row=stored(school,destination).orElseThrow(ReviewedAdmissionIntakeService::notFound);
        var actual=storedInput(row);
        if(expectedInput!=null&&!expectedInput.equals(actual))throw conflict();
        if(!row.id().equals(destination)||!row.pipelineId().equals(pipeline)||
            !auditAction(school,marker).filter(ACTION::equals).isPresent()||
            !db.sql("""
                select exists(select 1 from admission_case_history where school_id=:school and case_id=:case
                    and revision=0 and actor_subject=:actor and previous_stage is null and next_stage=:entry)
                """).param("school",school).param("case",destination).param("actor",actor).param("entry",entry.stageKey()).query(Boolean.class).single())
            throw notFound();
        if(!entry(school,pipeline).equals(entry))throw conflict();
        // The case may subsequently advance; only its immutable identity,
        // original intake and creation evidence are certified, not its stage.
        var latest=stored(school,destination).orElseThrow(ReviewedAdmissionIntakeService::notFound);
        if(!latest.pipelineId().equals(row.pipelineId())||!storedInput(latest).equals(storedInput(row)))throw conflict();
        authority(actor,school);
        return new ReviewedAdmissionIntakeReceipt(school,pipeline,destination,entry.stageKey(),0,operation);
    }
    private static ReviewedAdmissionIntakeInput storedInput(StoredCase row){
        try{
            var exact=ReviewedAdmissionIntakeCodec.input(row.reference(),row.applicantName());
            if(!exact.applicantName().equals(row.applicantName()))throw notFound();
            return exact;
        }catch(ResponseStatusException malformed){throw notFound();}
    }
    private Entry entry(UUID school,UUID pipeline){
        return db.sql("""
            select p.id pipeline_id,p.label pipeline_label,p.created_at,s.stage_key,s.label stage_label,s.sort_order
            from admission_pipeline p join admission_stage s on s.school_id=p.school_id and s.pipeline_id=p.id
            where p.school_id=:school and p.id=:pipeline and s.entry_point and s.outcome='OPEN'
            """).param("school",school).param("pipeline",pipeline).query(Entry.class).optional()
            .orElseThrow(ReviewedAdmissionIntakeService::notFound);
    }
    private java.util.Optional<StoredCase> stored(UUID school,UUID id){
        return db.sql("select id,pipeline_id,reference,applicant_name,stage_key,revision from admission_case where school_id=:school and id=:id")
            .param("school",school).param("id",id).query(StoredCase.class).optional();
    }
    private boolean referenceExists(UUID school,String reference){
        return db.sql("select exists(select 1 from admission_case where school_id=:school and reference=:reference)")
            .param("school",school).param("reference",reference).query(Boolean.class).single();
    }
    private java.util.Optional<String> auditAction(UUID school,UUID id){
        return db.sql("select action from audit_event where school_id=:school and id=:id").param("school",school).param("id",id)
            .query(String.class).optional();
    }
    private void authority(String actor,UUID school){
        if(!enabled)throw notFound();
        if(actor.codePoints().anyMatch(cp->cp==0||Character.getType(cp)==Character.SURROGATE))
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED);
        schools.scope(school);
        boolean allowed=db.sql("""
            select exists(select 1 from school_membership m join school s on s.id=m.school_id and s.active
                where m.school_id=:school and m.subject=:actor and m.active and (
                    select count(distinct rp.permission) from membership_role mr
                    join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                    left join school_module_catalog mod on mod.module_key=split_part(rp.permission,'.',1)
                    left join school_module_setting pref on pref.school_id=mr.school_id and pref.module_key=mod.module_key
                    where mr.school_id=m.school_id and mr.subject=m.subject
                        and rp.permission in ('admissions.read','admissions.intake')
                        and coalesce(pref.enabled,mod.default_enabled,true)
                )=2)
            """).param("school",school).param("actor",actor).query(Boolean.class).single();
        if(!allowed)throw new ResponseStatusException(HttpStatus.FORBIDDEN);
    }
    private void lockReference(UUID school,String reference){
        // No applicant name or raw reference in the lock key or SQL activity.
        String key=HexFormat.of().formatHex(digest("reference-lock","",school,new UUID(0,0),out->field(out,reference)));
        db.sql("select 1 from (select pg_advisory_xact_lock(hashtextextended(:key,0))) as admission_intake_lock")
            .param("key","eduverse:staff-intake:"+key).query(Integer.class).single();
    }
    private static String fingerprint(String actor,UUID school,Entry entry,ReviewedAdmissionIntakeInput input,UUID operation){
        return HexFormat.of().formatHex(digest("review",actor,school,entry.pipelineId(),out->{
            field(out,entry.pipelineLabel());field(out,entry.createdAt().toInstant().toString());
            field(out,entry.stageKey());field(out,entry.stageLabel());out.writeInt(entry.sortOrder());
            field(out,operation.toString());field(out,input.reference());field(out,input.applicantName());
        }));
    }
    static UUID destination(String actor,UUID school,UUID pipeline,UUID op){return derived("destination",actor,school,pipeline,op.toString());}
    static UUID marker(String actor,UUID school,UUID pipeline,UUID op){return derived("creation-audit",actor,school,pipeline,op.toString());}
    private static UUID derived(String kind,String actor,UUID school,UUID pipeline,String value){
        byte[] d=digest(kind,actor,school,pipeline,out->field(out,value));
        d[6]=(byte)((d[6]&15)|128);d[8]=(byte)((d[8]&63)|128);
        var b=ByteBuffer.wrap(d);return new UUID(b.getLong(),b.getLong());
    }
    private interface Fields{void write(DataOutputStream out)throws IOException;}
    private static byte[] digest(String kind,String actor,UUID school,UUID pipeline,Fields fields){
        try{
            var bytes=new ByteArrayOutputStream();
            try(var out=new DataOutputStream(bytes)){
                field(out,"eduverse-reviewed-staff-intake-v1:"+kind);field(out,actor);field(out,school.toString());
                field(out,pipeline.toString());fields.write(out);
            }
            return MessageDigest.getInstance("SHA-256").digest(bytes.toByteArray());
        }catch(IOException|java.security.NoSuchAlgorithmException impossible){throw new IllegalStateException(impossible);}
    }
    private static void field(DataOutputStream out,String value)throws IOException{
        if(value.codePoints().anyMatch(cp->cp==0||Character.getType(cp)==Character.SURROGATE))throw conflict();
        byte[] b=value.getBytes(StandardCharsets.UTF_8);out.writeInt(b.length);out.write(b);
    }
    private static ResponseStatusException notFound(){return new ResponseStatusException(HttpStatus.NOT_FOUND);}
    private static ResponseStatusException conflict(){return new ResponseStatusException(HttpStatus.CONFLICT);}
}
