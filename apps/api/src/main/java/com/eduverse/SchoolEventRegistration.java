package com.eduverse;

import com.fasterxml.jackson.annotation.JsonInclude;
import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import java.io.IOException;
import java.time.DateTimeException;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.time.temporal.ChronoUnit;
import java.util.HashMap;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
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
class SchoolEventRegistration {
    private static final String CAPACITY="/calendar-events/{event}/registration-capacity";
    private static final String MEMBER="/my-calendar/events/{event}/registration";
    private final SchoolEventRegistrationService registrations;
    SchoolEventRegistration(SchoolEventRegistrationService registrations){this.registrations=registrations;}

    @GetMapping("/calendar-event-registration/capabilities")
    ResponseEntity<EventRegistrationCapabilities> capabilities(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school) {
        return ok(registrations.capabilities(SchoolDirectory.subject(jwt),school));
    }
    @GetMapping(CAPACITY+"/context")
    ResponseEntity<EventCapacityContext> context(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID event) {
        return ok(registrations.context(SchoolDirectory.subject(jwt),school,event));
    }
    @GetMapping(CAPACITY)
    ResponseEntity<EventCapacityView> capacity(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID event) {
        return ok(registrations.capacity(SchoolDirectory.subject(jwt),school,event));
    }
    @PutMapping(CAPACITY)
    ResponseEntity<EventCapacityReceipt> configure(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID event,
        @RequestBody EventRegistrationInput input) {
        input.exact("capacity","opensOn","closesOn","enabled","expectedRevision");
        var config=registrations.configure(SchoolDirectory.subject(jwt),school,event,
            (int)input.integer("capacity",1,1000),input.date("opensOn"),input.date("closesOn"),input.enabled(),input.revision());
        return ok(config);
    }
    @GetMapping(MEMBER)
    ResponseEntity<MemberEventRegistration> own(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID event) {
        return ok(registrations.member(SchoolDirectory.subject(jwt),school,event,null));
    }
    @GetMapping(MEMBER+"/children/{child}")
    ResponseEntity<MemberEventRegistration> child(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID event,
        @PathVariable UUID child) {
        return ok(registrations.member(SchoolDirectory.subject(jwt),school,event,child));
    }
    @PostMapping(MEMBER)
    ResponseEntity<EventSeatReceipt> register(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID event,
        @RequestBody EventRegistrationInput input) {
        input.exact("operationId");
        var result=registrations.register(SchoolDirectory.subject(jwt),school,event,input.operation());
        return ResponseEntity.status(result.created()?HttpStatus.CREATED:HttpStatus.OK).cacheControl(CacheControl.noStore()).body(result.receipt());
    }
    @PutMapping(MEMBER+"/{registration}/cancellation")
    ResponseEntity<EventSeatReceipt> cancel(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID event,
        @PathVariable UUID registration,@RequestBody EventRegistrationInput input) {
        input.exact("expectedRevision");
        return ok(registrations.cancel(SchoolDirectory.subject(jwt),school,event,registration,input.revision()));
    }
    private static <T> ResponseEntity<T> ok(T body){return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(body);}
}

@JsonInclude(JsonInclude.Include.ALWAYS)
record EventCapacityView(boolean enabled,Integer capacity,int reserved,LocalDate opensOn,LocalDate closesOn,long revision,LocalDate schoolToday) {}
record EventCapacityReceipt(UUID eventId,long revision) {}
record EventCapacityContext(UUID eventId,String title,LocalDate startsOn) {}
record EventRegistrationCapabilities(boolean canReadCapacity,boolean canManageCapacity,boolean canRegisterSelf,
    boolean canReadLinkedChildren,LocalDate schoolToday) {}
