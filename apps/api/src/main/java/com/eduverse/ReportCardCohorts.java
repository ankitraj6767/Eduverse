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
import org.springframework.transaction.annotation.Isolation;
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
record ReportCardDiscoveryGrant(boolean manager,boolean draft,boolean review,boolean assigned,boolean extant,boolean rowsCurrent) {
    ReportCardDiscoveryGrant cap(ReportCardDiscoveryGrant current) {
        return new ReportCardDiscoveryGrant(manager&&current.manager,draft&&current.draft,
            review&&current.review,current.assigned,current.extant,current.rowsCurrent);
    }
    boolean sameVisibility(ReportCardDiscoveryGrant other) {
        return manager==other.manager&&draft==other.draft;
    }
}
record ReportCardDiscoveryScope(UUID year,UUID term,UUID cls) {}

@Service
class ReportCardCohortService {
    private final JdbcClient db;
    private final SchoolService schools;
    private final ClassStaffService staff;
    ReportCardCohortService(JdbcClient db,SchoolService schools,ClassStaffService staff) {
        this.db=db; this.schools=schools; this.staff=staff;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED,readOnly=true)
    List<ReportCardCohort> list(String actor,UUID school,int limit,ReportCardCursor after) {
        schools.scope(school);
        var initial=authorize(actor,school,List.of(),List.of(),false,false);
        var grant=initial;
        for(int pass=0;pass<2;pass++){
            var selected=cohortPage(actor,school,limit,after,grant);
            var scopes=selected.stream().map(c->new ReportCardDiscoveryScope(c.yearId(),c.termId(),c.classId())).distinct().toList();
            var current=capped(grant,authorize(actor,school,scopes,List.of(),grant.draft(),true));
            if(grant.sameVisibility(current)&&current.rowsCurrent()&&current.extant()&&(current.manager()||current.assigned())) return selected;
            // Repeat the original visibility predicate and cursor before LIMIT, never filter a previously selected page.
            grant=current;
        }
        throw new ResponseStatusException(HttpStatus.CONFLICT);
    }

