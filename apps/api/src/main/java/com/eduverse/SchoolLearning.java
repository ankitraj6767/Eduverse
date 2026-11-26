package com.eduverse;

import jakarta.validation.Valid;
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
class SchoolLearning {
    private static final String STAFF="/academic-years/{year}/classes/{cls}/learning-courses";
    private final SchoolLearningService learning;
    SchoolLearning(SchoolLearningService learning) { this.learning=learning; }

    @GetMapping("/learning-capabilities")
    ResponseEntity<LearningStaffCapabilities> staffCapabilities(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school) {
        return result(HttpStatus.OK,learning.staffCapabilities(SchoolDirectory.subject(jwt),school));
    }
    @GetMapping("/my-learning/capabilities")
    ResponseEntity<LearningMemberCapabilities> memberCapabilities(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school) {
        return result(HttpStatus.OK,learning.memberCapabilities(SchoolDirectory.subject(jwt),school));
    }
    @GetMapping("/academic-years/{year}/classes/{cls}/learning-options")
    ResponseEntity<LearningStaffOptions> staffOptions(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID year,@PathVariable UUID cls) {
        return result(HttpStatus.OK,learning.options(SchoolDirectory.subject(jwt),school,year,cls));
    }
    @GetMapping(STAFF)
    ResponseEntity<List<LearningCourse>> staff(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,
        @PathVariable UUID cls,@RequestParam(defaultValue="30") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return result(HttpStatus.OK,learning.staff(SchoolDirectory.subject(jwt),school,year,cls,limit,after));
    }
    @GetMapping(STAFF+"/{course}")
    ResponseEntity<LearningCourseDetail> detail(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,
        @PathVariable UUID cls,@PathVariable UUID course) {
        return result(HttpStatus.OK,learning.detail(SchoolDirectory.subject(jwt),school,year,cls,course));
    }
    @PostMapping(STAFF)
    ResponseEntity<LearningCourse> create(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,
        @PathVariable UUID cls,@Valid @RequestBody NewLearningCourse body) {
        return result(HttpStatus.CREATED,learning.create(SchoolDirectory.subject(jwt),school,year,cls,body));
    }
    @PostMapping(STAFF+"/{course}/lessons")
    ResponseEntity<LearningLesson> append(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,
        @PathVariable UUID cls,@PathVariable UUID course,@Valid @RequestBody NewLearningLesson body) {
        return result(HttpStatus.CREATED,learning.append(SchoolDirectory.subject(jwt),school,year,cls,course,body));
    }
    @PutMapping(STAFF+"/{course}/draft")
    ResponseEntity<LearningCourse> editCourse(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,
        @PathVariable UUID cls,@PathVariable UUID course,@Valid @RequestBody EditLearningCourse body) {
        return result(HttpStatus.OK,learning.editCourse(SchoolDirectory.subject(jwt),school,year,cls,course,body));
    }
    @PutMapping(STAFF+"/{course}/lessons/{lesson}")
    ResponseEntity<LearningLesson> editLesson(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,
        @PathVariable UUID cls,@PathVariable UUID course,@PathVariable UUID lesson,@Valid @RequestBody NewLearningLesson body) {
        return result(HttpStatus.OK,learning.editLesson(SchoolDirectory.subject(jwt),school,year,cls,course,lesson,body));
    }
    @PutMapping(STAFF+"/{course}/publication")
    ResponseEntity<LearningCourse> release(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,
        @PathVariable UUID cls,@PathVariable UUID course,@Valid @RequestBody LearningPublication body) {
        return result(HttpStatus.OK,learning.transition(SchoolDirectory.subject(jwt),school,year,cls,course,body));
    }
    @GetMapping({"/my-learning/courses","/my-learning/children/{child}/courses"})
    ResponseEntity<List<LearningCourse>> member(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable(required=false) UUID child,@RequestParam(defaultValue="30") @Min(1) @Max(100) int limit,
        @RequestParam(required=false) UUID after) {
        return result(HttpStatus.OK,learning.member(SchoolDirectory.subject(jwt),school,child,limit,after));
    }
    @GetMapping({"/my-learning/courses/{course}","/my-learning/children/{child}/courses/{course}"})
    ResponseEntity<LearningCourseDetail> memberExact(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable(required=false) UUID child,@PathVariable UUID course) {
        return result(HttpStatus.OK,learning.memberExact(SchoolDirectory.subject(jwt),school,child,course));
    }
    private static <T> ResponseEntity<T> result(HttpStatus status,T body) {
        return ResponseEntity.status(status).cacheControl(CacheControl.noStore()).body(body);
    }
}
record LearningStaffCapabilities(boolean canRead,boolean canManage) {}
record LearningMemberCapabilities(boolean enabled) {}
record LearningStaffOptions(boolean canManage,String classLabel,String section,String yearLabel,List<AcademicSubject> subjects) {}
record LearningClassLabels(String classLabel,String section,String yearLabel) {}
record LearningCourse(UUID id,UUID subjectId,String subjectLabel,String title,String summary,String state,long revision) {}
record LearningCourseDetail(LearningCourse course,List<LearningLesson> lessons) {}
record LearningLesson(UUID id,int position,String title,String body) {}
record NewLearningCourse(@NotNull UUID subjectId,@NotBlank @Size(max=140) String title,@NotBlank @Size(max=1200) String summary) {}
record EditLearningCourse(@NotBlank @Size(max=140) String title,@NotBlank @Size(max=1200) String summary,
                          @NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision) {}
