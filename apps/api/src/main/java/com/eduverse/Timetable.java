package com.eduverse;

import jakarta.validation.Valid;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;
import java.time.LocalDate;
import java.time.LocalTime;
import java.time.temporal.ChronoUnit;
import java.util.List;
import java.util.Locale;
import java.util.UUID;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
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
@RequestMapping("/api/v1/schools/{school}/academic-years/{year}/classes/{cls}")
class Timetable {
    private final TimetableService service;
    Timetable(TimetableService service) { this.service=service; }

    @GetMapping("/timetable-terms")
    List<AcademicTerm> terms(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,
            @PathVariable UUID cls) {
        return service.terms(SchoolDirectory.subject(jwt),school,year,cls);
    }

    @GetMapping("/terms/{term}/timetable")
    List<TimetablePeriod> periods(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,
            @PathVariable UUID cls,@PathVariable UUID term) {
        return service.periods(SchoolDirectory.subject(jwt),school,year,cls,term);
    }

    @GetMapping("/terms/{term}/my-regular-timetable")
    ResponseEntity<OwnRegularTimetable> ownRegular(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable UUID year,@PathVariable UUID cls,@PathVariable UUID term) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(service.ownRegular(SchoolDirectory.subject(jwt),school,year,cls,term));
    }

    @PostMapping(value="/terms/{term}/timetable/placement-preview",consumes=MediaType.APPLICATION_JSON_VALUE)
    ResponseEntity<TimetablePlacementPreview> preview(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,
            @PathVariable UUID cls,@PathVariable UUID term,@Valid @RequestBody SchedulePeriod input,HttpServletRequest request) {
        if(request.getQueryString()!=null||!request.getParameterMap().isEmpty())throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(service.previewPlacement(SchoolDirectory.subject(jwt),school,year,cls,term,input));
    }

    @PostMapping("/terms/{term}/timetable")
    @ResponseStatus(HttpStatus.CREATED)
    TimetablePeriod schedule(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,
            @PathVariable UUID cls,@PathVariable UUID term,@Valid @RequestBody SchedulePeriod input) {
        return service.schedule(SchoolDirectory.subject(jwt),school,year,cls,term,input);
    }
}

record TimetablePeriod(UUID id,UUID subjectId,String subjectCode,String subjectLabel,int weekday,
                       String startsAt,String endsAt,String room) {}
record OwnRegularTimetable(UUID schoolId,UUID yearId,UUID classId,UUID termId,LocalDate termStartsOn,LocalDate termEndsOn,
                           List<OwnRegularPeriod> periods) {}
record OwnRegularPeriod(UUID id,String subjectCode,String subjectLabel,int weekday,String startsAt,String endsAt) {}

record TimetablePlacementPreview(UUID schoolId,UUID yearId,UUID classId,UUID termId,String observation) {}
record TimetablePlacementBasis(AcademicTerm window,AcademicSubject subject,int start,int end,int weekday,
                                String teacher,String room,String roomKey,boolean clashes) {}
record TimetablePreviewAuthority(boolean permitted,boolean exactScope,boolean targetAllowed) {}

record SchedulePeriod(@NotNull UUID subjectId,@NotNull @Min(1) @Max(7) Integer weekday,
                      @NotBlank @Pattern(regexp="^([01][0-9]|2[0-3]):[0-5][0-9]$") String startsAt,
                      @NotBlank @Pattern(regexp="^([01][0-9]|2[0-3]):[0-5][0-9]$") String endsAt,
                      @Size(max=100) String room,@Size(max=255) String teacherSubject) {}

@Service
class TimetableService {
    private final JdbcClient db;
    private final SchoolService schools;
    private final ClassStaffService staff;

    TimetableService(JdbcClient db,SchoolService schools,ClassStaffService staff) {
        this.db=db; this.schools=schools; this.staff=staff;
    }

    @Transactional
    List<AcademicTerm> terms(String actor,UUID school,UUID year,UUID cls) {
        allowRead(actor,school,year,cls);
        boolean exists=db.sql("""
            select exists(select 1 from academic_class where school_id=:school and year_id=:year and id=:class)
            """).param("school",school).param("year",year).param("class",cls).query(Boolean.class).single();
        if (!exists) throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        return db.sql("""
            select id,label,starts_on,ends_on from academic_term where school_id=:school and year_id=:year
            order by starts_on,id limit 100
            """).param("school",school).param("year",year).query(AcademicTerm.class).list();
    }