record EventRegistrationMemberFlags(boolean canRegisterSelf,boolean canReadLinkedChildren,LocalDate schoolToday) {}
@JsonInclude(JsonInclude.Include.ALWAYS)
record MemberEventRegistration(boolean enabled,boolean accepting,boolean seatAvailable,boolean canRegister,boolean canCancel,
    LocalDate opensOn,LocalDate closesOn,LocalDate schoolToday,EventSeatReceipt registration) {}
record EventSeatReceipt(UUID id,String state,long revision) {}
record EventSeatWrite(EventSeatReceipt receipt,boolean created) {}
record EventSeatConfig(int capacity,LocalDate opensOn,LocalDate closesOn,boolean enabled,long revision) {}
record EventEdition(UUID yearId,UUID classId,LocalDate startsOn,LocalDate endsOn,String state,String kind,String title,long revision) {}
record EventRegistrationLink(UUID studentId,OffsetDateTime linkedAt) {}
record EventRegistrationClock(OffsetDateTime clockAt,LocalDate schoolToday) {}
record EventSeatReplay(UUID id,boolean matches) {}

@JsonDeserialize(using=EventRegistrationInput.Decoder.class)
record EventRegistrationInput(Map<String,JsonNode> data) {
    void exact(String... fields){if(!data.keySet().equals(Set.of(fields)))throw SchoolEventRegistrationService.invalid();}
    private String string(String field){
        var val=data.get(field);if(val==null||!val.isTextual())throw SchoolEventRegistrationService.invalid();return val.textValue();
    }
    long integer(String field,long min,long max) {
        var val=data.get(field);if(val==null||!val.isIntegralNumber()||!val.canConvertToLong())throw SchoolEventRegistrationService.invalid();
        long number=val.longValue();if(number<min||number>max)throw SchoolEventRegistrationService.invalid();return number;
    }
    long revision(){return integer("expectedRevision",0,9_007_199_254_740_990L);}
    boolean enabled(){
        var val=data.get("enabled");if(val==null||!val.isBoolean())throw SchoolEventRegistrationService.invalid();return val.booleanValue();
    }
    LocalDate date(String field) {
        var val=string(field);if(!val.matches("[0-9]{4}-[0-9]{2}-[0-9]{2}"))throw SchoolEventRegistrationService.invalid();
        try{return LocalDate.parse(val);}catch(DateTimeException e){throw SchoolEventRegistrationService.invalid();}
    }
    UUID operation(){
        var val=string("operationId");if(!val.matches("[a-fA-F0-9]{8}(?:-[a-fA-F0-9]{4}){3}-[a-fA-F0-9]{12}"))throw SchoolEventRegistrationService.invalid();
        return UUID.fromString(val);
    }
    static class Decoder extends JsonDeserializer<EventRegistrationInput> {
        @Override public EventRegistrationInput deserialize(JsonParser parser,DeserializationContext ctx)throws IOException {
            if(!parser.isExpectedStartObjectToken())return invalid(ctx);
            Map<String,JsonNode> values=new HashMap<>();
            while(parser.nextToken()==JsonToken.FIELD_NAME) {
                String field=parser.currentName();var token=parser.nextToken();
                if(values.size()>=5||values.containsKey(field)||token==null||!token.isScalarValue())return invalid(ctx);
                values.put(field,parser.readValueAsTree());
            }
            if(parser.currentToken()!=JsonToken.END_OBJECT)return invalid(ctx);
            return new EventRegistrationInput(Map.copyOf(values));
        }
        private static EventRegistrationInput invalid(DeserializationContext ctx)throws IOException {
            return ctx.reportInputMismatch(EventRegistrationInput.class,"Expected exact, strictly typed event registration fields");
        }
    }
}

