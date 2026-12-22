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

/** Review exact explicit future term dates and create only the approved term definitions. */
@RestController
@RequestMapping("/api/v1/schools/{school}/academic-years/{source}/term-catalogue-plan/{target}")
class ReviewedAcademicTermCatalogueCopies {
    private final ReviewedAcademicTermCatalogueCopyService copies;
    ReviewedAcademicTermCatalogueCopies(ReviewedAcademicTermCatalogueCopyService copies){this.copies=copies;}

    @GetMapping("/options")
    ResponseEntity<TermPlanOptions> options(@AuthenticationPrincipal Jwt jwt,
        @PathVariable String school,@PathVariable String source,@PathVariable String target,HttpServletRequest request){
        TermCatalogueCopyCodec.noQuery(request);
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(copies.options(SchoolDirectory.subject(jwt),scope(school,source,target)));
    }
    @PostMapping("/review")
    ResponseEntity<TermCatalogueCopyReview> review(@AuthenticationPrincipal Jwt jwt,
        @PathVariable String school,@PathVariable String source,@PathVariable String target,@RequestBody TermPlanInput input,HttpServletRequest request){
        TermCatalogueCopyCodec.noQuery(request);
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(copies.review(SchoolDirectory.subject(jwt),
            scope(school,source,target),input.terms()));
    }
    @PostMapping("/confirm")
    ResponseEntity<TermCatalogueCopyReceipt> copy(@AuthenticationPrincipal Jwt jwt,
        @PathVariable String school,@PathVariable String source,@PathVariable String target,
        @RequestBody TermCatalogueCopyConfirmation input,HttpServletRequest request){
        TermCatalogueCopyCodec.noQuery(request);
        try{
            var result=copies.copy(SchoolDirectory.subject(jwt),scope(school,source,target),input);
            return ResponseEntity.status(result.created()?HttpStatus.CREATED:HttpStatus.OK)
                .cacheControl(CacheControl.noStore()).body(result.receipt());
        }catch(DuplicateKeyException conflict){throw new ResponseStatusException(HttpStatus.CONFLICT);}
    }
    @GetMapping("/receipts/{operation}")
    ResponseEntity<TermCatalogueCopyReceipt> receipt(@AuthenticationPrincipal Jwt jwt,
        @PathVariable String school,@PathVariable String source,@PathVariable String target,@PathVariable String operation,
        @RequestParam String reviewedSchoolDay,@RequestParam String reviewedTimezone,@RequestParam String expectedFingerprint,HttpServletRequest request){
        if(request.getParameterMap().size()!=3||request.getParameterValues("reviewedTimezone").length!=1||request.getParameterValues("reviewedSchoolDay").length!=1||
            request.getParameterValues("expectedFingerprint").length!=1)throw TermCatalogueCopyCodec.invalid();
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(copies.receipt(SchoolDirectory.subject(jwt),
            scope(school,source,target),TermCatalogueCopyCodec.confirmation(reviewedSchoolDay,reviewedTimezone,expectedFingerprint,operation,List.of())));
    }
    private static TermCatalogueCopyScope scope(String school,String source,String target){
        return new TermCatalogueCopyScope(TermCatalogueCopyCodec.id(school),TermCatalogueCopyCodec.id(source),TermCatalogueCopyCodec.id(target));
    }
}
record TermCatalogueCopyScope(UUID school,UUID source,UUID target){}
record TermCatalogueCopyYear(UUID id,String label,LocalDate startsOn,LocalDate endsOn){}
record TermCatalogueCopyTerm(UUID id,String label,LocalDate startsOn,LocalDate endsOn){}
record TermPlanOptions(UUID schoolId,TermCatalogueCopyYear source,TermCatalogueCopyYear target,
    LocalDate reviewedSchoolDay,String reviewedTimezone,List<TermCatalogueCopyTerm> terms){}
