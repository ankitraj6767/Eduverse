package com.eduverse;

import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import java.time.Duration;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.time.ZoneId;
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
class SchoolConferences {
    private static final String STAFF="/academic-years/{year}/classes/{cls}/conference-slots";
    private static final String MINE="/my-conferences/children/{child}";
    private final SchoolConferenceService meetings;
    SchoolConferences(SchoolConferenceService meetings) { this.meetings=meetings; }
    @GetMapping("/conference-capabilities")
    ResponseEntity<ConferenceCapabilities> capabilities(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school) {
        return result(HttpStatus.OK,meetings.capabilities(SchoolDirectory.subject(jwt),school));
    }
    @GetMapping(STAFF)
    ResponseEntity<List<StaffConferenceSlot>> slots(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID year,@PathVariable UUID cls,@RequestParam(defaultValue="40") @Min(1) @Max(100) int limit,
        @RequestParam(required=false) UUID after) {
        return result(HttpStatus.OK,meetings.staff(SchoolDirectory.subject(jwt),school,year,cls,limit,after));
    }
    @PostMapping(STAFF)
    ResponseEntity<StaffConferenceSlot> plan(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,
        @PathVariable UUID cls,@Valid @RequestBody NewConferenceSlot input) {
        return result(HttpStatus.CREATED,meetings.plan(SchoolDirectory.subject(jwt),school,year,cls,input));
    }
    @PutMapping(STAFF+"/{slot}/cancel")
    ResponseEntity<StaffConferenceSlot> cancel(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,
        @PathVariable UUID cls,@PathVariable UUID slot,@Valid @RequestBody CancelConferenceSlot input) {
        return result(HttpStatus.OK,meetings.cancelSlot(SchoolDirectory.subject(jwt),school,year,cls,slot,input.expectedRevision()));
    }
    @PutMapping(STAFF+"/{slot}/release-reservation")
    ResponseEntity<StaffConferenceSlot> releaseReservation(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID year,@PathVariable UUID cls,@PathVariable UUID slot,@Valid @RequestBody CancelConferenceSlot input) {
        return result(HttpStatus.OK,meetings.releaseReservation(SchoolDirectory.subject(jwt),school,year,cls,slot,input.expectedRevision()));
    }
    @GetMapping("/my-conferences/capabilities")
    ResponseEntity<MemberConferenceCapability> memberCapability(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school) {
        return result(HttpStatus.OK,meetings.memberCapability(SchoolDirectory.subject(jwt),school));
    }
    @GetMapping(MINE+"/slots")
    ResponseEntity<List<MemberConferenceSlot>> available(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID child,@RequestParam(defaultValue="40") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return result(HttpStatus.OK,meetings.available(SchoolDirectory.subject(jwt),school,child,limit,after));
    }
    @GetMapping(MINE+"/reservations")
    ResponseEntity<List<MemberConferenceBooking>> mine(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID child,@RequestParam(defaultValue="40") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return result(HttpStatus.OK,meetings.mine(SchoolDirectory.subject(jwt),school,child,limit,after));
    }
    @PostMapping(MINE+"/slots/{slot}/reservation")
    ResponseEntity<MemberConferenceBooking> book(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID child,@PathVariable UUID slot) {
        var booked=meetings.book(SchoolDirectory.subject(jwt),school,child,slot);
        return result(booked.created()?HttpStatus.CREATED:HttpStatus.OK,booked.booking());
    }
    @PutMapping(MINE+"/reservations/{booking}/cancel")
    ResponseEntity<MemberConferenceBooking> cancel(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID child,@PathVariable UUID booking) {
        return result(HttpStatus.OK,meetings.cancelBooking(SchoolDirectory.subject(jwt),school,child,booking));
    }
    private static <T> ResponseEntity<T> result(HttpStatus status,T body) {
        return ResponseEntity.status(status).cacheControl(CacheControl.noStore()).body(body);
    }
}
record ConferenceCapabilities(boolean canPlanForOthers,String timezone) {}
record MemberConferenceCapability(boolean enabled) {}
record StaffConferenceSlot(UUID id,String label,String facilitatorLabel,OffsetDateTime startsAt,OffsetDateTime endsAt,
                           String timezone,String state,long revision,boolean reserved) {}
