package com.eduverse;

import jakarta.validation.Valid;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;
import java.time.LocalDate;
import java.time.LocalTime;
import java.util.List;
import java.util.Locale;
import java.util.Optional;
import java.util.UUID;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/v1/schools/{school}")
class ExamCalendars {
    private final ExamCalendarService exams;
    ExamCalendars(ExamCalendarService exams) { this.exams=exams; }

    @GetMapping("/exam-sessions")
    List<ExamSession> list(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return exams.list(SchoolDirectory.subject(jwt),school,limit,after);
    }

    @PostMapping("/exam-sessions")
    @ResponseStatus(HttpStatus.CREATED)
    ExamSession create(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@Valid @RequestBody NewExam body) {
        return exams.create(SchoolDirectory.subject(jwt),school,body);
    }

    @PutMapping("/exam-sessions/{id}/state")
    ExamSession change(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID id,
            @Valid @RequestBody ExamState body) {
        return exams.change(SchoolDirectory.subject(jwt),school,id,body);
    }

    @GetMapping("/my-exams")
    List<PersonalExam> mine(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return exams.mine(SchoolDirectory.subject(jwt),school,limit,after);
    }
}

record ExamSession(UUID id,UUID yearId,UUID termId,UUID classId,UUID subjectId,String classLabel,String section,
                   String subjectLabel,String title,LocalDate examOn,String startsAt,String endsAt,String room,
                   String state,long revision) {}
record PersonalExam(UUID id,String classLabel,String section,String subjectLabel,String title,LocalDate examOn,
                    String startsAt,String endsAt,String room) {}
record NewExam(@NotNull UUID yearId,@NotNull UUID termId,@NotNull UUID classId,@NotNull UUID subjectId,
              @NotBlank @Size(max=140) String title,@NotNull LocalDate examOn,
              @NotBlank @Pattern(regexp="^([01][0-9]|2[0-3]):[0-5][0-9]$") String startsAt,
              @NotBlank @Pattern(regexp="^([01][0-9]|2[0-3]):[0-5][0-9]$") String endsAt,@Size(max=100) String room) {}
record ExamState(@NotBlank @Pattern(regexp="DRAFT|PUBLISHED|CANCELLED") String state,
                 @NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision) {}

@Service
class ExamCalendarService {
    private static final String MANAGE="exams.manage";
    private static final String READ="exams.read";
    private static final String COLUMNS="""
        select e.id,e.year_id,e.term_id,e.class_id,e.subject_id,c.label as class_label,c.section,
               u.label as subject_label,e.title,e.exam_on,e.starts_minute,e.ends_minute,e.room,e.state,e.revision
        from exam_session e join academic_class c on c.school_id=e.school_id and c.id=e.class_id and c.year_id=e.year_id
        join academic_subject u on u.school_id=e.school_id and u.year_id=e.year_id and u.id=e.subject_id
        where e.school_id=:school
        """;
    private final JdbcClient db;
    private final SchoolService schools;
    ExamCalendarService(JdbcClient db,SchoolService schools) { this.db=db; this.schools=schools; }

    @Transactional
    List<ExamSession> list(String actor,UUID school,int limit,UUID after) {
        access(actor,school,false);
        var query=db.sql(COLUMNS+(after==null?"":" and e.id>:after")+" order by e.id limit :limit")
            .param("school",school).param("limit",limit);
        if(after!=null) query.param("after",after);
        return query.query(ExamCalendarService::map).list();
    }