record TermPlanDate(UUID sourceTermId,LocalDate startsOn,LocalDate endsOn){}
record TermPlanRow(UUID sourceTermId,String label,LocalDate sourceStartsOn,LocalDate sourceEndsOn,LocalDate startsOn,LocalDate endsOn){}
@JsonDeserialize(using=TermCatalogueCopyCodec.Plan.class)
record TermPlanInput(List<TermPlanDate> terms){}
record TermCatalogueCopyReview(UUID schoolId,TermCatalogueCopyYear source,TermCatalogueCopyYear target,
    LocalDate reviewedSchoolDay,String reviewedTimezone,String expectedFingerprint,UUID operationId,List<TermPlanRow> terms){}
record TermCatalogueCopyRow(UUID sourceTermId,UUID generatedTermId,String label,LocalDate sourceStartsOn,LocalDate sourceEndsOn,
    LocalDate startsOn,LocalDate endsOn){}
record TermCatalogueCopyReceipt(UUID schoolId,UUID sourceYearId,UUID targetYearId,LocalDate reviewedSchoolDay,
    String reviewedTimezone,String expectedFingerprint,UUID operationId,List<TermCatalogueCopyRow> recordedTerms){}
record TermCatalogueCopyResult(boolean created,TermCatalogueCopyReceipt receipt){}
@JsonDeserialize(using=TermCatalogueCopyCodec.Confirm.class)
record TermCatalogueCopyConfirmation(LocalDate reviewedSchoolDay,String reviewedTimezone,String expectedFingerprint,UUID operationId,List<TermPlanDate> terms){}

final class TermCatalogueCopyCodec {
    private TermCatalogueCopyCodec(){}
    static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST);}
    static UUID id(String raw){
        if(raw==null||raw.length()!=36)throw invalid();
        try{UUID id=UUID.fromString(raw);if(!id.toString().equals(raw)||id.equals(new UUID(0,0)))throw invalid();return id;}
        catch(IllegalArgumentException e){throw invalid();}
    }
    static LocalDate day(String raw){
        if(raw==null||!raw.matches("(?!0000)[0-9]{4}-[0-9]{2}-[0-9]{2}"))throw invalid();
        try{return LocalDate.parse(raw);}catch(java.time.format.DateTimeParseException e){throw invalid();}
    }
    static TermCatalogueCopyConfirmation confirmation(String day,String timezone,String fingerprint,String operation,List<TermPlanDate> terms){
        if(timezone==null||timezone.isBlank()||timezone.length()>100||timezone.codePoints().anyMatch(cp->Character.isISOControl(cp)||Character.getType(cp)==Character.SURROGATE)||
            fingerprint==null||!fingerprint.matches("[a-f0-9]{64}"))throw invalid();
        return new TermCatalogueCopyConfirmation(day(day),timezone,fingerprint,id(operation),terms);
    }
    static void noQuery(HttpServletRequest request){
        if(request.getQueryString()!=null||!request.getParameterMap().isEmpty())throw invalid();
    }
    private static List<TermPlanDate> dates(JsonParser p)throws IOException{
        if(p.currentToken()!=JsonToken.START_ARRAY)throw invalid();
        var rows=new ArrayList<TermPlanDate>();
        while(p.nextToken()!=JsonToken.END_ARRAY){
            if(p.currentToken()!=JsonToken.START_OBJECT||rows.size()>=100)throw invalid();
            var fields=new HashMap<String,String>();
            while(p.nextToken()!=JsonToken.END_OBJECT){
                if(p.currentToken()!=JsonToken.FIELD_NAME)throw invalid();
                String key=p.currentName();
                if(!Set.of("sourceTermId","startsOn","endsOn").contains(key)||fields.containsKey(key)||p.nextToken()!=JsonToken.VALUE_STRING)throw invalid();
                fields.put(key,p.getText());
            }
            if(fields.size()!=3)throw invalid();
            rows.add(new TermPlanDate(id(fields.get("sourceTermId")),day(fields.get("startsOn")),day(fields.get("endsOn"))));
        }
        if(rows.isEmpty())throw invalid();
        return List.copyOf(rows);
    }
    static class Plan extends JsonDeserializer<TermPlanInput>{
        @Override public TermPlanInput deserialize(JsonParser p,DeserializationContext c)throws IOException{
            if(p.currentToken()!=JsonToken.START_OBJECT||p.nextToken()!=JsonToken.FIELD_NAME||!"terms".equals(p.currentName()))throw invalid();
            p.nextToken();var rows=dates(p);
            if(p.nextToken()!=JsonToken.END_OBJECT||p.nextToken()!=null)throw invalid();
            return new TermPlanInput(rows);
        }
    }
    static class Confirm extends JsonDeserializer<TermCatalogueCopyConfirmation>{
        @Override public TermCatalogueCopyConfirmation deserialize(JsonParser p,DeserializationContext c)throws IOException{
            if(p.currentToken()!=JsonToken.START_OBJECT)throw invalid();
            var fields=new HashMap<String,String>();List<TermPlanDate> rows=null;
            while(p.nextToken()!=JsonToken.END_OBJECT){
                if(p.currentToken()!=JsonToken.FIELD_NAME)throw invalid();
                String key=p.currentName();p.nextToken();
                if("terms".equals(key)){if(rows!=null)throw invalid();rows=dates(p);}
                else{
                    if(!Set.of("reviewedSchoolDay","reviewedTimezone","expectedFingerprint","operationId").contains(key)||fields.containsKey(key)||p.currentToken()!=JsonToken.VALUE_STRING)throw invalid();
                    fields.put(key,p.getText());
                }
            }
            if(fields.size()!=4||rows==null||p.nextToken()!=null)throw invalid();
            return confirmation(fields.get("reviewedSchoolDay"),fields.get("reviewedTimezone"),fields.get("expectedFingerprint"),fields.get("operationId"),rows);
        }
    }
}

