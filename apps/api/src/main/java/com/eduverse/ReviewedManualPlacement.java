package com.eduverse;

import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import jakarta.servlet.http.HttpServletRequest;
import java.io.IOException;
import java.time.LocalDate;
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

/** Observes only an explicitly known proposed placement, never eligibility or causation. */
@RestController
@RequestMapping("/api/v1/schools/{school}/academic-years/{year}/students/{student}/placement")
class ReviewedManualPlacement {
    private final ReviewedManualPlacementService service;
    ReviewedManualPlacement(ReviewedManualPlacementService service){this.service=service;}

    @PostMapping(value="/review",consumes=MediaType.APPLICATION_JSON_VALUE)
    ResponseEntity<ManualPlacementReview> review(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,
        @PathVariable UUID student,@RequestBody ManualPlacementInput input,HttpServletRequest request){
        if(hasQuery(request))return ResponseEntity.badRequest().cacheControl(CacheControl.noStore()).build();
        try{
            return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(service.review(SchoolDirectory.subject(jwt),school,year,student,input.classId()));
        }catch(ResponseStatusException denied){return ResponseEntity.status(denied.getStatusCode()).cacheControl(CacheControl.noStore()).build();}
    }

    @PostMapping(value="/recorded-observation",consumes=MediaType.APPLICATION_JSON_VALUE)
    ResponseEntity<StudentPlacement> observe(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,
        @PathVariable UUID student,@RequestBody ManualPlacementInput input,HttpServletRequest request){
        if(hasQuery(request))return ResponseEntity.badRequest().cacheControl(CacheControl.noStore()).build();
        try{
            return service.observe(SchoolDirectory.subject(jwt),school,year,student,input.classId())
                .map(row->ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(row))
                .orElseGet(()->ResponseEntity.notFound().cacheControl(CacheControl.noStore()).build());
        }catch(ResponseStatusException denied){return ResponseEntity.status(denied.getStatusCode()).cacheControl(CacheControl.noStore()).build();}
    }

    private static boolean hasQuery(HttpServletRequest request){return request.getQueryString()!=null||!request.getParameterMap().isEmpty();}
}

@JsonDeserialize(using=ManualPlacementInput.Decode.class)
record ManualPlacementInput(UUID classId){
    static final class Decode extends JsonDeserializer<ManualPlacementInput>{
        @Override public ManualPlacementInput deserialize(JsonParser parser,DeserializationContext context)throws IOException{
            if(parser.currentToken()!=JsonToken.START_OBJECT||parser.nextToken()!=JsonToken.FIELD_NAME||
                !"classId".equals(parser.currentName())||parser.nextToken()!=JsonToken.VALUE_STRING)return bad(context);
            String value=parser.getText();
            if(!value.matches("[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}")||
                parser.nextToken()!=JsonToken.END_OBJECT||parser.nextToken()!=null)return bad(context);
            return new ManualPlacementInput(UUID.fromString(value));
        }
        private static <T>T bad(DeserializationContext context)throws IOException{
            return context.reportInputMismatch(ManualPlacementInput.class,"Expected exact known class");
        }
    }
}

record ManualPlacementReview(UUID schoolId,UUID studentId,UUID yearId,String yearLabel,LocalDate startsOn,LocalDate endsOn,
                             UUID classId,String classLabel,String section,String observation){}

@Service
class ReviewedManualPlacementService{
    private final JdbcClient db;
    private final SchoolService schools;
    ReviewedManualPlacementService(JdbcClient db,SchoolService schools){this.db=db;this.schools=schools;}

    private record Basis(UUID yearId,String yearLabel,LocalDate startsOn,LocalDate endsOn,
                         UUID classId,String classLabel,String section,UUID recordedClassId){}

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    ManualPlacementReview review(String actor,UUID school,UUID year,UUID student,UUID classId){
        Basis row=point(actor,school,year,student,classId);
        return new ManualPlacementReview(school,student,year,row.yearLabel(),row.startsOn(),row.endsOn(),classId,row.classLabel(),row.section(),
            row.recordedClassId()==null?"ABSENT_AT_REVIEW":"SAME_CLASS_RECORDED");
    }

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    Optional<StudentPlacement> observe(String actor,UUID school,UUID year,UUID student,UUID classId){
        Basis row=point(actor,school,year,student,classId);
        return row.recordedClassId()==null?Optional.empty():Optional.of(new StudentPlacement(student,year,classId));
    }

    private Basis point(String actor,UUID school,UUID year,UUID student,UUID classId){
        schools.scope(school);
        PlacementReadAuthority.require(db,actor,school,true);
        AcademicCatalogueLock.sharedReadCommitted(db,school);
        PlacementReadAuthority.require(db,actor,school,true);
        var first=lookup(school,year,student,classId);
        PlacementReadAuthority.require(db,actor,school,true);
        var current=lookup(school,year,student,classId);
        PlacementReadAuthority.require(db,actor,school,true);
        if(!first.equals(current))throw new ResponseStatusException(HttpStatus.CONFLICT);
        Basis basis=current.orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
        if(basis.recordedClassId()!=null&&!basis.recordedClassId().equals(classId))
            throw new ResponseStatusException(HttpStatus.CONFLICT);
        return basis;
    }

    private Optional<Basis> lookup(UUID school,UUID year,UUID student,UUID classId){
        return db.sql("""
            select y.id as year_id,y.label as year_label,y.starts_on,y.ends_on,c.id as class_id,c.label as class_label,c.section,
                   p.class_id as recorded_class_id
            from academic_year y
            join academic_class c on c.school_id=y.school_id and c.year_id=y.id and c.id=:class
            join student s on s.school_id=y.school_id and s.id=:student
            left join student_placement p on p.school_id=s.school_id and p.student_id=s.id and p.year_id=y.id
            where y.school_id=:school and y.id=:year
            """).param("school",school).param("year",year).param("student",student).param("class",classId).query(Basis.class).optional();
    }
}

/** Literal existing grants, together in one fresh active school/member snapshot. */
final class PlacementReadAuthority{
    private PlacementReadAuthority(){}
    static void require(JdbcClient db,String actor,UUID school,boolean manage){
        boolean permitted=db.sql("""
            select count(distinct rp.permission)=:required
            from school_membership m
            join school s on s.id=m.school_id and s.active
            join membership_role mr on mr.school_id=m.school_id and mr.subject=m.subject
            join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
            left join school_module_catalog mod on mod.module_key=split_part(rp.permission,'.',1)
            left join school_module_setting pref on pref.school_id=m.school_id and pref.module_key=mod.module_key
            where m.school_id=:school and m.subject=:actor and m.active
              and (rp.permission in ('academics.read','students.read') or (:manage and rp.permission='academics.manage'))
              and coalesce(pref.enabled,mod.default_enabled,true)
            """).param("school",school).param("actor",actor).param("manage",manage).param("required",manage?3:2).query(Boolean.class).single();
        if(!permitted)throw new ResponseStatusException(HttpStatus.FORBIDDEN);
    }
}
