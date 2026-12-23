package com.eduverse;

import jakarta.validation.Valid;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;
import java.time.LocalDate;
import java.util.List;
import java.util.Locale;
import java.util.UUID;
import org.springframework.dao.DuplicateKeyException;
import org.springframework.http.HttpStatus;
import org.springframework.http.CacheControl;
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
@RequestMapping("/api/v1/schools/{school}/academic-years/{year}")
class Curriculum {
    private final CurriculumService curriculum;
    Curriculum(CurriculumService curriculum) { this.curriculum=curriculum; }

    @GetMapping("/terms")
    List<AcademicTerm> terms(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year) {
        return curriculum.terms(SchoolDirectory.subject(jwt),school,year);
    }

    @PostMapping("/terms")
    ResponseEntity<AcademicTerm> addTerm(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,
            @Valid @RequestBody NewTerm input) {
        try { return ResponseEntity.status(HttpStatus.CREATED).cacheControl(CacheControl.noStore())
            .body(curriculum.term(SchoolDirectory.subject(jwt),school,year,input)); }
        catch(DuplicateKeyException ignored) { throw new ResponseStatusException(HttpStatus.CONFLICT); }
    }

    @GetMapping("/subjects")
    List<AcademicSubject> subjects(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year) {
        return curriculum.subjects(SchoolDirectory.subject(jwt),school,year);
    }

    @PostMapping("/subjects")
    ResponseEntity<AcademicSubject> addSubject(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,
            @Valid @RequestBody NewSubject input) {
        try { return ResponseEntity.status(HttpStatus.CREATED).cacheControl(CacheControl.noStore())
            .body(curriculum.subject(SchoolDirectory.subject(jwt),school,year,input)); }
        catch(DuplicateKeyException ignored) { throw new ResponseStatusException(HttpStatus.CONFLICT); }
    }
}

record AcademicTerm(UUID id,String label,LocalDate startsOn,LocalDate endsOn) {}
record AcademicSubject(UUID id,String code,String label) {}
record NewTerm(@NotBlank @Size(max=100) String label,@NotNull LocalDate startsOn,@NotNull LocalDate endsOn) {}
record NewSubject(@NotBlank @Pattern(regexp="^[A-Za-z0-9][A-Za-z0-9_-]{0,23}$") String code,
                  @NotBlank @Size(max=100) String label) {}

@Service
class CurriculumService {
    private final JdbcClient db;
    private final SchoolService schools;
    CurriculumService(JdbcClient db,SchoolService schools) { this.db=db; this.schools=schools; }