record NewLearningLesson(@NotBlank @Size(max=140) String title,@NotBlank @Size(max=18000) String body,
                         @NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision) {}
enum LearningTransition { PUBLISHED, ARCHIVED }
record LearningPublication(@NotNull LearningTransition state,@NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision) {}

@Service
class SchoolLearningService {
    private static final String MANAGE="learning.courses.manage", READ="learning.courses.read";
    private static final String COURSE="""
        select c.id,c.subject_id,s.label as subject_label,c.title,c.summary,c.state,c.revision
        from learning_course c join academic_subject s on s.school_id=c.school_id and s.year_id=c.year_id and s.id=c.subject_id
        where c.school_id=:school
        """;
    private static final String EXACT_CLASS=" and c.year_id=:year and c.class_id=:class";
    private static final String CANDIDATE="""
        and c.state='PUBLISHED' and exists(
            select 1 from student_placement p
            join academic_year y on y.school_id=p.school_id and y.id=p.year_id
            join school sc on sc.id=p.school_id and sc.active
            join school_membership m on m.school_id=p.school_id and m.subject=:actor and m.active
            where p.school_id=c.school_id and p.year_id=c.year_id and p.class_id=c.class_id
                and (now() at time zone sc.timezone)::date between y.starts_on and y.ends_on
        """;
    private final JdbcClient db;
    private final SchoolService schools;
    private final ClassStaffService staff;
    SchoolLearningService(JdbcClient db,SchoolService schools,ClassStaffService staff) {
        this.db=db; this.schools=schools; this.staff=staff;
    }
    @Transactional
    LearningStaffCapabilities staffCapabilities(String actor,UUID school) {
        scope(school);
        boolean manage=schools.hasPermission(actor,school,MANAGE);
        if(!manage&&!schools.hasPermission(actor,school,READ)) throw forbidden();
        return new LearningStaffCapabilities(true,manage);
    }
    @Transactional
    LearningMemberCapabilities memberCapabilities(String actor,UUID school) {
        schools.scope(school);
        SchoolModuleService.lock(db,school,"learning",true);
        if(!db.sql("""
            select exists(select 1 from school_membership m join school s on s.id=m.school_id and s.active
              where m.school_id=:school and m.subject=:actor and m.active)
            """).param("school",school).param("actor",actor).query(Boolean.class).single()) throw forbidden();
        return new LearningMemberCapabilities(enabled(school));
    }
    @Transactional
    LearningStaffOptions options(String actor,UUID school,UUID year,UUID cls) {
        boolean manage=access(actor,school,year,cls,false);
        var subjects=db.sql("""
            select id,code,label from academic_subject where school_id=:school and year_id=:year order by code,id limit 400
            """).param("school",school).param("year",year).query(AcademicSubject.class).list();
        var labels=classScope(db.sql("""
            select c.label as class_label,c.section,y.label as year_label from academic_class c
            join academic_year y on y.school_id=c.school_id and y.id=c.year_id
            where c.school_id=:school and c.year_id=:year and c.id=:class
            """),school,year,cls).query(LearningClassLabels.class).optional().orElseThrow(SchoolLearningService::notFound);
        return new LearningStaffOptions(manage,labels.classLabel(),labels.section(),labels.yearLabel(),subjects);
    }
    @Transactional
    List<LearningCourse> staff(String actor,UUID school,UUID year,UUID cls,int limit,UUID after) {
        boolean manages=access(actor,school,year,cls,false);
        return classScope(db.sql(COURSE+EXACT_CLASS+(manages?"":" and c.state='PUBLISHED'")+page(after)),school,year,cls)
            .params(cursor(limit,after)).query(LearningCourse.class).list();
    }
    @Transactional
    LearningCourseDetail detail(String actor,UUID school,UUID year,UUID cls,UUID course) {
        boolean manages=access(actor,school,year,cls,false);
        return lessons(school,find(school,year,cls,course,manages,false));
    }
    @Transactional
    LearningCourse create(String actor,UUID school,UUID year,UUID cls,NewLearningCourse body) {
        access(actor,school,year,cls,true);
        boolean subject=db.sql("select exists(select 1 from academic_subject where school_id=:school and year_id=:year and id=:subject)")
            .param("school",school).param("year",year).param("subject",body.subjectId()).query(Boolean.class).single();
        if(!subject) throw notFound();
        UUID course=UUID.randomUUID();
        classScope(db.sql("""
            insert into learning_course(school_id,year_id,class_id,subject_id,id,title,summary)
            values(:school,:year,:class,:subject,:id,:title,:summary)
            """),school,year,cls).param("subject",body.subjectId()).param("id",course)
            .param("title",text(body.title(),false)).param("summary",text(body.summary(),true)).update();
        audit(actor,school,cls,course,"learning.course.created");
        return find(school,year,cls,course,true,false);
    }
    @Transactional
    LearningLesson append(String actor,UUID school,UUID year,UUID cls,UUID course,NewLearningLesson body) {
        requireDraft(actor,school,year,cls,course,body.expectedRevision());
        int position=db.sql("select coalesce(max(position),0)+1 from learning_lesson where school_id=:school and course_id=:id")
            .param("school",school).param("id",course).query(Integer.class).single();
        if(position>200) throw conflict();
        UUID lesson=UUID.randomUUID();
        var saved=new LearningLesson(lesson,position,text(body.title(),false),text(body.body(),true));
        db.sql("""
            insert into learning_lesson(school_id,course_id,id,position,title,body)
            values(:school,:course,:id,:position,:title,:body)
            """).param("school",school).param("course",course).param("id",lesson).param("position",position)
            .param("title",saved.title()).param("body",saved.body()).update();
        bump(school,course);
        audit(actor,school,course,lesson,"learning.lesson.created");
        return saved;
    }
    @Transactional
    LearningCourse editCourse(String actor,UUID school,UUID year,UUID cls,UUID course,EditLearningCourse body) {
        requireDraft(actor,school,year,cls,course,body.expectedRevision());
        db.sql("""
            update learning_course set title=:title,summary=:summary,revision=revision+1
            where school_id=:school and id=:course
            """).param("school",school).param("course",course).param("title",text(body.title(),false))
            .param("summary",text(body.summary(),true)).update();
        audit(actor,school,cls,course,"learning.course.updated");
        return find(school,year,cls,course,true,false);
    }
    @Transactional
    LearningLesson editLesson(String actor,UUID school,UUID year,UUID cls,UUID course,UUID lesson,NewLearningLesson body) {
        requireDraft(actor,school,year,cls,course,body.expectedRevision());
        var updated=db.sql("""
            update learning_lesson set title=:title,body=:body where school_id=:school and course_id=:course and id=:lesson
            returning id,position,title,body
            """).param("school",school).param("course",course).param("lesson",lesson)
            .param("title",text(body.title(),false)).param("body",text(body.body(),true))
            .query(LearningLesson.class).optional().orElseThrow(SchoolLearningService::notFound);
        bump(school,course);
        audit(actor,school,course,lesson,"learning.lesson.updated");
        return updated;
    }
    private void requireDraft(String actor,UUID school,UUID year,UUID cls,UUID course,long expected) {
        access(actor,school,year,cls,true);
        var current=find(school,year,cls,course,true,true);
        access(actor,school,year,cls,true);
        if(!current.state().equals("DRAFT")||current.revision()!=expected) throw conflict();
    }
    private void bump(UUID school,UUID course) {
        db.sql("update learning_course set revision=revision+1 where school_id=:school and id=:course")
            .param("school",school).param("course",course).update();
    }
    @Transactional
    LearningCourse transition(String actor,UUID school,UUID year,UUID cls,UUID course,LearningPublication body) {
        access(actor,school,year,cls,true);
        var current=find(school,year,cls,course,true,true);
        access(actor,school,year,cls,true);
        if(current.revision()!=body.expectedRevision()) throw conflict();
        boolean publishing=body.state()==LearningTransition.PUBLISHED;
        if(publishing?!current.state().equals("DRAFT"):!current.state().equals("PUBLISHED")) throw conflict();
        if(publishing&&!db.sql("select exists(select 1 from learning_lesson where school_id=:school and course_id=:id)")
            .param("school",school).param("id",course).query(Boolean.class).single()) throw conflict();
        db.sql("""
            update learning_course set state=:state,revision=revision+1,published_at=coalesce(published_at,now())
            where school_id=:school and id=:id
            """).param("school",school).param("id",course).param("state",body.state().name()).update();
        audit(actor,school,cls,course,publishing?"learning.course.published":"learning.course.archived");
        return find(school,year,cls,course,true,false);
    }
    @Transactional
    List<LearningCourse> member(String actor,UUID school,UUID child,int limit,UUID after) {
        memberAccess(actor,school,child);
        return memberQuery(COURSE+placement(child)+page(after),actor,school,child)
            .params(cursor(limit,after)).query(LearningCourse.class).list();
    }
    @Transactional
    LearningCourseDetail memberExact(String actor,UUID school,UUID child,UUID id) {
        memberAccess(actor,school,child);
        var course=memberQuery(COURSE+placement(child)+" and c.id=:id for share of c",actor,school,child).param("id",id)
            .query(LearningCourse.class).optional().orElseThrow(SchoolLearningService::notFound);
        return lessons(school,course);
    }
    private void memberAccess(String actor,UUID school,UUID child) {
        scope(school);
        String table=child==null?"student_account":"guardian_relationship";
        boolean linked=memberQuery("""
            select exists(select 1 from
            """+table+" "+"""
            link join school_membership m on m.school_id=link.school_id and m.subject=link.subject and m.active
            join school s on s.id=link.school_id and s.active
            where link.school_id=:school and link.subject=:actor and link.revoked_at is null
            """+(child==null?"":" and link.student_id=:child")+")",actor,school,child).query(Boolean.class).single();
        if(!linked) throw notFound();
    }
    private static String placement(UUID child) {
        String table=child==null?"student_account":"guardian_relationship";
        return CANDIDATE+" and exists(select 1 from "+table+" "+"""
            link where link.school_id=p.school_id and link.student_id=p.student_id
            and link.subject=:actor and link.revoked_at is null
            """+(child==null?"":" and link.student_id=:child")+") )";
    }
    private JdbcClient.StatementSpec memberQuery(String sql,String actor,UUID school,UUID child) {
        var query=db.sql(sql).param("actor",actor).param("school",school);
        if(child!=null) query.param("child",child);
        return query;
    }
    void scope(UUID school) {
        schools.scope(school);
        SchoolModuleService.lock(db,school,"learning",true);
        if(!enabled(school)) throw forbidden();
    }
    private boolean enabled(UUID school) {
        return db.sql("""
            select coalesce(s.enabled,c.default_enabled) from school_module_catalog c
            left join school_module_setting s on s.school_id=:school and s.module_key=c.module_key
            where c.module_key='learning'
            """).param("school",school).query(Boolean.class).single();
    }
    private boolean access(String actor,UUID school,UUID year,UUID cls,boolean write) {
        scope(school);
        boolean wideManage=schools.hasPermission(actor,school,"academics.manage");
        boolean wideRead=wideManage||schools.hasPermission(actor,school,"academics.read");
        boolean canManage=schools.hasPermission(actor,school,MANAGE);
        boolean canRead=canManage||schools.hasPermission(actor,school,READ);
        boolean assigned=false;
        if(!wideRead||(canManage&&!wideManage)) {
            ClassStaffService.scopedLock(db,school,year,cls,actor,true);
            assigned=staff.assigned(actor,school,year,cls,false);
        }
        boolean manages=canManage&&(wideManage||assigned);
        if(write?!manages:(!canRead||(!wideRead&&!assigned))) throw forbidden();
        if(!classScope(db.sql("""
            select exists(select 1 from academic_class where school_id=:school and year_id=:year and id=:class)
            """),school,year,cls).query(Boolean.class).single()) throw notFound();
        return manages;
    }
    private LearningCourse find(UUID school,UUID year,UUID cls,UUID course,boolean manages,boolean lock) {
        return classScope(db.sql(COURSE+EXACT_CLASS+" and c.id=:id"+(manages?"":" and c.state='PUBLISHED'")
            +(lock?" for update of c":" for share of c")),school,year,cls).param("id",course)
            .query(LearningCourse.class).optional().orElseThrow(SchoolLearningService::notFound);
    }
    private LearningCourseDetail lessons(UUID school,LearningCourse course) {
        var lessons=db.sql("""
            select id,position,title,body from learning_lesson where school_id=:school and course_id=:course order by position
            """).param("school",school).param("course",course.id()).query(LearningLesson.class).list();
        return new LearningCourseDetail(course,lessons);
    }
    private static JdbcClient.StatementSpec classScope(JdbcClient.StatementSpec stmt,UUID school,UUID year,UUID cls) {
        return stmt.param("school",school).param("year",year).param("class",cls);
    }
    private static String page(UUID after) { return (after==null?"":" and c.id>:after")+" order by c.id limit :limit"; }
    private static java.util.Map<String,Object> cursor(int limit,UUID after) {
        return after==null?java.util.Map.of("limit",limit):java.util.Map.of("limit",limit,"after",after);
    }
    private static String text(String raw,boolean multiline) {
        String value=raw.strip();
        if(value.isEmpty()||value.codePoints().anyMatch(ch->Character.isISOControl(ch)&&
            !(multiline&&(ch=='\n'||ch=='\r'||ch=='\t')))) throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        return value;
    }
    private void audit(String actor,UUID school,UUID target,UUID id,String action) {
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id)
            values(:audit,:school,:actor,:action,:id,:target)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor)
            .param("action",action).param("id",id).param("target",target).update();
    }
    private static ResponseStatusException conflict() { return new ResponseStatusException(HttpStatus.CONFLICT); }
    private static ResponseStatusException notFound() { return new ResponseStatusException(HttpStatus.NOT_FOUND); }
    private static ResponseStatusException forbidden() { return new ResponseStatusException(HttpStatus.FORBIDDEN); }
}
