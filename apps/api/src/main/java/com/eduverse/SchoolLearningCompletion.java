package com.eduverse;

import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.util.Optional;
import org.springframework.beans.factory.annotation.Value;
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
@RequestMapping("/api/v1/schools/{school}/my-learning")
class SchoolLearningCompletion {
    private final SchoolLearningCompletionService completion;
    SchoolLearningCompletion(SchoolLearningCompletionService completion) { this.completion=completion; }
    @GetMapping({"/courses/{course}/progress","/children/{child}/courses/{course}/progress"})
    ResponseEntity<LearningProgress> progress(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable(required=false) UUID child,@PathVariable UUID course) {
        return privateBody(completion.progress(SchoolDirectory.subject(jwt),school,child,course));
    }
    @GetMapping("/courses/{course}/first-unmarked-lesson")
    ResponseEntity<LearningContinuation> firstUnmarked(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID course) {
        return privateBody(completion.firstUnmarked(SchoolDirectory.subject(jwt),school,course));
    }
    @PutMapping("/courses/{course}/lessons/{lesson}/completion")
    ResponseEntity<LearningCompletionItem> complete(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID course,@PathVariable UUID lesson) {
        return privateBody(completion.complete(SchoolDirectory.subject(jwt),school,course,lesson));
    }
    private static <T> ResponseEntity<T> privateBody(T value) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(value);
    }
}
record LearningProgress(int lessonCount,List<LearningCompletionItem> completed) {}
record LearningCompletionItem(UUID lessonId,LocalDate completedOn) {}
record LearningProgressAccess(UUID studentId,LocalDate schoolToday) {}
enum LearningContinuationState { FIRST_NOT_MARKED, ALL_MARKED_COMPLETE }
record LearningFirstUnmarked(UUID lessonId,Integer position) {}
record LearningContinuation(LearningContinuationState state,UUID lessonId,Integer position) {}

@Service
class SchoolLearningCompletionService {
    private final JdbcClient db;
    private final SchoolLearningService learning;
    @Value("${eduverse.withdrawal.learning-completion-guard-enabled:false}")
    private boolean withdrawalLearningGuardEnabled;
    @Value("${eduverse.withdrawal.cross-domain-gates-approved:false}")
    private boolean withdrawalCrossDomainGatesApproved;
    SchoolLearningCompletionService(JdbcClient db,SchoolLearningService learning) {
        this.db=db; this.learning=learning;
    }
    @Transactional
    LearningProgress progress(String actor,UUID school,UUID child,UUID course) {
        var access=access(actor,school,child,course);
        int total=db.sql("select count(*) from learning_lesson where school_id=:school and course_id=:course")
            .param("school",school).param("course",course).query(Integer.class).single();
        var items=db.sql("""
            select done.lesson_id,done.completed_on from learning_completion done
             join learning_lesson l on l.school_id=done.school_id and l.course_id=done.course_id and l.id=done.lesson_id
             where done.school_id=:school and done.course_id=:course and done.student_id=:student order by l.position
            """).param("school",school).param("course",course).param("student",access.studentId())
              .query(LearningCompletionItem.class).list();
        return new LearningProgress(total,items);
    }

    @Transactional
    LearningContinuation firstUnmarked(String actor,UUID school,UUID course) {
        var basis=access(actor,school,null,course);
        // A missing lesson source is unavailable, not a completed course. Both conclusions use one lesson snapshot.
        var read=db.sql("""
            with course_lessons as (
                select l.id,l.position from learning_lesson l where l.school_id=:school and l.course_id=:course
            ), first_unmarked as (
                select l.id,l.position from course_lessons l
                where not exists (
                    select 1 from learning_completion done where done.school_id=:school and done.course_id=:course
                        and done.student_id=:student and done.lesson_id=l.id
                )
                order by l.position limit 1
            )
            select next_lesson.id as lesson_id,next_lesson.position
            from (select 1 from course_lessons limit 1) available
            left join first_unmarked next_lesson on true
            """).param("school",school).param("course",course).param("student",basis.studentId())
            .query(LearningFirstUnmarked.class).optional().orElseThrow(SchoolLearningCompletionService::notFound);
        // Course/link are held by access(); reread current placement, active school, and actor scope before disclosure.
        if(!basis.equals(access(actor,school,null,course))) throw notFound();
        return read.lessonId()==null
            ? new LearningContinuation(LearningContinuationState.ALL_MARKED_COMPLETE,null,null)
            : new LearningContinuation(LearningContinuationState.FIRST_NOT_MARKED,read.lessonId(),read.position());
    }

