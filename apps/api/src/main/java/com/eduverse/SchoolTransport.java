package com.eduverse;

import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import java.util.List;
import java.util.Locale;
import java.util.UUID;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Isolation;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/v1/schools/{school}/transport")
class SchoolTransport {
    private final SchoolTransportService transport;
    SchoolTransport(SchoolTransportService transport) { this.transport=transport; }
    @GetMapping("/route-capabilities")
    ResponseEntity<TransportRouteCapabilities> capabilities(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,HttpServletRequest request) {
        return result(HttpStatus.OK,transport.capabilities(SchoolDirectory.subject(jwt),school,assignedOnly(request)));
    }
    @GetMapping("/routes")
    ResponseEntity<List<TransportRoute>> list(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @RequestParam(defaultValue="40") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after,
        HttpServletRequest request) {
        return result(HttpStatus.OK,transport.list(SchoolDirectory.subject(jwt),school,limit,after,assignedOnly(request)));
    }
    @GetMapping("/routes/{route}")
    ResponseEntity<TransportRouteDetail> detail(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID route,
        HttpServletRequest request) {
        return result(HttpStatus.OK,transport.detail(SchoolDirectory.subject(jwt),school,route,assignedOnly(request)));
    }
    @PostMapping("/routes")
    ResponseEntity<TransportRoute> create(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@Valid @RequestBody NewTransportRoute input) {
        return result(HttpStatus.CREATED,transport.create(SchoolDirectory.subject(jwt),school,input));
    }
    @PutMapping("/routes/{route}/draft")
    ResponseEntity<TransportRoute> rename(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID route,
        @Valid @RequestBody RenameTransportRoute input) {
        return result(HttpStatus.OK,transport.rename(SchoolDirectory.subject(jwt),school,route,input));
    }
    @PostMapping("/routes/{route}/stops")
    ResponseEntity<TransportStop> append(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID route,
        @Valid @RequestBody SaveTransportStop input) {
        return result(HttpStatus.CREATED,transport.stop(SchoolDirectory.subject(jwt),school,route,null,input));
    }
    @PutMapping("/routes/{route}/stops/{stop}")
    ResponseEntity<TransportStop> update(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID route,
        @PathVariable UUID stop,@Valid @RequestBody SaveTransportStop input) {
        return result(HttpStatus.OK,transport.stop(SchoolDirectory.subject(jwt),school,route,stop,input));
    }
    @PutMapping("/routes/{route}/publication")
    ResponseEntity<TransportRoute> publish(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID route,
        @Valid @RequestBody TransportPublication input) {
        return result(HttpStatus.OK,transport.transition(SchoolDirectory.subject(jwt),school,route,input));
    }
    private static boolean assignedOnly(HttpServletRequest request) {
        String[] values=request.getParameterValues("assignedOnly");
        if(values==null) return false;
        if(values.length!=1) throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        return switch(values[0]) {
            case "true" -> true;
            case "false" -> false;
            default -> throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        };
    }
    private static <T> ResponseEntity<T> result(HttpStatus status,T body) {
        return ResponseEntity.status(status).cacheControl(CacheControl.noStore()).body(body);
    }
}
record TransportRouteCapabilities(boolean canRead,boolean canManage,String timezone) {}
record TransportRoute(UUID id,String code,String label,String state,long revision) {}
record TransportRouteDetail(TransportRoute route,List<TransportStop> stops) {}
record TransportStop(UUID id,int position,String label,String pickup,String dropOff) {}
record NewTransportRoute(@NotBlank @Size(max=30) String code,@NotBlank @Size(max=120) String label) {}
record RenameTransportRoute(@NotBlank @Size(max=120) String label,@NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision) {}
record SaveTransportStop(@NotBlank @Size(max=120) String label,
    @Pattern(regexp="^(?:[01][0-9]|2[0-3]):[0-5][0-9]$") String pickup,
    @Pattern(regexp="^(?:[01][0-9]|2[0-3]):[0-5][0-9]$") String dropOff,
    @NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision) {}
enum TransportTargetState { PUBLISHED, ARCHIVED }
record TransportPublication(@NotNull TransportTargetState state,@NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision) {}

@Service
class SchoolTransportService {
    private static final String MANAGE="transport.routes.manage", READ="transport.routes.read",
        ASSIGNED=TransportSupervisorService.SCOPED;
    private static final String ROUTES="select id,code,label,state,revision from transport_route where school_id=:school";
    private static final String STOP_VIEW="id,position,label,to_char(date '2000-01-01'+pickup,'HH24:MI') as pickup,to_char(date '2000-01-01'+drop_off,'HH24:MI') as drop_off";
    private final JdbcClient db;
    private final SchoolService schools;
    SchoolTransportService(JdbcClient db,SchoolService schools) { this.db=db; this.schools=schools; }

