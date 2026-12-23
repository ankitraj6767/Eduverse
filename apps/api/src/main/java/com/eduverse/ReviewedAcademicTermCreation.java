package com.eduverse;

import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import jakarta.servlet.http.HttpServletRequest;
import java.io.IOException;
import java.time.LocalDate;
import java.time.format.DateTimeParseException;
import java.util.HashSet;
import java.util.Optional;
import java.util.UUID;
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

/** Read-only known term review and exact label/date observation. */
@RestController
@RequestMapping("/api/v1/schools/{school}/academic-years/{year}/terms")
class ReviewedAcademicTermCreation {
    private final ReviewedAcademicTermCreationService service;
    ReviewedAcademicTermCreation(ReviewedAcademicTermCreationService service){this.service=service;}

    @PostMapping(value="/creation-review",consumes=MediaType.APPLICATION_JSON_VALUE)
    ResponseEntity<AcademicTermCreationReview> review(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,
        @RequestBody AcademicTermCreationInput input,HttpServletRequest request){
        if(hasQuery(request))return ResponseEntity.badRequest().cacheControl(CacheControl.noStore()).build();
        try{
            return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(service.review(SchoolDirectory.subject(jwt),school,year,input));
        }catch(ResponseStatusException denied){return neutral(denied);}
    }

    @PostMapping(value="/creation-observation",consumes=MediaType.APPLICATION_JSON_VALUE)
    ResponseEntity<AcademicTerm> observe(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,
        @RequestBody AcademicTermCreationInput input,HttpServletRequest request){
        if(hasQuery(request))return ResponseEntity.badRequest().cacheControl(CacheControl.noStore()).build();
        try{
            return service.observe(SchoolDirectory.subject(jwt),school,year,input)
                .map(row->ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(row))
                .orElseGet(()->ResponseEntity.notFound().cacheControl(CacheControl.noStore()).build());
        }catch(ResponseStatusException denied){return neutral(denied);}
    }

    private static boolean hasQuery(HttpServletRequest request){return request.getQueryString()!=null||!request.getParameterMap().isEmpty();}
    private static <T> ResponseEntity<T> neutral(ResponseStatusException denied){
        if(denied.getStatusCode().equals(HttpStatus.FORBIDDEN)||denied.getStatusCode().equals(HttpStatus.NOT_FOUND)||
            denied.getStatusCode().equals(HttpStatus.CONFLICT)||denied.getStatusCode().equals(HttpStatus.BAD_REQUEST))
            return ResponseEntity.status(denied.getStatusCode()).cacheControl(CacheControl.noStore()).build();
        throw denied;
    }
}

@JsonDeserialize(using=AcademicTermCreationInput.Decode.class)
record AcademicTermCreationInput(String label,LocalDate startsOn,LocalDate endsOn){
    @Override public String toString(){return "AcademicTermCreationInput";}
    static final class Decode extends JsonDeserializer<AcademicTermCreationInput>{
        @Override public AcademicTermCreationInput deserialize(JsonParser parser,DeserializationContext context)throws IOException{
            if(parser.currentToken()!=JsonToken.START_OBJECT)return bad(context);
            String label=null;
            LocalDate starts=null,ends=null;
            var seen=new HashSet<String>();
            while(parser.nextToken()!=JsonToken.END_OBJECT){
                if(parser.currentToken()!=JsonToken.FIELD_NAME||!seen.add(parser.currentName()))return bad(context);
                String key=parser.currentName();
                if(!java.util.Set.of("label","startsOn","endsOn").contains(key)||parser.nextToken()!=JsonToken.VALUE_STRING)return bad(context);
                String value=parser.getText();
                if(key.equals("label")){
                    if(value.isBlank()||value.length()>100||value.codePoints().anyMatch(cp->cp==0||Character.getType(cp)==Character.SURROGATE))
                        return bad(context);
                    label=value.strip();
                }else{
                    if(!value.matches("[0-9]{4}-[0-9]{2}-[0-9]{2}"))return bad(context);
                    try{
                        var date=LocalDate.parse(value);
                        if(key.equals("startsOn"))starts=date;else ends=date;
                    }catch(DateTimeParseException invalid){return bad(context);}
                }
            }
            if(label==null||starts==null||ends==null||parser.nextToken()!=null)return bad(context);
            return new AcademicTermCreationInput(label,starts,ends);
        }
        private static <T>T bad(DeserializationContext context)throws IOException{
            return context.reportInputMismatch(AcademicTermCreationInput.class,"Expected exact term label and dates");
        }
    }
}
record AcademicTermCreationReview(UUID schoolId,UUID yearId,String label,LocalDate startsOn,LocalDate endsOn,String observation){
    @Override public String toString(){return "AcademicTermCreationReview";}
}

