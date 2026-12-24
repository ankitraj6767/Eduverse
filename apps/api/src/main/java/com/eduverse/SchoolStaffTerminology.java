package com.eduverse;

import com.fasterxml.jackson.annotation.JsonAnySetter;
import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import com.fasterxml.jackson.databind.JsonNode;
import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import java.io.IOException;
import java.util.IllformedLocaleException;
import java.util.Locale;
import java.util.UUID;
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

@RestController
@RequestMapping("/api/v1/schools/{school}/staff-terminology")
class SchoolStaffTerminology {
    private final StaffTerminologyService service;
    SchoolStaffTerminology(StaffTerminologyService service){this.service=service;}

    @GetMapping
    ResponseEntity<StaffTerminologyView> read(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school){
        return ok(service.read(SchoolDirectory.subject(jwt),school));
    }
    @PutMapping
    ResponseEntity<StaffTerminologyView> configure(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @Valid @RequestBody StaffTerminologyInput input){
        return ok(service.configure(SchoolDirectory.subject(jwt),school,input));
    }
    private static <T> ResponseEntity<T> ok(T body){return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(body);}
}

enum StaffClassTerm {
    CLASS("Class","Classes"),GRADE("Grade","Grades"),YEAR_GROUP("Year group","Year groups"),COHORT("Cohort","Cohorts");
    final String singular,plural;
    StaffClassTerm(String singular,String plural){this.singular=singular;this.plural=plural;}
}
enum StaffSectionTerm {
    SECTION("Section","Sections"),DIVISION("Division","Divisions"),GROUP("Group","Groups");
    final String singular,plural;
    StaffSectionTerm(String singular,String plural){this.singular=singular;this.plural=plural;}
}
record StaffTerminologyProfile(StaffClassTerm classTerm,StaffSectionTerm sectionTerm){}
record StaffTerminologyLabels(String classSingular,String classPlural,String sectionSingular,String sectionPlural){}
record StaffTerminologyView(long revision,String schoolLocale,boolean appliesToLocale,StaffTerminologyProfile profile,StaffTerminologyLabels labels){}
record StoredStaffTerminology(String schoolLocale,String classTerm,String sectionTerm,long revision){}
record StaffTerminologyInput(
    @JsonDeserialize(using=TerminologyRevisionToken.class) @NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision,
    @NotBlank @Size(max=35) String expectedSchoolLocale,
    @NotNull @Pattern(regexp="CLASS|GRADE|YEAR_GROUP|COHORT") String classTerm,
    @NotNull @Pattern(regexp="SECTION|DIVISION|GROUP") String sectionTerm){
    @JsonAnySetter void reject(String ignored,JsonNode value){throw new IllegalArgumentException("Unexpected terminology field");}
}

