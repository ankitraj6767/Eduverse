package com.eduverse;

import jakarta.servlet.http.HttpServletRequest;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.transaction.annotation.Isolation;
import java.util.List;
import java.util.Locale;
import java.util.Optional;
import java.util.UUID;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.dao.DataAccessException;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequestMapping("/api/v1/schools/{school}/my-learning/courses/{course}/published-exams")
class OwnCourseExamSchedules {
    private final OwnCourseExamScheduleService schedules;

    OwnCourseExamSchedules(OwnCourseExamScheduleService schedules) { this.schedules=schedules; }

    @GetMapping(produces=MediaType.APPLICATION_JSON_VALUE)
    ResponseEntity<OwnCourseExamSchedule> read(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable String course,HttpServletRequest request) {
        UUID id;
        try {
            id=UUID.fromString(course);
        } catch(IllegalArgumentException malformed) {
            return ResponseEntity.badRequest().cacheControl(CacheControl.noStore()).build();
        }
        if(!course.equals(id.toString())||request.getQueryString()!=null)
            return ResponseEntity.badRequest().cacheControl(CacheControl.noStore()).build();
        try{
            return schedules.read(SchoolDirectory.subject(jwt),school,id)
                .map(result->ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(result))
                .orElseGet(()->ResponseEntity.status(HttpStatus.NOT_FOUND).cacheControl(CacheControl.noStore()).build());
        }catch(OwnCourseScheduleUnavailable unavailable){
            return ResponseEntity.status(HttpStatus.SERVICE_UNAVAILABLE).cacheControl(CacheControl.noStore()).build();
        }
    }
}

record OwnCourseExamSchedule(UUID courseId,LocalDate fromSchoolDay,List<OwnCourseScheduledExam> exams,boolean truncated) {}
record OwnCourseScheduledExam(UUID id,String title,String subjectLabel,LocalDate examOn,String startsAt,String endsAt) {}
final class OwnCourseScheduleUnavailable extends RuntimeException {}

@Service
class OwnCourseExamScheduleService {
    private static final int MAX_EXAMS=30;
    private final JdbcClient db;
    private final SchoolService schools;
    @Value("${eduverse.withdrawal.own-exam-schedule-guard-enabled:false}")
    private boolean withdrawalOwnExamScheduleGuardEnabled;
    @Value("${eduverse.withdrawal.cross-domain-gates-approved:false}")
    private boolean withdrawalCrossDomainGatesApproved;

