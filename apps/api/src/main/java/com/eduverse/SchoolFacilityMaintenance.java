package com.eduverse;

import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import java.time.OffsetDateTime;
import java.util.List;
import java.util.Optional;
import java.util.Set;
import java.util.UUID;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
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
@RequestMapping("/api/v1/schools/{school}/facilities")
class SchoolFacilityMaintenance {
    private static final String ROOM="/categories/{category}/items/{facility}/maintenance";
    private static final String OWN=ROOM+"/my-requests", QUEUE=ROOM+"/requests";
    private static final Set<String> KINDS=Set.of("LIGHTING","PLUMBING","HVAC","EQUIPMENT","FURNISHINGS","SURFACE","OTHER");
    private static final Set<String> TRIAGE=Set.of("TRIAGED","IN_PROGRESS","RESOLVED","DECLINED");
    private final SchoolFacilityMaintenanceService service;
    SchoolFacilityMaintenance(SchoolFacilityMaintenanceService service){this.service=service;}

    @GetMapping("/maintenance/capabilities")
    ResponseEntity<FacilityMaintenanceCapabilities> capabilities(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school) {
        return ok(service.capabilities(SchoolDirectory.subject(jwt),school));
    }
    @GetMapping(OWN)
    ResponseEntity<List<FacilityMaintenanceRequest>> own(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID category,
        @PathVariable UUID facility,@RequestParam(defaultValue="30") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return ok(service.list(SchoolDirectory.subject(jwt),school,category,facility,true,limit,after));
    }
    @GetMapping(OWN+"/{request}")
    ResponseEntity<FacilityMaintenanceRequest> ownExact(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID category,
        @PathVariable UUID facility,@PathVariable UUID request) {
        return ok(service.read(SchoolDirectory.subject(jwt),school,category,facility,request,true));
    }
    @PostMapping(OWN)
    ResponseEntity<FacilityMaintenanceReceipt> report(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID category,
        @PathVariable UUID facility,@RequestBody FacilityInput input) {
        var exact=reportFields(input);
        var result=service.report(SchoolDirectory.subject(jwt),school,category,facility,exact.kind(),exact.summary(),exact.operation());
        return ResponseEntity.status(result.created()?HttpStatus.CREATED:HttpStatus.OK).cacheControl(CacheControl.noStore()).body(result.receipt());
    }
    @PostMapping(value=OWN+"/recorded-observation",consumes=MediaType.APPLICATION_JSON_VALUE)
    ResponseEntity<FacilityMaintenanceReceipt> recordedObservation(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID category,@PathVariable UUID facility,@RequestBody FacilityInput input,HttpServletRequest request) {
        if(request.getQueryString()!=null||!request.getParameterMap().isEmpty())
            return ResponseEntity.badRequest().cacheControl(CacheControl.noStore()).build();
        var exact=reportFields(input);
        return service.recordedObservation(SchoolDirectory.subject(jwt),school,category,facility,exact.kind(),exact.summary(),exact.operation())
            .map(SchoolFacilityMaintenance::ok).orElseGet(()->ResponseEntity.notFound().cacheControl(CacheControl.noStore()).build());
    }
    private record ReportFields(String kind,String summary,UUID operation){}
    private static ReportFields reportFields(FacilityInput input){
        input.exact("kind","summary","operationId");
        var kind=input.string("kind");
        String summary=input.text("summary");
        // Same existing single plain issue line and canonical operation rules.
        if(!KINDS.contains(kind)||input.string("summary").codePoints().anyMatch(c->Character.getType(c)==Character.FORMAT
            ||Character.getType(c)==Character.LINE_SEPARATOR||Character.getType(c)==Character.PARAGRAPH_SEPARATOR))
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        return new ReportFields(kind,summary,input.operation());
    }
    @PutMapping(OWN+"/{request}/cancellation")
    ResponseEntity<FacilityMaintenanceReceipt> cancel(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID category,
        @PathVariable UUID facility,@PathVariable UUID request,@RequestBody FacilityInput input) {
        input.exact("expectedRevision");
        return ok(service.change(SchoolDirectory.subject(jwt),school,category,facility,request,true,"CANCELLED",input.revision()));
    }
    @GetMapping(QUEUE)
    ResponseEntity<List<FacilityMaintenanceRequest>> queue(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID category,
        @PathVariable UUID facility,@RequestParam(defaultValue="30") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return ok(service.list(SchoolDirectory.subject(jwt),school,category,facility,false,limit,after));
    }
    @GetMapping(QUEUE+"/{request}")
    ResponseEntity<FacilityMaintenanceRequest> queueExact(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID category,
        @PathVariable UUID facility,@PathVariable UUID request) {
        return ok(service.read(SchoolDirectory.subject(jwt),school,category,facility,request,false));
    }
    @PutMapping(QUEUE+"/{request}/state")
    ResponseEntity<FacilityMaintenanceReceipt> triage(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID category,
        @PathVariable UUID facility,@PathVariable UUID request,@RequestBody FacilityInput input) {
        input.exact("state","expectedRevision");
        var state=input.string("state");
        if(!TRIAGE.contains(state))throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        return ok(service.change(SchoolDirectory.subject(jwt),school,category,facility,request,false,state,input.revision()));
    }
    private static <T> ResponseEntity<T> ok(T body){return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(body);}
}

