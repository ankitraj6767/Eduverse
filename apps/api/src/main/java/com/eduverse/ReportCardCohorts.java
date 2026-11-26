package com.eduverse;

import jakarta.validation.constraints.*;
import java.util.List;
import java.util.UUID;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/v1/schools/{school}")
class ReportCardCohorts {
    private final ReportCardCohortService cohorts;
    ReportCardCohorts(ReportCardCohortService cohorts) { this.cohorts=cohorts; }

    @GetMapping("/report-card-cohorts")
    ResponseEntity<List<ReportCardCohort>> cohorts(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,
            @RequestParam(required=false) @Size(min=73,max=73) String after) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(cohorts.list(SchoolDirectory.subject(jwt),school,limit,ReportCardCursor.parse(after)));
    }

    @GetMapping("/academic-years/{year}/terms/{term}/classes/{cls}/report-card-roster")
    ResponseEntity<List<ReportCardRosterRow>> roster(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable UUID year,@PathVariable UUID term,@PathVariable UUID cls,
            @RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(cohorts.roster(SchoolDirectory.subject(jwt),school,year,term,cls,limit,after));
    }
}

record ReportCardCursor(UUID term,UUID cls) {
    static ReportCardCursor parse(String text) {
        if(text==null) return null;
        try {
            String[] pair=text.split("~",-1);
            if(pair.length!=2) throw new IllegalArgumentException();
            UUID term=UUID.fromString(pair[0]),cls=UUID.fromString(pair[1]);
            if(!text.equals(term+"~"+cls)) throw new IllegalArgumentException();
            return new ReportCardCursor(term,cls);
        } catch(IllegalArgumentException badInput) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        }
    }
}
record ReportCardCohort(String cursor,UUID yearId,String yearLabel,UUID termId,String termLabel,
                       UUID classId,String classLabel,String section) {}
record ReportCardRosterRow(UUID studentId,String studentName) {}
record ReportCardDiscoveryGrant(boolean manager,boolean draft) {}

@Service
class ReportCardCohortService {
    private final JdbcClient db;
    private final SchoolService schools;
    private final ClassStaffService staff;
    ReportCardCohortService(JdbcClient db,SchoolService schools,ClassStaffService staff) {
        this.db=db; this.schools=schools; this.staff=staff;
    }

    @Transactional
    List<ReportCardCohort> list(String actor,UUID school,int limit,ReportCardCursor after) {
        var grant=authorize(actor,school);
        var sql="""
            select concat(t.id,'~',c.id) as cursor,y.id as year_id,y.label as year_label,
                t.id as term_id,t.label as term_label,c.id as class_id,c.label as class_label,c.section
            from academic_year y
            join academic_term t on t.school_id=y.school_id and t.year_id=y.id
            join academic_class c on c.school_id=y.school_id and c.year_id=y.id
            where y.school_id=:school and (:manager or exists(
                select 1 from class_staff a where a.school_id=c.school_id and a.year_id=c.year_id
                   and a.class_id=c.id and a.subject=:actor))
                and (:canDraft or exists(
                    select 1 from school_report_card report where report.school_id=c.school_id and report.year_id=c.year_id
                        and report.term_id=t.id and report.class_id=c.id and report.revision>0))
            """;
        var query=db.sql(sql+(after==null?"":" and (t.id,c.id)>(:term,:class)")+" order by t.id,c.id limit :limit")
            .param("school",school).param("manager",grant.manager()).param("canDraft",grant.draft())
            .param("actor",actor).param("limit",limit);
        if(after!=null) query.param("term",after.term()).param("class",after.cls());
        return query.query(ReportCardCohort.class).list();
    }

    @Transactional
    List<ReportCardRosterRow> roster(String actor,UUID school,UUID year,UUID term,UUID cls,int limit,UUID after) {
        var grant=authorize(actor,school);
        if(!grant.manager()) {
            ClassStaffService.scopedLock(db,school,year,cls,actor,true);
            grant=authorize(actor,school);
            if(!staff.assigned(actor,school,year,cls,false)) throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        }
        boolean exists=db.sql("""
            select exists(select 1 from academic_term t join academic_class c on c.school_id=t.school_id and c.year_id=t.year_id
                where t.school_id=:school and t.year_id=:year and t.id=:term and c.id=:class)
            """).param("school",school).param("year",year).param("term",term).param("class",cls).query(Boolean.class).single();
        if(!exists) throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        var sql="""
            select p.student_id,s.display_name as student_name from student_placement p
            join student s on s.school_id=p.school_id and s.id=p.student_id
            where p.school_id=:school and p.year_id=:year and p.class_id=:class
                and (:canDraft or exists(
                    select 1 from school_report_card r where r.school_id=p.school_id and r.year_id=p.year_id
                        and r.term_id=:term and r.class_id=p.class_id and r.student_id=p.student_id and r.revision>0))
            """;
        var query=db.sql(sql+(after==null?"":" and p.student_id>:after")+" order by p.student_id limit :limit")
            .param("school",school).param("year",year).param("class",cls).param("term",term)
            .param("canDraft",grant.draft()).param("limit",limit);
        if(after!=null) query.param("after",after);
        return query.query(ReportCardRosterRow.class).list();
    }

    private ReportCardDiscoveryGrant authorize(String actor,UUID school) {
        schools.scope(school);
        boolean draft=schools.hasPermission(actor,school,"reports.cards.draft");
        if(!draft&&!schools.hasPermission(actor,school,"reports.cards.approve")&&!schools.hasPermission(actor,school,"reports.cards.publish"))
            throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        return new ReportCardDiscoveryGrant(schools.hasPermission(actor,school,"academics.manage"),draft);
    }
}