    @Transactional
    ExamSession create(String actor,UUID school,NewExam body) {
        access(actor,school,true);
        int start=minutes(body.startsAt()),end=minutes(body.endsAt());
        if(end<=start) throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        var term=db.sql("""
            select id,label,starts_on,ends_on from academic_term
            where school_id=:school and year_id=:year and id=:term
            """).param("school",school).param("year",body.yearId()).param("term",body.termId())
            .query(AcademicTerm.class).optional().orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
        if(body.examOn().isBefore(term.startsOn()) || body.examOn().isAfter(term.endsOn()))
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        boolean exists=db.sql("""
            select exists(select 1 from academic_class c join academic_subject s on s.school_id=c.school_id and s.year_id=c.year_id
                where c.school_id=:school and c.year_id=:year and c.id=:class and s.id=:subject)
            """).param("school",school).param("year",body.yearId()).param("class",body.classId()).param("subject",body.subjectId())
            .query(Boolean.class).single();
        if(!exists) throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        if(SchoolCalendarService.closed(db,school,body.yearId(),body.classId(),body.examOn()))
            throw new ResponseStatusException(HttpStatus.LOCKED,"Published school calendar closure blocks this exam date");
        String room=body.room()==null||body.room().isBlank()?null:body.room().strip();
        String canonical=room==null?null:room.toLowerCase(Locale.ROOT);
        if(canonical!=null && canonical.length()>100) throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        lock(school,body.examOn(),"class:"+body.classId());
        if(canonical!=null) lock(school,body.examOn(),"room:"+canonical);
        boolean overlap=db.sql("""
            select exists(select 1 from exam_session where school_id=:school and exam_on=:day and state<>'CANCELLED'
                and starts_minute<:end and ends_minute>:start and (class_id=:class or room_key=:room))
            """).param("school",school).param("day",body.examOn()).param("end",end).param("start",start)
            .param("class",body.classId()).param("room",canonical).query(Boolean.class).single();
        if(overlap) throw new ResponseStatusException(HttpStatus.CONFLICT);
        UUID id=UUID.randomUUID();
        db.sql("""
            insert into exam_session(school_id,year_id,term_id,class_id,subject_id,id,title,exam_on,starts_minute,ends_minute,room,room_key)
            values(:school,:year,:term,:class,:subject,:id,:title,:day,:start,:end,:room,:room_key)
            """).param("school",school).param("year",body.yearId()).param("term",body.termId()).param("class",body.classId())
            .param("subject",body.subjectId()).param("id",id).param("title",body.title().strip()).param("day",body.examOn())
            .param("start",start).param("end",end).param("room",room).param("room_key",canonical).update();
        audit(actor,school,id,"exams.session.created");
        return find(school,id);
    }

    @Transactional
    ExamSession change(String actor,UUID school,UUID id,ExamState body) {
        access(actor,school,true);
        var existing=find(school,id);
        if(existing.state().equals("CANCELLED")) throw new ResponseStatusException(HttpStatus.CONFLICT);
        if(body.state().equals("PUBLISHED")&&SchoolCalendarService.closed(db,school,existing.yearId(),existing.classId(),existing.examOn()))
            throw new ResponseStatusException(HttpStatus.LOCKED,"Published school calendar closure blocks exam publication");
        int count=db.sql("""
            update exam_session set state=:state,revision=revision+1
            where school_id=:school and id=:id and state<>'CANCELLED' and revision=:expected
            """).param("school",school).param("id",id).param("state",body.state()).param("expected",body.expectedRevision()).update();
        if(count==0) throw new ResponseStatusException(HttpStatus.CONFLICT);
        audit(actor,school,id,"exams.session."+body.state().toLowerCase(Locale.ROOT));
        return find(school,id);
    }

    @Transactional
    List<PersonalExam> mine(String actor,UUID school,int limit,UUID after) {
        schools.scope(school);
        boolean member=db.sql("""
            select exists(select 1 from school_membership m join school s on s.id=m.school_id and s.active
                where m.school_id=:school and m.subject=:actor and m.active)
            """).param("school",school).param("actor",actor).query(Boolean.class).single();
        if(!member) throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        SchoolModuleService.lock(db,school,"exams",true);
        boolean enabled=db.sql("""
            select coalesce(overrides.enabled,catalog.default_enabled)
            from school_module_catalog catalog left join school_module_setting overrides on overrides.school_id=:school
                and overrides.module_key=catalog.module_key where catalog.module_key='exams'
            """).param("school",school).query(Boolean.class).single();
        if(!enabled) throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        var sql=COLUMNS+"""
            and e.state='PUBLISHED' and exists (
                select 1 from student_placement p
                where p.school_id=e.school_id and p.year_id=e.year_id and p.class_id=e.class_id
                  and (exists(select 1 from student_account a where a.school_id=p.school_id and a.student_id=p.student_id
                        and a.subject=:actor and a.revoked_at is null)
                    or exists(select 1 from guardian_relationship g where g.school_id=p.school_id and g.student_id=p.student_id
                        and g.subject=:actor and g.revoked_at is null)))
            """;
        var query=db.sql(sql+(after==null?"":" and e.id>:after")+" order by e.id limit :limit")
            .param("school",school).param("actor",actor).param("limit",limit);
        if(after!=null) query.param("after",after);
        return query.query((result,index)->new PersonalExam(result.getObject("id",UUID.class),result.getString("class_label"),
            result.getString("section"),result.getString("subject_label"),result.getString("title"),
            result.getObject("exam_on",LocalDate.class),clock(result.getInt("starts_minute")),
            clock(result.getInt("ends_minute")),result.getString("room"))).list();
    }