record FacilityMaintenanceCapabilities(boolean canReport,boolean canRead,boolean canManage) {}
record FacilityMaintenanceRequest(UUID id,String kind,String summary,String state,long revision,OffsetDateTime reportedAt,OffsetDateTime changedAt) {}
record FacilityMaintenanceReceipt(UUID id,String state,long revision) {}
record FacilityMaintenanceReplay(UUID id,boolean matches) {}
record FacilityMaintenanceResult(FacilityMaintenanceReceipt receipt,boolean created) {}

@Service
class SchoolFacilityMaintenanceService {
    private static final String REPORT="facilities.maintenance.report", READ="facilities.maintenance.read", MANAGE="facilities.maintenance.manage";
    private static final String ROOM=" where school_id=:school and category_id=:category and facility_id=:facility";
    private static final String ENTRIES=" from school_facility_maintenance"+ROOM;
    private static final String EXACT=" and id=:request";
    private static final String OWN=" and reporter_subject=:actor";
    private static final String FIELDS="id,kind,summary,state,revision,reported_at,changed_at";
    private static final String RECEIPT="id,state,revision";
    private final JdbcClient db;
    private final SchoolService schools;
    SchoolFacilityMaintenanceService(JdbcClient db,SchoolService schools){this.db=db;this.schools=schools;}