    @Transactional
    List<AcademicTerm> terms(String actor,UUID school,UUID year) {
        loadYear(actor,school,year,"academics.read");
        return db.sql("""
            select id,label,starts_on,ends_on from academic_term
            where school_id=:school and year_id=:year order by starts_on,id limit 100
            """).param("school",school).param("year",year).query(AcademicTerm.class).list();
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    AcademicTerm term(String actor,UUID school,UUID year,NewTerm body) {
        termWindow(actor,school,year);
        // Common gate also serializes complete reviewed next-year term plans.
        AcademicCatalogueLock.writer(db,school);
        var window=termWindow(actor,school,year);
        validateTermDates(window,body.startsOn(),body.endsOn());
        var result=new AcademicTerm(UUID.randomUUID(),body.label().strip(),body.startsOn(),body.endsOn());
        int inserted=db.sql("""
            insert into academic_term(school_id,year_id,id,label,starts_on,ends_on)
            values(:school,:year,:id,:label,:start,:end) on conflict do nothing
            """).param("school",school).param("year",year).param("id",result.id()).param("label",result.label())
            .param("start",result.startsOn()).param("end",result.endsOn()).update();
        schools.require(actor,school,"academics.manage");
        if(inserted!=1)throw new ResponseStatusException(HttpStatus.CONFLICT);
        audit(actor,school,year,result.id(),"academic.term.created");
        schools.require(actor,school,"academics.manage");
        var recorded=db.sql("""
            select id,label,starts_on,ends_on from academic_term
            where school_id=:school and year_id=:year and id=:id
            """).param("school",school).param("year",year).param("id",result.id()).query(AcademicTerm.class).optional();
        var current=termWindow(actor,school,year);
        if(!window.equals(current)||recorded.isEmpty()||!result.equals(recorded.get()))throw new ResponseStatusException(HttpStatus.CONFLICT);
        return recorded.get();
    }

    private AcademicYear termWindow(String actor,UUID school,UUID year) {
        schools.require(actor,school,"academics.manage");
        schools.scope(school);
        var window=db.sql("""
            select id,label,starts_on,ends_on from academic_year where school_id=:school and id=:year
            """).param("school",school).param("year",year).query(AcademicYear.class).optional();
        schools.require(actor,school,"academics.manage");
        return window.orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
    }

    static void validateTermDates(AcademicYear window,LocalDate startsOn,LocalDate endsOn) {
        if(startsOn.isBefore(window.startsOn())||endsOn.isAfter(window.endsOn())
            ||endsOn.isBefore(startsOn))throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
    }

    @Transactional
    List<AcademicSubject> subjects(String actor,UUID school,UUID year) {
        loadYear(actor,school,year,"academics.read");
        return db.sql("""
            select id,code,label from academic_subject
            where school_id=:school and year_id=:year order by code,id limit 400
            """).param("school",school).param("year",year).query(AcademicSubject.class).list();
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    AcademicSubject subject(String actor,UUID school,UUID year,NewSubject body) {
        subjectYear(actor,school,year);
        // Common catalogue writer gate also serializes reviewed next-year subject copies.
        AcademicCatalogueLock.writer(db,school);
        subjectYear(actor,school,year);
        var result=new AcademicSubject(UUID.randomUUID(),body.code().toUpperCase(Locale.ROOT),body.label().strip());
        int inserted=db.sql("""
            insert into academic_subject(school_id,year_id,id,code,label)
            values(:school,:year,:id,:code,:label) on conflict do nothing
            """).param("school",school).param("year",year).param("id",result.id()).param("label",result.label())
            .param("code",result.code()).update();
        schools.require(actor,school,"academics.manage");
        if(inserted!=1)throw new ResponseStatusException(HttpStatus.CONFLICT);
        audit(actor,school,year,result.id(),"academic.subject.created");
        schools.require(actor,school,"academics.manage");
        var recorded=db.sql("""
            select id,code,label from academic_subject where school_id=:school and year_id=:year and id=:id
            """).param("school",school).param("year",year).param("id",result.id()).query(AcademicSubject.class).optional();
        subjectYear(actor,school,year);
        if(recorded.isEmpty()||!result.equals(recorded.get()))throw new ResponseStatusException(HttpStatus.CONFLICT);
        return recorded.get();
    }

    private void subjectYear(String actor,UUID school,UUID year) {
        schools.require(actor,school,"academics.manage");
        schools.scope(school);
        boolean exists=db.sql("""
            select exists(select 1 from academic_year where school_id=:school and id=:year)
            """).param("school",school).param("year",year).query(Boolean.class).single();
        schools.require(actor,school,"academics.manage");
        if(!exists)throw new ResponseStatusException(HttpStatus.NOT_FOUND);
    }

    private AcademicYear loadYear(String actor,UUID school,UUID year,String capability) {
        schools.require(actor,school,capability);
        schools.scope(school);
        return db.sql("""
            select id,label,starts_on,ends_on from academic_year where school_id=:school and id=:year
            """).param("school",school).param("year",year).query(AcademicYear.class).optional()
            .orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
    }

    private void audit(String actor,UUID school,UUID year,UUID id,String action) {
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id)
            values(:audit,:school,:actor,:action,:id,:year)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor)
            .param("action",action).param("id",id).param("year",year).update();
    }
}