    @Transactional
    TransportRouteCapabilities capabilities(String actor,UUID school,boolean assignedOnly) {
        String initialPermission=readBranch(actor,school,assignedOnly);
        if(initialPermission.equals(ASSIGNED)) {
            if(!db.sql("""
                select exists(select 1 from transport_supervisor_grant g
                    join transport_route r on r.school_id=g.school_id and r.id=g.route_id and r.state='PUBLISHED'
                    where g.school_id=:school and g.subject=:actor and g.revoked_at is null)
                """).param("school",school).param("actor",actor).query(Boolean.class).single())
                throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        }
        String timezone=db.sql("select timezone from school where id=:school and active")
            .param("school",school).query(String.class).optional().orElseThrow(SchoolTransportService::notFound);
        if(assignedOnly) schools.require(actor,school,initialPermission);
        return new TransportRouteCapabilities(true,initialPermission.equals(MANAGE),timezone);
    }
    @Transactional
    List<TransportRoute> list(String actor,UUID school,int limit,UUID after,boolean assignedOnly) {
        String initialPermission=readBranch(actor,school,assignedOnly);
        boolean manage=initialPermission.equals(MANAGE), scoped=initialPermission.equals(ASSIGNED);
        String grants=scoped?"""
             and exists(select 1 from transport_supervisor_grant g
                where g.school_id=transport_route.school_id and g.route_id=transport_route.id
                  and g.subject=:actor and g.revoked_at is null)
            """:"";
        var q=db.sql(ROUTES+(manage?"":" and state='PUBLISHED'")+grants+(after==null?"":" and id>:after")+
            " order by id limit :limit").param("school",school).param("limit",limit);
        if(scoped) q.param("actor",actor);
        if(after!=null) q.param("after",after);
        var rows=q.query(TransportRoute.class).list();
        if(assignedOnly) schools.require(actor,school,initialPermission);
        return rows;
    }
    @Transactional
    TransportRouteDetail detail(String actor,UUID school,UUID route,boolean assignedOnly) {
        String initialPermission=readBranch(actor,school,assignedOnly);
        TransportRoute row;
        if(initialPermission.equals(ASSIGNED)) {
            row=db.sql("""
                select r.id,r.code,r.label,r.state,r.revision
                from transport_route r join transport_supervisor_grant g on g.school_id=r.school_id and g.route_id=r.id
                where r.school_id=:school and r.id=:route and r.state='PUBLISHED'
                  and g.subject=:actor and g.revoked_at is null for share of r,g
                """).param("school",school).param("route",route).param("actor",actor).query(TransportRoute.class).optional()
                .orElseThrow(SchoolTransportService::notFound);
        } else row=find(school,route,initialPermission.equals(MANAGE),false);
        // The route/grant lock can wait behind other work. Prove the same branch
        // against current membership and role permissions, never a new/broader one.
        schools.require(actor,school,initialPermission);
        var stops=db.sql("select "+STOP_VIEW+" from transport_stop where school_id=:school and route_id=:route order by position")
            .param("school",school).param("route",route).query(TransportStop.class).list();
        schools.require(actor,school,initialPermission);
        return new TransportRouteDetail(row,stops);
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    TransportRoute create(String actor,UUID school,NewTransportRoute input) {
        broadAccess(actor,school,true);
        if(!input.code().strip().matches("^[A-Za-z0-9][A-Za-z0-9_-]{0,29}$")) throw invalid();
        UUID route=UUID.randomUUID();
        String code=input.code().strip().toUpperCase(Locale.ROOT),name=label(input.label());
        int created=db.sql("""
            insert into transport_route(school_id,id,code,label) values(:school,:route,:code,:label) on conflict do nothing
            """).param("school",school).param("route",route).param("code",code)
            .param("label",name).update();
        // Reprove only the original exact write authority at transactional
        // boundaries. Any denial aborts this transaction and its audit.
        broadAccess(actor,school,true);
        if(created!=1) throw conflict();
        audit(actor,school,route,null,"transport.route.created");
        broadAccess(actor,school,true);
        var receipt=find(school,route,true,false);
        broadAccess(actor,school,true);
        if(!receipt.id().equals(route)||!receipt.code().equals(code)||!receipt.label().equals(name)||
            !receipt.state().equals("DRAFT")||receipt.revision()!=0) throw conflict();
        return receipt;
    }
    @Transactional
    TransportRoute rename(String actor,UUID school,UUID route,RenameTransportRoute input) {
        draft(actor,school,route,input.expectedRevision());
        db.sql("update transport_route set label=:label,revision=revision+1 where school_id=:school and id=:route")
            .param("school",school).param("route",route).param("label",label(input.label())).update();
        audit(actor,school,route,null,"transport.route.updated");
        return find(school,route,true,false);
    }
    @Transactional
    TransportStop stop(String actor,UUID school,UUID route,UUID stop,SaveTransportStop input) {
        draft(actor,school,route,input.expectedRevision());
        if(input.pickup()==null&&input.dropOff()==null) throw invalid();
        UUID id=stop==null?UUID.randomUUID():stop;
        String values="label=:label,pickup=cast(:pickup as time),drop_off=cast(:drop as time)";
        JdbcClient.StatementSpec change;
        if(stop==null) {
            int pos=db.sql("""
                select coalesce(max(position),0)+1 from transport_stop where school_id=:school and route_id=:route
                """).param("school",school).param("route",route).query(Integer.class).single();
            if(pos>80) throw conflict();
            change=db.sql("""
                insert into transport_stop(school_id,route_id,id,position,label,pickup,drop_off)
                values(:school,:route,:stop,:pos,:label,cast(:pickup as time),cast(:drop as time)) returning
                """+STOP_VIEW).param("pos",pos);
        } else {
            change=db.sql("update transport_stop set "+values+
                " where school_id=:school and route_id=:route and id=:stop returning "+STOP_VIEW);
        }
        var saved=change.param("school",school).param("route",route).param("stop",id).param("label",label(input.label()))
            .param("pickup",input.pickup()).param("drop",input.dropOff()).query(TransportStop.class).optional()
            .orElseThrow(SchoolTransportService::notFound);
        db.sql("update transport_route set revision=revision+1 where school_id=:school and id=:route")
            .param("school",school).param("route",route).update();
        audit(actor,school,route,id,stop==null?"transport.stop.created":"transport.stop.updated");
        return saved;
    }
    @Transactional
    TransportRoute transition(String actor,UUID school,UUID route,TransportPublication input) {
        broadAccess(actor,school,true);
        var current=find(school,route,true,true);
        schools.require(actor,school,MANAGE);
        if(current.revision()!=input.expectedRevision()) throw conflict();
        boolean publish=input.state()==TransportTargetState.PUBLISHED;
        if(publish?!current.state().equals("DRAFT"):!current.state().equals("PUBLISHED")) throw conflict();
        if(publish) {
            boolean hasStops=db.sql("select exists(select 1 from transport_stop where school_id=:school and route_id=:route)")
                .param("school",school).param("route",route).query(Boolean.class).single();
            if(!hasStops) throw conflict();
        } else if(db.sql("""
            select exists(select 1 from transport_assignment where school_id=:school and route_id=:route and revoked_at is null)
                or exists(select 1 from transport_trip where school_id=:school and route_id=:route and state in ('READY','STARTED'))
            """).param("school",school).param("route",route).query(Boolean.class).single()) throw conflict();
        db.sql("update transport_route set state=:state,revision=revision+1 where school_id=:school and id=:route")
            .param("school",school).param("route",route).param("state",input.state().name()).update();
        audit(actor,school,route,null,publish?"transport.route.published":"transport.route.archived");
        return find(school,route,true,false);
    }
    private void draft(String actor,UUID school,UUID route,long revision) {
        broadAccess(actor,school,true);
        var row=find(school,route,true,true);
        schools.require(actor,school,MANAGE);
        if(!row.state().equals("DRAFT")||row.revision()!=revision) throw conflict();
    }
    private TransportRoute find(UUID school,UUID route,boolean manage,boolean lock) {
        return db.sql(ROUTES+" and id=:route"+(manage?"":" and state='PUBLISHED'")+(lock?" for update":" for share"))
            .param("school",school).param("route",route).query(TransportRoute.class).optional()
            .orElseThrow(SchoolTransportService::notFound);
    }
    private boolean broadAccess(String actor,UUID school,boolean write) {
        schools.scope(school);
        SchoolModuleService.lock(db,school,"transport",true);
        boolean manage=schools.hasPermission(actor,school,MANAGE);
        if(!manage&&write) throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        return manage;
    }
    private String readBranch(String actor,UUID school,boolean assignedOnly) {
        if(assignedOnly) {
            schools.scope(school);
            SchoolModuleService.lock(db,school,"transport",true);
        } else {
            if(broadAccess(actor,school,false)) return MANAGE;
            if(schools.hasPermission(actor,school,READ)) return READ;
        }
        schools.require(actor,school,ASSIGNED);
        return ASSIGNED;
    }
    private static String label(String input) {
        String value=input.strip();
        if(value.isEmpty()||value.codePoints().anyMatch(Character::isISOControl)) throw invalid();
        return value;
    }
    private void audit(String actor,UUID school,UUID route,UUID exact,String action) {
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id)
            values(:audit,:school,:actor,:action,:resource,:target)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor).param("action",action)
            .param("resource",exact==null?route:exact).param("target",exact==null?null:route).update();
    }
    private static ResponseStatusException invalid() { return new ResponseStatusException(HttpStatus.BAD_REQUEST); }
    private static ResponseStatusException conflict() { return new ResponseStatusException(HttpStatus.CONFLICT); }
    private static ResponseStatusException notFound() { return new ResponseStatusException(HttpStatus.NOT_FOUND); }
}