    @Transactional
    FacilityMaintenanceCapabilities capabilities(String actor,UUID school) {
        scope(school);
        boolean report=schools.hasPermission(actor,school,REPORT),read=schools.hasPermission(actor,school,READ),manage=schools.hasPermission(actor,school,MANAGE);
        if(!report&&!read&&!manage)throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        return new FacilityMaintenanceCapabilities(report,read,manage);
    }
    @Transactional
    List<FacilityMaintenanceRequest> list(String actor,UUID school,UUID category,UUID facility,boolean own,int limit,UUID after) {
        access(actor,school,own?REPORT:READ);
        facility(school,category,facility,false);
        var query=room(db.sql("select "+FIELDS+ENTRIES+(own?OWN:"")+(after==null?"":" and id>:after")+" order by id limit :limit"),
            school,category,facility).param("limit",limit);
        if(own)query.param("actor",actor);
        if(after!=null)query.param("after",after);
        return query.query(FacilityMaintenanceRequest.class).list();
    }
    @Transactional
    FacilityMaintenanceRequest read(String actor,UUID school,UUID category,UUID facility,UUID request,boolean own) {
        access(actor,school,own?REPORT:READ);
        var query=room(db.sql("select "+FIELDS+ENTRIES+EXACT+(own?OWN:"")),school,category,facility).param("request",request);
        if(own)query.param("actor",actor);
        return query.query(FacilityMaintenanceRequest.class).optional().orElseThrow(SchoolFacilityMaintenanceService::notFound);
    }
    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    Optional<FacilityMaintenanceReceipt> recordedObservation(String actor,UUID school,UUID category,UUID facility,
            String kind,String summary,UUID operation){
        if(actor==null||actor.isBlank()||actor.length()>255||
            actor.codePoints().anyMatch(cp->cp==0||Character.getType(cp)==Character.SURROGATE))
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED);
        access(actor,school,REPORT);
        var observed=recordedReceipt(actor,school,category,facility,kind,summary,operation);
        schools.require(actor,school,REPORT);
        // No wait on an uncommitted insert, reservation, side effect, or
        // permission to retry: absence/mismatch are one generic observation.
        return observed;
    }
    private Optional<FacilityMaintenanceReceipt> recordedReceipt(String actor,UUID school,UUID category,UUID facility,
            String kind,String summary,UUID operation){
        return room(db.sql("select "+RECEIPT+ENTRIES+OWN+
            " and operation_id=:operation and kind=:kind and summary=:summary"),school,category,facility)
            .param("actor",actor).param("operation",operation).param("kind",kind).param("summary",summary)
            .query(FacilityMaintenanceReceipt.class).optional();
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    FacilityMaintenanceResult report(String actor,UUID school,UUID category,UUID facility,String kind,String summary,UUID operation) {
        access(actor,school,REPORT);
        // Only new reports briefly share the V66 facility lock, to serialize
        // creation with retirement. Updates never ask for the parent after an entry.
        var roomState=facility(school,category,facility,true);
        schools.require(actor,school,REPORT);
        var prior=room(db.sql("select id,(reporter_subject=:actor and kind=:kind and summary=:summary) matches"+
            ENTRIES+" and operation_id=:operation"),school,category,facility)
            .param("actor",actor).param("kind",kind).param("summary",summary).param("operation",operation)
            .query(FacilityMaintenanceReplay.class).optional();
        if(prior.isPresent()){
            schools.require(actor,school,REPORT);
            return replay(prior.get());
        }
        if(roomState.equals("RETIRED"))throw conflict();
        var saved=room(db.sql("""
            insert into school_facility_maintenance(school_id,category_id,facility_id,id,operation_id,reporter_subject,
              kind,summary,reported_at,changed_at)
            select :school,:category,:facility,:id,:operation,:actor,:kind,:summary,t.now_at,t.now_at
            from (select clock_timestamp() now_at)t
            on conflict(school_id,category_id,facility_id,operation_id) do nothing
            returning id,state,revision
            """),school,category,facility).param("id",UUID.randomUUID()).param("operation",operation)
            .param("actor",actor).param("kind",kind).param("summary",summary).query(FacilityMaintenanceReceipt.class).optional();
        schools.require(actor,school,REPORT);
        if(saved.isEmpty()) {
            // SELECT is a fresh statement at READ COMMITTED after the unique-key
            // conflict releases; exact concurrent retries must not duplicate rows.
            var concurrent=room(db.sql("select id,(reporter_subject=:actor and kind=:kind and summary=:summary) matches"+
                ENTRIES+" and operation_id=:operation"),school,category,facility)
                .param("actor",actor).param("kind",kind).param("summary",summary).param("operation",operation)
                .query(FacilityMaintenanceReplay.class).optional().orElseThrow(SchoolFacilityMaintenanceService::conflict);
            schools.require(actor,school,REPORT);
            return replay(concurrent);
        }
        audit(actor,school,facility,saved.get().id(),"facility.maintenance.reported");
        schools.require(actor,school,REPORT);
        var recorded=recordedReceipt(actor,school,category,facility,kind,summary,operation)
            .orElseThrow(SchoolFacilityMaintenanceService::conflict);
        schools.require(actor,school,REPORT);
        if(!recorded.equals(saved.get())||!recorded.state().equals("OPEN")||recorded.revision()!=0)throw conflict();
        return new FacilityMaintenanceResult(recorded,true);
    }
    @Transactional
    FacilityMaintenanceReceipt change(String actor,UUID school,UUID category,UUID facility,UUID request,boolean own,String target,long expected) {
        var permission=own?REPORT:MANAGE;
        access(actor,school,permission);
        var query=room(db.sql("select "+RECEIPT+ENTRIES+EXACT+(own?OWN:"")+" for update"),school,category,facility).param("request",request);
        if(own)query.param("actor",actor);
        var current=query.query(FacilityMaintenanceReceipt.class).optional().orElseThrow(SchoolFacilityMaintenanceService::notFound);
        schools.require(actor,school,permission);
        if(current.revision()!=expected||!allows(current.state(),target,own))throw conflict();
        var saved=room(db.sql("update school_facility_maintenance set state=:next,revision=revision+1,changed_at=clock_timestamp()"+
            ROOM+EXACT+" returning "+RECEIPT),school,category,facility).param("request",request).param("next",target)
            .query(FacilityMaintenanceReceipt.class).single();
        audit(actor,school,facility,request,"facility.maintenance."+target.toLowerCase(java.util.Locale.ROOT));
        return saved;
    }
    private static boolean allows(String from,String to,boolean own) {
        if(own)return from.equals("OPEN")&&to.equals("CANCELLED");
        return switch(from) {
            case "OPEN" -> to.equals("TRIAGED")||to.equals("DECLINED");
            case "TRIAGED" -> to.equals("IN_PROGRESS")||to.equals("DECLINED");
            case "IN_PROGRESS" -> to.equals("RESOLVED");
            default -> false;
        };
    }
    private static FacilityMaintenanceResult replay(FacilityMaintenanceReplay row) {
        if(!row.matches())throw conflict();
        return new FacilityMaintenanceResult(new FacilityMaintenanceReceipt(row.id(),"OPEN",0),false);
    }
    private String facility(UUID school,UUID category,UUID facility,boolean lock) {
        return room(db.sql("select state from school_facility where school_id=:school and category_id=:category and id=:facility"+
            (lock?" for share":"")),school,category,facility).query(String.class).optional().orElseThrow(SchoolFacilityMaintenanceService::notFound);
    }
    private void scope(UUID school){schools.scope(school);SchoolModuleService.lock(db,school,"facilities",true);}
    private void access(String actor,UUID school,String permission){scope(school);schools.require(actor,school,permission);}
    private static JdbcClient.StatementSpec room(JdbcClient.StatementSpec statement,UUID school,UUID category,UUID facility) {
        return statement.param("school",school).param("category",category).param("facility",facility);
    }
    private void audit(String actor,UUID school,UUID facility,UUID request,String action) {
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id,occurred_at)
            values(:id,:school,:actor,:action,:request,:facility,clock_timestamp())
            """).param("id",UUID.randomUUID()).param("school",school).param("actor",actor).param("action",action)
            .param("request",request).param("facility",facility).update();
    }
    private static ResponseStatusException notFound(){return new ResponseStatusException(HttpStatus.NOT_FOUND);}
    private static ResponseStatusException conflict(){return new ResponseStatusException(HttpStatus.CONFLICT);}
}
