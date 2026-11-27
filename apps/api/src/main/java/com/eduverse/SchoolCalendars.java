package com.eduverse;

import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import java.time.LocalDate;
import java.time.temporal.ChronoUnit;
import java.util.List;
import java.util.Optional;
import java.util.Locale;
import java.util.UUID;
import org.springframework.format.annotation.DateTimeFormat;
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
class SchoolCalendars {
    private final SchoolCalendarService calendar;
    SchoolCalendars(SchoolCalendarService calendar) { this.calendar=calendar; }
    @GetMapping("/calendar-events")
    ResponseEntity<List<CalendarEvent>> staff(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @RequestParam @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate from,
        @RequestParam @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate to,
        @RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(calendar.staff(SchoolDirectory.subject(jwt),school,from,to,limit,after));
    }
    @PostMapping("/calendar-events")
    ResponseEntity<CalendarEvent> create(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@Valid @RequestBody NewCalendarEvent input) {
        return ResponseEntity.status(HttpStatus.CREATED).cacheControl(CacheControl.noStore())
            .body(calendar.create(SchoolDirectory.subject(jwt),school,input));
    }
    @PutMapping("/calendar-events/{id}/state")
    ResponseEntity<CalendarEvent> state(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID id,
        @Valid @RequestBody CalendarState input) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(calendar.change(SchoolDirectory.subject(jwt),school,id,input));
    }
    @GetMapping("/my-calendar")
    ResponseEntity<List<PublishedCalendarEvent>> published(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @RequestParam @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate from,
        @RequestParam @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate to,
        @RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(calendar.published(SchoolDirectory.subject(jwt),school,from,to,limit,after));
    }
}

record NewCalendarEvent(@NotNull UUID yearId,UUID classId,@NotBlank @Size(max=120) String title,
                        @NotBlank @Pattern(regexp="EVENT|CLOSURE") String kind,
                        @NotNull LocalDate startsOn,@NotNull LocalDate endsOn) {}
record CalendarState(@NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision,
                     @NotBlank @Pattern(regexp="DRAFT|PUBLISHED|CANCELLED") String state) {}
record CalendarEvent(UUID id,UUID yearId,UUID classId,String title,String kind,LocalDate startsOn,LocalDate endsOn,
                     String state,long revision,String yearLabel,String classLabel,String section) {}
record PublishedCalendarEvent(UUID id,String title,String kind,LocalDate startsOn,LocalDate endsOn,String classLabel,String section) {}
record CalendarWindow(LocalDate startsOn,LocalDate endsOn) {}

@Service
class SchoolCalendarService {
    private static final String MODULE="calendar";
    private static final String MANAGE="calendar.manage";
    private static final String READ="calendar.read";
    private static final String STAFF_SELECT="""
        select e.id,e.year_id,e.class_id,e.title,e.event_kind as kind,e.starts_on,e.ends_on,e.state,e.revision,
            y.label as year_label,c.label as class_label,c.section
        from school_calendar_event e join academic_year y on y.school_id=e.school_id and y.id=e.year_id
        left join academic_class c on c.school_id=e.school_id and c.year_id=e.year_id and c.id=e.class_id
        where e.school_id=:school
        """;
    private final JdbcClient db;
    private final SchoolService schools;

    SchoolCalendarService(JdbcClient db,SchoolService schools) { this.db=db; this.schools=schools; }

    @Transactional
    List<CalendarEvent> staff(String actor,UUID school,LocalDate from,LocalDate to,int limit,UUID after) {
        authorize(actor,school,false);
        window(from,to);
        return range(STAFF_SELECT,school,from,to,limit,after)
            .query(CalendarEvent.class).list();
    }

