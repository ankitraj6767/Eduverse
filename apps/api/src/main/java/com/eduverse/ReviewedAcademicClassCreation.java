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

/** Read-only known class/section review and exact pair observation. */
@RestController
@RequestMapping("/api/v1/schools/{school}/academic-years/{year}/classes")
class ReviewedAcademicClassCreation {
    private final ReviewedAcademicClassCreationService service;
    ReviewedAcademicClassCreation(ReviewedAcademicClassCreationService service){this.service=service;}

    @PostMapping(value="/creation-review",consumes=MediaType.APPLICATION_JSON_VALUE)
    ResponseEntity<AcademicClassCreationReview> review(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID year,@RequestBody AcademicClassCreationInput input,HttpServletRequest request){
        if(hasQuery(request))return ResponseEntity.badRequest().cacheControl(CacheControl.noStore()).build();
        try{
            return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(service.review(SchoolDirectory.subject(jwt),school,year,input));
        }catch(ResponseStatusException denied){return neutral(denied);}
    }

    @PostMapping(value="/creation-observation",consumes=MediaType.APPLICATION_JSON_VALUE)
    ResponseEntity<AcademicClass> observe(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID year,@RequestBody AcademicClassCreationInput input,HttpServletRequest request){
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

@JsonDeserialize(using=AcademicClassCreationInput.Decode.class)
record AcademicClassCreationInput(String label,String section){
    @Override public String toString(){return "AcademicClassCreationInput";}
    static final class Decode extends JsonDeserializer<AcademicClassCreationInput>{
        @Override public AcademicClassCreationInput deserialize(JsonParser parser,DeserializationContext context)throws IOException{
            if(parser.currentToken()!=JsonToken.START_OBJECT)return bad(context);
            String label=null,section=null;
            var seen=new HashSet<String>();
            while(parser.nextToken()!=JsonToken.END_OBJECT){
                if(parser.currentToken()!=JsonToken.FIELD_NAME||!seen.add(parser.currentName()))return bad(context);
                String key=parser.currentName();
                if((!key.equals("label")&&!key.equals("section"))||parser.nextToken()!=JsonToken.VALUE_STRING)return bad(context);
                String value=parser.getText();
                if(value.isBlank()||value.length()>(key.equals("label")?100:80)||
                    value.codePoints().anyMatch(cp->cp==0||Character.getType(cp)==Character.SURROGATE))return bad(context);
                if(key.equals("label"))label=value.strip();else section=value.strip();
            }
            if(label==null||section==null||parser.nextToken()!=null)return bad(context);
            return new AcademicClassCreationInput(label,section);
        }
        private static <T>T bad(DeserializationContext context)throws IOException{
            return context.reportInputMismatch(AcademicClassCreationInput.class,"Expected exact class and section");
        }
    }
}
record AcademicClassCreationReview(UUID schoolId,UUID yearId,String label,String section,String observation){
    @Override public String toString(){return "AcademicClassCreationReview";}
}

@Service
class ReviewedAcademicClassCreationService {
    private final JdbcClient db;
    private final SchoolService schools;
    ReviewedAcademicClassCreationService(JdbcClient db,SchoolService schools){this.db=db;this.schools=schools;}

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    AcademicClassCreationReview review(String actor,UUID school,UUID year,AcademicClassCreationInput input){
        begin(actor,school,year);
        var exact=pair(actor,school,year,input);
        if(exact.isPresent())throw new ResponseStatusException(HttpStatus.CONFLICT);
        // This is a short current observation, never a reservation: a later
        // existing legacy POST still independently enforces its unique pair.
        return new AcademicClassCreationReview(school,year,input.label(),input.section(),"UNUSED_AT_REVIEW");
    }

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    Optional<AcademicClass> observe(String actor,UUID school,UUID year,AcademicClassCreationInput input){
        begin(actor,school,year);
        // Merely observes the exact unique current pair; not proof of which
        // caller or prior operation created it.
        return pair(actor,school,year,input);
    }

    private void begin(String actor,UUID school,UUID year){
        schools.scope(school);
        require(actor,school);
        AcademicCatalogueLock.sharedReadCommitted(db,school);
        require(actor,school);
        requireYear(actor,school,year);
    }

    private Optional<AcademicClass> pair(String actor,UUID school,UUID year,AcademicClassCreationInput input){
        var observed=lookup(school,year,input);
        require(actor,school);
        requireYear(actor,school,year);
        var current=lookup(school,year,input);
        require(actor,school);
        requireYear(actor,school,year);
        if(!observed.equals(current))throw new ResponseStatusException(HttpStatus.CONFLICT);
        return current;
    }
    private Optional<AcademicClass> lookup(UUID school,UUID year,AcademicClassCreationInput input){
        return db.sql("""
            select id,year_id,label,section from academic_class
            where school_id=:school and year_id=:year and label=:label and section=:section
            """).param("school",school).param("year",year).param("label",input.label()).param("section",input.section())
            .query(AcademicClass.class).optional();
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
