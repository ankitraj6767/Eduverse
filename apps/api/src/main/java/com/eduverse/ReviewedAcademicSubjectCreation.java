package com.eduverse;

import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import jakarta.servlet.http.HttpServletRequest;
import java.io.IOException;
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

/** Read-only known subject code and exact label observation. */
@RestController
@RequestMapping("/api/v1/schools/{school}/academic-years/{year}/subjects")
class ReviewedAcademicSubjectCreation {
    private final ReviewedAcademicSubjectCreationService service;
    ReviewedAcademicSubjectCreation(ReviewedAcademicSubjectCreationService service){this.service=service;}

    @PostMapping(value="/creation-review",consumes=MediaType.APPLICATION_JSON_VALUE)
    ResponseEntity<AcademicSubjectCreationReview> review(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID year,@RequestBody AcademicSubjectCreationInput input,HttpServletRequest request){
        if(hasQuery(request))return ResponseEntity.badRequest().cacheControl(CacheControl.noStore()).build();
        try{
            return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(service.review(SchoolDirectory.subject(jwt),school,year,input));
        }catch(ResponseStatusException denied){return neutral(denied);}
    }

    @PostMapping(value="/creation-observation",consumes=MediaType.APPLICATION_JSON_VALUE)
    ResponseEntity<AcademicSubject> observe(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID year,@RequestBody AcademicSubjectCreationInput input,HttpServletRequest request){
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

@JsonDeserialize(using=AcademicSubjectCreationInput.Decode.class)
record AcademicSubjectCreationInput(String code,String label){
    @Override public String toString(){return "AcademicSubjectCreationInput";}
    static final class Decode extends JsonDeserializer<AcademicSubjectCreationInput>{
        @Override public AcademicSubjectCreationInput deserialize(JsonParser parser,DeserializationContext context)throws IOException{
            if(parser.currentToken()!=JsonToken.START_OBJECT)return bad(context);
            String code=null,label=null;
            var seen=new HashSet<String>();
            while(parser.nextToken()!=JsonToken.END_OBJECT){
                if(parser.currentToken()!=JsonToken.FIELD_NAME||!seen.add(parser.currentName()))return bad(context);
                String key=parser.currentName();
                if((!key.equals("code")&&!key.equals("label"))||parser.nextToken()!=JsonToken.VALUE_STRING)return bad(context);
                String value=parser.getText();
                if(key.equals("code")){
                    if(!value.matches("[A-Za-z0-9][A-Za-z0-9_-]{0,23}"))return bad(context);
                    code=value.toUpperCase(java.util.Locale.ROOT);
                }else{
                    if(value.isBlank()||value.length()>100||value.codePoints().anyMatch(cp->cp==0||Character.getType(cp)==Character.SURROGATE))return bad(context);
                    label=value.strip();
                }
            }
            if(label==null||code==null||parser.nextToken()!=null)return bad(context);
            return new AcademicSubjectCreationInput(code,label);
        }
        private static <T>T bad(DeserializationContext context)throws IOException{
            return context.reportInputMismatch(AcademicSubjectCreationInput.class,"Expected exact subject code and label");
        }
    }
}
record AcademicSubjectCreationReview(UUID schoolId,UUID yearId,String code,String label,String observation){
    @Override public String toString(){return "AcademicSubjectCreationReview";}
}

@Service
class ReviewedAcademicSubjectCreationService {
    private final JdbcClient db;
    private final SchoolService schools;
    ReviewedAcademicSubjectCreationService(JdbcClient db,SchoolService schools){this.db=db;this.schools=schools;}

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    AcademicSubjectCreationReview review(String actor,UUID school,UUID year,AcademicSubjectCreationInput input){
        begin(actor,school,year);
        var exact=known(actor,school,year,input);
        if(exact.isPresent())throw new ResponseStatusException(HttpStatus.CONFLICT);
        // This is a short current observation, never a reservation: a later
        // existing legacy POST still independently enforces its unique code.
        return new AcademicSubjectCreationReview(school,year,input.code(),input.label(),"UNUSED_AT_REVIEW");
    }

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    Optional<AcademicSubject> observe(String actor,UUID school,UUID year,AcademicSubjectCreationInput input){
        begin(actor,school,year);
        // Merely observes the exact unique current code and matching label;
        // not proof of which caller or prior operation created it.
        var exact=known(actor,school,year,input);
        if(exact.isPresent()&&!exact.get().label().equals(input.label()))throw new ResponseStatusException(HttpStatus.CONFLICT);
        return exact;
    }

    private void begin(String actor,UUID school,UUID year){
        schools.scope(school);
        require(actor,school);
        AcademicCatalogueLock.sharedReadCommitted(db,school);
        require(actor,school);
        requireYear(actor,school,year);
    }

    private Optional<AcademicSubject> known(String actor,UUID school,UUID year,AcademicSubjectCreationInput input){
        var observed=lookup(school,year,input);
        require(actor,school);
        requireYear(actor,school,year);
        var current=lookup(school,year,input);
        require(actor,school);
        requireYear(actor,school,year);
        if(!observed.equals(current))throw new ResponseStatusException(HttpStatus.CONFLICT);
        return current;
    }
    private Optional<AcademicSubject> lookup(UUID school,UUID year,AcademicSubjectCreationInput input){
        return db.sql("""
            select id,code,label from academic_subject
            where school_id=:school and year_id=:year and code=:code
            """).param("school",school).param("year",year).param("code",input.code())
            .query(AcademicSubject.class).optional();
    }
    private void requireYear(String actor,UUID school,UUID year){
        boolean exists=db.sql("select exists(select 1 from academic_year where school_id=:school and id=:year)")
            .param("school",school).param("year",year).query(Boolean.class).single();
        require(actor,school);
        if(!exists)throw new ResponseStatusException(HttpStatus.NOT_FOUND);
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
