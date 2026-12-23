package com.eduverse;

import com.fasterxml.jackson.core.JsonFactory;
import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.charset.CodingErrorAction;
import java.nio.charset.StandardCharsets;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.EnumMap;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
import java.util.UUID;
import java.util.stream.Collectors;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpHeaders;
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

/** Explicit already-known selections only: no discovery, reservation, approval or promotion. */
@RestController
@RequestMapping("/api/v1/schools/{school}/academic-years/{source}/classes/{sourceClass}/rollover-preview/selected")
class SelectedAcademicRolloverPreview {
    private final SelectedAcademicRolloverPreviewService service;
    SelectedAcademicRolloverPreview(SelectedAcademicRolloverPreviewService service){this.service=service;}

    @PostMapping(consumes=MediaType.APPLICATION_JSON_VALUE,produces=MediaType.APPLICATION_JSON_VALUE)
    ResponseEntity<SelectedRolloverPreview> selected(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,
            @PathVariable String source,@PathVariable String sourceClass,HttpServletRequest request,HttpServletResponse output){
        output.setHeader(HttpHeaders.CACHE_CONTROL,CacheControl.noStore().getHeaderValue());
        if(request.getQueryString()!=null||!request.getParameterMap().isEmpty())throw SelectedRolloverInput.invalid();
        var input=SelectedRolloverInput.read(request);
        var path=new AcademicRolloverPath(SelectedRolloverInput.id(school),SelectedRolloverInput.id(source),
            SelectedRolloverInput.id(sourceClass),input.targetYearId(),input.targetClassId());
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(service.selected(SchoolDirectory.subject(jwt),path,input.studentIds()));
    }
}

record SelectedRolloverInput(UUID targetYearId,UUID targetClassId,List<UUID> studentIds) {
    static final int MAX_SELECTION=50,MAX_BODY=4096;
    private static final JsonFactory JSON=new JsonFactory();
    @Override public String toString(){return "SelectedRolloverInput[selection=REDACTED]";}
    static SelectedRolloverInput read(HttpServletRequest request){
        if(request.getContentLengthLong()>MAX_BODY||
            (request.getHeader(HttpHeaders.CONTENT_ENCODING)!=null&&
                !"identity".equalsIgnoreCase(request.getHeader(HttpHeaders.CONTENT_ENCODING))))throw invalid();
        try{
            byte[] bytes=request.getInputStream().readNBytes(MAX_BODY+1);
            if(bytes.length>MAX_BODY)throw invalid();
            String raw=StandardCharsets.UTF_8.newDecoder().onMalformedInput(CodingErrorAction.REPORT)
                .onUnmappableCharacter(CodingErrorAction.REPORT).decode(ByteBuffer.wrap(bytes)).toString();
            try(JsonParser p=JSON.createParser(raw)){
                if(p.nextToken()!=JsonToken.START_OBJECT)throw invalid();
                var keys=new HashSet<String>();
                UUID year=null,clazz=null;List<UUID> students=null;
                while(p.nextToken()!=JsonToken.END_OBJECT){
                    if(p.currentToken()!=JsonToken.FIELD_NAME)throw invalid();
                    String key=p.currentName();
                    if(!Set.of("targetYearId","targetClassId","studentIds").contains(key)||!keys.add(key))throw invalid();
                    JsonToken value=p.nextToken();
                    switch(key){
                        case "targetYearId" -> {if(value!=JsonToken.VALUE_STRING)throw invalid();year=id(p.getText());}
                        case "targetClassId" -> {if(value!=JsonToken.VALUE_STRING)throw invalid();clazz=id(p.getText());}
                        case "studentIds" -> {
                            if(value!=JsonToken.START_ARRAY)throw invalid();
                            var ordered=new ArrayList<UUID>();var unique=new HashSet<UUID>();
                            while(p.nextToken()!=JsonToken.END_ARRAY){
                                if(p.currentToken()!=JsonToken.VALUE_STRING||ordered.size()>=MAX_SELECTION)throw invalid();
                                UUID student=id(p.getText());
                                if(!unique.add(student))throw invalid();
                                ordered.add(student);
                            }
                            if(ordered.isEmpty())throw invalid();
                            students=List.copyOf(ordered);
                        }
                        default -> throw invalid();
                    }
                }
                if(keys.size()!=3||year==null||clazz==null||students==null||p.nextToken()!=null)throw invalid();
                return new SelectedRolloverInput(year,clazz,students);
            }
        }catch(IOException malformed){throw invalid();}
    }
    static UUID id(String value){
        if(value==null||value.length()!=36)throw invalid();
        try{
            UUID result=UUID.fromString(value);
            if(!result.toString().equals(value)||result.equals(new UUID(0,0)))throw invalid();
            return result;
        }catch(IllegalArgumentException malformed){throw invalid();}
    }
    static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST);}
}
record SelectedRolloverRow(UUID studentId,AcademicRolloverReason reason){}
record SelectedRolloverObservation(UUID studentId,AcademicRolloverReason reason,LocalDate schoolDay,boolean targetIsNextYear){}
record SelectedRolloverPreview(UUID schoolId,UUID sourceYearId,UUID sourceClassId,UUID targetYearId,UUID targetClassId,
    LocalDate schoolDay,String policy,boolean targetIsNextYear,List<SelectedRolloverRow> rows,AcademicRolloverCounts counts){}

