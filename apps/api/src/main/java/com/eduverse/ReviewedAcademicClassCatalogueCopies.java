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

/** Review and explicitly copy only the existing class catalogue into an empty next-year catalogue. */
@RestController
@RequestMapping("/api/v1/schools/{school}/academic-years/{source}/class-catalogue-copy/{target}")
class ReviewedAcademicClassCatalogueCopies {
    private final ReviewedAcademicClassCatalogueCopyService copies;
    ReviewedAcademicClassCatalogueCopies(ReviewedAcademicClassCatalogueCopyService copies){this.copies=copies;}

    @GetMapping("/review")
    ResponseEntity<ClassCatalogueCopyReview> review(@AuthenticationPrincipal Jwt jwt,
        @PathVariable String school,@PathVariable String source,@PathVariable String target,HttpServletRequest request){
        ClassCatalogueCopyCodec.noQuery(request);
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(copies.review(SchoolDirectory.subject(jwt),
            scope(school,source,target)));
    }
    @PostMapping("/confirm")
    ResponseEntity<ClassCatalogueCopyReceipt> copy(@AuthenticationPrincipal Jwt jwt,
        @PathVariable String school,@PathVariable String source,@PathVariable String target,
        @RequestBody ClassCatalogueCopyConfirmation input,HttpServletRequest request){
        ClassCatalogueCopyCodec.noQuery(request);
        try{
            var result=copies.copy(SchoolDirectory.subject(jwt),scope(school,source,target),input);
            return ResponseEntity.status(result.created()?HttpStatus.CREATED:HttpStatus.OK)
                .cacheControl(CacheControl.noStore()).body(result.receipt());
        }catch(DuplicateKeyException conflict){throw new ResponseStatusException(HttpStatus.CONFLICT);}
    }
    @GetMapping("/receipts/{operation}")
    ResponseEntity<ClassCatalogueCopyReceipt> receipt(@AuthenticationPrincipal Jwt jwt,
        @PathVariable String school,@PathVariable String source,@PathVariable String target,@PathVariable String operation,
        @RequestParam String reviewedSchoolDay,@RequestParam String expectedFingerprint,HttpServletRequest request){
        if(request.getParameterMap().size()!=2||request.getParameterValues("reviewedSchoolDay").length!=1||
            request.getParameterValues("expectedFingerprint").length!=1)throw ClassCatalogueCopyCodec.invalid();
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(copies.receipt(SchoolDirectory.subject(jwt),
            scope(school,source,target),ClassCatalogueCopyCodec.confirmation(reviewedSchoolDay,expectedFingerprint,operation)));
    }
    private static ClassCatalogueCopyScope scope(String school,String source,String target){
        return new ClassCatalogueCopyScope(ClassCatalogueCopyCodec.id(school),ClassCatalogueCopyCodec.id(source),ClassCatalogueCopyCodec.id(target));
    }
}
record ClassCatalogueCopyScope(UUID school,UUID source,UUID target){}
record ClassCatalogueCopyYear(UUID id,String label,LocalDate startsOn,LocalDate endsOn){}
record ClassCatalogueCopyClass(UUID id,String label,String section){}
record ClassCatalogueCopyReview(UUID schoolId,ClassCatalogueCopyYear source,ClassCatalogueCopyYear target,
    LocalDate reviewedSchoolDay,String expectedFingerprint,UUID operationId,List<ClassCatalogueCopyClass> classes){}
record ClassCatalogueCopyRow(UUID sourceClassId,UUID generatedClassId,String label,String section){}
record ClassCatalogueCopyReceipt(UUID schoolId,UUID sourceYearId,UUID targetYearId,LocalDate reviewedSchoolDay,
    String expectedFingerprint,UUID operationId,List<ClassCatalogueCopyRow> recordedClasses){}
record ClassCatalogueCopyResult(boolean created,ClassCatalogueCopyReceipt receipt){}
@JsonDeserialize(using=ClassCatalogueCopyCodec.Confirm.class)
record ClassCatalogueCopyConfirmation(LocalDate reviewedSchoolDay,String expectedFingerprint,UUID operationId){}