    OwnCourseExamScheduleService(JdbcClient db,SchoolService schools) { this.db=db;this.schools=schools; }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    Optional<OwnCourseExamSchedule> read(String actor,UUID school,UUID course) {
        try{return readScoped(actor,school,course);}
        catch(DataAccessException failure){
            if(withdrawalOwnExamScheduleGuardEnabled)throw new OwnCourseScheduleUnavailable();
            throw failure;
        }
    }
    private Optional<OwnCourseExamSchedule> readScoped(String actor,UUID school,UUID course){
        schools.scope(school);
        // Avoid taking module locks on an arbitrary tenant selected by an unlinked subject.
        if(!db.sql("""
            select exists(select 1 from student_account a
                join school_membership m on m.school_id=a.school_id and m.subject=a.subject and m.active
                join school s on s.id=a.school_id and s.active
                where a.school_id=:school and a.subject=:actor and a.revoked_at is null)
            """).param("school",school).param("actor",actor).query(Boolean.class).single()) return Optional.empty();
        // The existing read already uses a writable transaction for its
        // advisory gates; the optional shared school gate makes the bounded
        // projection coherent with a future exclusive withdrawal writer.
        FeedScope initial=null;
        if(withdrawalOwnExamScheduleGuardEnabled){
            var selected=feedScope(actor,school,course);
            if(selected.isEmpty())return Optional.empty();
            initial=selected.get();
            EnrollmentCutoverLock.prospectiveWriter(db,school);
        }
        // Keep both existing availability gates stable; actor, placement, exact course and exams
        // below are evaluated together, after any wait, in one native statement snapshot.
        SchoolModuleService.lock(db,school,"exams",true);
        SchoolModuleService.lock(db,school,"learning",true);
        FeedScope scope=null;
        WithdrawalParticipationEvidence.ScheduleWindow window=null;
        if(withdrawalOwnExamScheduleGuardEnabled){
            var selected=feedScope(actor,school,course);
            if(selected.isEmpty()||!initial.sameScope(selected.get()))return Optional.empty();
            scope=selected.get();
            window=scheduleWindow(school,scope);
        }
        String exactScope=scope==null?"":"""
            and a.student_id=:student and a.linked_at=:link and c.year_id=:year and c.class_id=:class
            and c.subject_id=:subject and (statement_timestamp() at time zone s.timezone)::date=:fromDay
            and y.ends_on=:endsOn
            """;
        String beforeCutoff=window==null?"":window.observation()==WithdrawalParticipationEvidence.Observation.EXCLUDED_BY_CUTOFF
            ?" and false":window.firstExcludedDay()==null?"":" and e.exam_on<:firstExcludedDay";
        var command=db.sql("""
            with selected as materialized (
                select c.school_id,c.year_id,c.class_id,c.subject_id,subject.label as subject_label,
                    (statement_timestamp() at time zone s.timezone)::date as from_school_day,y.ends_on
                from learning_course c
                join school s on s.id=c.school_id and s.active
                join academic_year y on y.school_id=c.school_id and y.id=c.year_id
                join academic_subject subject on subject.school_id=c.school_id
                    and subject.year_id=c.year_id and subject.id=c.subject_id
                join student_account a on a.school_id=c.school_id and a.subject=:actor and a.revoked_at is null
                join school_membership m on m.school_id=a.school_id and m.subject=a.subject and m.active
                join student_placement p on p.school_id=c.school_id and p.year_id=c.year_id
                    and p.student_id=a.student_id and p.class_id=c.class_id
                where c.school_id=:school and c.id=:course and c.state='PUBLISHED'
                    and (statement_timestamp() at time zone s.timezone)::date between y.starts_on and y.ends_on
                    and (select count(*) from school_module_catalog catalog
                        left join school_module_setting setting on setting.school_id=c.school_id
                            and setting.module_key=catalog.module_key
                        where catalog.module_key in ('learning','exams') and coalesce(setting.enabled,catalog.default_enabled))=2
            """+exactScope+"""
            )
            select chosen.from_school_day,chosen.subject_label,entry.id,entry.title,entry.exam_on,
                entry.starts_minute,entry.ends_minute
            from selected chosen left join lateral (
                select e.id,e.title,e.exam_on,e.starts_minute,e.ends_minute
                from exam_session e
                where e.school_id=chosen.school_id and e.year_id=chosen.year_id and e.class_id=chosen.class_id
                    and e.subject_id=chosen.subject_id and e.state='PUBLISHED'
                    and e.exam_on between chosen.from_school_day and chosen.ends_on
            """+beforeCutoff+"""
                order by e.exam_on,e.starts_minute,e.id limit :lookahead
            ) entry on true order by entry.exam_on,entry.starts_minute,entry.id
            """).param("school",school).param("actor",actor).param("course",course).param("lookahead",MAX_EXAMS+1);
        if(scope!=null)command.param("student",scope.studentId()).param("link",scope.linkedAt()).param("year",scope.yearId())
            .param("class",scope.classId()).param("subject",scope.subjectId()).param("fromDay",scope.fromSchoolDay()).param("endsOn",scope.endsOn());
        if(window!=null&&window.observation()!=WithdrawalParticipationEvidence.Observation.EXCLUDED_BY_CUTOFF&&window.firstExcludedDay()!=null)
            command.param("firstExcludedDay",window.firstExcludedDay());
        var rows=command.query((row,index)->{
                UUID exam=row.getObject("id",UUID.class);
                return new ScheduleRow(row.getObject("from_school_day",LocalDate.class),exam==null?null:
                    new OwnCourseScheduledExam(exam,row.getString("title"),row.getString("subject_label"),
                        row.getObject("exam_on",LocalDate.class),clock(row.getInt("starts_minute")),clock(row.getInt("ends_minute"))));
            }).list();
        if(rows.isEmpty()) return Optional.empty();
        if(scope!=null){
            // Reprove current exact link/scope after the bounded SELECT.
            // If onset crossed during this request or evidence became
            // invalid, do not disclose a stale projection or false empty.
            var fresh=feedScope(actor,school,course);
            if(fresh.isEmpty()||!scope.sameScope(fresh.get()))return Optional.empty();
            if(!window.equals(scheduleWindow(school,fresh.get())))throw new OwnCourseScheduleUnavailable();
        }
        var exams=rows.stream().map(ScheduleRow::exam).filter(java.util.Objects::nonNull).limit(MAX_EXAMS).toList();
        return Optional.of(new OwnCourseExamSchedule(course,rows.getFirst().fromSchoolDay(),exams,rows.size()>MAX_EXAMS));
    }

