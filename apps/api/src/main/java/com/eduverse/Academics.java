package com.eduverse;

import jakarta.validation.Valid;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;
import java.time.LocalDate;
import java.util.List;
import java.util.UUID;
import org.springframework.dao.DuplicateKeyException;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/v1/schools/{school}/academic-years")
class Academics {
    private final AcademicService academics;
    Academics(AcademicService academics) { this.academics=academics; }

    @GetMapping
    List<AcademicYear> years(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school) {
        return academics.years(SchoolDirectory.subject(jwt),school);
    }

    @PostMapping
    @ResponseStatus(HttpStatus.CREATED)
    AcademicYear addYear(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@Valid @RequestBody NewYear body) {
        try { return academics.addYear(SchoolDirectory.subject(jwt),school,body); }
        catch (DuplicateKeyException ignored) { throw new ResponseStatusException(HttpStatus.CONFLICT,"Year label already exists"); }
    }

    @GetMapping("/{year}/classes")
    List<AcademicClass> classes(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year) {
        return academics.classes(SchoolDirectory.subject(jwt),school,year);
    }

    @PostMapping("/{year}/classes")
    @ResponseStatus(HttpStatus.CREATED)
    AcademicClass addClass(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,
                           @Valid @RequestBody NewClass body) {
        try { return academics.addClass(SchoolDirectory.subject(jwt),school,year,body); }
        catch (DuplicateKeyException ignored) { throw new ResponseStatusException(HttpStatus.CONFLICT,"Class and section already exist"); }
    }
}

record AcademicYear(UUID id,String label,LocalDate startsOn,LocalDate endsOn) {}
record AcademicClass(UUID id,UUID yearId,String label,String section) {}
record NewYear(@NotBlank @Size(max=100) String label,@NotNull LocalDate startsOn,@NotNull LocalDate endsOn) {}
record NewClass(@NotBlank @Size(max=100) String label,@NotBlank @Size(max=80) String section) {}

@Service
class AcademicService {
    private final JdbcClient db;
    private final SchoolService schools;
    AcademicService(JdbcClient db,SchoolService schools) { this.db=db; this.schools=schools; }

    @Transactional
    List<AcademicYear> years(String actor,UUID school) {
        schools.require(actor,school,"academics.read");
        schools.scope(school);
        return db.sql("""
            select id,label,starts_on,ends_on from academic_year where school_id=:school
            order by starts_on desc,id limit 200
            """).param("school",school).query(AcademicYear.class).list();
    }

    @Transactional
    AcademicYear addYear(String actor,UUID school,NewYear body) {
        schools.require(actor,school,"academics.manage");
        schools.scope(school);
        if (body.endsOn().isBefore(body.startsOn())) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST,"Academic year must end on or after its start");
        }
        if (body.startsOn().getYear()<1900 || body.endsOn().getYear()>9999) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST,"Academic year dates are outside the supported range");
        }
        var year=new AcademicYear(UUID.randomUUID(),body.label().strip(),body.startsOn(),body.endsOn());
        db.sql("""
            insert into academic_year(school_id,id,label,starts_on,ends_on)
            values(:school,:id,:label,:starts,:ends)
            """).param("school",school).param("id",year.id()).param("label",year.label())
            .param("starts",year.startsOn()).param("ends",year.endsOn()).update();
        audit(actor,school,year.id(),"academic.year.created");
        return year;
    }

    @Transactional
    List<AcademicClass> classes(String actor,UUID school,UUID year) {
        schools.require(actor,school,"academics.read");
        schools.scope(school);
        requireYear(school,year);
        return db.sql("""
            select id,year_id,label,section from academic_class
            where school_id=:school and year_id=:year order by label,section,id limit 400
            """).param("school",school).param("year",year).query(AcademicClass.class).list();
    }

    @Transactional
    AcademicClass addClass(String actor,UUID school,UUID year,NewClass body) {
        schools.require(actor,school,"academics.manage");
        schools.scope(school);
        requireYear(school,year);
        var result=new AcademicClass(UUID.randomUUID(),year,body.label().strip(),body.section().strip());
        db.sql("""
            insert into academic_class(school_id,year_id,id,label,section)
            values(:school,:year,:id,:label,:section)
            """).param("school",school).param("year",year).param("id",result.id())
            .param("label",result.label()).param("section",result.section()).update();
        audit(actor,school,result.id(),"academic.class.created");
        return result;
    }

    private void requireYear(UUID school,UUID year) {
        boolean exists=db.sql("""
            select exists(select 1 from academic_year where school_id=:school and id=:year)
            """).param("school",school).param("year",year).query(Boolean.class).single();
        if (!exists) throw new ResponseStatusException(HttpStatus.NOT_FOUND);
    }

    private void audit(String actor,UUID school,UUID id,String action) {
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id)
            values(:audit,:school,:actor,:action,:resource)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor)
            .param("action",action).param("resource",id).update();
    }
}