record MemberConferenceSlot(UUID id,String label,String facilitatorLabel,OffsetDateTime startsAt,OffsetDateTime endsAt,String timezone,LocalDate serviceOn,String localStart,String localEnd) {}
record MemberConferenceBooking(UUID id,String label,String facilitatorLabel,OffsetDateTime startsAt,OffsetDateTime endsAt,
                               String timezone,LocalDate serviceOn,String localStart,String localEnd,boolean active,boolean canCancel) {}
record ConferenceBookResult(MemberConferenceBooking booking,boolean created) {}
record NewConferenceSlot(@Size(max=255) String facilitatorSubject,@NotBlank @Size(max=120) String facilitatorLabel,
                        @NotBlank @Size(max=120) String label,@NotBlank @Size(max=45) String startsAt,@NotBlank @Size(max=45) String endsAt) {}
record CancelConferenceSlot(@NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision) {}
record ConferenceFacilitator(UUID yearId,UUID classId,String facilitatorSubject) {}
record OccupiedConferenceSlot(UUID id,UUID yearId,UUID classId,String state,OffsetDateTime startsAt,OffsetDateTime endsAt) {}

@Service
class SchoolConferenceService {
    private static final String MANAGE="conferences.slots.manage", ASSIGNED="conferences.slots.assigned";
    private static final String STAFF="""
        select c.id,c.label,c.facilitator_label,c.starts_at,c.ends_at,c.timezone,c.state,c.revision,
            exists(select 1 from school_conference_booking b where b.school_id=c.school_id and b.slot_id=c.id and b.cancelled_at is null) reserved
        from school_conference_slot c where c.school_id=:school and c.year_id=:year and c.class_id=:class
        """;
    private static final String SLOT_VIEW="""
        select c.id,c.label,c.facilitator_label,c.starts_at,c.ends_at,c.timezone,c.service_on,
            to_char(c.starts_at at time zone c.timezone,'HH24:MI') local_start,to_char(c.ends_at at time zone c.timezone,'HH24:MI') local_end
        from school_conference_slot c
        join school sc on sc.id=c.school_id and sc.active where c.school_id=:school and c.state='OPEN'
        """;
    private static final String CHILD_PLACEMENT="""
        exists(select 1 from student_placement p join academic_year y on y.school_id=p.school_id and y.id=p.year_id
           where p.school_id=c.school_id and p.student_id=:child and p.year_id=c.year_id and p.class_id=c.class_id
             and c.service_on between y.starts_on and y.ends_on)
        """;
    private static final String BOOKING="""
        select b.id,c.label,c.facilitator_label,c.starts_at,c.ends_at,c.timezone,c.service_on,
            to_char(c.starts_at at time zone c.timezone,'HH24:MI') local_start,to_char(c.ends_at at time zone c.timezone,'HH24:MI') local_end,
            b.cancelled_at is null as active,(b.cancelled_at is null and c.starts_at>clock_timestamp()) as can_cancel
        from school_conference_booking b join school_conference_slot c on c.school_id=b.school_id and c.id=b.slot_id
        join school sc on sc.id=b.school_id and sc.active
        where b.school_id=:school and b.guardian_subject=:actor and b.student_id=:child
        """;
    private final JdbcClient db;
    private final SchoolService schools;
    private final ClassStaffService staff;
    SchoolConferenceService(JdbcClient db,SchoolService schools,ClassStaffService staff) { this.db=db; this.schools=schools; this.staff=staff; }

