package com.eduverse;

import jakarta.servlet.http.HttpServletRequest;
import java.time.DateTimeException;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.util.List;
import java.util.Locale;
import java.util.Optional;
import java.util.UUID;
import org.springframework.http.CacheControl;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.dao.DataAccessException;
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
        var actor=SchoolDirectory.subject(jwt);
        var result=service.withdrawalGuardEnabled()?service.readGuarded(actor,school,day):service.read(actor,school,day);
        return result
            .map(value->ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(value))
            .orElseGet(()->ResponseEntity.notFound().cacheControl(CacheControl.noStore()).build());
    }

    /** A deliberate server-clock selection; the explicit-date route has no default. */
    @GetMapping(path="/today",produces=MediaType.APPLICATION_JSON_VALUE)
    ResponseEntity<RecordedLearnerDay> today(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            HttpServletRequest request) {
        if(request.getQueryString()!=null||!request.getParameterMap().isEmpty()) return badDate();
        var actor=SchoolDirectory.subject(jwt);
        var result=service.withdrawalGuardEnabled()?service.readTodayGuarded(actor,school):service.readToday(actor,school);
        return result
            .map(value->ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(value))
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
    @Value("${eduverse.withdrawal.learner-day-timetable-guard-enabled:false}")
    private boolean withdrawalLearnerDayGuardEnabled;
    @Value("${eduverse.withdrawal.cross-domain-gates-approved:false}")
    private boolean withdrawalCrossDomainGatesApproved;

    boolean withdrawalGuardEnabled(){return withdrawalLearnerDayGuardEnabled;}

    LearnerDayTimetableService(JdbcClient db,SchoolService schools) { this.db=db;this.schools=schools; }

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    Optional<RecordedLearnerDay> read(String actor,UUID school,LocalDate day) {
        schools.scope(school);
        // Prove one recorded placement and one covering term before touching period storage.
        // A placement window is not an enrollment or publication decision.
        var initial=ownScope(actor,school,day);
        if(initial.isEmpty()) return Optional.empty();
        return readPeriods(actor,school,day,initial);
    }

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    Optional<RecordedLearnerDay> readToday(String actor,UUID school) {
        schools.scope(school);
        var initial=todayScope(actor,school);
        if(initial.isEmpty())return Optional.empty();
        var basis=initial.get();
        var result=readPeriods(actor,school,basis.schoolToday(),Optional.of(basis.scope()));
        if(result.isEmpty())return Optional.empty();
        // Unlike an explicit civil date, Today must not become yesterday if
        // the period statement waited across midnight or a school zone change.
        var fresh=todayScope(actor,school);
        return fresh.isPresent()&&basis.sameBasis(fresh.get())?result:Optional.empty();
    }

    private Optional<RecordedLearnerDay> readPeriods(String actor,UUID school,LocalDate day,Optional<DayScope> initial){
        var selected=initial.orElseThrow();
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

    // Only the explicitly selected current/future school-local date is
    // prospective data access. The returned weekly pattern is still a
    // recorded projection, not delivered lessons or enrollment status.
    // Keep the default-off controller branch on the original read-only
    // transaction; only the guarded branch needs the school cutover lock.
    @Transactional(isolation=Isolation.READ_COMMITTED)
    Optional<RecordedLearnerDay> readGuarded(String actor,UUID school,LocalDate day){
        try{return readGuardedScoped(actor,school,day);}
        catch(DataAccessException unavailable){return Optional.empty();}
    }
    private Optional<RecordedLearnerDay> readGuardedScoped(String actor,UUID school,LocalDate day){
        schools.scope(school);
        var original=guardedScope(actor,school,day);
        if(original.isEmpty())return Optional.empty();
        var initial=original.get();
        if(day.isBefore(initial.schoolToday())){
            var result=readPeriods(actor,school,day,Optional.of(initial.scope()));
            var fresh=guardedScope(actor,school,day);
            // Past patterns require no withdrawal evidence ACL. A concurrent
            // date/zone change must not turn this past-only read prospective.
            if(fresh.isEmpty()||!initial.sameLinkAndScope(fresh.get())||!day.isBefore(fresh.get().schoolToday()))
                return Optional.empty();
            return result;
        }
        EnrollmentCutoverLock.prospectiveWriter(db,school);
        var fresh=guardedScope(actor,school,day);
        if(fresh.isEmpty()||!initial.sameBasis(fresh.get()))return Optional.empty();
        var selected=fresh.get();
        var window=withdrawalWindow(school,selected);
        if(window.isEmpty()||!futureDateAvailable(window.get(),day))return Optional.empty();
        var result=readPeriods(actor,school,day,Optional.of(selected.scope()));
        if(result.isEmpty())return Optional.empty();
        // A period SELECT can really wait. Reprove the original exact link,
        // one covering placement and one term, current school clock and the
        // immutable reviewed cutoff after the wait, before disclosing rows.
        var finalScope=guardedScope(actor,school,day);
        if(finalScope.isEmpty()||!selected.sameBasis(finalScope.get()))return Optional.empty();
        var finalWindow=withdrawalWindow(school,finalScope.get());
        if(finalWindow.isEmpty()||!window.equals(finalWindow)||!futureDateAvailable(finalWindow.get(),day))
            return Optional.empty();
        return result;
    }

    // Today is always current/prospective for the selected exact school.
    // Never let a midnight transition take the historical-only guard branch.
    @Transactional(isolation=Isolation.READ_COMMITTED)
    Optional<RecordedLearnerDay> readTodayGuarded(String actor,UUID school){
        try{
            schools.scope(school);
            var initial=todayScope(actor,school);
            if(initial.isEmpty())return Optional.empty();
            EnrollmentCutoverLock.prospectiveWriter(db,school);
            var fresh=todayScope(actor,school);
            if(fresh.isEmpty()||!initial.get().sameBasis(fresh.get()))return Optional.empty();
            var selected=fresh.get();
            var day=selected.schoolToday();
            var window=withdrawalWindow(school,selected);
            if(window.isEmpty()||!futureDateAvailable(window.get(),day))return Optional.empty();
            var result=readPeriods(actor,school,day,Optional.of(selected.scope()));
            if(result.isEmpty())return Optional.empty();
            var finalScope=todayScope(actor,school);
            if(finalScope.isEmpty()||!selected.sameBasis(finalScope.get()))return Optional.empty();
            var finalWindow=withdrawalWindow(school,finalScope.get());
            if(finalWindow.isEmpty()||!window.equals(finalWindow)||!futureDateAvailable(finalWindow.get(),day))
                return Optional.empty();
            // Require current school-local date/link again after the separate
            // prospective evidence read. Do not return a past pattern.
            var observed=todayScope(actor,school);
            return observed.isPresent()&&selected.sameBasis(observed.get())?result:Optional.empty();
        }catch(DataAccessException unavailable){return Optional.empty();}
    }

    private record GuardedDayScope(DayScope scope,OffsetDateTime linkedAt,LocalDate schoolToday,String timezone,OffsetDateTime observedAt){
        boolean sameLinkAndScope(GuardedDayScope other){
            return scope.equals(other.scope)&&linkedAt.equals(other.linkedAt);
        }
        boolean sameBasis(GuardedDayScope other){
            return sameLinkAndScope(other)&&schoolToday.equals(other.schoolToday)&&timezone.equals(other.timezone);
        }
    }

    private Optional<GuardedDayScope> guardedScope(String actor,UUID school,LocalDate day){
        return bound(OWN_SCOPE+"""
            , wall as materialized(select clock_timestamp() observed_at)
            select q.student_id,q.year_id,q.class_id,q.term_id,a.linked_at,
                (wall.observed_at at time zone s.timezone)::date school_today,s.timezone,wall.observed_at
            from own_scope q
            join student_account a on a.school_id=:school and a.student_id=q.student_id and a.subject=:actor and a.revoked_at is null
            join school_membership m on m.school_id=a.school_id and m.subject=a.subject and m.active
            join school s on s.id=a.school_id and s.active
            cross join wall
            """,actor,school,day).query((row,n)->new GuardedDayScope(
                new DayScope(row.getObject("student_id",UUID.class),row.getObject("year_id",UUID.class),
                    row.getObject("class_id",UUID.class),row.getObject("term_id",UUID.class)),
                row.getObject("linked_at",OffsetDateTime.class),row.getObject("school_today",LocalDate.class),
                row.getString("timezone"),row.getObject("observed_at",OffsetDateTime.class))).optional();
    }

    /** One fresh statement: the exact own live link, school-local clock,
     * unique covering placement and unique covering term are observed together.
     * No public school-zone lookup or caller/device date can select this day. */
    private Optional<GuardedDayScope> todayScope(String actor,UUID school){
        return db.sql("""
            with wall as materialized(select clock_timestamp() observed_at),
            own_placements as materialized (
                select p.student_id,p.year_id,p.class_id,a.linked_at,s.timezone,
                    (wall.observed_at at time zone s.timezone)::date school_today,wall.observed_at
                from student_account a
                join school s on s.id=a.school_id and s.active
                join school_membership m on m.school_id=a.school_id and m.subject=a.subject and m.active
                join student_placement p on p.school_id=a.school_id and p.student_id=a.student_id
                join academic_year y on y.school_id=p.school_id and y.id=p.year_id
                cross join wall
                where a.school_id=:school and a.subject=:actor and a.revoked_at is null
                  and (wall.observed_at at time zone s.timezone)::date between y.starts_on and y.ends_on
                limit 2
            ),
            own_terms as materialized (
                select p.student_id,p.year_id,p.class_id,t.id term_id,p.linked_at,
                    p.school_today,p.timezone,p.observed_at
                from own_placements p
                join academic_term t on t.school_id=:school and t.year_id=p.year_id
                    and p.school_today between t.starts_on and t.ends_on
                where (select count(*) from own_placements)=1
                limit 2
            )
            select student_id,year_id,class_id,term_id,linked_at,school_today,timezone,observed_at
            from own_terms where (select count(*) from own_terms)=1
            """).param("school",school).param("actor",actor).query((row,n)->new GuardedDayScope(
                new DayScope(row.getObject("student_id",UUID.class),row.getObject("year_id",UUID.class),
                    row.getObject("class_id",UUID.class),row.getObject("term_id",UUID.class)),
                row.getObject("linked_at",OffsetDateTime.class),row.getObject("school_today",LocalDate.class),
                row.getString("timezone"),row.getObject("observed_at",OffsetDateTime.class))).optional();
    }

    private Optional<WithdrawalParticipationEvidence.ScheduleWindow> withdrawalWindow(UUID school,GuardedDayScope selected){
        if(!withdrawalCrossDomainGatesApproved||!db.sql("""
            select has_table_privilege(current_user,'school_withdrawal_intent','SELECT')
               and has_table_privilege(current_user,'school_withdrawal_intent_revision','SELECT')
               and has_table_privilege(current_user,'school_withdrawal_approval_evidence','SELECT')
            """).query(Boolean.class).single())return Optional.empty();
        var scope=selected.scope();
        var exact=new WithdrawalParticipationEvidence.Scope(school,scope.studentId(),scope.yearId(),scope.classId());
        var window=WithdrawalParticipationEvidence.scheduleWindow(db,exact,selected.observedAt().toInstant());
        if(window.observation()==WithdrawalParticipationEvidence.Observation.SCOPE_ABSENT||
            window.observation()==WithdrawalParticipationEvidence.Observation.UNVERIFIED_RECORDED_EVIDENCE)
            return Optional.empty();
        return Optional.of(window);
    }
    private static boolean futureDateAvailable(WithdrawalParticipationEvidence.ScheduleWindow window,LocalDate day){
        return window.observation()!=WithdrawalParticipationEvidence.Observation.EXCLUDED_BY_CUTOFF&&
            (window.firstExcludedDay()==null||day.isBefore(window.firstExcludedDay()));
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