    Optional<List<AgendaExamItem>> classAgenda(String actor,ClassAgendaScope key,int lookahead) {
        schools.scope(key.school());
        if(!canReadStaff(actor,key.school()))return Optional.empty();
        SchoolModuleService.lock(db,key.school(),"exams",true);
        if(!canReadStaff(actor,key.school()))return Optional.empty();
        var rows=db.sql("""
            select id,title,exam_on,starts_minute,ends_minute from exam_session
            where school_id=:school and year_id=:year and class_id=:class and state='PUBLISHED'
              and exam_on between :from and :to
            order by exam_on,starts_minute,id limit :limit
            """).param("school",key.school()).param("year",key.year()).param("class",key.classId())
            .param("from",key.from()).param("to",key.to()).param("limit",lookahead)
            .query((row,n)->new AgendaExamItem(row.getObject("id",UUID.class),row.getString("title"),
                row.getObject("exam_on",LocalDate.class),clock(row.getInt("starts_minute")),clock(row.getInt("ends_minute")))).list();
        return canReadStaff(actor,key.school())?Optional.of(rows):Optional.empty();
    }

    boolean canReadStaff(String actor,UUID school) {
        return schools.hasPermission(actor,school,READ)||schools.hasPermission(actor,school,MANAGE);
    }

    private void access(String actor,UUID school,boolean write) {
        authorize(actor,school,write);
        SchoolModuleService.lock(db,school,"exams",true);
        authorize(actor,school,write);
        schools.scope(school);
    }

    private void authorize(String actor,UUID school,boolean write) {
        if(write) schools.require(actor,school,MANAGE);
        else if(!canReadStaff(actor,school))
            throw new ResponseStatusException(HttpStatus.FORBIDDEN);
    }

    private void lock(UUID school,LocalDate day,String resource) {
        db.sql("select 1 from (select pg_advisory_xact_lock(hashtextextended(:key,0))) as exam_lock")
            .param("key","eduverse:exams:"+school+":"+day+":"+resource).query(Integer.class).single();
    }

    private ExamSession find(UUID school,UUID id) {
        return db.sql(COLUMNS+" and e.id=:id").param("school",school).param("id",id).query(ExamCalendarService::map)
            .optional().orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
    }

    private static ExamSession map(java.sql.ResultSet r,int index) throws java.sql.SQLException {
        return new ExamSession(r.getObject("id",UUID.class),r.getObject("year_id",UUID.class),r.getObject("term_id",UUID.class),
            r.getObject("class_id",UUID.class),r.getObject("subject_id",UUID.class),r.getString("class_label"),
            r.getString("section"),r.getString("subject_label"),r.getString("title"),r.getObject("exam_on",LocalDate.class),
            clock(r.getInt("starts_minute")),clock(r.getInt("ends_minute")),r.getString("room"),r.getString("state"),r.getLong("revision"));
    }

    private static int minutes(String value) { return LocalTime.parse(value).toSecondOfDay()/60; }
    private static String clock(int minute) { return String.format(Locale.ROOT,"%02d:%02d",minute/60,minute%60); }

    private void audit(String actor,UUID school,UUID id,String verb) {
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id) values(:audit,:school,:actor,:verb,:id)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor).param("verb",verb).param("id",id).update();
    }
}
