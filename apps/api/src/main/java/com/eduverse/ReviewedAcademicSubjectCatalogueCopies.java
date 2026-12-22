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
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HexFormat;
import java.util.List;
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

/** Review and explicitly copy only the existing subject catalogue into an empty next-year catalogue. */
@RestController
@RequestMapping("/api/v1/schools/{school}/academic-years/{source}/subject-catalogue-copy/{target}")
class ReviewedAcademicSubjectCatalogueCopies {
    private final ReviewedAcademicSubjectCatalogueCopyService copies;
    ReviewedAcademicSubjectCatalogueCopies(ReviewedAcademicSubjectCatalogueCopyService copies){this.copies=copies;}

    @GetMapping("/review")
    ResponseEntity<SubjectCatalogueCopyReview> review(@AuthenticationPrincipal Jwt jwt,
        @PathVariable String school,@PathVariable String source,@PathVariable String target,HttpServletRequest request){
        SubjectCatalogueCopyCodec.noQuery(request);
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(copies.review(SchoolDirectory.subject(jwt),
            scope(school,source,target)));
    }
    @PostMapping("/confirm")
    ResponseEntity<SubjectCatalogueCopyReceipt> copy(@AuthenticationPrincipal Jwt jwt,
        @PathVariable String school,@PathVariable String source,@PathVariable String target,
        @RequestBody SubjectCatalogueCopyConfirmation input,HttpServletRequest request){
        SubjectCatalogueCopyCodec.noQuery(request);
        try{
            var result=copies.copy(SchoolDirectory.subject(jwt),scope(school,source,target),input);
            return ResponseEntity.status(result.created()?HttpStatus.CREATED:HttpStatus.OK)
                .cacheControl(CacheControl.noStore()).body(result.receipt());
        }catch(DuplicateKeyException conflict){throw new ResponseStatusException(HttpStatus.CONFLICT);}
    }
    @GetMapping("/receipts/{operation}")
    ResponseEntity<SubjectCatalogueCopyReceipt> receipt(@AuthenticationPrincipal Jwt jwt,
        @PathVariable String school,@PathVariable String source,@PathVariable String target,@PathVariable String operation,
        @RequestParam String reviewedSchoolDay,@RequestParam String expectedFingerprint,HttpServletRequest request){
        if(request.getParameterMap().size()!=2||request.getParameterValues("reviewedSchoolDay").length!=1||
            request.getParameterValues("expectedFingerprint").length!=1)throw SubjectCatalogueCopyCodec.invalid();
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(copies.receipt(SchoolDirectory.subject(jwt),
            scope(school,source,target),SubjectCatalogueCopyCodec.confirmation(reviewedSchoolDay,expectedFingerprint,operation)));
    }
    private static SubjectCatalogueCopyScope scope(String school,String source,String target){
        return new SubjectCatalogueCopyScope(SubjectCatalogueCopyCodec.id(school),SubjectCatalogueCopyCodec.id(source),SubjectCatalogueCopyCodec.id(target));
    }
}
record SubjectCatalogueCopyScope(UUID school,UUID source,UUID target){}
record SubjectCatalogueCopyYear(UUID id,String label,LocalDate startsOn,LocalDate endsOn){}
record SubjectCatalogueCopySubject(UUID id,String code,String label){}
record SubjectCatalogueCopyReview(UUID schoolId,SubjectCatalogueCopyYear source,SubjectCatalogueCopyYear target,
    LocalDate reviewedSchoolDay,String expectedFingerprint,UUID operationId,List<SubjectCatalogueCopySubject> subjects){}
record SubjectCatalogueCopyRow(UUID sourceSubjectId,UUID generatedSubjectId,String code,String label){}
record SubjectCatalogueCopyReceipt(UUID schoolId,UUID sourceYearId,UUID targetYearId,LocalDate reviewedSchoolDay,
    String expectedFingerprint,UUID operationId,List<SubjectCatalogueCopyRow> recordedSubjects){}