    @Transactional
    List<TimetablePeriod> periods(String actor,UUID school,UUID year,UUID cls,UUID term) {
        allowRead(actor,school,year,cls);
        validateScope(school,year,cls,term);
        return scoped("""
            select p.id,p.subject_id,s.code,s.label,p.weekday,p.starts_minute,p.ends_minute,p.room
            from class_timetable_period p
            join academic_subject s on s.school_id=p.school_id and s.year_id=p.year_id and s.id=p.subject_id
            where p.school_id=:school and p.year_id=:year and p.class_id=:class and p.term_id=:term
            order by p.weekday,p.starts_minute,p.id limit 500
            """,school,year,cls,term).query((r,n)->new TimetablePeriod(r.getObject("id",UUID.class),
            r.getObject("subject_id",UUID.class),r.getString("code"),r.getString("label"),r.getInt("weekday"),
            clock(r.getInt("starts_minute")),clock(r.getInt("ends_minute")),r.getString("room"))).list();
    }

    @Transactional(readOnly=true)
    OwnRegularTimetable ownRegular(String actor,UUID school,UUID year,UUID cls,UUID term) {
        schools.scope(school);
        requireOwnClass(actor,school,year,cls);
        ClassStaffService.scopedLock(db,school,year,cls,actor,true);
        requireOwnClass(actor,school,year,cls);
        var window=validateScope(school,year,cls,term);
        var rows=scoped("""
            select p.id,s.code,s.label,p.weekday,p.starts_minute,p.ends_minute
            from class_timetable_period p
            join academic_subject s on s.school_id=p.school_id and s.year_id=p.year_id and s.id=p.subject_id
            where p.school_id=:school and p.year_id=:year and p.class_id=:class and p.term_id=:term
              and p.teacher_subject=:actor
            order by p.weekday,p.starts_minute,p.id limit 501
            """,school,year,cls,term).param("actor",actor).query((r,n)->new OwnRegularPeriod(
                r.getObject("id",UUID.class),r.getString("code"),r.getString("label"),r.getInt("weekday"),
                clock(r.getInt("starts_minute")),clock(r.getInt("ends_minute")))).list();
        // The class-staff key is still held; check active school and membership again before disclosing.
        requireOwnClass(actor,school,year,cls);
        if(rows.size()>500) throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE);
        return new OwnRegularTimetable(school,year,cls,term,window.startsOn(),window.endsOn(),List.copyOf(rows));
    }

    private void requireOwnClass(String actor,UUID school,UUID year,UUID cls) {
        if(!staff.assigned(actor,school,year,cls,false)) throw new ResponseStatusException(HttpStatus.FORBIDDEN);
    }

    @Transactional
    TimetablePeriod schedule(String actor,UUID school,UUID year,UUID cls,UUID term,SchedulePeriod input) {
        return scheduleWithId(actor,school,year,cls,term,input,UUID.randomUUID());
    }

    // Package-internal deterministic identity for a reviewed atomic term
    // copy only. The public create route never accepts a caller-supplied ID.
    @Transactional
    TimetablePeriod scheduleWithId(String actor,UUID school,UUID year,UUID cls,UUID term,SchedulePeriod input,UUID id) {
        return scheduleWithIds(actor,school,year,cls,term,input,id,null);
    }

    // Only the exact reviewed one-period operation supplies the deterministic
    // audit id. Existing ordinary create and term-copy callers still generate
    // the original random audit id at the same point in the native write.
    @Transactional
    TimetablePeriod scheduleWithIds(String actor,UUID school,UUID year,UUID cls,UUID term,SchedulePeriod input,UUID id,UUID auditId) {
        var basis=inspectPlacement(actor,school,year,cls,term,input);
        if(basis.clashes())throw new ResponseStatusException(HttpStatus.CONFLICT,"Timetable clash");
        var subject=basis.subject();
        int start=basis.start(),end=basis.end(),weekday=basis.weekday();
        String teacher=basis.teacher(),room=basis.room(),roomKey=basis.roomKey();
        scoped("""
            insert into class_timetable_period(school_id,year_id,class_id,term_id,id,subject_id,
                teacher_subject,room,room_key,weekday,starts_minute,ends_minute)
            values(:school,:year,:class,:term,:id,:subject,:teacher,:room,:room_key,:weekday,:starts,:ends)
            """,school,year,cls,term).param("id",id).param("subject",subject.id()).param("teacher",teacher)
            .param("room",room).param("room_key",roomKey).param("weekday",weekday).param("starts",start).param("ends",end).update();
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id)
            values(:audit,:school,:actor,'academic.timetable.period-created',:id,:class)
            """).param("audit",auditId==null?UUID.randomUUID():auditId).param("school",school).param("actor",actor)
            .param("id",id).param("class",cls).update();
        return new TimetablePeriod(id,subject.id(),subject.code(),subject.label(),weekday,input.startsAt(),input.endsAt(),room);
    }

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    TimetablePlacementPreview previewPlacement(String actor,UUID school,UUID year,UUID cls,UUID term,SchedulePeriod input) {
        final TimetablePlacementBasis basis;
        try {
            basis=inspectPlacement(actor,school,year,cls,term,input);
        } catch (ResponseStatusException denied) {
            // A failed scope or assignment lookup can itself have waited.
            // Do not expose its outcome after current scheduling authority is lost.
            schools.require(actor,school,"academics.manage");
            throw denied;
        }
        requirePreviewBasis(actor,school,year,cls,term,basis);
        return new TimetablePlacementPreview(school,year,cls,term,basis.clashes()?"CLASH":"NO_RECORDED_CLASH");
    }

    TimetablePlacementBasis inspectPlacement(String actor,UUID school,UUID year,UUID cls,UUID term,SchedulePeriod input) {
        schools.require(actor,school,"academics.manage");
        schools.scope(school);
        var window=validateScope(school,year,cls,term);
        int start=minutes(input.startsAt()), end=minutes(input.endsAt()), weekday=input.weekday();
        if (end<=start) throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        var subject=db.sql("""
            select id,code,label from academic_subject where school_id=:school and year_id=:year and id=:subject
            """).param("school",school).param("year",year).param("subject",input.subjectId())
            .query(AcademicSubject.class).optional().orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
        // A weekly period must occur at least once inside its inclusive term.
        int daysUntilWeekday=Math.floorMod(weekday-window.startsOn().getDayOfWeek().getValue(),7);
        if (daysUntilWeekday>ChronoUnit.DAYS.between(window.startsOn(),window.endsOn()))
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST,"Weekday does not occur in the term");
        String teacher=input.teacherSubject()==null || input.teacherSubject().isBlank()?null:input.teacherSubject();
        String room=input.room()==null || input.room().isBlank()?null:input.room().strip();
        String roomKey=room==null?null:room.toLowerCase(Locale.ROOT);
        if (roomKey!=null && roomKey.length()>100) throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        // Acquire the V73 module lock before either the class-staff lock or
        // the existing weekday teacher key. Default-off with no recorded
        // covers preserves V19; existing holds remain reserved during a pause.
        boolean checkCover=teacher!=null&&SchoolTimetableSubstitutionService.lockEnabled(db,school);
        if (teacher!=null) {
            ClassStaffService.scopedLock(db,school,year,cls,teacher,true);
            if (!staff.assigned(teacher,school,year,cls,false)) throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        }
        periodLock(db,school,weekday,"class:"+cls);
        if (teacher!=null) periodLock(db,school,weekday,"teacher:"+teacher);
        if (roomKey!=null) periodLock(db,school,weekday,"room:"+roomKey);
        // Overlapping terms only clash if the common interval contains an occurrence of this weekday.
        boolean conflict=db.sql("""
            select exists(select 1 from class_timetable_period p
                join academic_term t on t.school_id=p.school_id and t.year_id=p.year_id and t.id=p.term_id
                where p.school_id=:school and p.weekday=:weekday
                    and p.starts_minute<:ends and p.ends_minute>:starts
                    and t.starts_on<=:term_ends and t.ends_on>=:term_starts
                    and greatest(t.starts_on,cast(:term_starts as date)) +
                        ((p.weekday+7-extract(isodow from greatest(t.starts_on,cast(:term_starts as date)))::integer)%7)
                        <=least(t.ends_on,cast(:term_ends as date))
                    and (p.class_id=:class or p.teacher_subject=:teacher or p.room_key=:room))
            """).param("school",school).param("weekday",weekday).param("starts",start).param("ends",end)
            .param("term_starts",window.startsOn()).param("term_ends",window.endsOn()).param("class",cls)
            .param("teacher",teacher).param("room",roomKey).query(Boolean.class).single();
        if(checkCover) {
            schools.require(actor,school,"academics.manage");
            if(!staff.assigned(teacher,school,year,cls,false))throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        }
        boolean clashes=conflict||(teacher!=null&&SchoolTimetableSubstitutionService.clashesWithCover(
            db,school,teacher,weekday,start,end,window.startsOn(),window.endsOn()));
        return new TimetablePlacementBasis(window,subject,start,end,weekday,teacher,room,roomKey,clashes);
    }

    // Fresh joint observation after every possible relation/lock wait. No new
    // locks or teacher details are acquired after the native scheduling keys.
    void requirePreviewBasis(String actor,UUID school,UUID year,UUID cls,UUID term,TimetablePlacementBasis basis){
        var current=db.sql("""
            select exists(select 1 from school_membership m
                join school s on s.id=m.school_id and s.active
                join membership_role mr on mr.school_id=m.school_id and mr.subject=m.subject
                join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                where m.school_id=:school and m.subject=:actor and m.active and rp.permission='academics.manage'
                  and not exists(select 1 from school_module_catalog module
                    left join school_module_setting setting on setting.school_id=m.school_id and setting.module_key=module.module_key
                    where module.module_key='academics' and not coalesce(setting.enabled,module.default_enabled))) permitted,
                exists(select 1 from academic_term t
                    join academic_class c on c.school_id=t.school_id and c.year_id=t.year_id and c.id=:class
                    join academic_subject sub on sub.school_id=t.school_id and sub.year_id=t.year_id and sub.id=:subject
                    where t.school_id=:school and t.year_id=:year and t.id=:term
                      and t.starts_on=:from and t.ends_on=:to) exact_scope,
                (cast(:teacher as varchar) is null or exists(select 1 from class_staff a
                    join school_membership m on m.school_id=a.school_id and m.subject=a.subject and m.active
                    join school s on s.id=a.school_id and s.active
                    where a.school_id=:school and a.year_id=:year and a.class_id=:class and a.subject=:teacher)) target_allowed
            """).param("school",school).param("actor",actor).param("year",year).param("class",cls).param("term",term)
            .param("subject",basis.subject().id()).param("from",basis.window().startsOn()).param("to",basis.window().endsOn())
            .param("teacher",basis.teacher()).query(TimetablePreviewAuthority.class).single();
        if(!current.permitted())throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        if(!current.exactScope()||!current.targetAllowed())throw new ResponseStatusException(HttpStatus.NOT_FOUND);
    }

    private void allowRead(String actor,UUID school,UUID year,UUID cls) {
        schools.scope(school);
        if (!schools.hasPermission(actor,school,"academics.read")) {
            if (!staff.assigned(actor,school,year,cls,false)) throw new ResponseStatusException(HttpStatus.FORBIDDEN);
            ClassStaffService.scopedLock(db,school,year,cls,actor,true);
            if (!staff.assigned(actor,school,year,cls,false)) throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        }
    }

    private AcademicTerm validateScope(UUID school,UUID year,UUID cls,UUID term) {
        return scoped("""
            select t.id,t.label,t.starts_on,t.ends_on from academic_term t
            join academic_class c on c.school_id=t.school_id and c.year_id=t.year_id
            where t.school_id=:school and t.year_id=:year and t.id=:term and c.id=:class
            """,school,year,cls,term).query(AcademicTerm.class).optional()
            .orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
    }

    private JdbcClient.StatementSpec scoped(String sql,UUID school,UUID year,UUID cls,UUID term) {
        return db.sql(sql).param("school",school).param("year",year).param("class",cls).param("term",term);
    }

    static void periodLock(JdbcClient db,UUID school,int weekday,String resource) {
        db.sql("select 1 from (select pg_advisory_xact_lock(hashtextextended(:key,0))) as timetable_lock")
            .param("key","eduverse:timetable:"+school+":"+weekday+":"+resource).query(Integer.class).single();
    }

    private static int minutes(String value) { return LocalTime.parse(value).toSecondOfDay()/60; }
    private static String clock(int minute) { return String.format(Locale.ROOT,"%02d:%02d",minute/60,minute%60); }
}