    private record FeedScope(UUID studentId,OffsetDateTime linkedAt,UUID yearId,UUID classId,UUID subjectId,
        LocalDate fromSchoolDay,LocalDate endsOn,OffsetDateTime observedAt){
        boolean sameScope(FeedScope other){
            return studentId.equals(other.studentId)&&linkedAt.equals(other.linkedAt)&&yearId.equals(other.yearId)&&
                classId.equals(other.classId)&&subjectId.equals(other.subjectId)&&fromSchoolDay.equals(other.fromSchoolDay)&&endsOn.equals(other.endsOn);
        }
    }
    private Optional<FeedScope> feedScope(String actor,UUID school,UUID course){
        return db.sql("""
            with wall_clock as materialized (select clock_timestamp() observed_at)
            select a.student_id,a.linked_at,c.year_id,c.class_id,c.subject_id,
                (wall_clock.observed_at at time zone s.timezone)::date from_school_day,y.ends_on,wall_clock.observed_at
            from learning_course c
            join school s on s.id=c.school_id and s.active
            join academic_year y on y.school_id=c.school_id and y.id=c.year_id
            join academic_subject subject on subject.school_id=c.school_id and subject.year_id=c.year_id and subject.id=c.subject_id
            join student_account a on a.school_id=c.school_id and a.subject=:actor and a.revoked_at is null
            join school_membership m on m.school_id=a.school_id and m.subject=a.subject and m.active
            join student_placement p on p.school_id=c.school_id and p.year_id=c.year_id and p.student_id=a.student_id and p.class_id=c.class_id
            cross join wall_clock
            where c.school_id=:school and c.id=:course and c.state='PUBLISHED'
              and (wall_clock.observed_at at time zone s.timezone)::date between y.starts_on and y.ends_on
              and (select count(*) from school_module_catalog catalog left join school_module_setting setting
                  on setting.school_id=c.school_id and setting.module_key=catalog.module_key
                  where catalog.module_key in ('learning','exams') and coalesce(setting.enabled,catalog.default_enabled))=2
            """).param("school",school).param("actor",actor).param("course",course).query(FeedScope.class).optional();
    }
    private WithdrawalParticipationEvidence.ScheduleWindow scheduleWindow(UUID school,FeedScope scope){
        if(!withdrawalCrossDomainGatesApproved||!db.sql("""
            select has_table_privilege(current_user,'school_withdrawal_intent','SELECT')
               and has_table_privilege(current_user,'school_withdrawal_intent_revision','SELECT')
               and has_table_privilege(current_user,'school_withdrawal_approval_evidence','SELECT')
            """).query(Boolean.class).single())throw new OwnCourseScheduleUnavailable();
        var exact=new WithdrawalParticipationEvidence.Scope(school,scope.studentId(),scope.yearId(),scope.classId());
        var window=WithdrawalParticipationEvidence.scheduleWindow(db,exact,scope.observedAt().toInstant());
        if(window.observation()==WithdrawalParticipationEvidence.Observation.SCOPE_ABSENT||
            window.observation()==WithdrawalParticipationEvidence.Observation.UNVERIFIED_RECORDED_EVIDENCE)
            throw new OwnCourseScheduleUnavailable();
        return window;
    }

    private static String clock(int minute) { return String.format(Locale.ROOT,"%02d:%02d",minute/60,minute%60); }

    private record ScheduleRow(LocalDate fromSchoolDay,OwnCourseScheduledExam exam) {}
}