@Service
class SelectedAcademicRolloverPreviewService {
    private final JdbcClient db;
    private final SchoolService schools;
    SelectedAcademicRolloverPreviewService(JdbcClient db,SchoolService schools){this.db=db;this.schools=schools;}

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    SelectedRolloverPreview selected(String actor,AcademicRolloverPath path,List<UUID> students){
        if(actor.codePoints().anyMatch(cp->cp==0||Character.getType(cp)==Character.SURROGATE))
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED);
        schools.scope(path.school());
        requireCurrent(actor,path.school());
        // Same relative order as the existing reviewed one-learner preview.
        db.sql("select 1 from (select pg_advisory_xact_lock_shared(hashtextextended(:key,0))) as selected_rollover_roles")
            .param("key","roles:"+path.school()).query(Integer.class).single();
        SchoolModuleService.lock(db,path.school(),"academic_rollover",true);
        AcademicCatalogueLock.sharedReadCommitted(db,path.school());
        requireCurrent(actor,path.school());
        // Values are canonical UUIDs, bound as an array parameter (not SQL interpolation).
        String keys=students.stream().map(UUID::toString).collect(Collectors.joining(",","{","}"));
        var first=observe(path,keys);
        requireCurrent(actor,path.school());
        if(first.size()!=students.size())throw notFound();
        // A second complete fresh observation denies drift rather than combining
        // heterogeneous per-student results. It is not a reservation: future
        // writes still require their own exact authorized native review.
        var second=observe(path,keys);
        requireCurrent(actor,path.school());
        if(second.size()!=students.size())throw notFound();
        if(!first.equals(second))throw new ResponseStatusException(HttpStatus.CONFLICT);
        var snapshot=second.getFirst();
        var totals=new EnumMap<AcademicRolloverReason,Integer>(AcademicRolloverReason.class);
        var rows=second.stream().map(row->{
            totals.merge(row.reason(),1,Integer::sum);
            return new SelectedRolloverRow(row.studentId(),row.reason());
        }).toList();
        var counts=new AcademicRolloverCounts(rows.size(),count(totals,AcademicRolloverReason.READY_NEW_PLACEMENT),
            count(totals,AcademicRolloverReason.READY_EXISTING_TARGET_PLACEMENT),count(totals,AcademicRolloverReason.ALREADY_PROMOTED),
            count(totals,AcademicRolloverReason.OTHER_PROMOTION),count(totals,AcademicRolloverReason.TARGET_CLASS_CONFLICT),
            count(totals,AcademicRolloverReason.TARGET_NOT_NEXT_YEAR));
        return new SelectedRolloverPreview(path.school(),path.source(),path.sourceClass(),path.targetYear(),path.targetClass(),
            snapshot.schoolDay(),"manual-next-year-v1",snapshot.targetIsNextYear(),rows,counts);
    }

    private List<SelectedRolloverObservation> observe(AcademicRolloverPath path,String keys){
        // Exact selected placements only. Reason priority and immediate-next
        // predicate intentionally match SchoolAcademicRolloverPreviewService /
        // AcademicNextYearPolicy, not configured promotion or withdrawal policy.
        return db.sql("""
            with selected as materialized (select unnest(cast(:students as uuid[])) student_id),
            basis as materialized (
                select coalesce(ty.starts_on=(select min(y.starts_on) from academic_year y
                    where y.school_id=s.id and y.starts_on>sy.ends_on),false) target_is_next_year,
                    (clock_timestamp() at time zone s.timezone)::date school_day
                from school s join academic_year sy on sy.school_id=s.id and sy.id=:source
                join academic_class sc on sc.school_id=s.id and sc.year_id=sy.id and sc.id=:sourceClass
                join academic_year ty on ty.school_id=s.id and ty.id=:target
                join academic_class tc on tc.school_id=s.id and tc.year_id=ty.id and tc.id=:targetClass
                where s.id=:school and s.active
            )
            select c.student_id,case
                when prior.student_id is not null then
                    case when prior.target_year_id=:target and prior.target_class_id=:targetClass
                        then 'ALREADY_PROMOTED' else 'OTHER_PROMOTION' end
                when not basis.target_is_next_year then 'TARGET_NOT_NEXT_YEAR'
                when placed.class_id=:targetClass then 'READY_EXISTING_TARGET_PLACEMENT'
                when placed.class_id is not null then 'TARGET_CLASS_CONFLICT'
                else 'READY_NEW_PLACEMENT' end reason,
                basis.school_day,basis.target_is_next_year
            from selected c cross join basis
            join student_placement source_placed on source_placed.school_id=:school
                and source_placed.year_id=:source and source_placed.class_id=:sourceClass and source_placed.student_id=c.student_id
            left join student_promotion prior on prior.school_id=:school and prior.source_year_id=:source and prior.student_id=c.student_id
            left join student_placement placed on placed.school_id=:school and placed.year_id=:target and placed.student_id=c.student_id
            order by c.student_id
            """).param("students",keys).param("school",path.school()).param("source",path.source())
            .param("sourceClass",path.sourceClass()).param("target",path.targetYear()).param("targetClass",path.targetClass())
            .query(SelectedRolloverObservation.class).list();
    }
    private void requireCurrent(String actor,UUID school){
        if(!db.sql("""
            select exists(select 1 from school_membership m join school s on s.id=m.school_id and s.active
                where m.school_id=:school and m.subject=:actor and m.active
                and exists(select 1 from school_module_catalog mod
                    left join school_module_setting pref on pref.school_id=m.school_id and pref.module_key=mod.module_key
                    where mod.module_key='academic_rollover' and coalesce(pref.enabled,mod.default_enabled,false)) and (
                    select count(distinct rp.permission) from membership_role mr
                    join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                    where mr.school_id=m.school_id and mr.subject=m.subject
                    and rp.permission in ('academic_rollover.preview','academics.manage','students.read')
                    and not exists(select 1 from school_module_catalog mod
                        left join school_module_setting pref on pref.school_id=m.school_id and pref.module_key=mod.module_key
                        where mod.module_key=split_part(rp.permission,'.',1) and not coalesce(pref.enabled,mod.default_enabled))
                )=3)
            """).param("school",school).param("actor",actor).query(Boolean.class).single())
            throw new ResponseStatusException(HttpStatus.FORBIDDEN);
    }
    private static int count(EnumMap<AcademicRolloverReason,Integer> totals,AcademicRolloverReason reason){
        return totals.getOrDefault(reason,0);
    }
    private static ResponseStatusException notFound(){return new ResponseStatusException(HttpStatus.NOT_FOUND);}
}
