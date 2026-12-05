package com.eduverse;

import jakarta.servlet.http.HttpServletRequest;
import java.time.DateTimeException;
import java.time.LocalDate;
import java.util.List;
import java.util.Locale;
import java.util.Optional;
import java.util.UUID;
import org.springframework.http.CacheControl;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Isolation;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequestMapping("/api/v1/schools/{school}/my-timetable/day")
class LearnerDayTimetable {
    private final LearnerDayTimetableService service;

    LearnerDayTimetable(LearnerDayTimetableService service) { this.service=service; }

    @GetMapping(produces=MediaType.APPLICATION_JSON_VALUE)
    ResponseEntity<RecordedLearnerDay> read(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            HttpServletRequest request) {
        var values=request.getParameterMap();
        if(values.size()!=1) return badDate();
        var dates=values.get("on");
        if(dates==null||dates.length!=1||!dates[0].matches("[0-9]{4}-[0-9]{2}-[0-9]{2}")) return badDate();
        LocalDate day;
        try {
            day=LocalDate.parse(dates[0]);
        } catch(DateTimeException malformed) {
            return badDate();
        }
        if(day.getYear()<1900) return badDate();
        return service.read(SchoolDirectory.subject(jwt),school,day)
            .map(result->ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(result))
            .orElseGet(()->ResponseEntity.notFound().cacheControl(CacheControl.noStore()).build());
    }

    private static ResponseEntity<RecordedLearnerDay> badDate() {
        return ResponseEntity.badRequest().cacheControl(CacheControl.noStore()).build();
    }
}

record RecordedLearnerDay(UUID schoolId,LocalDate on,UUID yearId,UUID classId,UUID termId,
                          List<RecordedLearnerPeriod> regularPeriods) {}
record RecordedLearnerPeriod(UUID id,String subjectCode,String subjectLabel,String startsAt,String endsAt) {}

@Service
class LearnerDayTimetableService {
    private static final int MAX_PERIODS=500;

    private static final String OWN_SCOPE="""
        with own_placements as materialized (
            select p.student_id,p.year_id,p.class_id
            from student_account a
            join school s on s.id=a.school_id and s.active
            join school_membership m on m.school_id=a.school_id and m.subject=a.subject and m.active
            join student_placement p on p.school_id=a.school_id and p.student_id=a.student_id
            join academic_year y on y.school_id=p.school_id and y.id=p.year_id
            where a.school_id=:school and a.subject=:actor and a.revoked_at is null
              and :day between y.starts_on and y.ends_on
            limit 2
        ),
        own_terms as materialized (
            select p.student_id,p.year_id,p.class_id,t.id as term_id
            from own_placements p
            join academic_term t on t.school_id=:school and t.year_id=p.year_id
                and :day between t.starts_on and t.ends_on
            where (select count(*) from own_placements)=1
            limit 2
        ),
        own_scope as materialized (
            select student_id,year_id,class_id,term_id from own_terms
            where (select count(*) from own_terms)=1
        )
        """;

    private final JdbcClient db;
    private final SchoolService schools;

    LearnerDayTimetableService(JdbcClient db,SchoolService schools) { this.db=db;this.schools=schools; }

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    Optional<RecordedLearnerDay> read(String actor,UUID school,LocalDate day) {
        schools.scope(school);
        // Prove one recorded placement and one covering term before touching period storage.
        // A placement window is not an enrollment or publication decision.
        var initial=ownScope(actor,school,day);
        if(initial.isEmpty()) return Optional.empty();
        var selected=initial.get();
        var rows=bound(OWN_SCOPE+"""
            select slot.id,slot.code,slot.label,slot.starts_minute,slot.ends_minute
            from own_scope q
            left join lateral (
                select p.id,s.code,s.label,p.starts_minute,p.ends_minute
                from class_timetable_period p
                join academic_subject s on s.school_id=p.school_id and s.year_id=p.year_id and s.id=p.subject_id
                where p.school_id=:school and p.year_id=q.year_id and p.class_id=q.class_id
                    and p.term_id=q.term_id and p.weekday=:weekday
                order by p.starts_minute,p.ends_minute,p.id
                limit :lookahead
            ) slot on true
            where q.student_id=:student and q.year_id=:year and q.class_id=:class and q.term_id=:term
            order by slot.starts_minute,slot.ends_minute,slot.id
            """,actor,school,day)
            .param("student",selected.studentId()).param("year",selected.yearId())
            .param("class",selected.classId()).param("term",selected.termId())
            .param("weekday",day.getDayOfWeek().getValue()).param("lookahead",MAX_PERIODS+1)
            .query((row,index)-> {
                UUID id=row.getObject("id",UUID.class);
                return new PeriodRow(id==null?null:new RecordedLearnerPeriod(id,row.getString("code"),row.getString("label"),
                    clock(row.getInt("starts_minute")),clock(row.getInt("ends_minute"))));
            }).list();
        if(rows.isEmpty()||rows.size()>MAX_PERIODS) return Optional.empty();
        // The period statement can wait. Require the same live relationship and exact unambiguous scope
        // again in a new READ COMMITTED statement before disclosing even an empty result.
        if(!initial.equals(ownScope(actor,school,day))) return Optional.empty();
        var periods=rows.getFirst().period()==null?List.<RecordedLearnerPeriod>of():
            rows.stream().map(PeriodRow::period).toList();
        return Optional.of(new RecordedLearnerDay(school,day,selected.yearId(),selected.classId(),selected.termId(),periods));
    }

    private Optional<DayScope> ownScope(String actor,UUID school,LocalDate day) {
        return bound(OWN_SCOPE+"select student_id,year_id,class_id,term_id from own_scope",actor,school,day)
            .query((row,index)->new DayScope(row.getObject("student_id",UUID.class),row.getObject("year_id",UUID.class),
                row.getObject("class_id",UUID.class),row.getObject("term_id",UUID.class))).optional();
    }

    private JdbcClient.StatementSpec bound(String sql,String actor,UUID school,LocalDate day) {
        return db.sql(sql).param("school",school).param("actor",actor).param("day",day);
    }

    private static String clock(int minute) { return String.format(Locale.ROOT,"%02d:%02d",minute/60,minute%60); }

    private record DayScope(UUID studentId,UUID yearId,UUID classId,UUID termId) {}
    private record PeriodRow(RecordedLearnerPeriod period) {}
}