@Service
class ReviewedAcademicTermCreationService {
    private final JdbcClient db;
    private final SchoolService schools;
    ReviewedAcademicTermCreationService(JdbcClient db,SchoolService schools){this.db=db;this.schools=schools;}

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    AcademicTermCreationReview review(String actor,UUID school,UUID year,AcademicTermCreationInput input){
        var window=begin(actor,school,year);
        CurriculumService.validateTermDates(window,input.startsOn(),input.endsOn());
        var exact=known(actor,school,year,input,window);
        if(exact.isPresent())throw new ResponseStatusException(HttpStatus.CONFLICT);
        // An unused label now is not a reservation. The ordinary term POST
        // independently enforces its existing current manager, window and uniqueness.
        return new AcademicTermCreationReview(school,year,input.label(),input.startsOn(),input.endsOn(),"UNUSED_AT_REVIEW");
    }

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    Optional<AcademicTerm> observe(String actor,UUID school,UUID year,AcademicTermCreationInput input){
        var window=begin(actor,school,year);
        var found=known(actor,school,year,input,window);
        if(found.isPresent()&&(!found.get().startsOn().equals(input.startsOn())||!found.get().endsOn().equals(input.endsOn())))
            throw new ResponseStatusException(HttpStatus.CONFLICT);
        // Exact current stored identity only; the recorded dates are not a
        // new eligibility decision, reservation, or evidence of a particular caller.
        return found;
    }

    private AcademicYear begin(String actor,UUID school,UUID year){
        schools.scope(school);
        require(actor,school);
        AcademicCatalogueLock.sharedReadCommitted(db,school);
        require(actor,school);
        return year(actor,school,year);
    }

    private Optional<AcademicTerm> known(String actor,UUID school,UUID year,AcademicTermCreationInput input,AcademicYear initial){
        var observed=lookup(school,year,input);
        require(actor,school);
        var current=lookup(school,year,input);
        require(actor,school);
        if(!initial.equals(year(actor,school,year))||!observed.equals(current))throw new ResponseStatusException(HttpStatus.CONFLICT);
        return current;
    }
    private AcademicYear year(String actor,UUID school,UUID year){
        var found=db.sql("""
            select id,label,starts_on,ends_on from academic_year where school_id=:school and id=:year
            """).param("school",school).param("year",year).query(AcademicYear.class).optional();
        require(actor,school);
        return found.orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
    }
    private Optional<AcademicTerm> lookup(UUID school,UUID year,AcademicTermCreationInput input){
        return db.sql("""
            select id,label,starts_on,ends_on from academic_term
            where school_id=:school and year_id=:year and label=:label
            """).param("school",school).param("year",year).param("label",input.label()).query(AcademicTerm.class).optional();
    }
    private void require(String actor,UUID school){
        boolean permitted=db.sql("""
            select count(distinct rp.permission)=2
            from school_membership m
            join school s on s.id=m.school_id and s.active
            join membership_role mr on mr.school_id=m.school_id and mr.subject=m.subject
            join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
            where m.school_id=:school and m.subject=:actor and m.active
              and rp.permission in ('academics.read','academics.manage')
              and not exists (
                select 1 from school_module_catalog module
                left join school_module_setting setting on setting.school_id=m.school_id and setting.module_key=module.module_key
                where module.module_key=split_part(rp.permission,'.',1) and not coalesce(setting.enabled,module.default_enabled))
            """).param("school",school).param("actor",actor).query(Boolean.class).single();
        if(!permitted)throw new ResponseStatusException(HttpStatus.FORBIDDEN);
    }
}
