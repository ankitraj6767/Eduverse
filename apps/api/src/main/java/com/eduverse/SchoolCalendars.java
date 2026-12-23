package com.eduverse;

import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.util.ArrayList;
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
import org.springframework.transaction.annotation.Isolation;
import org.springframework.beans.factory.annotation.Value;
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
    @GetMapping("/calendar-events/{id}")
    ResponseEntity<CalendarEvent> exact(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID id,HttpServletRequest request) {
        if(request.getQueryString()!=null||!request.getParameterMap().isEmpty()||
            request.getContentLengthLong()>0||request.getHeader("Transfer-Encoding")!=null)
            return ResponseEntity.badRequest().cacheControl(CacheControl.noStore()).build();
        try{
            return calendar.exactStaff(SchoolDirectory.subject(jwt),school,id)
                .map(row->ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(row))
                .orElseGet(()->ResponseEntity.notFound().cacheControl(CacheControl.noStore()).build());
        }catch(ResponseStatusException denied){
            if(denied.getStatusCode().equals(HttpStatus.FORBIDDEN))
                return ResponseEntity.status(HttpStatus.FORBIDDEN).cacheControl(CacheControl.noStore()).build();
            throw denied;
        }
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
    @Value("${eduverse.withdrawal.class-event-calendar-guard-enabled:false}")
    private boolean withdrawalClassEventCalendarGuardEnabled;
    @Value("${eduverse.withdrawal.cross-domain-gates-approved:false}")
    private boolean withdrawalCrossDomainGatesApproved;
    private static final int MAX_CALENDAR_SCOPES=128;

    SchoolCalendarService(JdbcClient db,SchoolService schools) { this.db=db; this.schools=schools; }

    @Transactional
    List<CalendarEvent> staff(String actor,UUID school,LocalDate from,LocalDate to,int limit,UUID after) {
        authorize(actor,school,false);
        window(from,to);
        return range(STAFF_SELECT,school,from,to,limit,after)
            .query(CalendarEvent.class).list();
    }

    /** Same exact private staff scope as the calendar list; no date/page inference. */
    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    Optional<CalendarEvent> exactStaff(String actor,UUID school,UUID id){
        schools.scope(school);
        SchoolModuleService.lock(db,school,MODULE,true);
        requireExactStaffRead(actor,school);
        var row=db.sql(STAFF_SELECT+" and e.id=:id").param("school",school).param("id",id)
            .query(CalendarEvent.class).optional();
        // The event or its academic labels may wait. Observe current
        // membership, enabled module and either existing grant together again,
        // even if the exact row was absent. Never disclose a stale authority.
        requireExactStaffRead(actor,school);
        return row;
    }

    private void requireExactStaffRead(String actor,UUID school){
        boolean permitted=db.sql("""
            select exists(
                select 1 from school_membership m
                join school s on s.id=m.school_id and s.active
                join membership_role mr on mr.school_id=m.school_id and mr.subject=m.subject
                join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                where m.school_id=:school and m.subject=:actor and m.active and rp.permission in ('calendar.read','calendar.manage')
                  and not exists (
                    select 1 from school_module_catalog module
                    left join school_module_setting setting on setting.school_id=m.school_id and setting.module_key=module.module_key
                    where module.module_key=split_part(rp.permission,'.',1) and not coalesce(setting.enabled,module.default_enabled))
            )
            """).param("school",school).param("actor",actor).query(Boolean.class).single();
        if(!permitted)throw new ResponseStatusException(HttpStatus.FORBIDDEN);
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    CalendarEvent create(String actor,UUID school,NewCalendarEvent input) {
        authorize(actor,school,true);
        return createInternal(actor,school,input,UUID.randomUUID(),UUID.randomUUID(),input.kind().equals("EVENT"));
    }

    CalendarEvent createWithId(String actor,UUID school,NewCalendarEvent input,UUID id,UUID auditId) {
        // The separate reviewed replacement retains its original own authority,
        // operation locks, exact validation and historical readback.
        return createInternal(actor,school,input,id,auditId,false);
    }

    private CalendarEvent createInternal(String actor,UUID school,NewCalendarEvent input,UUID id,UUID auditId,boolean ordinary){
        final String label;
        try{label=validateDraft(school,input);}
        catch(ResponseStatusException invalid){
            if(ordinary)schools.require(actor,school,MANAGE);
            throw invalid;
        }
        if(ordinary)schools.require(actor,school,MANAGE);
        db.sql("""
            insert into school_calendar_event(school_id,id,year_id,class_id,title,event_kind,starts_on,ends_on)
            values(:school,:id,:year,:class,:title,:kind,:start,:end)
            """).param("school",school).param("id",id).param("year",input.yearId())
            .param("class",input.classId(),java.sql.Types.OTHER).param("title",label).param("kind",input.kind())
            .param("start",input.startsOn()).param("end",input.endsOn()).update();
        if(ordinary)schools.require(actor,school,MANAGE);
        auditWithId(actor,school,id,"calendar.event.created",auditId);
        if(ordinary)schools.require(actor,school,MANAGE);
        var saved=view(school,id);
        if(ordinary)schools.require(actor,school,MANAGE);
        return saved;
    }

    String validateDraft(UUID school,NewCalendarEvent input) {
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
        return label;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    CalendarEvent change(String actor,UUID school,UUID id,CalendarState input) {
        authorize(actor,school,true);
        final CalendarEvent row;
        try{row=view(school,id);}
        catch(ResponseStatusException absent){
            schools.require(actor,school,MANAGE);
            throw absent;
        }
        if(row.kind().equals("CLOSURE")) yearLock(db,school,row.yearId(),false);
        schools.require(actor,school,MANAGE);
        boolean ordinary=row.kind().equals("EVENT");
        int count=db.sql("""
            update school_calendar_event set state=:state,revision=revision+1
            where school_id=:school and id=:id and revision=:expected and state<>'CANCELLED' and state<>:state
            """).param("school",school).param("id",id).param("expected",input.expectedRevision()).param("state",input.state()).update();
        // Ordinary event state changes do not acquire any new lock after
        // the row UPDATE. The existing closure year-lock branch is unchanged.
        if(ordinary)schools.require(actor,school,MANAGE);
        if(count!=1) throw new ResponseStatusException(HttpStatus.CONFLICT);
        audit(actor,school,id,"calendar.event."+input.state().toLowerCase(Locale.ROOT));
        if(ordinary)schools.require(actor,school,MANAGE);
        var saved=view(school,id);
        if(ordinary)schools.require(actor,school,MANAGE);
        return saved;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    List<PublishedCalendarEvent> published(String actor,UUID school,LocalDate from,LocalDate to,int limit,UUID after) {
        schools.scope(school);
        if(withdrawalClassEventCalendarGuardEnabled){
            if(!activeCalendarMember(actor,school))throw new ResponseStatusException(HttpStatus.FORBIDDEN);
            EnrollmentCutoverLock.prospectiveWriter(db,school);
        }
        SchoolModuleService.lock(db,school,MODULE,true);
        boolean available=db.sql("""
            select exists(select 1 from school_membership m join school s on s.id=m.school_id and s.active
                where m.school_id=:school and m.subject=:actor and m.active)
            """).param("school",school).param("actor",actor).query(Boolean.class).single();
        if(!available||!calendarEnabled(db,school)) throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        window(from,to);
        if(withdrawalClassEventCalendarGuardEnabled){
            // Preserve the exact registration closeout branch while its
            // module is current, using the existing calendar→registration order.
            SchoolModuleService.lock(db,school,"event_registration",true);
            return guardedPublished(actor,school,from,to,limit,after);
        }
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

    // Scope is strictly prospective class-bound EVENT, not CLOSURE,
    // school-wide/transition content, assigned staff authority or past
    // events. A previously recorded exact own/linked seat remains an
    // independent closeout card; this never confers a new registration.
    private record CalendarFeedClock(LocalDate schoolDay,String timezone,OffsetDateTime observedAt){}
    private record CalendarFeedLink(UUID studentId,String linkKind,OffsetDateTime linkedAt){}
    private record CalendarFeedScope(UUID studentId,UUID yearId,UUID classId,String linkKind,OffsetDateTime linkedAt){}
    private record CalendarFeedEvidence(CalendarFeedScope scope,WithdrawalParticipationEvidence.ScheduleWindow window){}
    private record CalendarFeedProof(CalendarFeedClock clock,List<CalendarFeedLink> links,List<CalendarFeedEvidence> evidence){
        boolean sameBasis(CalendarFeedProof other){
            return clock.schoolDay().equals(other.clock.schoolDay())&&clock.timezone().equals(other.clock.timezone())&&
                links.equals(other.links)&&evidence.equals(other.evidence);
        }
    }

    private boolean activeCalendarMember(String actor,UUID school){
        return db.sql("""
            select exists(select 1 from school_membership m join school s on s.id=m.school_id and s.active
                where m.school_id=:school and m.subject=:actor and m.active)
            """).param("school",school).param("actor",actor).query(Boolean.class).single();
    }

    private List<PublishedCalendarEvent> guardedPublished(String actor,UUID school,LocalDate from,LocalDate to,int limit,UUID after){
        var proof=calendarFeedProof(actor,school,from,to);
        var result=guardedCalendarPage(actor,school,from,to,limit,after,proof);
        var fresh=calendarFeedProof(actor,school,from,to);
        if(!proof.sameBasis(fresh))throw calendarFeedUnavailable();
        // Independently assigned staff and exact original seat closeout
        // branches can change without a withdrawal lock. Recheck the exact
        // visible page in the current authority snapshot rather than
        // freezing a stale staff assignment or related receipt.
        var confirmed=guardedCalendarPage(actor,school,from,to,limit,after,fresh);
        if(!result.equals(confirmed)||!fresh.sameBasis(calendarFeedProof(actor,school,from,to)))
            throw calendarFeedUnavailable();
        return confirmed;
    }

    private List<PublishedCalendarEvent> guardedCalendarPage(String actor,UUID school,LocalDate from,LocalDate to,int limit,UUID after,
            CalendarFeedProof proof){
        var allowed=proof.evidence().stream().filter(v->v.window().observation()!=WithdrawalParticipationEvidence.Observation.EXCLUDED_BY_CUTOFF).toList();
        StringBuilder values=new StringBuilder("with allowed(student_id,year_id,class_id,link_kind,linked_at,cutoff) as (");
        if(allowed.isEmpty())values.append("select null::uuid,null::uuid,null::uuid,null::text,null::timestamptz,null::date where false");
        else{
            values.append("values ");
            for(int i=0;i<allowed.size();i++){
                if(i!=0)values.append(",");
                values.append("(cast(:s").append(i).append(" as uuid),cast(:y").append(i).append(" as uuid),cast(:c").append(i)
                    .append(" as uuid),cast(:k").append(i).append(" as text),cast(:l").append(i)
                    .append(" as timestamptz),cast(:d").append(i).append(" as date))");
            }
        }
        values.append(") ");
        var query=range(values+"""
            select e.id,e.title,e.event_kind as kind,e.starts_on,e.ends_on,c.label as class_label,c.section
            from school_calendar_event e left join academic_class c on c.school_id=e.school_id and c.year_id=e.year_id and c.id=e.class_id
            where e.school_id=:school and e.state='PUBLISHED'
              and exists(select 1 from school_membership m join school sc on sc.id=m.school_id and sc.active
                  where m.school_id=:school and m.subject=:actor and m.active and sc.timezone=:zone
                    and (statement_timestamp() at time zone sc.timezone)::date=:day)
              and exists(select 1 from school_module_catalog cat
                  left join school_module_setting pref on pref.school_id=:school and pref.module_key=cat.module_key
                  where cat.module_key='calendar' and coalesce(pref.enabled,cat.default_enabled))
              and (
                e.class_id is null or exists (
                    select 1 from class_staff staff where staff.school_id=e.school_id and staff.year_id=e.year_id
                    and staff.class_id=e.class_id and staff.subject=:actor)
                or exists (
                    select 1 from student_placement p where p.school_id=e.school_id and p.year_id=e.year_id and p.class_id=e.class_id
                    and (
                        ((e.event_kind<>'EVENT' or e.ends_on<:day) and (
                            exists(select 1 from student_account a where a.school_id=p.school_id and a.student_id=p.student_id
                                and a.subject=:actor and a.revoked_at is null)
                            or exists(select 1 from guardian_relationship g where g.school_id=p.school_id and g.student_id=p.student_id
                                and g.subject=:actor and g.revoked_at is null)))
                        or (e.event_kind='EVENT' and e.ends_on>=:day and (
                            exists(select 1 from allowed f where f.student_id=p.student_id and f.year_id=p.year_id and f.class_id=p.class_id
                                and (f.cutoff is null or e.ends_on<f.cutoff)
                                and ((f.link_kind='OWN' and exists(select 1 from student_account a
                                    where a.school_id=p.school_id and a.student_id=p.student_id and a.subject=:actor
                                        and a.revoked_at is null and a.linked_at=f.linked_at))
                                  or (f.link_kind='GUARDIAN' and exists(select 1 from guardian_relationship g
                                    where g.school_id=p.school_id and g.student_id=p.student_id and g.subject=:actor
                                        and g.revoked_at is null and g.verified_at=f.linked_at))))
                            or (exists(select 1 from school_module_catalog cat
                                    left join school_module_setting pref on pref.school_id=:school and pref.module_key=cat.module_key
                                    where cat.module_key='event_registration' and coalesce(pref.enabled,cat.default_enabled))
                                and exists(select 1 from school_event_registration_seat seat
                                    where seat.school_id=e.school_id and seat.event_id=e.id and seat.student_id=p.student_id
                                    and (
                                        exists(select 1 from student_account a
                                            where a.school_id=p.school_id and a.student_id=p.student_id and a.subject=:actor
                                                and a.revoked_at is null and seat.actor_subject=:actor and seat.linked_at=a.linked_at
                                                and seat.registered_at>=a.linked_at)
                                        or exists(select 1 from guardian_relationship g
                                            where g.school_id=p.school_id and g.student_id=p.student_id and g.subject=:actor
                                                and g.revoked_at is null and seat.registered_at>=g.verified_at)
                                    )
                                ))
                        ))
                    )
                )
              )
            """,school,from,to,limit,after).param("actor",actor).param("zone",proof.clock().timezone()).param("day",proof.clock().schoolDay());
        for(int i=0;i<allowed.size();i++){
            var row=allowed.get(i);var scope=row.scope();
            query.param("s"+i,scope.studentId()).param("y"+i,scope.yearId()).param("c"+i,scope.classId())
                .param("k"+i,scope.linkKind()).param("l"+i,scope.linkedAt())
                .param("d"+i,row.window().firstExcludedDay(),java.sql.Types.DATE);
        }
        return query.query(PublishedCalendarEvent.class).list();
    }

    private CalendarFeedProof calendarFeedProof(String actor,UUID school,LocalDate from,LocalDate to){
        if(!withdrawalCrossDomainGatesApproved||!db.sql("""
            select has_table_privilege(current_user,'school_withdrawal_intent','SELECT')
               and has_table_privilege(current_user,'school_withdrawal_intent_revision','SELECT')
               and has_table_privilege(current_user,'school_withdrawal_approval_evidence','SELECT')
            """).query(Boolean.class).single())throw calendarFeedUnavailable();
        var observed=db.sql("""
            with wall as materialized(select clock_timestamp() observed_at)
            select (wall.observed_at at time zone s.timezone)::date school_day,s.timezone,wall.observed_at
            from school s join school_membership m on m.school_id=s.id and m.subject=:actor and m.active
            cross join wall where s.id=:school and s.active and exists(
                select 1 from school_module_catalog cat
                left join school_module_setting pref on pref.school_id=s.id and pref.module_key=cat.module_key
                where cat.module_key='calendar' and coalesce(pref.enabled,cat.default_enabled))
            """).param("actor",actor).param("school",school).query(CalendarFeedClock.class).optional()
            .orElseThrow(()->new ResponseStatusException(HttpStatus.FORBIDDEN));
        var links=db.sql("""
            select * from (
                select a.student_id,'OWN'::text link_kind,a.linked_at from student_account a
                where a.school_id=:school and a.subject=:actor and a.revoked_at is null
                union all
                select g.student_id,'GUARDIAN'::text,g.verified_at from guardian_relationship g
                where g.school_id=:school and g.subject=:actor and g.revoked_at is null
            ) linked order by student_id,link_kind,linked_at limit :bound
            """).param("school",school).param("actor",actor).param("bound",MAX_CALENDAR_SCOPES+1)
            .query(CalendarFeedLink.class).list();
        if(links.size()>MAX_CALENDAR_SCOPES)throw calendarFeedUnavailable();
        var scopes=db.sql("""
            with linked as materialized (
                select a.school_id,a.student_id,'OWN'::text link_kind,a.linked_at
                from student_account a where a.school_id=:school and a.subject=:actor and a.revoked_at is null
                union all
                select g.school_id,g.student_id,'GUARDIAN'::text,g.verified_at
                from guardian_relationship g where g.school_id=:school and g.subject=:actor and g.revoked_at is null
            )
            select distinct p.student_id,p.year_id,p.class_id,l.link_kind,l.linked_at
            from linked l join student_placement p on p.school_id=l.school_id and p.student_id=l.student_id
            where exists(select 1 from school_calendar_event e where e.school_id=p.school_id and e.year_id=p.year_id
                and e.class_id=p.class_id and e.state='PUBLISHED' and e.event_kind='EVENT'
                and e.ends_on>=:day and e.starts_on<=:to and e.ends_on>=:from)
            order by p.student_id,p.year_id,p.class_id,l.link_kind,l.linked_at limit :bound
            """).param("school",school).param("actor",actor).param("day",observed.schoolDay()).param("from",from).param("to",to)
            .param("bound",MAX_CALENDAR_SCOPES+1).query(CalendarFeedScope.class).list();
        if(scopes.size()>MAX_CALENDAR_SCOPES)throw calendarFeedUnavailable();
        var proof=new ArrayList<CalendarFeedEvidence>();
        for(var scope:scopes){
            var exact=new WithdrawalParticipationEvidence.Scope(school,scope.studentId(),scope.yearId(),scope.classId());
            var window=WithdrawalParticipationEvidence.scheduleWindow(db,exact,observed.observedAt().toInstant());
            if(window.observation()==WithdrawalParticipationEvidence.Observation.SCOPE_ABSENT||
                window.observation()==WithdrawalParticipationEvidence.Observation.UNVERIFIED_RECORDED_EVIDENCE)
                throw calendarFeedUnavailable();
            proof.add(new CalendarFeedEvidence(scope,window));
        }
        return new CalendarFeedProof(observed,links,List.copyOf(proof));
    }
    private static ResponseStatusException calendarFeedUnavailable(){return new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE);}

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

    void authorize(String actor,UUID school,boolean write) {
        schools.scope(school);
        SchoolModuleService.lock(db,school,MODULE,true);
        if(write) schools.require(actor,school,MANAGE);
        else if(!canReadStaff(actor,school))
            throw new ResponseStatusException(HttpStatus.FORBIDDEN);
    }

    CalendarEvent view(UUID school,UUID id) {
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
        auditWithId(actor,school,id,action,UUID.randomUUID());
    }
    void auditWithId(String actor,UUID school,UUID id,String action,UUID auditId) {
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id)
            values(:audit,:school,:actor,:action,:event)
            """).param("audit",auditId).param("school",school).param("actor",actor).param("action",action).param("event",id).update();
    }
    private static ResponseStatusException notFound() { return new ResponseStatusException(HttpStatus.NOT_FOUND); }
}
