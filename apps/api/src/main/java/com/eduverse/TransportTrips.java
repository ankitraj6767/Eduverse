package com.eduverse;

import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import java.io.IOException;
import java.time.LocalDate;
import java.time.OffsetDateTime;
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
@RequestMapping("/api/v1/schools/{school}/transport")
class TransportTrips {
    private static final String ROUTE="/routes/{route}/trips";
    private static final String ASSIGNED_ROUTE="/assigned-routes/{route}/trips";
    private final TransportTripService trips;
    TransportTrips(TransportTripService trips) { this.trips=trips; }
    @GetMapping("/trip-capabilities")
    ResponseEntity<TransportTripCapabilities> capabilities(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school) {
        return result(HttpStatus.OK,trips.capabilities(SchoolDirectory.subject(jwt),school));
    }
    @GetMapping("/trip-routes")
    ResponseEntity<List<TransportTripRoute>> routes(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @RequestParam(defaultValue="40") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return result(HttpStatus.OK,trips.routes(SchoolDirectory.subject(jwt),school,limit,after));
    }
    @GetMapping("/archived-trip-routes")
    ResponseEntity<List<ArchivedTransportTripRoute>> archivedRoutes(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @RequestParam(defaultValue="20") @Min(1) @Max(20) int limit,@RequestParam(required=false) UUID after) {
        return result(HttpStatus.OK,trips.archivedRoutes(SchoolDirectory.subject(jwt),school,limit,after));
    }
    @GetMapping(ROUTE)
    ResponseEntity<List<TransportTrip>> list(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID route,
        @RequestParam LocalDate from,@RequestParam LocalDate to,@RequestParam(defaultValue="40") @Min(1) @Max(100) int limit,
        @RequestParam(required=false) UUID after) {
        return result(HttpStatus.OK,trips.list(SchoolDirectory.subject(jwt),school,route,from,to,limit,after));
    }
    @PostMapping(ROUTE)
    ResponseEntity<TransportTrip> create(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID route,
        @Valid @RequestBody NewTransportTrip input) {
        return result(HttpStatus.CREATED,trips.create(SchoolDirectory.subject(jwt),school,route,input));
    }
    @GetMapping(ROUTE+"/{trip}")
    ResponseEntity<TransportTrip> exact(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID route,@PathVariable UUID trip) {
        return result(HttpStatus.OK,trips.exact(SchoolDirectory.subject(jwt),school,route,trip));
    }
    @GetMapping(ROUTE+"/{trip}/riders")
    ResponseEntity<List<TransportRider>> riders(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID route,
        @PathVariable UUID trip,@RequestParam(defaultValue="40") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return result(HttpStatus.OK,trips.riders(SchoolDirectory.subject(jwt),school,route,trip,limit,after));
    }
    @PutMapping(ROUTE+"/{trip}/state")
    ResponseEntity<TransportTrip> state(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID route,
        @PathVariable UUID trip,@Valid @RequestBody TransportTripTransition input) {
        return result(HttpStatus.OK,trips.transition(SchoolDirectory.subject(jwt),school,route,trip,input));
    }
    @PutMapping(ROUTE+"/{trip}/riders/{student}/mark")
    ResponseEntity<TransportRider> mark(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID route,
        @PathVariable UUID trip,@PathVariable UUID student,@Valid @RequestBody TransportRiderMark input) {
        return result(HttpStatus.OK,trips.mark(SchoolDirectory.subject(jwt),school,route,trip,student,input));
    }
    @GetMapping("/assigned-trip-capabilities")
    ResponseEntity<TransportTripCapabilities> assignedCapabilities(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school) {
        return result(HttpStatus.OK,trips.assignedCapabilities(SchoolDirectory.subject(jwt),school));
    }
    @GetMapping("/assigned-trip-routes")
    ResponseEntity<List<TransportTripRoute>> assignedRoutes(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @RequestParam(defaultValue="20") @Min(1) @Max(20) int limit,@RequestParam(required=false) UUID after) {
        return result(HttpStatus.OK,trips.assignedRoutes(SchoolDirectory.subject(jwt),school,limit,after));
    }
    @GetMapping(ASSIGNED_ROUTE)
    ResponseEntity<List<TransportTrip>> assignedList(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID route,@RequestParam LocalDate from,@RequestParam LocalDate to,
        @RequestParam(defaultValue="3") @Min(1) @Max(3) int limit) {
        return result(HttpStatus.OK,trips.assignedList(SchoolDirectory.subject(jwt),school,route,from,to,limit));
    }
    @GetMapping(ASSIGNED_ROUTE+"/{trip}")
    ResponseEntity<TransportTrip> assignedExact(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID route,@PathVariable UUID trip) {
        return result(HttpStatus.OK,trips.assignedExact(SchoolDirectory.subject(jwt),school,route,trip));
    }
    @PutMapping(path=ASSIGNED_ROUTE+"/{trip}/end",consumes="application/json",produces="application/json")
    ResponseEntity<TransportTrip> assignedEnd(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID route,@PathVariable UUID trip,@RequestBody AssignedTransportTripEnd input) {
        return result(HttpStatus.OK,trips.assignedEnd(SchoolDirectory.subject(jwt),school,route,trip,input.expectedRevision()));
    }
    private static <T> ResponseEntity<T> result(HttpStatus status,T body) {
        return ResponseEntity.status(status).cacheControl(CacheControl.noStore()).body(body);
    }
}
enum TransportTripDirection { PICKUP, DROP_OFF }
enum TransportStateChange { STARTED, ENDED, CANCELLED }
enum TransportRiderStatus { BOARDED, ABSENT, DROPPED_OFF }
record NewTransportTrip(@NotNull LocalDate serviceOn,@NotNull TransportTripDirection direction) {}
record TransportTripTransition(@NotNull TransportStateChange state,@NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision) {}
@JsonDeserialize(using=AssignedTransportTripEnd.Decoder.class)
record AssignedTransportTripEnd(long expectedRevision) {
    static final long MAX_PREVIOUS_REVISION=9007199254740990L;

