package com.eduverse;

import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import java.time.Duration;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.io.ByteArrayOutputStream;
import java.io.DataOutputStream;
import java.util.HexFormat;
import jakarta.servlet.http.HttpServletRequest;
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
import org.springframework.beans.factory.annotation.Value;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.annotation.Isolation;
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
    // Exact own-only route is deliberately separate from the legacy
    // staff register's manager/assigned union. No facilitator input.
    @GetMapping("/academic-years/{year}/classes/{cls}/my-conference-slots")
    ResponseEntity<List<StaffConferenceSlot>> ownSlots(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID year,@PathVariable UUID cls,@RequestParam(defaultValue="40") @Min(1) @Max(100) int limit,
        @RequestParam(required=false) UUID after,HttpServletRequest request) {
        var params=request.getParameterMap();
        if(request.getContentLengthLong()>0||request.getHeader("Transfer-Encoding")!=null
            ||params.entrySet().stream().anyMatch(e->e.getValue().length!=1
                ||!java.util.Set.of("limit","after").contains(e.getKey()))
            ||(params.containsKey("limit")&&!Integer.toString(limit).equals(params.get("limit")[0]))
            ||(params.containsKey("after")&&(after==null||!after.toString().equals(params.get("after")[0]))))
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        return result(HttpStatus.OK,meetings.ownSlots(SchoolDirectory.subject(jwt),school,year,cls,limit,after));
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
    @GetMapping(MINE+"/reservations/{booking}/reschedule/{target}")
    ResponseEntity<ConferenceMoveReview> reviewMove(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,
        @PathVariable String child,@PathVariable String booking,@PathVariable String target,HttpServletRequest request) {
        if(request.getQueryString()!=null||!request.getParameterMap().isEmpty())throw ConferenceMoveInput.invalid();
        return result(HttpStatus.OK,meetings.reviewMove(ConferenceMoveInput.actor(jwt),ConferenceMoveInput.id(school),
            ConferenceMoveInput.id(child),ConferenceMoveInput.id(booking),ConferenceMoveInput.id(target)));
    }
    @PostMapping(MINE+"/reservations/{booking}/reschedule/{target}")
    ResponseEntity<ConferenceMoveReceipt> move(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,
        @PathVariable String child,@PathVariable String booking,@PathVariable String target,@RequestBody ConferenceMoveInput input,HttpServletRequest request) {
        if(request.getQueryString()!=null||!request.getParameterMap().isEmpty())throw ConferenceMoveInput.invalid();
        var moved=meetings.move(ConferenceMoveInput.actor(jwt),ConferenceMoveInput.id(school),
            ConferenceMoveInput.id(child),ConferenceMoveInput.id(booking),ConferenceMoveInput.id(target),input.expectedFingerprint());
        return result(moved.created()?HttpStatus.CREATED:HttpStatus.OK,moved.receipt());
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
    @Value("${eduverse.withdrawal.conference-booking-guard-enabled:false}")
    private boolean withdrawalConferenceBookingGuardEnabled;
    @Value("${eduverse.withdrawal.cross-domain-gates-approved:false}")
    private boolean withdrawalCrossDomainGatesApproved;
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
    @Transactional(isolation=Isolation.READ_COMMITTED)
    List<StaffConferenceSlot> ownSlots(String actor,UUID school,UUID year,UUID cls,int limit,UUID after) {
        if(actor==null||actor.isBlank()||actor.length()>255||
            actor.codePoints().anyMatch(cp->cp==0||Character.getType(cp)==Character.SURROGATE))
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED);
        if(limit<1||limit>100)throw invalid();
        on(school);
        // Preserve the existing module -> exact class-staff lock order.
        // Never use staffAccess: gaining a manager grant cannot broaden this route.
        requireOwnSlotAuthority(actor,school,year,cls);
        ClassStaffService.scopedLock(db,school,year,cls,actor,true);
        requireOwnSlotAuthority(actor,school,year,cls);
        var query=classQuery(STAFF+" and c.facilitator_subject=:actor"+page("c.id",after),school,year,cls)
            .param("actor",actor).param("limit",limit);
        if(after!=null)query.param("after",after);
        var rows=query.query(StaffConferenceSlot.class).list();
        // The SELECT may wait. Reobserve the current active school/member,
        // literal assigned grant, module and assignment together before disclosure.
        requireOwnSlotAuthority(actor,school,year,cls);
        return rows;
    }

    private void requireOwnSlotAuthority(String actor,UUID school,UUID year,UUID cls) {
        boolean allowed=classQuery("""
            select exists(
                select 1 from school s
                join school_membership m on m.school_id=s.id and m.subject=:actor and m.active
                join class_staff cs on cs.school_id=s.id and cs.year_id=:year and cs.class_id=:class and cs.subject=m.subject
                join academic_class c on c.school_id=cs.school_id and c.year_id=cs.year_id and c.id=cs.class_id
                join membership_role mr on mr.school_id=m.school_id and mr.subject=m.subject
                join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id and rp.permission=:permission
                join school_module_catalog catalog on catalog.module_key='conferences'
                left join school_module_setting setting on setting.school_id=s.id and setting.module_key=catalog.module_key
                where s.id=:school and s.active and coalesce(setting.enabled,catalog.default_enabled)
            )
            """,school,year,cls).param("actor",actor).param("permission",ASSIGNED).query(Boolean.class).single();
        if(!allowed)throw forbidden();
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
    @Transactional(isolation=org.springframework.transaction.annotation.Isolation.READ_COMMITTED)
    ConferenceBookResult book(String actor,UUID school,UUID child,UUID slot) {
        var initialLink=prospectiveConferenceGate(actor,school,child);
        guardian(actor,school,child);
        if(withdrawalConferenceBookingGuardEnabled&&!initialLink.equals(guardianStamp(actor,school,child)))throw notFound();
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
        if(withdrawalConferenceBookingGuardEnabled)guardProspectiveConference(actor,school,child,slot,facilitator,initialLink);
        if(db.sql("""
            select exists(select 1 from school_conference_booking b
              join school_conference_slot c on c.school_id=b.school_id and c.id=b.slot_id
              where b.school_id=:school and (b.guardian_subject=:actor or b.student_id=:child) and b.cancelled_at is null
                and c.starts_at<:end and c.ends_at>:start)
            """).param("school",school).param("actor",actor).param("child",child).param("start",selected.startsAt()).param("end",selected.endsAt())
            .query(Boolean.class).single()) throw conflict();
        UUID id=UUID.randomUUID();
        createBookingRow(actor,school,child,slot,id);
        if(withdrawalConferenceBookingGuardEnabled)guardProspectiveConference(actor,school,child,slot,facilitator,initialLink);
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
        cancelBookingRow(actor,school,child,slot,id);
        return booking(actor,school,child,id);
    }
    // Reuse the native row changes and their existing audit events. The
    // reschedule path takes both slot locks and invokes both in one transaction.
    private void createBookingRow(String actor,UUID school,UUID child,UUID slot,UUID id){
        if(scopeBooking("""
            insert into school_conference_booking(school_id,id,slot_id,student_id,guardian_subject)
            values(:school,:id,:slot,:child,:actor) on conflict do nothing
            """,actor,school,child).param("id",id).param("slot",slot).update()!=1) throw conflict();
        bumpSlot(school,slot);
        audit(actor,school,slot,id,"conferences.reservation.created");
    }
    private boolean cancelBookingRow(String actor,UUID school,UUID child,UUID slot,UUID id){
        if(scopeBooking("""
            update school_conference_booking set cancelled_at=greatest(clock_timestamp(),booked_at),cancelled_by=:actor
            where school_id=:school and id=:id and student_id=:child and guardian_subject=:actor and cancelled_at is null
            """,actor,school,child).param("id",id).update()!=1)return false;
        bumpSlot(school,slot);
        audit(actor,school,slot,id,"conferences.reservation.cancelled");
        return true;
    }

    private record MoveBasis(UUID original,UUID year,UUID cls,String facilitator,MemberConferenceSlot source,MemberConferenceSlot target,
        OffsetDateTime bookedAt,boolean sourceActive,String cancelledBy,boolean eligible,boolean targetReserved){
        @Override public String toString(){return "MoveBasis[original="+original+"]";}
    }
    private record DestinationRow(UUID slotId,UUID studentId,String guardianSubject,boolean cancelled){
        @Override public String toString(){return "DestinationRow[slotId="+slotId+"]";}
    }

    @Transactional(isolation=org.springframework.transaction.annotation.Isolation.READ_COMMITTED)
    ConferenceMoveReview reviewMove(String actor,UUID school,UUID child,UUID original,UUID target){
        guardian(actor,school,child);
        var basis=moveBasis(actor,school,child,original,target);
        String fingerprint=moveFingerprint(school,child,basis);
        var receipt=moveReceipt(actor,school,child,basis,fingerprint);
        if(receipt==null)requireNewMove(actor,school,child,basis);
        guardian(actor,school,child);
        return new ConferenceMoveReview(original,basis.source(),basis.target(),fingerprint,receipt);
    }
    @Transactional(isolation=org.springframework.transaction.annotation.Isolation.READ_COMMITTED)
    ConferenceMoveResult move(String actor,UUID school,UUID child,UUID original,UUID target,String fingerprint){
        var initialLink=prospectiveConferenceGate(actor,school,child);
        guardian(actor,school,child);
        if(withdrawalConferenceBookingGuardEnabled&&!initialLink.equals(guardianStamp(actor,school,child)))throw notFound();
        advisory("guardian",school,actor);
        advisory("learner",school,child.toString());
        var initial=moveBasis(actor,school,child,original,target);
        if(!moveFingerprint(school,child,initial).equals(fingerprint))throw conflict();
        // Identical global lock order as book/cancel: module and verified
        // link -> guardian -> learner -> assigned facilitator -> slot locks.
        // Two competing moves acquire both slot rows by the same PG UUID order.
        ClassStaffService.scopedLock(db,school,initial.year(),initial.cls(),initial.facilitator(),true);
        var locked=db.sql("""
            select id from school_conference_slot where school_id=:school and id in (:source,:target)
            order by id for update
            """).param("school",school).param("source",initial.source().id()).param("target",target).query(UUID.class).list();
        if(locked.size()!=2)throw notFound();
        var basis=moveBasis(actor,school,child,original,target);
        if(!moveFingerprint(school,child,basis).equals(fingerprint))throw conflict();
        var prior=moveReceipt(actor,school,child,basis,fingerprint);
        if(prior!=null){
            guardian(actor,school,child);
            return new ConferenceMoveResult(false,prior);
        }
        requireNewMove(actor,school,child,basis);
        var facilitator=new ConferenceFacilitator(basis.year(),basis.cls(),basis.facilitator());
        if(withdrawalConferenceBookingGuardEnabled)guardProspectiveConference(actor,school,child,target,facilitator,initialLink);
        UUID next=moveDestinationId(fingerprint);
        if(!cancelBookingRow(actor,school,child,basis.source().id(),original))throw conflict();
        createBookingRow(actor,school,child,target,next);
        auditMove(actor,school,original,next,fingerprint);
        // Current active guardian link/member/school, immutable source and
        // target, exact facilitator/placement and real DB clock in one fresh
        // statement after all FK/update/audit waits. No independent old
        // cancellation can survive a failed destination or stale authority.
        var recordedBasis=moveBasis(actor,school,child,original,target);
        var receipt=moveReceipt(actor,school,child,recordedBasis,fingerprint);
        if(receipt==null||receipt.destinationCancelled())throw conflict();
        var finalBasis=moveBasis(actor,school,child,original,target);
        if(!moveFingerprint(school,child,finalBasis).equals(fingerprint)||!finalBasis.eligible()||
            finalBasis.sourceActive()||!actor.equals(finalBasis.cancelledBy())||!finalBasis.targetReserved())throw conflict();
        if(withdrawalConferenceBookingGuardEnabled)guardProspectiveConference(actor,school,child,target,facilitator,initialLink);
        return new ConferenceMoveResult(true,receipt);
    }
    private void requireNewMove(String actor,UUID school,UUID child,MoveBasis basis){
        if(!basis.sourceActive()||!basis.eligible()||basis.targetReserved())throw conflict();
        // Native overlap rule, excluding only the exact old reservation that
        // is about to be cancelled atomically. Siblings and other guardians
        // sharing this learner still retain the native conflict protection.
        if(db.sql("""
            select exists(select 1 from school_conference_booking b
              join school_conference_slot c on c.school_id=b.school_id and c.id=b.slot_id
              where b.school_id=:school and (b.guardian_subject=:actor or b.student_id=:child)
                and b.cancelled_at is null and b.id<>:original
                and c.starts_at<:end and c.ends_at>:start)
            """).param("school",school).param("actor",actor).param("child",child).param("original",basis.original())
            .param("start",basis.target().startsAt()).param("end",basis.target().endsAt()).query(Boolean.class).single())throw conflict();
    }
    private MoveBasis moveBasis(String actor,UUID school,UUID child,UUID original,UUID target){
        return db.sql("""
            with tick as materialized(select clock_timestamp() as now)
            select b.id original_id,s.year_id,s.class_id,s.facilitator_subject,b.booked_at,
                b.cancelled_at is null as source_active,b.cancelled_by,
                s.id source_id,s.label source_label,s.facilitator_label source_facilitator,s.starts_at source_start,
                s.ends_at source_end,s.timezone source_zone,s.service_on source_day,
                to_char(s.starts_at at time zone s.timezone,'HH24:MI') source_local_start,
                to_char(s.ends_at at time zone s.timezone,'HH24:MI') source_local_end,
                t.id target_id,t.label target_label,t.facilitator_label target_facilitator,t.starts_at target_start,
                t.ends_at target_end,t.timezone target_zone,t.service_on target_day,
                to_char(t.starts_at at time zone t.timezone,'HH24:MI') target_local_start,
                to_char(t.ends_at at time zone t.timezone,'HH24:MI') target_local_end,
                (s.state='OPEN' and t.state='OPEN' and s.starts_at>tick.now and t.starts_at>tick.now
                  and exists(select 1 from school_membership m join class_staff cs on cs.school_id=m.school_id and cs.subject=m.subject
                    where m.school_id=s.school_id and m.subject=s.facilitator_subject and m.active
                      and cs.year_id=s.year_id and cs.class_id=s.class_id)
                  and exists(select 1 from student_placement p join academic_year y on y.school_id=p.school_id and y.id=p.year_id
                    where p.school_id=s.school_id and p.student_id=:child and p.year_id=t.year_id and p.class_id=t.class_id
                      and t.service_on between y.starts_on and y.ends_on and s.service_on between y.starts_on and y.ends_on)) eligible,
                exists(select 1 from school_conference_booking occupied where occupied.school_id=t.school_id and occupied.slot_id=t.id
                    and occupied.cancelled_at is null) target_reserved
            from school_conference_booking b
            join school_conference_slot s on s.school_id=b.school_id and s.id=b.slot_id
            join school_conference_slot t on t.school_id=s.school_id and t.year_id=s.year_id and t.class_id=s.class_id
                  and t.facilitator_subject=s.facilitator_subject and t.id=:target and t.id<>s.id
            join guardian_relationship g on g.school_id=b.school_id and g.student_id=b.student_id and g.subject=b.guardian_subject and g.revoked_at is null
            join school_membership m on m.school_id=g.school_id and m.subject=g.subject and m.active
            join school sc on sc.id=m.school_id and sc.active
            cross join tick
            where b.school_id=:school and b.id=:original and b.student_id=:child and b.guardian_subject=:actor
            """).param("school",school).param("child",child).param("actor",actor).param("original",original).param("target",target)
            .query((rs,n)->new MoveBasis(rs.getObject("original_id",UUID.class),rs.getObject("year_id",UUID.class),
                rs.getObject("class_id",UUID.class),rs.getString("facilitator_subject"),moveSlot(rs,"source"),moveSlot(rs,"target"),
                rs.getObject("booked_at",OffsetDateTime.class),rs.getBoolean("source_active"),rs.getString("cancelled_by"),
                rs.getBoolean("eligible"),rs.getBoolean("target_reserved"))).optional().orElseThrow(SchoolConferenceService::notFound);
    }
    private static MemberConferenceSlot moveSlot(java.sql.ResultSet rs,String prefix)throws java.sql.SQLException{
        return new MemberConferenceSlot(rs.getObject(prefix+"_id",UUID.class),rs.getString(prefix+"_label"),
            rs.getString(prefix+"_facilitator"),rs.getObject(prefix+"_start",OffsetDateTime.class),
            rs.getObject(prefix+"_end",OffsetDateTime.class),rs.getString(prefix+"_zone"),rs.getObject(prefix+"_day",LocalDate.class),
            rs.getString(prefix+"_local_start"),rs.getString(prefix+"_local_end"));
    }
    private ConferenceMoveReceipt moveReceipt(String actor,UUID school,UUID child,MoveBasis basis,String fingerprint){
        UUID id=moveDestinationId(fingerprint);
        var row=db.sql("""
            select slot_id,student_id,guardian_subject,cancelled_at is not null as cancelled
            from school_conference_booking where school_id=:school and id=:id
            """).param("school",school).param("id",id).query(DestinationRow.class).optional();
        // V43 permits only the redacted audit id/school/action/time columns.
        // The deterministic linkage-event ID independently proves the native
        // atomic move; do not expand audit ACLs or infer it from booking IDs.
        var event=db.sql("select action from audit_event where school_id=:school and id=:id")
            .param("school",school).param("id",moveAuditId(fingerprint)).query(String.class).optional();
        if(row.isEmpty()&&event.isEmpty())return null;
        if(row.isEmpty()||event.isEmpty()||!event.get().equals("conferences.reservation.rescheduled"))throw conflict();
        var actual=row.get();
        if(basis.sourceActive()||!actor.equals(basis.cancelledBy())||!actual.slotId().equals(basis.target().id())||
            !actual.studentId().equals(child)||!actual.guardianSubject().equals(actor))throw conflict();
        return new ConferenceMoveReceipt(basis.original(),id,basis.source(),basis.target(),actual.cancelled());
    }
    private static String moveFingerprint(UUID school,UUID child,MoveBasis basis){
        try(var bytes=new ByteArrayOutputStream();var out=new DataOutputStream(bytes)){
            out.writeUTF("eduverse-conference-reschedule-v1");out.writeUTF(school.toString());out.writeUTF(child.toString());
            out.writeUTF(basis.original().toString());out.writeUTF(basis.year().toString());out.writeUTF(basis.cls().toString());
            out.writeUTF(basis.bookedAt().toInstant().toString());
            for(var slot:List.of(basis.source(),basis.target())){
                out.writeUTF(slot.id().toString());out.writeUTF(slot.label());out.writeUTF(slot.facilitatorLabel());
                out.writeUTF(slot.startsAt().toInstant().toString());out.writeUTF(slot.endsAt().toInstant().toString());
                out.writeUTF(slot.timezone());out.writeUTF(slot.serviceOn().toString());out.writeUTF(slot.localStart());out.writeUTF(slot.localEnd());
            }
            out.flush();return HexFormat.of().formatHex(moveHash(bytes.toByteArray()));
        }catch(java.io.IOException impossible){throw new IllegalStateException(impossible);}
    }
    private void auditMove(String actor,UUID school,UUID original,UUID destination,String fingerprint){
        try{
            db.sql("""
                insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id)
                values(:id,:school,:actor,'conferences.reservation.rescheduled',:destination,:original)
                """).param("id",moveAuditId(fingerprint)).param("school",school).param("actor",actor)
                .param("destination",destination).param("original",original).update();
        }catch(org.springframework.dao.DuplicateKeyException collision){throw conflict();}
    }
    private static UUID moveDestinationId(String fingerprint){return moveId("eduverse-conference-rescheduled-id-v1:",fingerprint);}
    private static UUID moveAuditId(String fingerprint){return moveId("eduverse-conference-rescheduled-audit-id-v1:",fingerprint);}
    private static UUID moveId(String namespace,String fingerprint){
        byte[] digest=moveHash((namespace+fingerprint).getBytes(StandardCharsets.US_ASCII));
        digest[6]=(byte)((digest[6]&15)|128);digest[8]=(byte)((digest[8]&63)|128);
        var bytes=ByteBuffer.wrap(digest);return new UUID(bytes.getLong(),bytes.getLong());
    }
    private static byte[] moveHash(byte[] bytes){
        try{return MessageDigest.getInstance("SHA-256").digest(bytes);}
        catch(java.security.NoSuchAlgorithmException impossible){throw new IllegalStateException(impossible);}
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
    // Only the existing placement-dependent new booking/replacement path
    // receives this staged guard. A separate post-exit transition consultation
    // would need its own policy/authority. No current appointment is pruned.
    private OffsetDateTime prospectiveConferenceGate(String actor,UUID school,UUID child){
        if(!withdrawalConferenceBookingGuardEnabled)return null;
        schools.scope(school);
        if(!enabled(school))throw forbidden();
        var initial=guardianStamp(actor,school,child); // no module, link or domain row locks
        EnrollmentCutoverLock.prospectiveWriter(db,school);
        return initial;
    }
    private OffsetDateTime guardianStamp(String actor,UUID school,UUID child){
        return db.sql("""
            select g.verified_at from guardian_relationship g
            join school_membership m on m.school_id=g.school_id and m.subject=g.subject and m.active
            join school sc on sc.id=g.school_id and sc.active
            where g.school_id=:school and g.subject=:actor and g.student_id=:child and g.revoked_at is null
            """).param("school",school).param("actor",actor).param("child",child).query(OffsetDateTime.class)
            .optional().orElseThrow(SchoolConferenceService::notFound);
    }
    private record ProspectiveConferenceDate(LocalDate serviceOn,String timezone,OffsetDateTime startsAt,OffsetDateTime endsAt,OffsetDateTime nowAt,OffsetDateTime verifiedAt){}
    private void guardProspectiveConference(String actor,UUID school,UUID child,UUID slot,ConferenceFacilitator facilitator,OffsetDateTime stamp){
        if(!withdrawalCrossDomainGatesApproved||!db.sql("""
            select has_table_privilege(current_user,'school_withdrawal_intent','SELECT')
               and has_table_privilege(current_user,'school_withdrawal_intent_revision','SELECT')
               and has_table_privilege(current_user,'school_withdrawal_approval_evidence','SELECT')
            """).query(Boolean.class).single())throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE);
        // Joint current exact authority, stored slot date and fresh wall clock
        // after all domain waits. V55 stores service_on and its original zone;
        // do not recast a meeting using the school's later timezone.
        var basis=db.sql("""
            with tick as materialized(select clock_timestamp() as now_at)
            select c.service_on,c.timezone,c.starts_at,c.ends_at,tick.now_at,g.verified_at
            from school_conference_slot c
            join school sc on sc.id=c.school_id and sc.active
            join guardian_relationship g on g.school_id=c.school_id and g.student_id=:child and g.subject=:actor and g.revoked_at is null
            join school_membership gm on gm.school_id=g.school_id and gm.subject=g.subject and gm.active
            join school_membership fm on fm.school_id=c.school_id and fm.subject=c.facilitator_subject and fm.active
            join class_staff cs on cs.school_id=c.school_id and cs.year_id=c.year_id and cs.class_id=c.class_id and cs.subject=fm.subject
            join student_placement p on p.school_id=c.school_id and p.year_id=c.year_id and p.class_id=c.class_id and p.student_id=g.student_id
            join academic_year y on y.school_id=c.school_id and y.id=c.year_id and c.service_on between y.starts_on and y.ends_on
            join school_module_catalog mod on mod.module_key='conferences'
            left join school_module_setting setting on setting.school_id=c.school_id and setting.module_key=mod.module_key
            cross join tick
            where c.school_id=:school and c.id=:slot and c.year_id=:year and c.class_id=:class
                and c.facilitator_subject=:facilitator and c.state='OPEN' and c.starts_at>tick.now_at
                and coalesce(setting.enabled,mod.default_enabled)
            """).param("school",school).param("actor",actor).param("child",child).param("slot",slot)
            .param("year",facilitator.yearId()).param("class",facilitator.classId()).param("facilitator",facilitator.facilitatorSubject())
            .query(ProspectiveConferenceDate.class).optional().orElseThrow(SchoolConferenceService::notFound);
        if(!stamp.equals(basis.verifiedAt()))throw notFound();
        try{
            var zone=ZoneId.of(basis.timezone());
            if(!basis.startsAt().toInstant().atZone(zone).toLocalDate().equals(basis.serviceOn())||
                !basis.endsAt().toInstant().atZone(zone).toLocalDate().equals(basis.serviceOn()))
                throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE);
        }catch(java.time.DateTimeException invalid){throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE);}
        var exact=new WithdrawalParticipationEvidence.Scope(school,child,facilitator.yearId(),facilitator.classId());
        // V55 retains an unambiguous scheduled instant as well as a local
        // date and original zone. When a later school timezone or the slot
        // zone differs from the withdrawal review zone, comparing unrelated
        // local date labels would misclassify the cutoff. New reservations
        // are indivisible half-open intervals [start,end). Neither starting
        // at/after the frozen onset nor extending beyond it is compatible;
        // ending exactly there is allowed. Compare precise instants without
        // rounding, and also recheck the present action instant. Existing
        // recorded reservations/replays/cancellation remain independent.
        acceptConferenceCutoff(WithdrawalParticipationEvidence.atInstant(db,exact,basis.startsAt().toInstant()));
        acceptConferenceCutoff(WithdrawalParticipationEvidence.onExclusiveIntervalEnd(db,exact,basis.endsAt().toInstant()));
        acceptConferenceCutoff(WithdrawalParticipationEvidence.atInstant(db,exact,basis.nowAt().toInstant()));
    }
    private static void acceptConferenceCutoff(WithdrawalParticipationEvidence.Observation observation){
        switch(observation){
            case NO_RECORDED_CUTOFF,BEFORE_RECORDED_CUTOFF -> {}
            case EXCLUDED_BY_CUTOFF -> throw conflict();
            case SCOPE_ABSENT -> throw notFound();
            case UNVERIFIED_RECORDED_EVIDENCE -> throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE);
        }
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