    @Transactional
    CalendarEvent create(String actor,UUID school,NewCalendarEvent input) {
        authorize(actor,school,true);
        window(input.startsOn(),input.endsOn());
        String label=input.title().strip();
        if(label.isBlank()||label.codePoints().anyMatch(ch->Character.isISOControl(ch)||Character.getType(ch)==Character.FORMAT))
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        var year=db.sql("select starts_on,ends_on from academic_year where school_id=:school and id=:year")
            .param("school",school).param("year",input.yearId()).query(CalendarWindow.class).optional().orElseThrow(SchoolCalendarService::notFound);
        if(input.startsOn().isBefore(year.startsOn())||input.endsOn().isAfter(year.endsOn()))
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        if(input.classId()!=null && !db.sql("""
            select exists(select 1 from academic_class where school_id=:school and year_id=:year and id=:class)
            """).param("school",school).param("year",input.yearId()).param("class",input.classId()).query(Boolean.class).single()) throw notFound();
        UUID id=UUID.randomUUID();
        db.sql("""
            insert into school_calendar_event(school_id,id,year_id,class_id,title,event_kind,starts_on,ends_on)
            values(:school,:id,:year,:class,:title,:kind,:start,:end)
            """).param("school",school).param("id",id).param("year",input.yearId())
            .param("class",input.classId(),java.sql.Types.OTHER).param("title",label).param("kind",input.kind())
            .param("start",input.startsOn()).param("end",input.endsOn()).update();
        audit(actor,school,id,"calendar.event.created");
        return view(school,id);
    }

    @Transactional
    CalendarEvent change(String actor,UUID school,UUID id,CalendarState input) {
        authorize(actor,school,true);
        var row=view(school,id);
        if(row.kind().equals("CLOSURE")) yearLock(db,school,row.yearId(),false);
        schools.require(actor,school,MANAGE);
        int count=db.sql("""
            update school_calendar_event set state=:state,revision=revision+1
            where school_id=:school and id=:id and revision=:expected and state<>'CANCELLED' and state<>:state
            """).param("school",school).param("id",id).param("expected",input.expectedRevision()).param("state",input.state()).update();
        if(count!=1) throw new ResponseStatusException(HttpStatus.CONFLICT);
        audit(actor,school,id,"calendar.event."+input.state().toLowerCase(Locale.ROOT));
        return view(school,id);
    }

    @Transactional
    List<PublishedCalendarEvent> published(String actor,UUID school,LocalDate from,LocalDate to,int limit,UUID after) {
        schools.scope(school);
        SchoolModuleService.lock(db,school,MODULE,true);
        boolean available=db.sql("""
            select exists(select 1 from school_membership m join school s on s.id=m.school_id and s.active
                where m.school_id=:school and m.subject=:actor and m.active)
            """).param("school",school).param("actor",actor).query(Boolean.class).single();
        if(!available||!calendarEnabled(db,school)) throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        window(from,to);
        return range("""
            select e.id,e.title,e.event_kind as kind,e.starts_on,e.ends_on,c.label as class_label,c.section
            from school_calendar_event e left join academic_class c on c.school_id=e.school_id and c.year_id=e.year_id and c.id=e.class_id
            where e.school_id=:school and e.state='PUBLISHED' and (
                e.class_id is null or exists (
                    select 1 from class_staff staff where staff.school_id=e.school_id and staff.year_id=e.year_id
                    and staff.class_id=e.class_id and staff.subject=:actor)
                or exists (select 1 from student_placement p where p.school_id=e.school_id and p.year_id=e.year_id and p.class_id=e.class_id
                    and (exists(select 1 from student_account a where a.school_id=p.school_id and a.student_id=p.student_id
                        and a.subject=:actor and a.revoked_at is null)
                    or exists(select 1 from guardian_relationship g where g.school_id=p.school_id and g.student_id=p.student_id
                        and g.subject=:actor and g.revoked_at is null))))
            """,school,from,to,limit,after).param("actor",actor).query(PublishedCalendarEvent.class).list();
    }

