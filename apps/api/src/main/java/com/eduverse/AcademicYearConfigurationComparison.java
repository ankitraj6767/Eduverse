package com.eduverse;

import jakarta.servlet.http.HttpServletRequest;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.List;
import java.util.TreeMap;
import java.util.TreeSet;
import java.util.UUID;
import java.util.function.Function;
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

/** Exact academic configuration comparison, not a promotion or copy action. */
@RestController
@RequestMapping("/api/v1/schools/{school}/academic-years/{source}/configuration-comparison")
class AcademicYearConfigurationComparison {
    private final AcademicYearConfigurationComparisonService service;
    AcademicYearConfigurationComparison(AcademicYearConfigurationComparisonService service){this.service=service;}

    @GetMapping
    ResponseEntity<YearConfigurationComparison> compare(@AuthenticationPrincipal Jwt jwt,
        @PathVariable UUID school,@PathVariable UUID source,@RequestParam UUID targetYearId,HttpServletRequest request){
        if(request.getParameterMap().size()!=1||request.getParameterValues("targetYearId").length!=1)
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(
            service.compare(SchoolDirectory.subject(jwt),school,source,targetYearId));
    }
}

enum ConfigComparisonStatus { MATCHED,SOURCE_ONLY,TARGET_ONLY,DIFFERENT }
record ComparedAcademicYear(UUID id,String label,LocalDate startsOn,LocalDate endsOn) {}
record ComparedClass(String label,String section,ConfigComparisonStatus status) {}
record ComparedSubject(String code,String sourceLabel,String targetLabel,ConfigComparisonStatus status) {}
record ComparedTerm(String label,LocalDate sourceStartsOn,LocalDate sourceEndsOn,
                    LocalDate targetStartsOn,LocalDate targetEndsOn,ConfigComparisonStatus status) {}
record YearConfigurationComparison(UUID schoolId,ComparedAcademicYear source,ComparedAcademicYear target,
    List<ComparedClass> classes,List<ComparedSubject> subjects,List<ComparedTerm> terms) {}

/**
 * Bounded complete observation of existing classes, subjects and terms.
 * DIFFERENT is an observation, not an error or a recommendation to change either
 * configuration. In particular term dates are never shifted into another year.
 */
@Service
class AcademicYearConfigurationComparisonService {
    private final JdbcClient db;
    private final SchoolService schools;
    AcademicYearConfigurationComparisonService(JdbcClient db,SchoolService schools){this.db=db;this.schools=schools;}