    @Transactional
    ConferenceCapabilities capabilities(String actor,UUID school) {
        on(school);
        boolean plan=schools.hasPermission(actor,school,MANAGE);
        if(!plan&&!schools.hasPermission(actor,school,ASSIGNED)) throw forbidden();
        return new ConferenceCapabilities(plan,timezone(school).getId());
    }
    @Transactional
    List<StaffConferenceSlot> staff(String actor,UUID school,UUID year,UUID cls,int limit,UUID after) {
        boolean broad=staffAccess(actor,school,year,cls);
        var q=classQuery(STAFF+(broad?"":" and c.facilitator_subject=:actor")+page("c.id",after),school,year,cls).param("limit",limit);
        if(!broad) q.param("actor",actor);
        if(after!=null) q.param("after",after);
        return q.query(StaffConferenceSlot.class).list();
    }
    @Transactional
    StaffConferenceSlot plan(String actor,UUID school,UUID year,UUID cls,NewConferenceSlot input) {
        boolean broad=staffAccess(actor,school,year,cls);
        String facilitator=input.facilitatorSubject()==null?actor:input.facilitatorSubject();
        if(!broad&&!facilitator.equals(actor)) throw forbidden();
        if(!facilitator.equals(facilitator.strip())||facilitator.codePoints().anyMatch(Character::isISOControl)) throw invalid();
        ClassStaffService.scopedLock(db,school,year,cls,facilitator,true);
        if(!staff.assigned(facilitator,school,year,cls,false)) throw notFound();
        advisory("educator",school,facilitator);
        if(!staffAccess(actor,school,year,cls)&&!facilitator.equals(actor)) throw forbidden();
        ZoneId zone=timezone(school);
        var start=parse(input.startsAt());var end=parse(input.endsAt());
        var moment=db.sql("select clock_timestamp()").query(OffsetDateTime.class).single();
        var duration=Duration.between(start,end);
        if(!zone.getRules().isValidOffset(start.toLocalDateTime(),start.getOffset())||
           !zone.getRules().isValidOffset(end.toLocalDateTime(),end.getOffset())||
           !start.isAfter(moment)||start.isAfter(moment.plusDays(90))||
           duration.compareTo(Duration.ofMinutes(10))<0||duration.compareTo(Duration.ofMinutes(60))>0||
           start.getSecond()!=0||start.getNano()!=0||end.getSecond()!=0||end.getNano()!=0||
           !start.toLocalDate().equals(end.toLocalDate())) throw invalid();
        boolean yearValid=db.sql("""
            select exists(select 1 from academic_year where school_id=:school and id=:year and :day between starts_on and ends_on)
            """).param("school",school).param("year",year).param("day",start.toLocalDate()).query(Boolean.class).single();
        if(!yearValid) throw invalid();
        if(db.sql("""
            select exists(select 1 from school_conference_slot where school_id=:school and facilitator_subject=:facilitator and state='OPEN'
            and starts_at<:end and ends_at>:start)
            """).param("school",school).param("facilitator",facilitator).param("start",start).param("end",end).query(Boolean.class).single())
            throw conflict();
        UUID id=UUID.randomUUID();
        classQuery("""
            insert into school_conference_slot(school_id,year_id,class_id,id,facilitator_subject,facilitator_label,label,timezone,service_on,starts_at,ends_at)
            values(:school,:year,:class,:id,:facilitator,:display,:label,:zone,:day,:start,:end)
            """,school,year,cls).param("id",id).param("facilitator",facilitator).param("display",label(input.facilitatorLabel()))
            .param("label",label(input.label())).param("zone",zone.getId()).param("day",start.toLocalDate()).param("start",start).param("end",end).update();
        audit(actor,school,cls,id,"conferences.slot.created");
        return staffSlot(school,year,cls,id);
    }
    @Transactional
    StaffConferenceSlot cancelSlot(String actor,UUID school,UUID year,UUID cls,UUID id,long revision) {
        boolean broad=staffAccess(actor,school,year,cls);
        var q=classQuery("""
            select facilitator_subject from school_conference_slot where school_id=:school and year_id=:year and class_id=:class and id=:id
            """+(broad?"":" and facilitator_subject=:actor")+" for update",school,year,cls).param("id",id);
        if(!broad) q.param("actor",actor);
        String facilitator=q.query(String.class).optional().orElseThrow(SchoolConferenceService::notFound);
        if(!staffAccess(actor,school,year,cls)&&!facilitator.equals(actor)) throw forbidden();
        var current=staffSlot(school,year,cls,id);
        if(current.revision()!=revision||current.reserved()||!current.state().equals("OPEN")||
            !db.sql("select clock_timestamp()<:start").param("start",current.startsAt()).query(Boolean.class).single()) throw conflict();
        db.sql("update school_conference_slot set state='CANCELLED',revision=revision+1 where school_id=:school and id=:id")
            .param("school",school).param("id",id).update();
        audit(actor,school,cls,id,"conferences.slot.cancelled");
        return staffSlot(school,year,cls,id);
    }
    @Transactional
    StaffConferenceSlot releaseReservation(String actor,UUID school,UUID year,UUID cls,UUID id,long revision) {
        if(!staffAccess(actor,school,year,cls)) throw forbidden();
        lockSlot(school,year,cls,id);
        if(!staffAccess(actor,school,year,cls)) throw forbidden();
        var current=staffSlot(school,year,cls,id);
        if(current.revision()!=revision||!current.reserved()||!current.state().equals("OPEN")||
            !db.sql("select clock_timestamp()<:start").param("start",current.startsAt()).query(Boolean.class).single()) throw conflict();
        var released=db.sql("""
            update school_conference_booking set cancelled_at=greatest(clock_timestamp(),booked_at),cancelled_by=:actor
            where school_id=:school and slot_id=:slot and cancelled_at is null returning id
            """).param("school",school).param("slot",id).param("actor",actor).query(UUID.class).optional()
            .orElseThrow(SchoolConferenceService::conflict);
        bumpSlot(school,id);
        audit(actor,school,id,released,"conferences.reservation.staff_released");
        return staffSlot(school,year,cls,id);
    }
    @Transactional
    MemberConferenceCapability memberCapability(String actor,UUID school) {
        schools.scope(school);
        SchoolModuleService.lock(db,school,"conferences",true);
        if(!db.sql("""
            select exists(select 1 from school_membership m join school s on s.id=m.school_id and s.active
                where m.school_id=:school and m.subject=:actor and m.active)
            """).param("school",school).param("actor",actor).query(Boolean.class).single()) throw forbidden();
        return new MemberConferenceCapability(enabled(school));
    }
    @Transactional
    List<MemberConferenceSlot> available(String actor,UUID school,UUID child,int limit,UUID after) {
        guardian(actor,school,child);
        var q=db.sql(SLOT_VIEW+" and c.starts_at>clock_timestamp() and "+CHILD_PLACEMENT+"""
            and exists(select 1 from school_membership m join class_staff t on t.school_id=m.school_id and t.subject=m.subject
                where m.school_id=c.school_id and m.subject=c.facilitator_subject and m.active and t.year_id=c.year_id and t.class_id=c.class_id)
            and not exists(select 1 from school_conference_booking b where b.school_id=c.school_id and b.slot_id=c.id and b.cancelled_at is null)
            """+page("c.id",after)).param("school",school).param("child",child).param("limit",limit);
        if(after!=null)q.param("after",after);
        return q.query(MemberConferenceSlot.class).list();
    }
    @Transactional
    List<MemberConferenceBooking> mine(String actor,UUID school,UUID child,int limit,UUID after) {
        guardian(actor,school,child);
        var q=scopeBooking(BOOKING+" and b.cancelled_at is null and c.ends_at>clock_timestamp()"+page("b.id",after),actor,school,child)
            .param("limit",limit);
        if(after!=null) q.param("after",after);
        return q.query(MemberConferenceBooking.class).list();
    }
    @Transactional
    ConferenceBookResult book(String actor,UUID school,UUID child,UUID slot) {
        guardian(actor,school,child);
        advisory("guardian",school,actor);
        advisory("learner",school,child.toString());
        var facilitator=db.sql("""
            select c.year_id,c.class_id,c.facilitator_subject from school_conference_slot c
            where c.school_id=:school and c.id=:id and
            """+CHILD_PLACEMENT).param("school",school).param("id",slot).param("child",child)
            .query(ConferenceFacilitator.class).optional().orElseThrow(SchoolConferenceService::notFound);
        ClassStaffService.scopedLock(db,school,facilitator.yearId(),facilitator.classId(),facilitator.facilitatorSubject(),true);
        var selected=db.sql("""
            select c.id,c.year_id,c.class_id,c.state,c.starts_at,c.ends_at
            from school_conference_slot c join school sc on sc.id=c.school_id and sc.active
            where c.school_id=:school and c.id=:id and
            """+CHILD_PLACEMENT+"""
            and exists(select 1 from school_membership m join class_staff t on t.school_id=m.school_id and t.subject=m.subject
                where m.school_id=c.school_id and m.subject=c.facilitator_subject and m.active and t.year_id=c.year_id and t.class_id=c.class_id)
            for update of c
            """).param("school",school).param("id",slot).param("child",child)
            .query(OccupiedConferenceSlot.class).optional().orElseThrow(SchoolConferenceService::notFound);
        guardian(actor,school,child);
        if(!staff.assigned(facilitator.facilitatorSubject(),school,facilitator.yearId(),facilitator.classId(),false)) throw notFound();
        if(!db.sql("""
            select exists(select 1 from school_conference_slot c where c.school_id=:school and c.id=:id and
            """+CHILD_PLACEMENT+")").param("school",school).param("id",slot).param("child",child)
             .query(Boolean.class).single()) throw notFound();
        if(!selected.state().equals("OPEN")||!db.sql("select clock_timestamp()<:start").param("start",selected.startsAt()).query(Boolean.class).single())
            throw conflict();
        var prior=scopeBooking(BOOKING+" and b.slot_id=:slot and b.cancelled_at is null",actor,school,child)
            .param("slot",slot).query(MemberConferenceBooking.class).optional();
        if(prior.isPresent())return new ConferenceBookResult(prior.get(),false);
        if(db.sql("""
            select exists(select 1 from school_conference_booking b
              join school_conference_slot c on c.school_id=b.school_id and c.id=b.slot_id
              where b.school_id=:school and (b.guardian_subject=:actor or b.student_id=:child) and b.cancelled_at is null
                and c.starts_at<:end and c.ends_at>:start)
            """).param("school",school).param("actor",actor).param("child",child).param("start",selected.startsAt()).param("end",selected.endsAt())
            .query(Boolean.class).single()) throw conflict();
        UUID id=UUID.randomUUID();
        if(scopeBooking("""
            insert into school_conference_booking(school_id,id,slot_id,student_id,guardian_subject)
            values(:school,:id,:slot,:child,:actor) on conflict do nothing
            """,actor,school,child).param("id",id).param("slot",slot).update()!=1) throw conflict();
        bumpSlot(school,slot);
        audit(actor,school,slot,id,"conferences.reservation.created");
        return new ConferenceBookResult(booking(actor,school,child,id),true);
    }
    @Transactional
    MemberConferenceBooking cancelBooking(String actor,UUID school,UUID child,UUID id) {
        guardian(actor,school,child);
        advisory("guardian",school,actor);
        advisory("learner",school,child.toString());
        UUID slot=scopeBooking("""
            select c.id from school_conference_booking b join school_conference_slot c on c.school_id=b.school_id and c.id=b.slot_id
            where b.school_id=:school and b.guardian_subject=:actor and b.student_id=:child and b.id=:id for update of c
            """,actor,school,child).param("id",id).query(UUID.class).optional().orElseThrow(SchoolConferenceService::notFound);
        guardian(actor,school,child);
        var current=booking(actor,school,child,id);
        if(!current.active())return current;
        if(!db.sql("select clock_timestamp()<:start").param("start",current.startsAt()).query(Boolean.class).single()) throw conflict();
        if(scopeBooking("""
            update school_conference_booking set cancelled_at=greatest(clock_timestamp(),booked_at),cancelled_by=:actor
            where school_id=:school and id=:id and student_id=:child and guardian_subject=:actor and cancelled_at is null
            """,actor,school,child).param("id",id).update()==1) {
            bumpSlot(school,slot);
            audit(actor,school,slot,id,"conferences.reservation.cancelled");
        }
        return booking(actor,school,child,id);
    }
    private void lockSlot(UUID school,UUID year,UUID cls,UUID id) {
        classQuery("""
            select id from school_conference_slot where school_id=:school and year_id=:year and class_id=:class and id=:id for update
            """,school,year,cls).param("id",id).query(UUID.class).optional().orElseThrow(SchoolConferenceService::notFound);
    }
    private void bumpSlot(UUID school,UUID id) {
        db.sql("update school_conference_slot set revision=revision+1 where school_id=:school and id=:id")
            .param("school",school).param("id",id).update();
    }
    private boolean staffAccess(String actor,UUID school,UUID year,UUID cls) {
        on(school);
        boolean broad=schools.hasPermission(actor,school,MANAGE);
        if(!broad) {
            schools.require(actor,school,ASSIGNED);
            ClassStaffService.scopedLock(db,school,year,cls,actor,true);
            schools.require(actor,school,ASSIGNED);
            if(!staff.assigned(actor,school,year,cls,false)) throw forbidden();
        }
        if(!classQuery("select exists(select 1 from academic_class where school_id=:school and year_id=:year and id=:class)",school,year,cls)
            .query(Boolean.class).single()) throw notFound();
        return broad;
    }
    private void guardian(String actor,UUID school,UUID child) {
        on(school);
        if(db.sql("""
            select g.student_id from guardian_relationship g join school_membership m on m.school_id=g.school_id and m.subject=g.subject and m.active
              join school s on s.id=g.school_id and s.active
            where g.school_id=:school and g.subject=:actor and g.student_id=:child and g.revoked_at is null for share of g
            """).param("school",school).param("actor",actor).param("child",child).query(UUID.class).optional().isEmpty()) throw notFound();
    }
    private ZoneId timezone(UUID school) {
        return ZoneId.of(db.sql("select timezone from school where id=:school and active").param("school",school)
            .query(String.class).optional().orElseThrow(SchoolConferenceService::notFound));
    }
    private void on(UUID school) {
        schools.scope(school);
        SchoolModuleService.lock(db,school,"conferences",true);
        if(!enabled(school)) throw forbidden();
    }
    private boolean enabled(UUID school) {
        return db.sql("""
            select coalesce(s.enabled,c.default_enabled) from school_module_catalog c
            left join school_module_setting s on s.school_id=:school and s.module_key=c.module_key
            where c.module_key='conferences'
            """).param("school",school).query(Boolean.class).single();
    }
    private StaffConferenceSlot staffSlot(UUID school,UUID year,UUID cls,UUID id) {
        return classQuery(STAFF+" and c.id=:id",school,year,cls).param("id",id)
            .query(StaffConferenceSlot.class).optional().orElseThrow(SchoolConferenceService::notFound);
    }
    private MemberConferenceBooking booking(String actor,UUID school,UUID child,UUID id) {
        return scopeBooking(BOOKING+" and b.id=:id",actor,school,child).param("id",id)
            .query(MemberConferenceBooking.class).optional().orElseThrow(SchoolConferenceService::notFound);
    }
    private JdbcClient.StatementSpec scopeBooking(String sql,String actor,UUID school,UUID child) {
        return db.sql(sql).param("school",school).param("actor",actor).param("child",child);
    }
    private JdbcClient.StatementSpec classQuery(String sql,UUID school,UUID year,UUID cls) {
        return db.sql(sql).param("school",school).param("year",year).param("class",cls);
    }
    private static String page(String col,UUID after) {
        return (after==null?"":" and "+col+">:after")+" order by "+col+" limit :limit";
    }
    private void advisory(String category,UUID school,String subject) {
        db.sql("select 1 from (select pg_advisory_xact_lock(hashtextextended(:key,0))) as conference_lock")
            .param("key","eduverse:conference:"+category+":"+school+":"+subject).query(Integer.class).single();
    }
    private static OffsetDateTime parse(String value) {
        try { return OffsetDateTime.parse(value); }
        catch(java.time.format.DateTimeParseException e) { throw invalid(); }
    }
    private static String label(String raw) {
        String s=raw.strip();
        if(s.isEmpty()||s.codePoints().anyMatch(Character::isISOControl)) throw invalid();
        return s;
    }
    private void audit(String actor,UUID school,UUID scope,UUID id,String action) {
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id)
            values(:audit,:school,:actor,:action,:id,:scope)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor)
            .param("action",action).param("id",id).param("scope",scope).update();
    }
    private static ResponseStatusException invalid() { return new ResponseStatusException(HttpStatus.BAD_REQUEST); }
    private static ResponseStatusException forbidden() { return new ResponseStatusException(HttpStatus.FORBIDDEN); }
    private static ResponseStatusException conflict() { return new ResponseStatusException(HttpStatus.CONFLICT); }
    private static ResponseStatusException notFound() { return new ResponseStatusException(HttpStatus.NOT_FOUND); }
}