@Service
class ReviewedAcademicTermCatalogueCopyService {
    static final int MAX_TERMS=100;
    private static final String MODULE="academic_rollover",TERM_CREATED="academic.term.created",
        COPIED="academic.term.catalogue-planned";
    @Value("${eduverse.academic-rollover.term-catalogue-plan-enabled:false}") private boolean enabled;
    private final JdbcClient db;
    private final SchoolService schools;
    ReviewedAcademicTermCatalogueCopyService(JdbcClient db,SchoolService schools){this.db=db;this.schools=schools;}
    private record Clock(LocalDate schoolDay,String timezone){}
    private record Catalogue(TermCatalogueCopyYear source,TermCatalogueCopyYear target,List<TermCatalogueCopyTerm> from,
        List<TermCatalogueCopyTerm> to){}

    @Transactional(isolation=Isolation.READ_COMMITTED)
    TermPlanOptions options(String actor,TermCatalogueCopyScope scope){
        Clock clock=begin(actor,scope);
        var catalogue=catalogue(scope);
        requireNew(scope,catalogue,clock);
        if(catalogue.from().stream().anyMatch(t->t.startsOn().isBefore(catalogue.source().startsOn())||t.endsOn().isAfter(catalogue.source().endsOn())))throw conflict();
        reprove(actor,scope,clock,catalogue);
        return new TermPlanOptions(scope.school(),catalogue.source(),catalogue.target(),clock.schoolDay(),clock.timezone(),catalogue.from());
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    TermCatalogueCopyReview review(String actor,TermCatalogueCopyScope scope,List<TermPlanDate> dates){
        Clock clock=begin(actor,scope);
        var catalogue=catalogue(scope);
        requireNew(scope,catalogue,clock);
        var plan=plan(catalogue,dates);
        String fingerprint=fingerprint(actor,scope,catalogue,clock.schoolDay(),clock.timezone(),plan);
        var op=operation(actor,scope,fingerprint);
        reprove(actor,scope,clock,catalogue);
        return new TermCatalogueCopyReview(scope.school(),catalogue.source(),catalogue.target(),clock.schoolDay(),clock.timezone(),fingerprint,op,plan);
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    TermCatalogueCopyResult copy(String actor,TermCatalogueCopyScope scope,TermCatalogueCopyConfirmation input){
        Clock clock=begin(actor,scope);
        var catalogue=catalogue(scope);
        if(!operation(actor,scope,input.expectedFingerprint()).equals(input.operationId()))throw conflict();
        UUID marker=derived("copy-audit",actor,scope,input.operationId().toString(),"");
        var prior=auditAction(scope,marker);
        if(prior.isPresent()){
            if(!COPIED.equals(prior.get()))throw conflict();
            var receipt=historical(actor,scope,input,catalogue);
            if(!receipt.recordedTerms().stream().map(r->new TermPlanDate(r.sourceTermId(),r.startsOn(),r.endsOn())).toList()
                .equals(input.terms().stream().sorted(java.util.Comparator.comparing(r->r.sourceTermId().toString())).toList()))throw conflict();
            reprove(actor,scope,clock,catalogue);
            return new TermCatalogueCopyResult(false,receipt);
        }
        requireNew(scope,catalogue,clock);
        List<TermPlanRow> plan;
        try{plan=plan(catalogue,input.terms());}
        catch(ResponseStatusException invalid){throw conflict();}
        if(!clock.schoolDay().equals(input.reviewedSchoolDay())||!clock.timezone().equals(input.reviewedTimezone())||
            !fingerprint(actor,scope,catalogue,clock.schoolDay(),clock.timezone(),plan).equals(input.expectedFingerprint()))throw conflict();
        for(var row:plan){
            UUID destination=destination(actor,scope,input.operationId(),row.sourceTermId());
            db.sql("""
                insert into academic_term(school_id,year_id,id,label,starts_on,ends_on)
                values(:school,:year,:id,:label,:start,:end)
                """).param("school",scope.school()).param("year",scope.target()).param("id",destination)
                .param("label",row.label()).param("start",row.startsOn()).param("end",row.endsOn()).update();
            audit(actor,scope,derived("term-audit",actor,scope,input.operationId().toString(),row.sourceTermId().toString()),
                TERM_CREATED,destination,scope.target());
        }
        audit(actor,scope,marker,COPIED,scope.target(),scope.source());
        var current=catalogue(scope);
        // Reprove authority before distinguishing drift, even if an unsupported
        // owner mutation raced the write. The final check after historical proof remains.
        if(!authority(actor,scope).equals(clock))throw conflict();
        if(!catalogue.source().equals(current.source())||!catalogue.target().equals(current.target())||
            !catalogue.from().equals(current.from())||current.to().size()!=catalogue.from().size()||
            !AcademicNextYearPolicy.permits(db,scope.school(),current.source().endsOn(),scope.target()))throw conflict();
        var receipt=historical(actor,scope,input,current);
        if(receipt.recordedTerms().size()!=plan.size())throw conflict();
        reprove(actor,scope,clock,current);
        return new TermCatalogueCopyResult(true,receipt);
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    TermCatalogueCopyReceipt receipt(String actor,TermCatalogueCopyScope scope,TermCatalogueCopyConfirmation input){
        Clock clock=begin(actor,scope);
        var catalogue=catalogue(scope);
        var receipt=historical(actor,scope,input,catalogue);
        reprove(actor,scope,clock,catalogue);
        return receipt;
    }
    private Clock begin(String actor,TermCatalogueCopyScope scope){
        if(!enabled)throw notFound();
        if(scope.source().equals(scope.target()))throw TermCatalogueCopyCodec.invalid();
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
    private Clock authority(String actor,TermCatalogueCopyScope scope){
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
    private Catalogue catalogue(TermCatalogueCopyScope scope){
        return new Catalogue(year(scope,scope.source()),year(scope,scope.target()),
            terms(scope,scope.source()),terms(scope,scope.target()));
    }
    private TermCatalogueCopyYear year(TermCatalogueCopyScope scope,UUID year){
        return db.sql("select id,label,starts_on,ends_on from academic_year where school_id=:school and id=:year")
            .param("school",scope.school()).param("year",year).query(TermCatalogueCopyYear.class).optional().orElseThrow(ReviewedAcademicTermCatalogueCopyService::notFound);
    }
    private List<TermCatalogueCopyTerm> terms(TermCatalogueCopyScope scope,UUID year){
        var rows=db.sql("""
            select id,label,starts_on,ends_on from academic_term where school_id=:school and year_id=:year order by id limit :limit
            """).param("school",scope.school()).param("year",year).param("limit",MAX_TERMS+1).query(TermCatalogueCopyTerm.class).list();
        if(rows.size()>MAX_TERMS)throw new ResponseStatusException(HttpStatus.UNPROCESSABLE_ENTITY);
        for(var row:rows)if(!valid(row.label(),100))throw conflict();
        return List.copyOf(rows);
    }
    private static boolean valid(String text,int max){
        return text!=null&&!text.isBlank()&&text.equals(text.strip())&&text.length()<=max&&
            text.codePoints().noneMatch(cp->Character.isISOControl(cp)||Character.getType(cp)==Character.SURROGATE);
    }
    private void requireNew(TermCatalogueCopyScope scope,Catalogue catalogue,Clock clock){
        if(catalogue.from().isEmpty()||!catalogue.to().isEmpty()||!catalogue.target().startsOn().isAfter(clock.schoolDay())||
            !AcademicNextYearPolicy.permits(db,scope.school(),catalogue.source().endsOn(),scope.target()))throw conflict();
        if(!valid(catalogue.source().label(),100)||!valid(catalogue.target().label(),100))throw conflict();
    }
    private void reprove(String actor,TermCatalogueCopyScope scope,Clock clock,Catalogue expected){
        if(!authority(actor,scope).equals(clock)||!catalogue(scope).equals(expected)||!authority(actor,scope).equals(clock))throw conflict();
    }
    private List<TermPlanRow> plan(Catalogue catalogue,List<TermPlanDate> dates){
        var input=new HashMap<UUID,TermPlanDate>();
        for(var d:dates)if(input.putIfAbsent(d.sourceTermId(),d)!=null)throw TermCatalogueCopyCodec.invalid();
        if(input.size()!=catalogue.from().size())throw TermCatalogueCopyCodec.invalid();
        var rows=new ArrayList<TermPlanRow>();
        for(var source:catalogue.from()){
            var date=input.get(source.id());
            if(date==null||source.startsOn().isBefore(catalogue.source().startsOn())||source.endsOn().isAfter(catalogue.source().endsOn())||
               date.startsOn().isBefore(catalogue.target().startsOn())||date.endsOn().isAfter(catalogue.target().endsOn())||
               date.endsOn().isBefore(date.startsOn()))throw TermCatalogueCopyCodec.invalid();
            rows.add(new TermPlanRow(source.id(),source.label(),source.startsOn(),source.endsOn(),date.startsOn(),date.endsOn()));
        }
        var chronological=rows.stream().sorted(java.util.Comparator.comparing(TermPlanRow::startsOn)).toList();
        for(int i=1;i<chronological.size();i++)if(!chronological.get(i-1).endsOn().isBefore(chronological.get(i).startsOn()))throw TermCatalogueCopyCodec.invalid();
        return List.copyOf(rows);
    }
    private TermCatalogueCopyReceipt historical(String actor,TermCatalogueCopyScope scope,TermCatalogueCopyConfirmation input,Catalogue current){
        if(!operation(actor,scope,input.expectedFingerprint()).equals(input.operationId())||
            !auditAction(scope,derived("copy-audit",actor,scope,input.operationId().toString(),"")).filter(COPIED::equals).isPresent())throw notFound();
        var target=new HashMap<UUID,TermCatalogueCopyTerm>();
        for(var row:current.to())target.put(row.id(),row);
        var sourceRows=new ArrayList<TermPlanRow>();
        var receipt=new ArrayList<TermCatalogueCopyRow>();
        for(var row:current.from()){
            UUID dest=destination(actor,scope,input.operationId(),row.id());
            var actual=target.get(dest);
            if(actual==null)continue;
            if(!row.label().equals(actual.label())||
                !auditAction(scope,derived("term-audit",actor,scope,input.operationId().toString(),row.id().toString())).filter(TERM_CREATED::equals).isPresent())
                throw notFound();
            sourceRows.add(new TermPlanRow(row.id(),row.label(),row.startsOn(),row.endsOn(),actual.startsOn(),actual.endsOn()));
            receipt.add(new TermCatalogueCopyRow(row.id(),dest,row.label(),row.startsOn(),row.endsOn(),actual.startsOn(),actual.endsOn()));
        }
        if(sourceRows.isEmpty()||!fingerprint(actor,scope,current,input.reviewedSchoolDay(),input.reviewedTimezone(),sourceRows).equals(input.expectedFingerprint()))throw notFound();
        return new TermCatalogueCopyReceipt(scope.school(),scope.source(),scope.target(),input.reviewedSchoolDay(),input.reviewedTimezone(),
            input.expectedFingerprint(),input.operationId(),List.copyOf(receipt));
    }
    // V43 exposes only the redacted action and ID to edu_app. Deterministic IDs bind
    // actor, exact scope, operation and row; the immutable destination/fingerprint
    // independently prove the recorded subset without expanding audit visibility.
    private java.util.Optional<String> auditAction(TermCatalogueCopyScope scope,UUID marker){
        return db.sql("select action from audit_event where school_id=:school and id=:marker")
            .param("school",scope.school()).param("marker",marker).query(String.class).optional();
    }
    private void audit(String actor,TermCatalogueCopyScope scope,UUID id,String action,UUID resource,UUID target){
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id)
            values(:id,:school,:actor,:action,:resource,:target)
            """).param("id",id).param("school",scope.school()).param("actor",actor).param("action",action)
            .param("resource",resource).param("target",target).update();
    }
    private static String fingerprint(String actor,TermCatalogueCopyScope scope,Catalogue catalogue,LocalDate day,String timezone,List<TermPlanRow> rows){
        return HexFormat.of().formatHex(digest("review",actor,scope,out->{
            field(out,day.toString());field(out,timezone);
            for(var year:List.of(catalogue.source(),catalogue.target())){
                field(out,year.id().toString());field(out,year.label());field(out,year.startsOn().toString());field(out,year.endsOn().toString());
            }
            out.writeInt(rows.size());for(var row:rows){field(out,row.sourceTermId().toString());field(out,row.label());field(out,row.sourceStartsOn().toString());field(out,row.sourceEndsOn().toString());field(out,row.startsOn().toString());field(out,row.endsOn().toString());}
            field(out,"EMPTY_TARGET_TERM_CATALOGUE");
        }));
    }
    private static UUID operation(String actor,TermCatalogueCopyScope scope,String fingerprint){return derived("operation",actor,scope,fingerprint,"");}
    private static UUID destination(String actor,TermCatalogueCopyScope scope,UUID operation,UUID sourceTerm){
        return derived("destination",actor,scope,operation.toString(),sourceTerm.toString());
    }
    private static UUID derived(String kind,String actor,TermCatalogueCopyScope scope,String a,String b){
        byte[] d=digest(kind,actor,scope,out->{field(out,a);field(out,b);});
        d[6]=(byte)((d[6]&15)|128);d[8]=(byte)((d[8]&63)|128);
        var buf=ByteBuffer.wrap(d);return new UUID(buf.getLong(),buf.getLong());
    }
    private interface Fields{void write(DataOutputStream out)throws IOException;}
    private static byte[] digest(String kind,String actor,TermCatalogueCopyScope scope,Fields fields){
        try{
            var bytes=new ByteArrayOutputStream();
            try(var out=new DataOutputStream(bytes)){
                field(out,"eduverse-academic-term-catalogue-plan-v1:"+kind);field(out,actor);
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