    static final class Decoder extends JsonDeserializer<AssignedTransportTripEnd> {
        @Override public AssignedTransportTripEnd deserialize(JsonParser parser,DeserializationContext context) throws IOException {
            if(!parser.isExpectedStartObjectToken()||parser.nextToken()!=JsonToken.FIELD_NAME
                ||!"expectedRevision".equals(parser.currentName())||parser.nextToken()!=JsonToken.VALUE_NUMBER_INT)
                return context.reportInputMismatch(AssignedTransportTripEnd.class,"Expected an exact trip revision");
            var revision=parser.getBigIntegerValue();
            if(revision.signum()<0||revision.compareTo(java.math.BigInteger.valueOf(MAX_PREVIOUS_REVISION))>0
                ||parser.nextToken()!=JsonToken.END_OBJECT||parser.nextToken()!=null)
                return context.reportInputMismatch(AssignedTransportTripEnd.class,"Expected an exact trip revision");
            return new AssignedTransportTripEnd(revision.longValueExact());
        }
    }
}
record TransportRiderMark(@NotNull TransportRiderStatus mark,@NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision) {}
record TransportTrip(UUID id,LocalDate serviceOn,String direction,String state,long revision) {}
record TransportRider(UUID studentId,String studentName,String stopLabel,String mark,long revision) {}
record TransportTripCapabilities(boolean canRead,boolean canPlan,LocalDate schoolToday,String timezone) {}
record TransportTripRoute(UUID id,String code,String label,String state) {}
record TransportDay(LocalDate schoolToday,String timezone) {}
record ArchivedTransportTripRoute(UUID id,String label) {}
record TransportTripAccess(boolean broad,String routeState,OffsetDateTime grantStartedAt) {}
record TransportOperationTime(OffsetDateTime happenedAt,LocalDate schoolToday) {}

@Service
class TransportTripService {
    private static final String MANAGE="transport.trips.manage", SCOPED="transport.trips.assigned";
    private static final String TRIPS="select id,service_on,direction,state,revision from transport_trip where school_id=:school and route_id=:route";
    private static final String RIDERS="""
        select a.student_id,s.display_name as student_name,t.label as stop_label,a.mark,a.revision
        from transport_trip_rider a join student s on s.school_id=a.school_id and s.id=a.student_id
        join transport_stop t on t.school_id=a.school_id and t.route_id=a.route_id and t.id=a.stop_id
        where a.school_id=:school and a.route_id=:route and a.trip_id=:trip
        """;
    private static final String ASSIGNED_ROUTES="""
        select r.id,r.code,r.label,r.state from transport_route r
        join transport_supervisor_grant g on g.school_id=r.school_id and g.route_id=r.id
          and g.subject=:actor and g.revoked_at is null
        where r.school_id=:school and r.state='PUBLISHED'
        """;
    private final JdbcClient db;
    private final SchoolService schools;
    TransportTripService(JdbcClient db,SchoolService schools) { this.db=db; this.schools=schools; }