record SubjectCatalogueCopyResult(boolean created,SubjectCatalogueCopyReceipt receipt){}
@JsonDeserialize(using=SubjectCatalogueCopyCodec.Confirm.class)
record SubjectCatalogueCopyConfirmation(LocalDate reviewedSchoolDay,String expectedFingerprint,UUID operationId){}

final class SubjectCatalogueCopyCodec {
    private SubjectCatalogueCopyCodec(){}
    static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST);}
    static UUID id(String raw){
        if(raw==null||raw.length()!=36)throw invalid();
        try{UUID id=UUID.fromString(raw);if(!id.toString().equals(raw)||id.equals(new UUID(0,0)))throw invalid();return id;}
        catch(IllegalArgumentException e){throw invalid();}
    }
    static SubjectCatalogueCopyConfirmation confirmation(String day,String fingerprint,String operation){
        if(day==null||!day.matches("(?!0000)[0-9]{4}-[0-9]{2}-[0-9]{2}")||
            fingerprint==null||!fingerprint.matches("[a-f0-9]{64}"))throw invalid();
        try{return new SubjectCatalogueCopyConfirmation(LocalDate.parse(day),fingerprint,id(operation));}
        catch(java.time.format.DateTimeParseException invalidDay){throw invalid();}
    }
    static void noQuery(HttpServletRequest request){
        if(request.getQueryString()!=null||!request.getParameterMap().isEmpty())throw invalid();
    }
    static class Confirm extends JsonDeserializer<SubjectCatalogueCopyConfirmation>{
        @Override public SubjectCatalogueCopyConfirmation deserialize(JsonParser p,DeserializationContext c)throws IOException{
            var expected=Set.of("reviewedSchoolDay","expectedFingerprint","operationId");
            if(p.currentToken()!=JsonToken.START_OBJECT)return malformed(c);
            var fields=new HashMap<String,String>();
            while(p.nextToken()!=JsonToken.END_OBJECT){
                if(p.currentToken()!=JsonToken.FIELD_NAME||fields.size()>=expected.size())return malformed(c);
                String key=p.currentName();
                if(!expected.contains(key)||fields.containsKey(key)||p.nextToken()!=JsonToken.VALUE_STRING)return malformed(c);
                fields.put(key,p.getText());
            }
            if(!fields.keySet().equals(expected)||p.nextToken()!=null)return malformed(c);
            return confirmation(fields.get("reviewedSchoolDay"),fields.get("expectedFingerprint"),fields.get("operationId"));
        }
        private static <T>T malformed(DeserializationContext c)throws IOException{
            return c.reportInputMismatch(SubjectCatalogueCopyConfirmation.class,"Expected exact subject catalogue confirmation");
        }
    }
}

@Service
class ReviewedAcademicSubjectCatalogueCopyService {
    static final int MAX_SUBJECTS=400;
    private static final String MODULE="academic_rollover",SUBJECT_CREATED="academic.subject.created",
        COPIED="academic.subject.catalogue-copied";
    @Value("${eduverse.academic-rollover.subject-catalogue-copy-enabled:false}") private boolean enabled;
    private final JdbcClient db;
    private final SchoolService schools;
    ReviewedAcademicSubjectCatalogueCopyService(JdbcClient db,SchoolService schools){this.db=db;this.schools=schools;}
    private record Clock(LocalDate schoolDay,String timezone){}
    private record Catalogue(SubjectCatalogueCopyYear source,SubjectCatalogueCopyYear target,List<SubjectCatalogueCopySubject> from,
        List<SubjectCatalogueCopySubject> to){}