final class ClassCatalogueCopyCodec {
    private ClassCatalogueCopyCodec(){}
    static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST);}
    static UUID id(String raw){
        if(raw==null||raw.length()!=36)throw invalid();
        try{UUID id=UUID.fromString(raw);if(!id.toString().equals(raw)||id.equals(new UUID(0,0)))throw invalid();return id;}
        catch(IllegalArgumentException e){throw invalid();}
    }
    static ClassCatalogueCopyConfirmation confirmation(String day,String fingerprint,String operation){
        if(day==null||!day.matches("(?!0000)[0-9]{4}-[0-9]{2}-[0-9]{2}")||
            fingerprint==null||!fingerprint.matches("[a-f0-9]{64}"))throw invalid();
        try{return new ClassCatalogueCopyConfirmation(LocalDate.parse(day),fingerprint,id(operation));}
        catch(java.time.format.DateTimeParseException invalidDay){throw invalid();}
    }
    static void noQuery(HttpServletRequest request){
        if(request.getQueryString()!=null||!request.getParameterMap().isEmpty())throw invalid();
    }
    static class Confirm extends JsonDeserializer<ClassCatalogueCopyConfirmation>{
        @Override public ClassCatalogueCopyConfirmation deserialize(JsonParser p,DeserializationContext c)throws IOException{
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
            return c.reportInputMismatch(ClassCatalogueCopyConfirmation.class,"Expected exact class catalogue confirmation");
        }
    }
}

@Service
class ReviewedAcademicClassCatalogueCopyService {
    static final int MAX_CLASSES=100;
    private static final String MODULE="academic_rollover",CLASS_CREATED="academic.class.created",
        COPIED="academic.class.catalogue-copied";
    @Value("${eduverse.academic-rollover.class-catalogue-copy-enabled:false}") private boolean enabled;
    private final JdbcClient db;
    private final SchoolService schools;
    ReviewedAcademicClassCatalogueCopyService(JdbcClient db,SchoolService schools){this.db=db;this.schools=schools;}
    private record Clock(LocalDate schoolDay,String timezone){}
    private record Catalogue(ClassCatalogueCopyYear source,ClassCatalogueCopyYear target,List<ClassCatalogueCopyClass> from,
        List<ClassCatalogueCopyClass> to){}

