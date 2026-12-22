package com.eduverse;

import jakarta.servlet.http.HttpServletRequest;
import java.time.LocalDate;
import java.time.temporal.ChronoUnit;
import java.util.List;
import java.util.Set;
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

/** Independent published due-date source; existing two-source agenda stays unchanged. */
@RestController
@RequestMapping("/api/v1/schools/{school}/academic-years/{year}/classes/{classId}/agenda/homework")
class StaffHomeworkAgenda {
    private final StaffHomeworkAgendaService service;
    StaffHomeworkAgenda(StaffHomeworkAgendaService service){this.service=service;}
    @GetMapping
    ResponseEntity<ExactHomeworkAgenda> agenda(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,
        @PathVariable UUID classId,@RequestParam String from,@RequestParam String to,HttpServletRequest request){
        var params=request.getParameterMap();
        if(!params.keySet().equals(Set.of("from","to"))||params.values().stream().anyMatch(v->v.length!=1))throw invalid();
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(service.read(
            SchoolDirectory.subject(jwt),school,year,classId,date(from),date(to)));
    }
    private static LocalDate date(String raw){
        if(raw==null||!raw.matches("[0-9]{4}-[0-9]{2}-[0-9]{2}"))throw invalid();
        try{return LocalDate.parse(raw);}catch(java.time.DateTimeException malformed){throw invalid();}
    }
    private static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST);}
}
record HomeworkAgendaItem(UUID id,String title,LocalDate dueOn){}
record ExactHomeworkAgenda(UUID schoolId,UUID yearId,UUID classId,LocalDate from,LocalDate to,String timezone,
    List<HomeworkAgendaItem> items,boolean truncated){}

@Service
class StaffHomeworkAgendaService {
    private static final int MAX_ITEMS=50;
    private final JdbcClient db;
    private final SchoolService schools;
    StaffHomeworkAgendaService(JdbcClient db,SchoolService schools){this.db=db;this.schools=schools;}
    private record Basis(boolean permitted,LocalDate startsOn,LocalDate endsOn,String timezone){}

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    ExactHomeworkAgenda read(String actor,UUID school,UUID year,UUID cls,LocalDate from,LocalDate to){
        if(from.getYear()<1900||to.getYear()>9999||from.isAfter(to)||ChronoUnit.DAYS.between(from,to)>=31)throw invalid();
        schools.scope(school);
        var initial=basis(actor,school,year,cls);
        requireWindow(initial,from,to);
        var first=published(school,year,cls,from,to);
        var after=basis(actor,school,year,cls);
        requireWindow(after,from,to);
        // Independent source, not an immutable receipt. Re-read the bounded
        // published projection before returning it; no lock or writer scope.
        var confirmed=published(school,year,cls,from,to);
        var finalBasis=basis(actor,school,year,cls);
        requireWindow(finalBasis,from,to);
        if(!initial.equals(after)||!after.equals(finalBasis)||!first.equals(confirmed))throw new ResponseStatusException(HttpStatus.CONFLICT);
        return new ExactHomeworkAgenda(school,year,cls,from,to,finalBasis.timezone(),
            List.copyOf(confirmed.subList(0,Math.min(MAX_ITEMS,confirmed.size()))),confirmed.size()>MAX_ITEMS);
    }
    private List<HomeworkAgendaItem> published(UUID school,UUID year,UUID cls,LocalDate from,LocalDate to){
        return db.sql("""
            select id,title,due_on from class_homework
            where school_id=:school and year_id=:year and class_id=:class and published
              and due_on between :from and :to
            order by due_on,id limit :limit
            """).param("school",school).param("year",year).param("class",cls).param("from",from).param("to",to)
            .param("limit",MAX_ITEMS+1).query(HomeworkAgendaItem.class).list();
    }
    private static void requireWindow(Basis b,LocalDate from,LocalDate to){
        if(!b.permitted())throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        if(b.startsOn()==null||b.endsOn()==null||b.timezone()==null)throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        if(from.isBefore(b.startsOn())||to.isAfter(b.endsOn()))throw invalid();
    }
    private Basis basis(String actor,UUID school,UUID year,UUID cls){
        // Intersection only: original staff agenda requires academics.read;
        // with that existing broad academic read, Homework exact read requires
        // effective assignments.read or assignments.manage. No assigned-only
        // fallback or new ability to see drafts is introduced.
        return db.sql("""
            with effective as (
                select rp.permission from school_membership m
                join school s on s.id=m.school_id and s.active
                join membership_role mr on mr.school_id=m.school_id and mr.subject=m.subject
                join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                where m.school_id=:school and m.subject=:actor and m.active
                  and not exists (
                    select 1 from school_module_catalog module
                    left join school_module_setting setting on setting.school_id=m.school_id and setting.module_key=module.module_key
                    where module.module_key=split_part(rp.permission,'.',1) and not coalesce(setting.enabled,module.default_enabled))
            ), class_bounds as (
                select y.starts_on,y.ends_on,s.timezone from academic_class c
                join academic_year y on y.school_id=c.school_id and y.id=c.year_id
                join school s on s.id=c.school_id and s.active
                where c.school_id=:school and c.year_id=:year and c.id=:class
            )
            select (exists(select 1 from effective where permission='academics.read')
                and exists(select 1 from effective where permission in ('academics.assignments.read','academics.assignments.manage'))) as permitted,
                (select starts_on from class_bounds) as starts_on,(select ends_on from class_bounds) as ends_on,
                (select timezone from class_bounds) as timezone
            """).param("school",school).param("year",year).param("class",cls).param("actor",actor).query(Basis.class).single();
    }
    private static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST,"Only an exact class academic window of up to 31 days is available");}
}