final class TerminologyRevisionToken extends JsonDeserializer<Long> {
    @Override public Long deserialize(JsonParser parser,DeserializationContext context)throws IOException{
        if(!parser.hasToken(JsonToken.VALUE_NUMBER_INT))return context.reportInputMismatch(Long.class,"Expected an exact terminology revision");
        return parser.getLongValue();
    }
}
@Service
class StaffTerminologyService {
    private static final String MODULE="staff_terminology", READ=MODULE+".read", CONFIGURE=MODULE+".configure";
    private final JdbcClient db;
    private final SchoolService schools;
    StaffTerminologyService(JdbcClient db,SchoolService schools){this.db=db;this.schools=schools;}

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    StaffTerminologyView read(String actor,UUID school){
        scope(school);
        requireRead(actor,school);
        var stored=snapshot(school);
        requireRead(actor,school);
        return view(stored);
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    StaffTerminologyView configure(String actor,UUID school,StaffTerminologyInput input){
        scope(school);
        schools.require(actor,school,CONFIGURE);
        validateLocale(input.expectedSchoolLocale());
        // Keep current branding-owned school locale stable, without changing its data or revision.
        var reviewed=db.sql("select locale from school where id=:school and active for share").param("school",school)
            .query(String.class).optional().orElseThrow(StaffTerminologyService::forbidden);
        db.sql("select 1 from (select pg_advisory_xact_lock(hashtextextended(:key,0))) as staff_terminology_lock")
            .param("key","eduverse:staff-terminology:"+school).query(Integer.class).single();
        schools.require(actor,school,CONFIGURE);
        var current=snapshot(school);
        // The profile snapshot can wait independently of the advisory lock.
        // Reprove even before no-op or stale-revision responses.
        schools.require(actor,school,CONFIGURE);
        // Stale review must fail before testing for a no-op.
        if(current.revision()!=input.expectedRevision()||!reviewed.equals(input.expectedSchoolLocale())
                ||!reviewed.equals(current.schoolLocale()))throw conflict();
        if(current.classTerm().equals(input.classTerm())&&current.sectionTerm().equals(input.sectionTerm()))return view(current);
        long revision=current.revision()+1;
        var saved=current.revision()==0?db.sql("""
            insert into school_staff_terminology(school_id,class_term,section_term,revision)
            values(:school,:class,:section,1)
            """).param("school",school).param("class",input.classTerm()).param("section",input.sectionTerm()).update()
            :db.sql("""
                update school_staff_terminology set class_term=:class,section_term=:section,revision=revision+1
                where school_id=:school and revision=:revision
                """).param("school",school).param("class",input.classTerm()).param("section",input.sectionTerm())
                .param("revision",input.expectedRevision()).update();
        // The insert/update may itself wait; denial takes precedence over a CAS conflict.
        schools.require(actor,school,CONFIGURE);
        if(saved!=1)throw conflict();
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,occurred_at)
            values(:id,:school,:actor,'school.staff-terminology.changed',:school,clock_timestamp())
            """).param("id",UUID.randomUUID()).param("school",school).param("actor",actor).update();
        // The audit may also wait. A late loss rolls the profile and audit back together.
        schools.require(actor,school,CONFIGURE);
        var confirmed=snapshot(school);
        schools.require(actor,school,CONFIGURE);
        if(!confirmed.equals(new StoredStaffTerminology(reviewed,input.classTerm(),input.sectionTerm(),revision)))throw conflict();
        return view(confirmed);
    }

    private StoredStaffTerminology snapshot(UUID school){
        return db.sql("""
            select s.locale as school_locale,coalesce(t.class_term,'CLASS') as class_term,
                   coalesce(t.section_term,'SECTION') as section_term,coalesce(t.revision,0) as revision
            from school s left join school_staff_terminology t on t.school_id=s.id
            where s.id=:school and s.active
            """).param("school",school).query(StoredStaffTerminology.class).optional().orElseThrow(StaffTerminologyService::forbidden);
    }
    private void scope(UUID school){schools.scope(school);SchoolModuleService.lock(db,school,MODULE,true);}
    private void requireRead(String actor,UUID school){
        if(!schools.hasPermission(actor,school,READ)&&!schools.hasPermission(actor,school,CONFIGURE))throw forbidden();
    }
    private static void validateLocale(String tag){
        try{if(new Locale.Builder().setLanguageTag(tag).build().getLanguage().isEmpty())throw new IllformedLocaleException();}
        catch(IllformedLocaleException malformed){throw new ResponseStatusException(HttpStatus.BAD_REQUEST);}
    }
    private static StaffTerminologyView view(StoredStaffTerminology stored){
        var configuredClass=StaffClassTerm.valueOf(stored.classTerm());
        var configuredSection=StaffSectionTerm.valueOf(stored.sectionTerm());
        boolean english=Locale.forLanguageTag(stored.schoolLocale()).getLanguage().equals("en");
        var cls=english?configuredClass:StaffClassTerm.CLASS;
        var section=english?configuredSection:StaffSectionTerm.SECTION;
        return new StaffTerminologyView(stored.revision(),stored.schoolLocale(),english,
            new StaffTerminologyProfile(configuredClass,configuredSection),
            new StaffTerminologyLabels(cls.singular,cls.plural,section.singular,section.plural));
    }
    private static ResponseStatusException conflict(){return new ResponseStatusException(HttpStatus.CONFLICT);}
    private static ResponseStatusException forbidden(){return new ResponseStatusException(HttpStatus.FORBIDDEN);}
}