    @Transactional(isolation=Isolation.READ_COMMITTED)
    ClassCatalogueCopyReview review(String actor,ClassCatalogueCopyScope scope){
        Clock clock=begin(actor,scope);
        var catalogue=catalogue(scope);
        requireNew(scope,catalogue,clock);
        String fingerprint=fingerprint(actor,scope,catalogue,clock.schoolDay(),catalogue.from());
        var op=operation(actor,scope,fingerprint);
        reprove(actor,scope,clock,catalogue);
        return new ClassCatalogueCopyReview(scope.school(),catalogue.source(),catalogue.target(),clock.schoolDay(),fingerprint,op,catalogue.from());
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    ClassCatalogueCopyResult copy(String actor,ClassCatalogueCopyScope scope,ClassCatalogueCopyConfirmation input){
        Clock clock=begin(actor,scope);
        var catalogue=catalogue(scope);
        if(!operation(actor,scope,input.expectedFingerprint()).equals(input.operationId()))throw conflict();
        UUID marker=derived("copy-audit",actor,scope,input.operationId().toString(),"");
        var prior=auditAction(scope,marker);
        if(prior.isPresent()){
            if(!COPIED.equals(prior.get()))throw conflict();
            var receipt=historical(actor,scope,input,catalogue);
            reprove(actor,scope,clock,catalogue);
            return new ClassCatalogueCopyResult(false,receipt);
        }
        requireNew(scope,catalogue,clock);
        if(!clock.schoolDay().equals(input.reviewedSchoolDay())||
            !fingerprint(actor,scope,catalogue,clock.schoolDay(),catalogue.from()).equals(input.expectedFingerprint()))throw conflict();
        for(var row:catalogue.from()){
            UUID destination=destination(actor,scope,input.operationId(),row.id());
            db.sql("""
                insert into academic_class(school_id,year_id,id,label,section)
                values(:school,:year,:id,:label,:section)
                """).param("school",scope.school()).param("year",scope.target()).param("id",destination)
                .param("label",row.label()).param("section",row.section()).update();
            audit(actor,scope,derived("class-audit",actor,scope,input.operationId().toString(),row.id().toString()),
                CLASS_CREATED,destination);
        }
        audit(actor,scope,marker,COPIED,scope.target());
        var current=catalogue(scope);
        if(!catalogue.source().equals(current.source())||!catalogue.target().equals(current.target())||
            !catalogue.from().equals(current.from())||current.to().size()!=catalogue.from().size()||
            !AcademicNextYearPolicy.permits(db,scope.school(),current.source().endsOn(),scope.target()))throw conflict();
        var receipt=historical(actor,scope,input,current);
        if(receipt.recordedClasses().size()!=catalogue.from().size())throw conflict();
        reprove(actor,scope,clock,current);
        return new ClassCatalogueCopyResult(true,receipt);
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    ClassCatalogueCopyReceipt receipt(String actor,ClassCatalogueCopyScope scope,ClassCatalogueCopyConfirmation input){
        Clock clock=begin(actor,scope);
        var catalogue=catalogue(scope);
        var receipt=historical(actor,scope,input,catalogue);
        reprove(actor,scope,clock,catalogue);
        return receipt;
    }
    private Clock begin(String actor,ClassCatalogueCopyScope scope){
        if(!enabled)throw notFound();
        if(scope.source().equals(scope.target()))throw ClassCatalogueCopyCodec.invalid();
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
    private Clock authority(String actor,ClassCatalogueCopyScope scope){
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
    private Catalogue catalogue(ClassCatalogueCopyScope scope){
        return new Catalogue(year(scope,scope.source()),year(scope,scope.target()),
            classes(scope,scope.source()),classes(scope,scope.target()));
    }
    private ClassCatalogueCopyYear year(ClassCatalogueCopyScope scope,UUID year){
        return db.sql("select id,label,starts_on,ends_on from academic_year where school_id=:school and id=:year")
            .param("school",scope.school()).param("year",year).query(ClassCatalogueCopyYear.class).optional().orElseThrow(ReviewedAcademicClassCatalogueCopyService::notFound);
    }
    private List<ClassCatalogueCopyClass> classes(ClassCatalogueCopyScope scope,UUID year){
        var rows=db.sql("""
            select id,label,section from academic_class where school_id=:school and year_id=:year order by id limit :limit
            """).param("school",scope.school()).param("year",year).param("limit",MAX_CLASSES+1).query(ClassCatalogueCopyClass.class).list();
        if(rows.size()>MAX_CLASSES)throw new ResponseStatusException(HttpStatus.UNPROCESSABLE_ENTITY);
        for(var row:rows)if(!valid(row.label(),100)||!valid(row.section(),80))throw conflict();
        return List.copyOf(rows);
    }
    private static boolean valid(String text,int max){
        return text!=null&&!text.isBlank()&&text.equals(text.strip())&&text.length()<=max&&
            text.codePoints().noneMatch(cp->Character.isISOControl(cp)||Character.getType(cp)==Character.SURROGATE);
    }
    private void requireNew(ClassCatalogueCopyScope scope,Catalogue catalogue,Clock clock){
        if(catalogue.from().isEmpty()||!catalogue.to().isEmpty()||!catalogue.target().startsOn().isAfter(clock.schoolDay())||
            !AcademicNextYearPolicy.permits(db,scope.school(),catalogue.source().endsOn(),scope.target()))throw conflict();
        if(!valid(catalogue.source().label(),100)||!valid(catalogue.target().label(),100))throw conflict();
    }
    private void reprove(String actor,ClassCatalogueCopyScope scope,Clock clock,Catalogue expected){
        if(!catalogue(scope).equals(expected)||!authority(actor,scope).equals(clock))throw conflict();
    }
    private ClassCatalogueCopyReceipt historical(String actor,ClassCatalogueCopyScope scope,ClassCatalogueCopyConfirmation input,Catalogue current){
        if(!operation(actor,scope,input.expectedFingerprint()).equals(input.operationId())||
            !auditAction(scope,derived("copy-audit",actor,scope,input.operationId().toString(),"")).filter(COPIED::equals).isPresent())throw notFound();
        var target=new HashMap<UUID,ClassCatalogueCopyClass>();
        for(var row:current.to())target.put(row.id(),row);
        var sourceRows=new ArrayList<ClassCatalogueCopyClass>();
        var receipt=new ArrayList<ClassCatalogueCopyRow>();
        for(var row:current.from()){
            UUID dest=destination(actor,scope,input.operationId(),row.id());
            var actual=target.get(dest);
            if(actual==null)continue; // Later normal catalogue additions were not part of the operation.
            if(!row.label().equals(actual.label())||!row.section().equals(actual.section())||
                !auditAction(scope,derived("class-audit",actor,scope,input.operationId().toString(),row.id().toString())).filter(CLASS_CREATED::equals).isPresent())
                throw notFound();
            sourceRows.add(row);
            receipt.add(new ClassCatalogueCopyRow(row.id(),dest,row.label(),row.section()));
        }
        if(sourceRows.isEmpty()||!fingerprint(actor,scope,current,input.reviewedSchoolDay(),sourceRows).equals(input.expectedFingerprint()))throw notFound();
        return new ClassCatalogueCopyReceipt(scope.school(),scope.source(),scope.target(),input.reviewedSchoolDay(),
            input.expectedFingerprint(),input.operationId(),List.copyOf(receipt));
    }
    private java.util.Optional<String> auditAction(ClassCatalogueCopyScope scope,UUID marker){
        return db.sql("select action from audit_event where school_id=:school and id=:marker")
            .param("school",scope.school()).param("marker",marker).query(String.class).optional();
    }
    private void audit(String actor,ClassCatalogueCopyScope scope,UUID id,String action,UUID resource){
        db.sql("insert into audit_event(id,school_id,actor_subject,action,resource_id) values(:id,:school,:actor,:action,:resource)")
            .param("id",id).param("school",scope.school()).param("actor",actor).param("action",action).param("resource",resource).update();
    }
    private static String fingerprint(String actor,ClassCatalogueCopyScope scope,Catalogue catalogue,LocalDate day,List<ClassCatalogueCopyClass> rows){
        return HexFormat.of().formatHex(digest("review",actor,scope,out->{
            field(out,day.toString());
            for(var year:List.of(catalogue.source(),catalogue.target())){
                field(out,year.id().toString());field(out,year.label());field(out,year.startsOn().toString());field(out,year.endsOn().toString());
            }
            out.writeInt(rows.size());for(var row:rows){field(out,row.id().toString());field(out,row.label());field(out,row.section());}
            field(out,"EMPTY_TARGET_CLASS_CATALOGUE");
        }));
    }
    private static UUID operation(String actor,ClassCatalogueCopyScope scope,String fingerprint){return derived("operation",actor,scope,fingerprint,"");}
    private static UUID destination(String actor,ClassCatalogueCopyScope scope,UUID operation,UUID sourceClass){
        return derived("destination",actor,scope,operation.toString(),sourceClass.toString());
    }
    private static UUID derived(String kind,String actor,ClassCatalogueCopyScope scope,String a,String b){
        byte[] d=digest(kind,actor,scope,out->{field(out,a);field(out,b);});
        d[6]=(byte)((d[6]&15)|128);d[8]=(byte)((d[8]&63)|128);
        var buf=ByteBuffer.wrap(d);return new UUID(buf.getLong(),buf.getLong());
    }
    private interface Fields{void write(DataOutputStream out)throws IOException;}
    private static byte[] digest(String kind,String actor,ClassCatalogueCopyScope scope,Fields fields){
        try{
            var bytes=new ByteArrayOutputStream();
            try(var out=new DataOutputStream(bytes)){
                field(out,"eduverse-academic-class-catalogue-copy-v1:"+kind);field(out,actor);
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