@Service
class SchoolEventRegistrationService {
    private static final String MODULE="event_registration", READ=MODULE+".capacity.read", MANAGE=MODULE+".capacity.manage";
    private static final String SCOPE=" where school_id=:school and event_id=:event";
    private static final String SEAT=" from school_event_registration_seat"+SCOPE;
    private static final String RECEIPT="id,state,revision";
    private final JdbcClient db;
    private final SchoolService schools;
    @Value("${eduverse.withdrawal.class-event-registration-guard-enabled:false}")
    private boolean withdrawalClassEventGuardEnabled;
    @Value("${eduverse.withdrawal.cross-domain-gates-approved:false}")
    private boolean withdrawalCrossDomainGatesApproved;
    SchoolEventRegistrationService(JdbcClient db,SchoolService schools){this.db=db;this.schools=schools;}

    @Transactional
    EventRegistrationCapabilities capabilities(String actor,UUID school) {
        if(!scopeEnabled(school))throw notFound();
        var member=db.sql("""
            select exists(select 1 from student_account a where a.school_id=m.school_id and a.subject=m.subject and a.revoked_at is null)
                can_register_self,
                exists(select 1 from guardian_relationship g where g.school_id=m.school_id and g.subject=m.subject and g.revoked_at is null)
                can_read_linked_children,
                (clock_timestamp() at time zone s.timezone)::date school_today
            from school_membership m join school s on s.id=m.school_id and s.active
            where m.school_id=:school and m.subject=:actor and m.active
            """).param("school",school).param("actor",actor).query(EventRegistrationMemberFlags.class)
            .optional().orElseThrow(SchoolEventRegistrationService::notFound);
        return new EventRegistrationCapabilities(schools.hasPermission(actor,school,READ),schools.hasPermission(actor,school,MANAGE),
            member.canRegisterSelf(),member.canReadLinkedChildren(),member.schoolToday());
    }
    @Transactional
    EventCapacityContext context(String actor,UUID school,UUID eventId) {
        scope(school);requireCapacityPrivilege(actor,school);
        var event=event(school,eventId,false);
        requireCapacityPrivilege(actor,school);
        return new EventCapacityContext(eventId,event.title(),event.startsOn());
    }
    private void requireCapacityPrivilege(String actor,UUID school) {
        if(!schools.hasPermission(actor,school,READ)&&!schools.hasPermission(actor,school,MANAGE))throw forbidden();
    }
    @Transactional
    EventCapacityView capacity(String actor,UUID school,UUID eventId) {
        scope(school);schools.require(actor,school,READ);
        event(school,eventId,false);schools.require(actor,school,READ);
        var config=config(school,eventId);
        var today=time(school).schoolToday();
        if(config==null)return new EventCapacityView(false,null,0,null,null,0,today);
        return new EventCapacityView(config.enabled(),config.capacity(),count(school,eventId),config.opensOn(),config.closesOn(),config.revision(),today);
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    EventCapacityReceipt configure(String actor,UUID school,UUID eventId,int capacity,LocalDate opens,LocalDate closes,boolean enabled,long expected) {
        scope(school);requireCapacityManager(actor,school);
        EventEdition event;
        try{event=event(school,eventId,true);}
        catch(ResponseStatusException denied){requireCapacityManager(actor,school);throw denied;}
        requireCapacityManager(actor,school);
        if(opens.getYear()<1900||opens.isAfter(closes)||ChronoUnit.DAYS.between(opens,closes)>=90||!closes.isBefore(event.startsOn()))
            throw invalid();
        var original=config(school,eventId);
        int reserved=count(school,eventId);
        checkCapacityWindow(actor,school,event,closes,enabled);
        if((original==null?0:original.revision())!=expected||reserved>capacity)throw conflict();
        if(original!=null&&original.capacity()==capacity&&original.opensOn().equals(opens)&&original.closesOn().equals(closes)
            &&original.enabled()==enabled)return new EventCapacityReceipt(eventId,expected);
        var command=original==null?db.sql("""
            insert into school_event_seat_config(school_id,event_id,capacity,opens_on,closes_on,enabled,revision)
            values(:school,:event,:capacity,:opens,:closes,:enabled,1) returning event_id,revision
            """):db.sql("update school_event_seat_config set capacity=:capacity,opens_on=:opens,closes_on=:closes,enabled=:enabled,revision=revision+1"+
                SCOPE+" and revision=:expected returning event_id,revision").param("expected",expected);
        var saved=exact(command,school,eventId).param("capacity",capacity).param("opens",opens).param("closes",closes).param("enabled",enabled)
            .query(EventCapacityReceipt.class).optional();
        checkCapacityWindow(actor,school,event,closes,enabled);
        var receipt=new EventCapacityReceipt(eventId,expected+1);
        if(saved.isEmpty()||!saved.get().equals(receipt))throw conflict();
        audit(actor,school,eventId,null,"calendar.registration.capacity_configured");
        checkCapacityWindow(actor,school,event,closes,enabled);
        var confirmed=config(school,eventId);
        int observedReserved=count(school,eventId);
        checkCapacityWindow(actor,school,event,closes,enabled);
        if(!new EventSeatConfig(capacity,opens,closes,enabled,receipt.revision()).equals(confirmed)||observedReserved!=reserved)
            throw conflict();
        return receipt;
    }

    // The existing module and exact event locks serialize normal capacity/seat
    // writers. Reprove current literal authority after each potentially waiting
    // observation, including the audit and receipt read, in the same transaction.
    private LocalDate requireCapacityManager(String actor,UUID school){
        // Read the effective authority and school-local date from one current
        // statement, not a separate clock captured before permission reproof.
        return db.sql("""
            select (clock_timestamp() at time zone s.timezone)::date
            from school s where s.id=:school and s.active
              and exists(select 1 from school_membership m
                join membership_role mr on mr.school_id=m.school_id and mr.subject=m.subject
                join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                where m.school_id=s.id and m.subject=:actor and m.active and rp.permission=:permission)
              and (select count(*) from school_module_catalog c
                left join school_module_setting p on p.school_id=s.id and p.module_key=c.module_key
                where c.module_key in ('calendar','event_registration') and coalesce(p.enabled,c.default_enabled))=2
            """).param("school",school).param("actor",actor).param("permission",MANAGE)
            .query(LocalDate.class).optional().orElseThrow(SchoolEventRegistrationService::forbidden);
    }
    private void checkCapacityWindow(String actor,UUID school,EventEdition event,LocalDate closes,boolean enabled){
        var today=requireCapacityManager(actor,school);
        if(!today.isBefore(event.startsOn())||(enabled&&closes.isBefore(today)))throw conflict();
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    MemberEventRegistration member(String actor,UUID school,UUID eventId,UUID child) {
        var initial=child==null?prospectiveGate(actor,school):null;
        scope(school);link(actor,school,child);
        var event=event(school,eventId,false);
        var proved=link(actor,school,child);
        eligible(school,event,proved.studentId());
        var today=time(school).schoolToday();
        var config=config(school,eventId);
        if(config==null)return new MemberEventRegistration(false,false,false,false,false,null,null,today,null);
        String relationship=child==null?"student_account":"guardian_relationship";
        String linkDate=child==null?"linked_at":"verified_at";
        var query=exact(db.sql("select "+RECEIPT+SEAT+" and student_id=:student and registered_at>=:link"+
            (child==null?" and actor_subject=:actor and linked_at=:link":"")+
            " and exists(select 1 from "+relationship+" l join school_membership m on m.school_id=l.school_id and m.subject=l.subject and m.active"+
                " where l.school_id=:school and l.student_id=:student and l.subject=:actor and l.revoked_at is null and l."+linkDate+"=:link)"+
            " order by (state='REGISTERED') desc,registered_at desc,id desc limit 1"),school,eventId).param("student",proved.studentId()).param("actor",actor).param("link",proved.linkedAt())
            .query(EventSeatReceipt.class).optional().orElse(null);
        boolean accepting=accepting(config,event,today);
        boolean available=accepting&&count(school,eventId)<config.capacity();
        boolean reserved=query!=null&&query.state().equals("REGISTERED");
        // A durable seat on a previous learner link is kept but not disclosed.
        // The same identity still cannot open a second seat for that learner.
        boolean mayRegister=child==null&&available&&!reserved&&!hasSeat(school,eventId,proved.studentId());
        if(!proved.equals(link(actor,school,child)))throw notFound();
        eligible(school,event,proved.studentId());
        if(mayRegister&&guardedClass(event)){
            if(!proved.equals(initial))throw notFound();
            mayRegister=mayRegisterForClass(actor,school,eventId,proved,event,config,today);
            if(!proved.equals(link(actor,school,child)))throw notFound();
            eligible(school,event,proved.studentId());
        }
        return new MemberEventRegistration(config.enabled(),accepting,available,mayRegister,
            child==null&&reserved&&today.isBefore(event.startsOn()),config.opensOn(),config.closesOn(),today,query);
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    EventSeatWrite register(String actor,UUID school,UUID eventId,UUID operation) {
        var initial=prospectiveGate(actor,school);
        scope(school);link(actor,school,null);
        var event=event(school,eventId,true);
        var proved=link(actor,school,null);
        eligible(school,event,proved.studentId());
        var prior=exact(db.sql("select id,(actor_subject=:actor and linked_at=:link and student_id=:student) matches"+
            SEAT+" and operation_id=:operation"),school,eventId).param("actor",actor).param("link",proved.linkedAt())
            .param("student",proved.studentId()).param("operation",operation).query(EventSeatReplay.class).optional();
        if(prior.isPresent()) {
            if(!prior.get().matches())throw conflict();
            return new EventSeatWrite(new EventSeatReceipt(prior.get().id(),"REGISTERED",0),false);
        }
        if(guardedClass(event)&&!proved.equals(initial))throw notFound();
        var time=time(school);var config=config(school,eventId);
        // No eligibility-based discount: a seat belongs to its learner until
        // exact cancellation or authoritative event cancellation, even on rollover.
        if(config==null||!accepting(config,event,time.schoolToday())||count(school,eventId)>=config.capacity()
            ||hasSeat(school,eventId,proved.studentId()))throw conflict();
        String assertionZone=guardedClass(event)?
            guardClassRegistration(actor,school,eventId,proved,event,config,time.schoolToday(),null):null;
        var saved=exact(db.sql("""
            insert into school_event_registration_seat(school_id,event_id,id,student_id,actor_subject,linked_at,operation_id,registered_at)
            values(:school,:event,:id,:student,:actor,:link,:operation,:clock) returning id,state,revision
            """),school,eventId).param("id",UUID.randomUUID()).param("student",proved.studentId()).param("actor",actor)
            .param("link",proved.linkedAt()).param("operation",operation).param("clock",time.clockAt()).query(EventSeatReceipt.class).single();
        if(!proved.equals(link(actor,school,null)))throw notFound();
        eligible(school,event,proved.studentId());
        audit(actor,school,saved.id(),eventId,"calendar.registration.created");
        if(guardedClass(event))
            guardClassRegistration(actor,school,eventId,proved,event,config,time.schoolToday(),assertionZone);
        return new EventSeatWrite(saved,true);
    }
    @Transactional
    EventSeatReceipt cancel(String actor,UUID school,UUID eventId,UUID id,long expected) {
        scope(school);link(actor,school,null);
        var event=event(school,eventId,true);
        var proved=link(actor,school,null);
        eligible(school,event,proved.studentId());
        var seat=exact(db.sql("select "+RECEIPT+SEAT+
            " and id=:id and student_id=:student and actor_subject=:actor and linked_at=:link for update"),school,eventId)
            .param("id",id).param("student",proved.studentId()).param("actor",actor).param("link",proved.linkedAt())
            .query(EventSeatReceipt.class).optional().orElseThrow(SchoolEventRegistrationService::notFound);
        if(!proved.equals(link(actor,school,null)))throw notFound();
        eligible(school,event,proved.studentId());
        var clock=time(school);
        if(expected!=seat.revision()||!seat.state().equals("REGISTERED")||!clock.schoolToday().isBefore(event.startsOn()))throw conflict();
        var saved=exact(db.sql("update school_event_registration_seat set state='CANCELLED',revision=1,cancelled_at=:clock"+
            SCOPE+" and id=:id returning "+RECEIPT),school,eventId).param("clock",clock.clockAt()).param("id",id)
            .query(EventSeatReceipt.class).single();
        audit(actor,school,saved.id(),eventId,"calendar.registration.cancelled");
        return saved;
    }
    private EventRegistrationLink prospectiveGate(String actor,UUID school){
        if(!withdrawalClassEventGuardEnabled)return null;
        schools.scope(school);
        // Preserve the exact prewait link stamp for a new class-bound action.
        // Current V28 prevents subject reissue; binding the original proven
        // identity is conservative and avoids changing legacy receipt replay.
        var initial=link(actor,school,null);
        EnrollmentCutoverLock.prospectiveWriter(db,school);
        return initial;
    }
    private boolean guardedClass(EventEdition event){
        // V40 class-null means school-wide event in a configured year, not
        // a purpose/audience classification. Public, transition and broader
        // school events require their own reviewed policy. Do not infer it
        // here. The class-bound seat is explicitly placement-dependent.
        return withdrawalClassEventGuardEnabled&&event.classId()!=null;
    }
    private boolean mayRegisterForClass(String actor,UUID school,UUID eventId,EventRegistrationLink link,
            EventEdition event,EventSeatConfig config,LocalDate day){
        try{guardClassRegistration(actor,school,eventId,link,event,config,day,null);return true;}
        catch(ResponseStatusException denied){
            if(Set.of(HttpStatus.FORBIDDEN,HttpStatus.NOT_FOUND,HttpStatus.CONFLICT,HttpStatus.SERVICE_UNAVAILABLE)
                .contains(denied.getStatusCode()))return false;
            throw denied;
        }
    }
    private record ParticipationSnapshot(UUID studentId,OffsetDateTime linkedAt,UUID yearId,UUID classId,
            LocalDate startsOn,LocalDate endsOn,String state,String kind,String title,long eventRevision,
            Integer capacity,LocalDate opensOn,LocalDate closesOn,Boolean enabled,Long configRevision,
            String timezone,OffsetDateTime clockAt,LocalDate schoolToday,boolean scheduleInYear){}
    private String guardClassRegistration(String actor,UUID school,UUID eventId,EventRegistrationLink proved,
            EventEdition expected,EventSeatConfig expectedConfig,LocalDate expectedDay,String expectedZone){
        if(!withdrawalCrossDomainGatesApproved||!db.sql("""
            select has_table_privilege(current_user,'school_withdrawal_intent','SELECT')
               and has_table_privilege(current_user,'school_withdrawal_intent_revision','SELECT')
               and has_table_privilege(current_user,'school_withdrawal_approval_evidence','SELECT')
            """).query(Boolean.class).single())throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE);
        // The original event row lock protects the published edition and
        // capacity configuration. Prove both modules, exact active learner
        // link generation and actual placement in one fresh observation.
        var row=db.sql("""
            with permitted as materialized (
                select s.id,s.timezone,a.student_id,a.linked_at
                from school s join school_membership m on m.school_id=s.id and m.subject=:actor and m.active
                join student_account a on a.school_id=m.school_id and a.subject=m.subject and a.revoked_at is null
                where s.id=:school and s.active and (
                    select count(*) from school_module_catalog c
                    left join school_module_setting pref on pref.school_id=s.id and pref.module_key=c.module_key
                    where c.module_key in ('calendar','event_registration') and coalesce(pref.enabled,c.default_enabled)
                )=2
            ), wall as materialized(select clock_timestamp() clock_at)
            select a.student_id,a.linked_at,e.year_id,e.class_id,e.starts_on,e.ends_on,e.state,e.event_kind kind,e.title,
                e.revision event_revision,c.capacity,c.opens_on,c.closes_on,c.enabled,c.revision config_revision,
                a.timezone,wall.clock_at,(wall.clock_at at time zone a.timezone)::date school_today,
                (e.starts_on>=y.starts_on and e.ends_on<=y.ends_on) schedule_in_year
            from permitted a cross join wall
            join school_calendar_event e on e.school_id=a.id and e.id=:event and e.class_id is not null
            join academic_year y on y.school_id=e.school_id and y.id=e.year_id
            join academic_class cl on cl.school_id=e.school_id and cl.year_id=e.year_id and cl.id=e.class_id
            join student_placement p on p.school_id=e.school_id and p.student_id=a.student_id
                and p.year_id=e.year_id and p.class_id=e.class_id
            left join school_event_seat_config c on c.school_id=e.school_id and c.event_id=e.id
            """).param("actor",actor).param("school",school).param("event",eventId)
            .query(ParticipationSnapshot.class).optional().orElseThrow(SchoolEventRegistrationService::notFound);
        var edition=new EventEdition(row.yearId(),row.classId(),row.startsOn(),row.endsOn(),row.state(),row.kind(),row.title(),row.eventRevision());
        if(!proved.equals(new EventRegistrationLink(row.studentId(),row.linkedAt()))||!expected.equals(edition)||
            !row.scheduleInYear()||!expectedDay.equals(row.schoolToday())||
            (expectedZone!=null&&!expectedZone.equals(row.timezone()))||
            row.capacity()==null||row.enabled()==null||row.configRevision()==null||
            !expectedConfig.equals(new EventSeatConfig(row.capacity(),row.opensOn(),row.closesOn(),row.enabled(),row.configRevision()))||
            !accepting(expectedConfig,edition,row.schoolToday()))throw conflict();
        var exact=new WithdrawalParticipationEvidence.Scope(school,row.studentId(),row.yearId(),row.classId());
        acceptClassParticipation(WithdrawalParticipationEvidence.atInstant(db,exact,row.clockAt().toInstant()));
        acceptClassParticipation(WithdrawalParticipationEvidence.onSchoolDate(db,exact,row.schoolToday()));
        // One indivisible seat covers the whole published event, not merely
        // the day of registration. A future cutoff within that calendar
        // interval disallows a new class-bound seat; no partial bookings.
        acceptClassParticipation(WithdrawalParticipationEvidence.onSchoolDate(db,exact,row.endsOn()));
        return row.timezone();
    }
    private static void acceptClassParticipation(WithdrawalParticipationEvidence.Observation observation){
        switch(observation){
            case NO_RECORDED_CUTOFF,BEFORE_RECORDED_CUTOFF -> {}
            case SCOPE_ABSENT -> throw notFound();
            case EXCLUDED_BY_CUTOFF,UNVERIFIED_RECORDED_EVIDENCE -> throw conflict();
        }
    }

    private static boolean accepting(EventSeatConfig config,EventEdition event,LocalDate today) {
        return config.enabled()&&today.isBefore(event.startsOn())&&!today.isBefore(config.opensOn())&&!today.isAfter(config.closesOn());
    }
    private EventEdition event(UUID school,UUID event,boolean writing) {
        // Module locks, then exact original V40 row. Calendar publication
        // cancellation already takes the same row and requires no V40 edit.
        var row=exact(db.sql("select year_id,class_id,starts_on,ends_on,state,event_kind kind,title,revision from school_calendar_event"+
            " where school_id=:school and id=:event"+(writing?" for update":" for share")),school,event)
            .query(EventEdition.class).optional().orElseThrow(SchoolEventRegistrationService::notFound);
        if(!row.state().equals("PUBLISHED")||!row.kind().equals("EVENT"))throw notFound();
        return row;
    }
    private EventSeatConfig config(UUID school,UUID event) {
        return exact(db.sql("select capacity,opens_on,closes_on,enabled,revision from school_event_seat_config"+SCOPE),school,event)
            .query(EventSeatConfig.class).optional().orElse(null);
    }
    private int count(UUID school,UUID event) {
        return exact(db.sql("select count(*)"+SEAT+" and state='REGISTERED'"),school,event).query(Integer.class).single();
    }
    private boolean hasSeat(UUID school,UUID event,UUID student) {
        return exact(db.sql("select exists(select 1"+SEAT+" and student_id=:student and state='REGISTERED')"),school,event)
            .param("student",student).query(Boolean.class).single();
    }
    private EventRegistrationLink link(String actor,UUID school,UUID child) {
        boolean guardian=child!=null;
        String table=guardian?"guardian_relationship":"student_account";
        String stamp=guardian?"verified_at":"linked_at";
        var query=db.sql("select l.student_id,l."+stamp+" linked_at from "+table+
            " l join school_membership m on m.school_id=l.school_id and m.subject=l.subject and m.active"+
            " join school s on s.id=l.school_id and s.active where l.school_id=:school and l.subject=:actor and l.revoked_at is null"+
            (guardian?" and l.student_id=:child":"")).param("school",school).param("actor",actor);
        if(guardian)query.param("child",child);
        return query.query(EventRegistrationLink.class).optional().orElseThrow(SchoolEventRegistrationService::notFound);
    }
    private void eligible(UUID school,EventEdition event,UUID student) {
        if(!db.sql("""
            select exists(select 1 from student_placement p where p.school_id=:school and p.student_id=:student and p.year_id=:year
              and (cast(:class as uuid) is null or p.class_id=:class))
            """).param("school",school).param("student",student).param("year",event.yearId())
            .param("class",event.classId(),java.sql.Types.OTHER).query(Boolean.class).single())throw notFound();
    }
    private EventRegistrationClock time(UUID school) {
        return db.sql("""
            select t.clock_at,(t.clock_at at time zone s.timezone)::date school_today
            from school s cross join (select clock_timestamp() clock_at)t where s.id=:school and s.active
            """).param("school",school).query(EventRegistrationClock.class).optional().orElseThrow(SchoolEventRegistrationService::forbidden);
    }
    private void scope(UUID school) {if(!scopeEnabled(school))throw forbidden();}
    private boolean scopeEnabled(UUID school) {
        schools.scope(school);
        SchoolModuleService.lock(db,school,"calendar",true);
        SchoolModuleService.lock(db,school,MODULE,true);
        return db.sql("""
            select count(*)=2 from school_module_catalog c left join school_module_setting s on s.school_id=:school and s.module_key=c.module_key
            where c.module_key in ('calendar','event_registration') and coalesce(s.enabled,c.default_enabled)
            """).param("school",school).query(Boolean.class).single();
    }
    private static JdbcClient.StatementSpec exact(JdbcClient.StatementSpec statement,UUID school,UUID event) {
        return statement.param("school",school).param("event",event);
    }
    private void audit(String actor,UUID school,UUID id,UUID target,String action) {
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id,occurred_at)
            values(:id,:school,:actor,:action,:resource,:target,clock_timestamp())
            """).param("id",UUID.randomUUID()).param("school",school).param("actor",actor).param("action",action).param("resource",id)
            .param("target",target).update();
    }
    static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST);}
    private static ResponseStatusException forbidden(){return new ResponseStatusException(HttpStatus.FORBIDDEN);}
    private static ResponseStatusException notFound(){return new ResponseStatusException(HttpStatus.NOT_FOUND);}
    private static ResponseStatusException conflict(){return new ResponseStatusException(HttpStatus.CONFLICT);}
}