    @Transactional
    LearningCompletionItem complete(String actor,UUID school,UUID course,UUID lesson) {
        CompletionScope initial=null;
        if(withdrawalLearningGuardEnabled){
            initial=completionScope(actor,school,course,lesson,false);
            EnrollmentCutoverLock.prospectiveWriter(db,school);
        }
        var access=access(actor,school,null,course);
        boolean exact=db.sql("""
            select exists(select 1 from learning_lesson where school_id=:school and course_id=:course and id=:lesson)
            """).param("school",school).param("course",course).param("lesson",lesson).query(Boolean.class).single();
        if(!exact) throw notFound();
        CompletionScope before=null;
        if(withdrawalLearningGuardEnabled){
            before=completionScope(actor,school,course,lesson,true);
            requireSameScope(initial,before);
            if(!access.studentId().equals(before.studentId()))throw notFound();
            // A known saved completion is recorded history, not a new
            // participation or entitlement. No prospective ACL is required.
            var prior=recordedCompletion(school,course,before.studentId(),lesson);
            if(prior.isPresent()){
                requireSameScope(before,completionScope(actor,school,course,lesson,true));
                return prior.get();
            }
            guardCompletion(school,before);
        }
        int recorded=db.sql("""
            insert into learning_completion(school_id,course_id,student_id,lesson_id,completed_on)
            values(:school,:course,:student,:lesson,:today) on conflict do nothing
            """).param("school",school).param("course",course).param("student",access.studentId())
            .param("lesson",lesson).param("today",withdrawalLearningGuardEnabled?before.schoolToday():access.schoolToday()).update();
        if(recorded==1) db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id)
            values(:audit,:school,:actor,'learning.lesson.completed',:lesson,:course)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor)
            .param("lesson",lesson).param("course",course).update();
        if(!withdrawalLearningGuardEnabled)return db.sql("""
            select lesson_id,completed_on from learning_completion
            where school_id=:school and course_id=:course and student_id=:student and lesson_id=:lesson
            """).param("school",school).param("course",course).param("student",access.studentId())
            .param("lesson",lesson).query(LearningCompletionItem.class).single();
        var result=recordedCompletion(school,course,access.studentId(),lesson)
            .orElseThrow(SchoolLearningCompletionService::notFound);
        {
            var fresh=completionScope(actor,school,course,lesson,true);
            requireSameScope(before,fresh);
            if(recorded==1){
                // Revalidate after the actual row and audit waits, using
                // stored onset and fresh clock. Do not backdate a new mark.
                if(!before.schoolToday().equals(fresh.schoolToday()))throw new ResponseStatusException(HttpStatus.CONFLICT);
                guardCompletion(school,fresh);
            }
            // If a competing participant committed the exact same record,
            // this is historical readback only (no insert/audit by us).
        }
        return result;
    }
    private Optional<LearningCompletionItem> recordedCompletion(UUID school,UUID course,UUID student,UUID lesson){
        return db.sql("""
            select lesson_id,completed_on from learning_completion
            where school_id=:school and course_id=:course and student_id=:student and lesson_id=:lesson
            """).param("school",school).param("course",course).param("student",student)
            .param("lesson",lesson).query(LearningCompletionItem.class).optional();
    }
    private record CompletionScope(UUID studentId,UUID yearId,UUID classId,LocalDate schoolToday,OffsetDateTime observedAt){}
    private CompletionScope completionScope(String actor,UUID school,UUID course,UUID lesson,boolean domainLocked){
        if(domainLocked)learning.scope(school);
        else{
            // Exact tenant scope as SchoolService.scope; deliberately no
            // learning.scope call until AFTER the school cutover gate,
            // because learning.scope acquires the module advisory key.
            db.sql("select set_config('eduverse.school_id', :school, true)")
                .param("school",school.toString()).query(String.class).single();
            if(!db.sql("""
                select coalesce(s.enabled,c.default_enabled) from school_module_catalog c
                left join school_module_setting s on s.school_id=:school and s.module_key=c.module_key
                where c.module_key='learning'
                """).param("school",school).query(Boolean.class).single())
                throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        }
        // Only the exact own active account is used for a write, never
        // guardian/sibling relation or future progress from a generic feed.
        // This initial snapshot obtains no locks. The same observation is
        // repeated after the cutover/course/link and row/receipt waits.
        return db.sql("""
            with instant as materialized (select clock_timestamp() as observed_at)
            select p.student_id,c.year_id,c.class_id,
                (instant.observed_at at time zone sc.timezone)::date as school_today,instant.observed_at
            from learning_course c join school sc on sc.id=c.school_id and sc.active
            join school_membership m on m.school_id=c.school_id and m.subject=:actor and m.active
            join academic_year y on y.school_id=c.school_id and y.id=c.year_id
            join student_placement p on p.school_id=c.school_id and p.year_id=c.year_id and p.class_id=c.class_id
            join student_account a on a.school_id=p.school_id and a.student_id=p.student_id and a.subject=m.subject and a.revoked_at is null
            join learning_lesson l on l.school_id=c.school_id and l.course_id=c.id and l.id=:lesson
            cross join instant
            where c.school_id=:school and c.id=:course and c.state='PUBLISHED'
                and (instant.observed_at at time zone sc.timezone)::date between y.starts_on and y.ends_on
            """).param("actor",actor).param("school",school).param("course",course).param("lesson",lesson)
            .query(CompletionScope.class).optional().orElseThrow(SchoolLearningCompletionService::notFound);
    }
    private static void requireSameScope(CompletionScope before,CompletionScope after){
        if(!before.studentId().equals(after.studentId())||!before.yearId().equals(after.yearId())||!before.classId().equals(after.classId()))
            throw notFound();
    }
    private void guardCompletion(UUID school,CompletionScope scope){
        LearnerWithdrawalWriterGuard.require(db,withdrawalCrossDomainGatesApproved,school,scope.studentId(),
            scope.yearId(),scope.classId(),scope.observedAt());
    }
    private LearningProgressAccess access(String actor,UUID school,UUID child,UUID course) {
        learning.scope(school);
        String relation=child==null?"student_account":"guardian_relationship";
        var query=db.sql("""
            select link.student_id,(now() at time zone sc.timezone)::date as school_today
            from learning_course c join school sc on sc.id=c.school_id and sc.active
            join school_membership m on m.school_id=c.school_id and m.subject=:actor and m.active
            join academic_year y on y.school_id=c.school_id and y.id=c.year_id
            join student_placement p on p.school_id=c.school_id and p.year_id=c.year_id and p.class_id=c.class_id
            join
            """+relation+" "+"""
             link on link.school_id=p.school_id and link.student_id=p.student_id and link.subject=m.subject and link.revoked_at is null
            where c.school_id=:school and c.id=:course and c.state='PUBLISHED'
                and (now() at time zone sc.timezone)::date between y.starts_on and y.ends_on
            """+(child==null?"":" and link.student_id=:child")+" for share of c, link")
            .param("actor",actor).param("school",school).param("course",course);
        if(child!=null) query.param("child",child);
        return query.query(LearningProgressAccess.class).optional().orElseThrow(SchoolLearningCompletionService::notFound);
    }
    private static ResponseStatusException notFound() { return new ResponseStatusException(HttpStatus.NOT_FOUND); }
}
