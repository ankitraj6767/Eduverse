package com.eduverse;

import java.time.LocalDate;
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
        var access=access(actor,school,null,course);
        boolean exact=db.sql("""
            select exists(select 1 from learning_lesson where school_id=:school and course_id=:course and id=:lesson)
            """).param("school",school).param("course",course).param("lesson",lesson).query(Boolean.class).single();
        if(!exact) throw notFound();
        int recorded=db.sql("""
            insert into learning_completion(school_id,course_id,student_id,lesson_id,completed_on)
            values(:school,:course,:student,:lesson,:today) on conflict do nothing
            """).param("school",school).param("course",course).param("student",access.studentId())
            .param("lesson",lesson).param("today",access.schoolToday()).update();
        if(recorded==1) db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id)
            values(:audit,:school,:actor,'learning.lesson.completed',:lesson,:course)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor)
            .param("lesson",lesson).param("course",course).update();
        return db.sql("""
            select lesson_id,completed_on from learning_completion
            where school_id=:school and course_id=:course and student_id=:student and lesson_id=:lesson
            """).param("school",school).param("course",course).param("student",access.studentId())
            .param("lesson",lesson).query(LearningCompletionItem.class).single();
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