    @Transactional(isolation=Isolation.READ_COMMITTED)
    SubjectCatalogueCopyReview review(String actor,SubjectCatalogueCopyScope scope){
        Clock clock=begin(actor,scope);
        var catalogue=catalogue(scope);
        requireNew(scope,catalogue,clock);
        String fingerprint=fingerprint(actor,scope,catalogue,clock.schoolDay(),catalogue.from());
        var op=operation(actor,scope,fingerprint);
        reprove(actor,scope,clock,catalogue);
        return new SubjectCatalogueCopyReview(scope.school(),catalogue.source(),catalogue.target(),clock.schoolDay(),fingerprint,op,catalogue.from());
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    SubjectCatalogueCopyResult copy(String actor,SubjectCatalogueCopyScope scope,SubjectCatalogueCopyConfirmation input){
        Clock clock=begin(actor,scope);
        var catalogue=catalogue(scope);
        if(!operation(actor,scope,input.expectedFingerprint()).equals(input.operationId()))throw conflict();
        UUID marker=derived("copy-audit",actor,scope,input.operationId().toString(),"");
        var prior=auditAction(scope,marker);
        if(prior.isPresent()){
            if(!COPIED.equals(prior.get()))throw conflict();
            var receipt=historical(actor,scope,input,catalogue);
            reprove(actor,scope,clock,catalogue);
            return new SubjectCatalogueCopyResult(false,receipt);
        }
        requireNew(scope,catalogue,clock);
        if(!clock.schoolDay().equals(input.reviewedSchoolDay())||
            !fingerprint(actor,scope,catalogue,clock.schoolDay(),catalogue.from()).equals(input.expectedFingerprint()))throw conflict();
        for(var row:catalogue.from()){
            UUID destination=destination(actor,scope,input.operationId(),row.id());
            db.sql("""
                insert into academic_subject(school_id,year_id,id,code,label)
                values(:school,:year,:id,:code,:label)
                """).param("school",scope.school()).param("year",scope.target()).param("id",destination)
                .param("code",row.code()).param("label",row.label()).update();
            audit(actor,scope,derived("subject-audit",actor,scope,input.operationId().toString(),row.id().toString()),
                SUBJECT_CREATED,destination,scope.target());
        }
        audit(actor,scope,marker,COPIED,scope.target(),scope.source());
        var current=catalogue(scope);
        if(!catalogue.source().equals(current.source())||!catalogue.target().equals(current.target())||
            !catalogue.from().equals(current.from())||current.to().size()!=catalogue.from().size()||
            !AcademicNextYearPolicy.permits(db,scope.school(),current.source().endsOn(),scope.target()))throw conflict();
        var receipt=historical(actor,scope,input,current);
        if(receipt.recordedSubjects().size()!=catalogue.from().size())throw conflict();
        reprove(actor,scope,clock,current);
        return new SubjectCatalogueCopyResult(true,receipt);
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    SubjectCatalogueCopyReceipt receipt(String actor,SubjectCatalogueCopyScope scope,SubjectCatalogueCopyConfirmation input){
        Clock clock=begin(actor,scope);
        var catalogue=catalogue(scope);
        var receipt=historical(actor,scope,input,catalogue);
        reprove(actor,scope,clock,catalogue);
        return receipt;
    }
    private Clock begin(String actor,SubjectCatalogueCopyScope scope){
        if(!enabled)throw notFound();
        if(scope.source().equals(scope.target()))throw SubjectCatalogueCopyCodec.invalid();
        if(actor.codePoints().anyMatch(cp->cp==0||Character.getType(cp)==Character.SURROGATE))
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED);
        authority(actor,scope);
        db.sql("select 1 from (select pg_advisory_xact_lock_shared(hashtextextended(:key,0))) as role_lock")
            .param("key","roles:"+scope.school()).query(Integer.class).single();
        SchoolModuleService.lock(db,scope.school(),MODULE,true);
        authority(actor,scope);
        AcademicCatalogueLock.writer(db,scope.school());
        return authority(actor,scope);
    }
    private Clock authority(String actor,SubjectCatalogueCopyScope scope){
        schools.scope(scope.school());
        return db.sql("""
            select (clock_timestamp() at time zone sc.timezone)::date as school_day,sc.timezone from school sc
            join school_membership m on m.school_id=sc.id and m.subject=:actor and m.active
            where sc.id=:school and sc.active and exists (
                select 1 from school_module_catalog mod
                left join school_module_setting pref on pref.school_id=sc.id and pref.module_key=mod.module_key
                where mod.module_key='academic_rollover' and coalesce(pref.enabled,mod.default_enabled,false)
            ) and (
                select count(distinct rp.permission) from membership_role mr
                join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                left join school_module_catalog mod on mod.module_key=split_part(rp.permission,'.',1)
                left join school_module_setting pref on pref.school_id=mr.school_id and pref.module_key=mod.module_key
                where mr.school_id=m.school_id and mr.subject=m.subject and
                rp.permission in ('academics.read','academics.manage','academic_rollover.preview')
                and coalesce(pref.enabled,mod.default_enabled,true)
            )=3
            """).param("school",scope.school()).param("actor",actor).query(Clock.class).optional()
            .orElseThrow(()->new ResponseStatusException(HttpStatus.FORBIDDEN));
    }
    private Catalogue catalogue(SubjectCatalogueCopyScope scope){
        return new Catalogue(year(scope,scope.source()),year(scope,scope.target()),
            subjects(scope,scope.source()),subjects(scope,scope.target()));
    }
    private SubjectCatalogueCopyYear year(SubjectCatalogueCopyScope scope,UUID year){
        return db.sql("select id,label,starts_on,ends_on from academic_year where school_id=:school and id=:year")
            .param("school",scope.school()).param("year",year).query(SubjectCatalogueCopyYear.class).optional().orElseThrow(ReviewedAcademicSubjectCatalogueCopyService::notFound);
    }
    private List<SubjectCatalogueCopySubject> subjects(SubjectCatalogueCopyScope scope,UUID year){
        var rows=db.sql("""
            select id,code,label from academic_subject where school_id=:school and year_id=:year order by id limit :limit
            """).param("school",scope.school()).param("year",year).param("limit",MAX_SUBJECTS+1).query(SubjectCatalogueCopySubject.class).list();
        if(rows.size()>MAX_SUBJECTS)throw new ResponseStatusException(HttpStatus.UNPROCESSABLE_ENTITY);
        for(var row:rows)if(!row.code().matches("[A-Z0-9][A-Z0-9_-]{0,23}")||!valid(row.label(),100))throw conflict();
        return List.copyOf(rows);
    }
    private static boolean valid(String text,int max){
        return text!=null&&!text.isBlank()&&text.equals(text.strip())&&text.length()<=max&&
            text.codePoints().noneMatch(cp->Character.isISOControl(cp)||Character.getType(cp)==Character.SURROGATE);
    }
    private void requireNew(SubjectCatalogueCopyScope scope,Catalogue catalogue,Clock clock){
        if(catalogue.from().isEmpty()||!catalogue.to().isEmpty()||!catalogue.target().startsOn().isAfter(clock.schoolDay())||
            !AcademicNextYearPolicy.permits(db,scope.school(),catalogue.source().endsOn(),scope.target()))throw conflict();
        if(!valid(catalogue.source().label(),100)||!valid(catalogue.target().label(),100))throw conflict();
    }
    private void reprove(String actor,SubjectCatalogueCopyScope scope,Clock clock,Catalogue expected){
        if(!catalogue(scope).equals(expected)||!authority(actor,scope).equals(clock))throw conflict();
    }
    private SubjectCatalogueCopyReceipt historical(String actor,SubjectCatalogueCopyScope scope,SubjectCatalogueCopyConfirmation input,Catalogue current){
        if(!operation(actor,scope,input.expectedFingerprint()).equals(input.operationId())||
            !auditAction(scope,derived("copy-audit",actor,scope,input.operationId().toString(),"")).filter(COPIED::equals).isPresent())throw notFound();
        var target=new HashMap<UUID,SubjectCatalogueCopySubject>();
        for(var row:current.to())target.put(row.id(),row);
        var sourceRows=new ArrayList<SubjectCatalogueCopySubject>();
        var receipt=new ArrayList<SubjectCatalogueCopyRow>();
        for(var row:current.from()){
            UUID dest=destination(actor,scope,input.operationId(),row.id());
            var actual=target.get(dest);
            if(actual==null)continue; // Later normal catalogue additions were not part of the operation.
            if(!row.code().equals(actual.code())||!row.label().equals(actual.label())||
                !auditAction(scope,derived("subject-audit",actor,scope,input.operationId().toString(),row.id().toString())).filter(SUBJECT_CREATED::equals).isPresent())
                throw notFound();
            sourceRows.add(row);
            receipt.add(new SubjectCatalogueCopyRow(row.id(),dest,row.code(),row.label()));
        }
        if(sourceRows.isEmpty()||!fingerprint(actor,scope,current,input.reviewedSchoolDay(),sourceRows).equals(input.expectedFingerprint()))throw notFound();
        return new SubjectCatalogueCopyReceipt(scope.school(),scope.source(),scope.target(),input.reviewedSchoolDay(),
            input.expectedFingerprint(),input.operationId(),List.copyOf(receipt));
    }
    // V43 exposes only the redacted action and ID to edu_app. Deterministic IDs bind
    // actor, exact scope, operation and row; the immutable destination/fingerprint
    // independently prove the recorded subset without expanding audit visibility.
    private java.util.Optional<String> auditAction(SubjectCatalogueCopyScope scope,UUID marker){
        return db.sql("select action from audit_event where school_id=:school and id=:marker")
            .param("school",scope.school()).param("marker",marker).query(String.class).optional();
    }
    private void audit(String actor,SubjectCatalogueCopyScope scope,UUID id,String action,UUID resource,UUID target){
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id)
            values(:id,:school,:actor,:action,:resource,:target)
            """).param("id",id).param("school",scope.school()).param("actor",actor).param("action",action)
            .param("resource",resource).param("target",target).update();
    }
    private static String fingerprint(String actor,SubjectCatalogueCopyScope scope,Catalogue catalogue,LocalDate day,List<SubjectCatalogueCopySubject> rows){
        return HexFormat.of().formatHex(digest("review",actor,scope,out->{
            field(out,day.toString());
            for(var year:List.of(catalogue.source(),catalogue.target())){
                field(out,year.id().toString());field(out,year.label());field(out,year.startsOn().toString());field(out,year.endsOn().toString());
            }
            out.writeInt(rows.size());for(var row:rows){field(out,row.id().toString());field(out,row.code());field(out,row.label());}
            field(out,"EMPTY_TARGET_SUBJECT_CATALOGUE");
        }));
    }
    private static UUID operation(String actor,SubjectCatalogueCopyScope scope,String fingerprint){return derived("operation",actor,scope,fingerprint,"");}
    private static UUID destination(String actor,SubjectCatalogueCopyScope scope,UUID operation,UUID sourceSubject){
        return derived("destination",actor,scope,operation.toString(),sourceSubject.toString());
    }
    private static UUID derived(String kind,String actor,SubjectCatalogueCopyScope scope,String a,String b){
        byte[] d=digest(kind,actor,scope,out->{field(out,a);field(out,b);});
        d[6]=(byte)((d[6]&15)|128);d[8]=(byte)((d[8]&63)|128);
        var buf=ByteBuffer.wrap(d);return new UUID(buf.getLong(),buf.getLong());
    }
    private interface Fields{void write(DataOutputStream out)throws IOException;}
    private static byte[] digest(String kind,String actor,SubjectCatalogueCopyScope scope,Fields fields){
        try{
            var bytes=new ByteArrayOutputStream();
            try(var out=new DataOutputStream(bytes)){
                field(out,"eduverse-academic-subject-catalogue-copy-v1:"+kind);field(out,actor);
                field(out,scope.school().toString());field(out,scope.source().toString());field(out,scope.target().toString());fields.write(out);
            }
            return MessageDigest.getInstance("SHA-256").digest(bytes.toByteArray());
        }catch(IOException|java.security.NoSuchAlgorithmException impossible){throw new IllegalStateException(impossible);}
    }
    private static void field(DataOutputStream out,String value)throws IOException{
        if(value.codePoints().anyMatch(cp->cp==0||Character.getType(cp)==Character.SURROGATE))throw conflict();
        byte[] bytes=value.getBytes(StandardCharsets.UTF_8);out.writeInt(bytes.length);out.write(bytes);
    }
    private static ResponseStatusException conflict(){return new ResponseStatusException(HttpStatus.CONFLICT);}
    private static ResponseStatusException notFound(){return new ResponseStatusException(HttpStatus.NOT_FOUND);}
}