    private record Row(UUID yearId,String kind,String label,String detail,LocalDate startsOn,LocalDate endsOn){}
    private record ClassKey(String label,String section){}
    private static final Comparator<ClassKey> CLASS_ORDER=Comparator.comparing(ClassKey::label).thenComparing(ClassKey::section);
    private static final int MAX_CLASSES=400,MAX_SUBJECTS=400,MAX_TERMS=100;

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    YearConfigurationComparison compare(String actor,UUID school,UUID source,UUID target){
        if(actor.codePoints().anyMatch(cp->cp==0||Character.getType(cp)==Character.SURROGATE))
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED);
        schools.scope(school);
        require(actor,school);
        if(source.equals(target))throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        db.sql("select 1 from (select pg_advisory_xact_lock_shared(hashtextextended(:key,0))) as role_lock")
            .param("key","roles:"+school).query(Integer.class).single();
        require(actor,school);
        // A single SQL snapshot covers both years and all three kinds. Terms and
        // subjects have no common catalogue writer lock; a series of independent
        // SELECTs under READ COMMITTED could observe inconsistent configurations.
        // Every lateral query reads at most its documented limit + 1. Never
        // return a truncated comparison, and never query student or staff rows.
        var rows=db.sql("""
            with selected as materialized (
                select y.id,y.label,y.starts_on,y.ends_on from academic_year y
                join school s on s.id=y.school_id and s.active
                where y.school_id=:school and (y.id=:source or y.id=:target)
            )
            select y.id year_id,'YEAR' kind,y.label,null::text detail,y.starts_on,y.ends_on from selected y
            union all
            select y.id,'CLASS',c.label,c.section,null::date,null::date from selected y
            cross join lateral (
                select c.label,c.section from academic_class c
                where c.school_id=:school and c.year_id=y.id
                order by c.label,c.section,c.id limit :classLimit
            ) c
            union all
            select y.id,'SUBJECT',s.label,s.code,null::date,null::date from selected y
            cross join lateral (
                select s.label,s.code from academic_subject s
                where s.school_id=:school and s.year_id=y.id
                order by s.code,s.id limit :subjectLimit
            ) s
            union all
            select y.id,'TERM',t.label,null::text,t.starts_on,t.ends_on from selected y
            cross join lateral (
                select t.label,t.starts_on,t.ends_on from academic_term t
                where t.school_id=:school and t.year_id=y.id
                order by t.label,t.id limit :termLimit
            ) t
            """).param("school",school).param("source",source).param("target",target)
            .param("classLimit",MAX_CLASSES+1).param("subjectLimit",MAX_SUBJECTS+1).param("termLimit",MAX_TERMS+1)
            .query((r,n)->new Row(r.getObject("year_id",UUID.class),r.getString("kind"),r.getString("label"),
                r.getString("detail"),r.getObject("starts_on",LocalDate.class),r.getObject("ends_on",LocalDate.class))).list();
        require(actor,school);
        var sourceYear=year(rows,source);
        var targetYear=year(rows,target);
        var sourceClasses=bounded(rows,source,"CLASS",MAX_CLASSES);
        var targetClasses=bounded(rows,target,"CLASS",MAX_CLASSES);
        var sourceSubjects=bounded(rows,source,"SUBJECT",MAX_SUBJECTS);
        var targetSubjects=bounded(rows,target,"SUBJECT",MAX_SUBJECTS);
        var sourceTerms=bounded(rows,source,"TERM",MAX_TERMS);
        var targetTerms=bounded(rows,target,"TERM",MAX_TERMS);
        return new YearConfigurationComparison(school,sourceYear,targetYear,
            classes(sourceClasses,targetClasses),subjects(sourceSubjects,targetSubjects),terms(sourceTerms,targetTerms));
    }

    private void require(String actor,UUID school){
        schools.require(actor,school,"academics.read");
        schools.require(actor,school,"academics.manage");
    }

    private static ComparedAcademicYear year(List<Row> rows,UUID year){
        var row=rows.stream().filter(r->r.yearId().equals(year)&&r.kind().equals("YEAR")).findFirst()
            .orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
        return new ComparedAcademicYear(row.yearId(),row.label(),row.startsOn(),row.endsOn());
    }

    private static List<Row> bounded(List<Row> rows,UUID year,String kind,int limit){
        var selected=rows.stream().filter(r->r.yearId().equals(year)&&r.kind().equals(kind)).toList();
        if(selected.size()>limit)throw new ResponseStatusException(HttpStatus.UNPROCESSABLE_ENTITY);
        return selected;
    }

    private static List<ComparedClass> classes(List<Row> source,List<Row> target){
        Function<Row,ClassKey> key=r->new ClassKey(r.label(),r.detail());
        var left=index(source,key,CLASS_ORDER);var right=index(target,key,CLASS_ORDER);
        var keys=new TreeSet<ClassKey>(CLASS_ORDER);keys.addAll(left.keySet());keys.addAll(right.keySet());
        var compared=new ArrayList<ComparedClass>();
        for(var name:keys)compared.add(new ComparedClass(name.label(),name.section(),
            status(left.get(name),right.get(name),true)));
        return List.copyOf(compared);
    }

    private static List<ComparedSubject> subjects(List<Row> source,List<Row> target){
        var left=index(source,Row::detail,Comparator.naturalOrder());var right=index(target,Row::detail,Comparator.naturalOrder());
        var keys=new TreeSet<String>();keys.addAll(left.keySet());keys.addAll(right.keySet());
        var compared=new ArrayList<ComparedSubject>();
        for(var code:keys){
            var a=left.get(code);var b=right.get(code);
            compared.add(new ComparedSubject(code,a==null?null:a.label(),b==null?null:b.label(),
                status(a,b,a!=null&&b!=null&&a.label().equals(b.label()))));
        }
        return List.copyOf(compared);
    }

    private static List<ComparedTerm> terms(List<Row> source,List<Row> target){
        var left=index(source,Row::label,Comparator.naturalOrder());var right=index(target,Row::label,Comparator.naturalOrder());
        var keys=new TreeSet<String>();keys.addAll(left.keySet());keys.addAll(right.keySet());
        var compared=new ArrayList<ComparedTerm>();
        for(var label:keys){
            var a=left.get(label);var b=right.get(label);
            compared.add(new ComparedTerm(label,a==null?null:a.startsOn(),a==null?null:a.endsOn(),
                b==null?null:b.startsOn(),b==null?null:b.endsOn(),
                status(a,b,a!=null&&b!=null&&a.startsOn().equals(b.startsOn())&&a.endsOn().equals(b.endsOn()))));
        }
        return List.copyOf(compared);
    }

    private static <K> TreeMap<K,Row> index(List<Row> rows,Function<Row,K> key,Comparator<K> order){
        var result=new TreeMap<K,Row>(order);
        for(var row:rows)if(result.putIfAbsent(key.apply(row),row)!=null)
            throw new IllegalStateException("Duplicate academic configuration key");
        return result;
    }

    private static ConfigComparisonStatus status(Row source,Row target,boolean equal){
        if(source==null)return ConfigComparisonStatus.TARGET_ONLY;
        if(target==null)return ConfigComparisonStatus.SOURCE_ONLY;
        return equal?ConfigComparisonStatus.MATCHED:ConfigComparisonStatus.DIFFERENT;
    }
}