    Optional<List<AgendaCalendarItem>> classAgenda(String actor,ClassAgendaScope key,int lookahead) {
        schools.scope(key.school());
        if(!canReadStaff(actor,key.school()))return Optional.empty();
        SchoolModuleService.lock(db,key.school(),MODULE,true);
        if(!canReadStaff(actor,key.school()))return Optional.empty();
        var rows=db.sql("""
            select id,title,event_kind as kind,starts_on,ends_on from school_calendar_event
            where school_id=:school and year_id=:year and state='PUBLISHED'
              and (class_id is null or class_id=:class) and starts_on<=:to and ends_on>=:from
            order by greatest(starts_on,:from),starts_on,ends_on,id limit :limit
            """).param("school",key.school()).param("year",key.year()).param("class",key.classId())
            .param("from",key.from()).param("to",key.to()).param("limit",lookahead).query(AgendaCalendarItem.class).list();
        return canReadStaff(actor,key.school())?Optional.of(rows):Optional.empty();
    }

    boolean canReadStaff(String actor,UUID school) {
        return schools.hasPermission(actor,school,MANAGE)||schools.hasPermission(actor,school,READ);
    }

    static boolean closed(JdbcClient db,UUID school,UUID year,UUID cls,LocalDate day) {
        SchoolModuleService.lock(db,school,MODULE,true);
        if(!calendarEnabled(db,school)) return false;
        yearLock(db,school,year,true);
        return db.sql("""
            select exists(select 1 from school_calendar_event
                where school_id=:school and year_id=:year and state='PUBLISHED' and event_kind='CLOSURE'
                    and starts_on<=:day and ends_on>=:day and (class_id is null or class_id=:class))
            """).param("school",school).param("year",year).param("class",cls).param("day",day).query(Boolean.class).single();
    }

    private static boolean calendarEnabled(JdbcClient db,UUID school) {
        return db.sql("""
            select coalesce(setting.enabled,catalog.default_enabled) from school_module_catalog catalog
            left join school_module_setting setting on setting.school_id=:school and setting.module_key=catalog.module_key
            where catalog.module_key='calendar'
            """).param("school",school).query(Boolean.class).single();
    }

    private void authorize(String actor,UUID school,boolean write) {
        schools.scope(school);
        SchoolModuleService.lock(db,school,MODULE,true);
        if(write) schools.require(actor,school,MANAGE);
        else if(!canReadStaff(actor,school))
            throw new ResponseStatusException(HttpStatus.FORBIDDEN);
    }

    private CalendarEvent view(UUID school,UUID id) {
        return db.sql(STAFF_SELECT+" and e.id=:id")
            .param("school",school).param("id",id).query(CalendarEvent.class).optional().orElseThrow(SchoolCalendarService::notFound);
    }

    private JdbcClient.StatementSpec range(String sql,UUID school,LocalDate from,LocalDate to,int count,UUID after) {
        var query=db.sql(sql+" and e.starts_on<=:to and e.ends_on>=:from"+(after==null?"":" and e.id>:after")
            +" order by e.id limit :limit").param("school",school).param("from",from).param("to",to).param("limit",count);
        if(after!=null) query.param("after",after);
        return query;
    }

    private static void yearLock(JdbcClient db,UUID school,UUID year,boolean shared) {
        String mode=shared?"pg_advisory_xact_lock_shared":"pg_advisory_xact_lock";
        db.sql("select 1 from (select "+mode+"(hashtextextended(:key,0))) as calendar_lock")
            .param("key","eduverse:calendar-policy:"+school+":"+year).query(Integer.class).single();
    }

    private static void window(LocalDate from,LocalDate to) {
        if(from.getYear()<1900||to.getYear()>9999||from.isAfter(to)||ChronoUnit.DAYS.between(from,to)>366)
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
    }

    private void audit(String actor,UUID school,UUID id,String action) {
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id)
            values(:audit,:school,:actor,:action,:event)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor).param("action",action).param("event",id).update();
    }
    private static ResponseStatusException notFound() { return new ResponseStatusException(HttpStatus.NOT_FOUND); }
}