    @Transactional
    TransportTripCapabilities capabilities(String actor,UUID school) {
        boolean broad=scope(actor,school);
        if(!broad&&!db.sql("""
            select exists(select 1 from transport_supervisor_grant g
                join transport_route r on r.school_id=g.school_id and r.id=g.route_id and r.state='PUBLISHED'
                where g.school_id=:school and g.subject=:actor and g.revoked_at is null)
            """).param("school",school).param("actor",actor).query(Boolean.class).single()) throw forbidden();
        var day=db.sql("select (statement_timestamp() at time zone timezone)::date as school_today,timezone from school where id=:school and active")
            .param("school",school).query(TransportDay.class).optional().orElseThrow(TransportTripService::notFound);
        return new TransportTripCapabilities(true,broad,day.schoolToday(),day.timezone());
    }
    @Transactional
    List<TransportTripRoute> routes(String actor,UUID school,int limit,UUID after) {
        boolean broad=scope(actor,school);
        String permitted=broad?"""
            and (r.state='PUBLISHED' or (r.state='ARCHIVED' and exists(select 1 from transport_trip t
               where t.school_id=r.school_id and t.route_id=r.id)))
            """:"""
            and r.state='PUBLISHED' and exists(select 1 from transport_supervisor_grant g
                where g.school_id=r.school_id and g.route_id=r.id and g.subject=:actor and g.revoked_at is null)
            """;
        var q=db.sql("select r.id,r.code,r.label,r.state from transport_route r where r.school_id=:school "+permitted+
            (after==null?"":" and r.id>:after")+" order by r.id limit :limit").param("school",school).param("limit",limit);
        if(after!=null) q.param("after",after);
        if(!broad) q.param("actor",actor);
        return q.query(TransportTripRoute.class).list();
    }
    @Transactional
    List<ArchivedTransportTripRoute> archivedRoutes(String actor,UUID school,int limit,UUID after) {
        schools.scope(school);
        schools.require(actor,school,MANAGE);
        SchoolModuleService.lock(db,school,"transport",true);
        schools.require(actor,school,MANAGE);
        // Match the existing broad history eligibility, without its published or assigned branches.
        var q=db.sql("""
            select r.id,r.label from transport_route r
            where r.school_id=:school and r.state='ARCHIVED'
                and exists(select 1 from transport_trip t where t.school_id=r.school_id and t.route_id=r.id)
            """+(after==null?"":" and r.id>:after")+" order by r.id limit :limit")
            .param("school",school).param("limit",limit);
        if(after!=null) q.param("after",after);
        var archived=q.query(ArchivedTransportTripRoute.class).list();
        schools.require(actor,school,MANAGE);
        return archived;
    }
    @Transactional
    List<TransportTrip> list(String actor,UUID school,UUID route,LocalDate from,LocalDate to,int limit,UUID after) {
        var access=access(actor,school,route);
        if(to.isBefore(from)||java.time.temporal.ChronoUnit.DAYS.between(from,to)>31) throw invalid();
        var q=visibleTrips(db.sql(TRIPS+tripVisibility(access)+" and service_on between :from and :to"+
            (after==null?"":" and id>:after")+" order by id limit :limit"),school,route,access)
            .param("from",from).param("to",to).param("limit",limit);
        if(after!=null) q.param("after",after);
        return q.query(TransportTrip.class).list();
    }
    @Transactional
    TransportTrip exact(String actor,UUID school,UUID route,UUID trip) {
        var access=access(actor,school,route);
        var row=find(school,route,trip,false,access);
        recheck(actor,school,access);
        return row;
    }
    @Transactional
    TransportTrip create(String actor,UUID school,UUID route,NewTransportTrip input) {
        var scope=access(actor,school,route);
        if(!scope.broad()) throw forbidden();
        if(!scope.routeState().equals("PUBLISHED")) throw conflict();
        validatePlanningDay(input.serviceOn(),operationTime(school).schoolToday());
        UUID trip=UUID.randomUUID();
        if(route(db.sql("""
            insert into transport_trip(school_id,route_id,id,service_on,direction) values(:school,:route,:id,:day,:direction)
            on conflict do nothing
            """),school,route).param("id",trip).param("day",input.serviceOn()).param("direction",input.direction().name()).update()!=1)
            throw conflict();
        // A conflicting insert can also wait. Re-evaluate after that wait, and
        // roll back the proposed row if authority or the planning date changed.
        recheck(actor,school,scope);
        var when=operationTime(school);
        validatePlanningDay(input.serviceOn(),when.schoolToday());
        audit(actor,school,route,trip,"transport.trip.created",when.happenedAt());
        return find(school,route,trip,false,scope);
    }
    @Transactional
    List<TransportRider> riders(String actor,UUID school,UUID route,UUID trip,int limit,UUID after) {
        var access=access(actor,school,route);
        find(school,route,trip,false,access);
        recheck(actor,school,access);
        var q=route(db.sql(RIDERS+(after==null?"":" and a.student_id>:after")+" order by a.student_id limit :limit"),
            school,route).param("trip",trip).param("limit",limit);
        if(after!=null) q.param("after",after);
        return q.query(TransportRider.class).list();
    }
    @Transactional
    TransportTrip transition(String actor,UUID school,UUID route,UUID trip,TransportTripTransition input) {
        var scope=access(actor,school,route);
        var row=find(school,route,trip,true,scope);
        recheck(actor,school,scope);
        var when=operationTime(school);
        if(row.revision()!=input.expectedRevision()) throw conflict();
        switch(input.state()) {
            case STARTED -> {
                if(!row.state().equals("READY")||!when.schoolToday().equals(row.serviceOn())||!scope.routeState().equals("PUBLISHED"))
                    throw conflict();
                route(db.sql("""
                    insert into transport_trip_rider(school_id,route_id,trip_id,student_id,stop_id,assignment_id)
                    select a.school_id,a.route_id,:trip,a.student_id,a.stop_id,a.id from transport_assignment a
                    join transport_stop st on st.school_id=a.school_id and st.route_id=a.route_id and st.id=a.stop_id
                    where a.school_id=:school and a.route_id=:route and a.revoked_at is null and a.assigned_on<=:service
                      and (case when :direction='PICKUP' then st.pickup is not null else st.drop_off is not null end)
                      and exists(select 1 from student_placement p join academic_year y on y.school_id=p.school_id and y.id=p.year_id
                        where p.school_id=a.school_id and p.student_id=a.student_id and :service between y.starts_on and y.ends_on)
                    """),school,route).param("trip",trip).param("service",row.serviceOn()).param("direction",row.direction()).update();
            }
            case ENDED -> { if(!row.state().equals("STARTED")) throw conflict(); }
            case CANCELLED -> {
                if(!scope.broad()) throw forbidden();
                if(!row.state().equals("READY")&&!row.state().equals("STARTED")) throw conflict();
            }
        }
        route(db.sql("""
            update transport_trip set state=:state,revision=revision+1,
             started_at=case when :state='STARTED' then cast(:when as timestamptz) else started_at end,
             closed_at=case when :state in ('ENDED','CANCELLED') then greatest(cast(:when as timestamptz),started_at) else null end
            where school_id=:school and route_id=:route and id=:trip
            """),school,route).param("trip",trip).param("state",input.state().name()).param("when",when.happenedAt()).update();
        audit(actor,school,route,trip,"transport.trip."+input.state().name().toLowerCase(java.util.Locale.ROOT),when.happenedAt());
        return find(school,route,trip,false,scope);
    }
    @Transactional
    TransportRider mark(String actor,UUID school,UUID route,UUID trip,UUID student,TransportRiderMark input) {
        var access=access(actor,school,route);
        var row=find(school,route,trip,true,access);
        recheck(actor,school,access);
        if(!row.state().equals("STARTED")) throw conflict();
        var current=one(school,route,trip,student);
        if(current.revision()!=input.expectedRevision()) throw conflict();
        if((input.mark()==TransportRiderStatus.DROPPED_OFF&&!row.direction().equals("DROP_OFF"))||
           (input.mark()==TransportRiderStatus.BOARDED&&!row.direction().equals("PICKUP"))) throw conflict();
        if(current.mark().equals(input.mark().name())) return current;
        route(db.sql("""
            update transport_trip_rider set mark=:mark,revision=revision+1
            where school_id=:school and route_id=:route and trip_id=:trip and student_id=:student
            """),school,route).param("trip",trip).param("student",student).param("mark",input.mark().name()).update();
        audit(actor,school,trip,student,"transport.trip.rider_marked",operationTime(school).happenedAt());
        return one(school,route,trip,student);
    }
    // This lane never calls the generic capability/access/transition methods: granting
    // manager access between checks must not make an assigned request use that branch.
    @Transactional
    TransportTripCapabilities assignedCapabilities(String actor,UUID school) {
        beginAssigned(actor,school);
        if(lockedAssignedRoutes(actor,school,1,null).isEmpty()) throw forbidden();
        var day=db.sql("select (clock_timestamp() at time zone timezone)::date as school_today,timezone from school where id=:school and active")
            .param("school",school).query(TransportDay.class).optional().orElseThrow(TransportTripService::notFound);
        recheckAssigned(actor,school);
        return new TransportTripCapabilities(true,false,day.schoolToday(),day.timezone());
    }
    @Transactional
    List<TransportTripRoute> assignedRoutes(String actor,UUID school,int limit,UUID after) {
        beginAssigned(actor,school);
        var rows=lockedAssignedRoutes(actor,school,limit,after);
        if(rows.isEmpty()&&(after==null||lockedAssignedRoutes(actor,school,1,null).isEmpty())) throw forbidden();
        recheckAssigned(actor,school);
        return rows;
    }
    @Transactional
    List<TransportTrip> assignedList(String actor,UUID school,UUID route,LocalDate from,LocalDate to,int limit) {
        var narrow=assignedAccess(actor,school,route);
        if(!from.equals(to)||!from.equals(operationTime(school).schoolToday())) throw invalid();
        var rows=visibleTrips(db.sql(TRIPS+tripVisibility(narrow)+" and service_on=:day order by id limit :limit for share"),
            school,route,narrow).param("day",from).param("limit",limit).query(TransportTrip.class).list();
        recheckAssigned(actor,school);
        if(!from.equals(operationTime(school).schoolToday())) throw invalid();
        return rows;
    }
    @Transactional
    TransportTrip assignedExact(String actor,UUID school,UUID route,UUID trip) {
        var narrow=assignedAccess(actor,school,route);
        var row=find(school,route,trip,false,narrow);
        recheckAssigned(actor,school);
        if(!row.serviceOn().equals(operationTime(school).schoolToday())) throw notFound();
        return row;
    }
    @Transactional
    TransportTrip assignedEnd(String actor,UUID school,UUID route,UUID trip,long expectedRevision) {
        var narrow=assignedAccess(actor,school,route);
        var row=find(school,route,trip,true,narrow);
        recheckAssigned(actor,school);
        var when=operationTime(school);
        if(!row.serviceOn().equals(when.schoolToday())) throw notFound();
        if(!row.state().equals("STARTED")||row.revision()!=expectedRevision) throw conflict();
        // Exact locked trip, transition and revision. No rider read/write or other state change.
        if(route(db.sql("""
            update transport_trip set state='ENDED',revision=revision+1,
              closed_at=greatest(cast(:when as timestamptz),started_at)
            where school_id=:school and route_id=:route and id=:trip and state='STARTED' and revision=:revision
            """),school,route).param("trip",trip).param("when",when.happenedAt()).param("revision",expectedRevision).update()!=1)
            throw conflict();
        recheckAssigned(actor,school);
        if(!row.serviceOn().equals(operationTime(school).schoolToday())) throw notFound();
        audit(actor,school,route,trip,"transport.trip.ended",when.happenedAt());
        var ended=find(school,route,trip,false,narrow);
        recheckAssigned(actor,school);
        return ended;
    }
    private List<TransportTripRoute> lockedAssignedRoutes(String actor,UUID school,int limit,UUID after) {
        var q=db.sql(ASSIGNED_ROUTES+(after==null?"":" and r.id>:after")+" order by r.id limit :limit for share of r,g")
            .param("school",school).param("actor",actor).param("limit",limit);
        if(after!=null) q.param("after",after);
        return q.query(TransportTripRoute.class).list();
    }
    private TransportTripAccess assignedAccess(String actor,UUID school,UUID route) {
        beginAssigned(actor,school);
        // The route and the exact live grant stay share-locked; revoke/regrant and
        // route state writes cannot swap its epoch before readback or audit.
        var access=route(db.sql("""
            select false as broad,r.state as route_state,g.created_at as grant_started_at
            from transport_route r
            join transport_supervisor_grant g on g.school_id=r.school_id and g.route_id=r.id
              and g.subject=:actor and g.revoked_at is null
            where r.school_id=:school and r.id=:route and r.state='PUBLISHED'
            for share of r,g
            """),school,route).param("actor",actor).query(TransportTripAccess.class).optional()
            .orElseThrow(TransportTripService::notFound);
        recheckAssigned(actor,school);
        return access;
    }
    private void beginAssigned(String actor,UUID school) {
        schools.scope(school);
        SchoolModuleService.lock(db,school,"transport",true);
        recheckAssigned(actor,school);
    }
    private void recheckAssigned(String actor,UUID school) {
        if(schools.hasPermission(actor,school,MANAGE)||!schools.hasPermission(actor,school,SCOPED)) throw forbidden();
    }
    private TransportTripAccess access(String actor,UUID school,UUID route) {
        boolean broad=scope(actor,school);
        var q=route(db.sql("""
            select :broad as broad,r.state as route_state,
            """+(broad?" cast(null as timestamptz)":" g.created_at")+"""
             as grant_started_at from transport_route r join school s on s.id=r.school_id and s.active
            """+(broad?"":" join transport_supervisor_grant g on g.school_id=r.school_id and g.route_id=r.id and g.subject=:actor and g.revoked_at is null ")+
            " where r.school_id=:school and r.id=:route"+(broad?" and r.state in ('PUBLISHED','ARCHIVED') for share of r"
                :" and r.state='PUBLISHED' for share of r,g")),school,route).param("broad",broad);
        if(!broad) q.param("actor",actor);
        var access=q.query(TransportTripAccess.class).optional().orElseThrow(TransportTripService::notFound);
        recheck(actor,school,access);
        return access;
    }
    private boolean scope(String actor,UUID school) {
        schools.scope(school);
        SchoolModuleService.lock(db,school,"transport",true);
        boolean broad=schools.hasPermission(actor,school,MANAGE);
        if(!broad&&!schools.hasPermission(actor,school,SCOPED)) throw forbidden();
        return broad;
    }
    private void recheck(String actor,UUID school,TransportTripAccess access) {
        // Never upgrade a scoped request or fall back from a lost broad grant.
        // This rechecks after waits; role administration has no shared lock here.
        schools.require(actor,school,access.broad()?MANAGE:SCOPED);
    }
    private static String tripVisibility(TransportTripAccess access) {
        // READY has no rider snapshot. Exact grant row stays locked through
        // the request, so revocation/regrant cannot retain historical access.
        return access.broad()?"":" and (state='READY' or started_at>=:grantStartedAt)";
    }
    private static JdbcClient.StatementSpec visibleTrips(JdbcClient.StatementSpec q,UUID school,UUID route,TransportTripAccess access) {
        route(q,school,route);
        if(!access.broad()) q.param("grantStartedAt",access.grantStartedAt());
        return q;
    }
    private TransportTrip find(UUID school,UUID route,UUID trip,boolean write,TransportTripAccess access) {
        return visibleTrips(db.sql(TRIPS+" and id=:id"+tripVisibility(access)+(write?" for update":" for share")),school,route,access)
            .param("id",trip).query(TransportTrip.class).optional().orElseThrow(TransportTripService::notFound);
    }
    private TransportOperationTime operationTime(UUID school) {
        return db.sql("""
            select op.happened_at,(op.happened_at at time zone s.timezone)::date as school_today
            from school s cross join (select clock_timestamp() as happened_at) op where s.id=:school and s.active
            """).param("school",school).query(TransportOperationTime.class).optional().orElseThrow(TransportTripService::notFound);
    }
    private static void validatePlanningDay(LocalDate planned,LocalDate today) {
        if(planned.isBefore(today)||planned.isAfter(today.plusDays(90))) throw invalid();
    }
    private TransportRider one(UUID school,UUID route,UUID trip,UUID student) {
        return route(db.sql(RIDERS+" and a.student_id=:student"),school,route).param("trip",trip).param("student",student)
            .query(TransportRider.class).optional().orElseThrow(TransportTripService::notFound);
    }
    private static JdbcClient.StatementSpec route(JdbcClient.StatementSpec q,UUID school,UUID route) {
        return q.param("school",school).param("route",route);
    }
    private void audit(String actor,UUID school,UUID scope,UUID record,String action,OffsetDateTime when) {
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id,occurred_at)
            values(:audit,:school,:actor,:action,:record,:scope,:when)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor)
            .param("action",action).param("record",record).param("scope",scope).param("when",when).update();
    }
    private static ResponseStatusException invalid() { return new ResponseStatusException(HttpStatus.BAD_REQUEST); }
    private static ResponseStatusException forbidden() { return new ResponseStatusException(HttpStatus.FORBIDDEN); }
    private static ResponseStatusException conflict() { return new ResponseStatusException(HttpStatus.CONFLICT); }
    private static ResponseStatusException notFound() { return new ResponseStatusException(HttpStatus.NOT_FOUND); }
}