    private List<ReportCardCohort> cohortPage(String actor,UUID school,int limit,ReportCardCursor after,
            ReportCardDiscoveryGrant grant) {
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

    @Transactional(isolation=Isolation.READ_COMMITTED)
    List<ReportCardRosterRow> roster(String actor,UUID school,UUID year,UUID term,UUID cls,int limit,UUID after) {
        schools.scope(school);
        var scopes=List.of(new ReportCardDiscoveryScope(year,term,cls));
        var grant=authorize(actor,school,scopes,List.of(),false,false);
        requireKnownScope(grant);
        if(!grant.manager()){
            ClassStaffService.scopedLock(db,school,year,cls,actor,true);
            grant=capped(grant,authorize(actor,school,scopes,List.of(),false,false));
            requireKnownScope(grant);
        }
        for(int pass=0;pass<2;pass++){
            var selected=rosterPage(school,year,term,cls,limit,after,grant);
            var current=capped(grant,authorize(actor,school,scopes,selected,grant.draft(),false));
            requireKnownScope(current);
            if(grant.sameVisibility(current)&&current.rowsCurrent()) return selected;
            grant=current;
        }
        throw new ResponseStatusException(HttpStatus.CONFLICT);
    }

    private List<ReportCardRosterRow> rosterPage(UUID school,UUID year,UUID term,UUID cls,int limit,UUID after,
            ReportCardDiscoveryGrant grant) {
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

    private static ReportCardDiscoveryGrant capped(ReportCardDiscoveryGrant previous,ReportCardDiscoveryGrant current) {
        var grant=previous.cap(current);
        requireRole(grant);
        return grant;
    }

    private static void requireRole(ReportCardDiscoveryGrant grant) {
        if(!grant.draft()&&!grant.review()) throw new ResponseStatusException(HttpStatus.FORBIDDEN);
    }

    private static void requireKnownScope(ReportCardDiscoveryGrant grant) {
        if(!grant.extant()||(!grant.manager()&&!grant.assigned())) throw new ResponseStatusException(HttpStatus.NOT_FOUND);
    }

    private ReportCardDiscoveryGrant authorize(String actor,UUID school,List<ReportCardDiscoveryScope> scopes,
            List<ReportCardRosterRow> rows,boolean canDraft,boolean checkCohorts) {
        // A whole page is bounded by the existing 100-item limit. Only exact selected keys enter this proof.
        var keys=new java.util.ArrayList<String>();
        for(int n=0;n<scopes.size();n++) keys.add("(cast(:year"+n+" as uuid),cast(:term"+n+" as uuid),cast(:class"+n+" as uuid))");
        String selected=scopes.isEmpty()?"select null::uuid,null::uuid,null::uuid where false":"values "+String.join(",",keys);
        var learners=new java.util.ArrayList<String>();
        for(int n=0;n<rows.size();n++) learners.add("(cast(:student"+n+" as uuid),cast(:name"+n+" as text))");
        String selectedLearners=rows.isEmpty()?"select null::uuid,null::text where false":"values "+String.join(",",learners);
        String rowProof=rows.isEmpty()?"true":"""
                   not exists(select 1 from learners l cross join selected x where not exists(
                       select 1 from student_placement p join student s on s.school_id=p.school_id and s.id=p.student_id
                       where p.school_id=:school and p.year_id=x.year_id and p.class_id=x.class_id
                           and p.student_id=l.student_id and s.display_name=l.student_name
                           and (:canDraft or exists(select 1 from school_report_card r where r.school_id=p.school_id
                               and r.year_id=p.year_id and r.term_id=x.term_id and r.class_id=p.class_id
                               and r.student_id=p.student_id and r.revision>0))))
            """;
        if(checkCohorts&&!canDraft) rowProof="""
            not exists(select 1 from selected x where not exists(select 1 from school_report_card r
                where r.school_id=:school and r.year_id=x.year_id and r.term_id=x.term_id
                    and r.class_id=x.class_id and r.revision>0))
            """;
        var query=db.sql("""
            with effective as materialized (
                select rp.permission from school_membership m
                join school s on s.id=m.school_id and s.active
                join membership_role mr on mr.school_id=m.school_id and mr.subject=m.subject
                join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                where m.school_id=:school and m.subject=:actor and m.active
                    and not exists(select 1 from school_module_catalog module
                        left join school_module_setting setting on setting.school_id=m.school_id and setting.module_key=module.module_key
                        where module.module_key=split_part(rp.permission,'.',1) and not coalesce(setting.enabled,module.default_enabled))
            ), selected(year_id,term_id,class_id) as (
            """+selected+"""
            ), learners(student_id,student_name) as (
            """+selectedLearners+"""
            )
            select exists(select 1 from effective where permission='academics.manage') manager,
                   exists(select 1 from effective where permission='reports.cards.draft') draft,
                   exists(select 1 from effective where permission in ('reports.cards.approve','reports.cards.publish')) review,
                   not exists(select 1 from selected x where not exists(
                       select 1 from class_staff a where a.school_id=:school and a.year_id=x.year_id
                           and a.class_id=x.class_id and a.subject=:actor)) assigned,
                   not exists(select 1 from selected x where not exists(
                       select 1 from academic_term t join academic_class c on c.school_id=t.school_id and c.year_id=t.year_id
                       where t.school_id=:school and t.year_id=x.year_id and t.id=x.term_id and c.id=x.class_id)) extant,
            """+rowProof+" as rows_current").param("school",school).param("actor",actor);
        if(!rows.isEmpty())query.param("canDraft",canDraft);
        for(int n=0;n<scopes.size();n++){
            var exact=scopes.get(n);
            query.param("year"+n,exact.year()).param("term"+n,exact.term()).param("class"+n,exact.cls());
        }
        for(int n=0;n<rows.size();n++) query.param("student"+n,rows.get(n).studentId()).param("name"+n,rows.get(n).studentName());
        var grant=query.query(ReportCardDiscoveryGrant.class).single();
        requireRole(grant);
        return grant;
    }
}
