package com.eduverse;

import jakarta.validation.Valid;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;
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
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.annotation.Isolation;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/v1/schools/{school}/hostel")
class SchoolHostelInventory {
    private static final String BUILDING = "/buildings/{building}";
    private static final String ROOMS = BUILDING + "/rooms";
    private static final String ROOM = ROOMS + "/{room}";
    private static final String BEDS = ROOM + "/beds";
    private static final String BED = BEDS + "/{bed}";
    private final SchoolHostelInventoryService inventory;
    SchoolHostelInventory(SchoolHostelInventoryService inventory) { this.inventory = inventory; }

    @GetMapping("/inventory-capabilities")
    ResponseEntity<HostelInventoryCapabilities> capabilities(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school) {
        return ok(inventory.capabilities(SchoolDirectory.subject(jwt),school));
    }

    @GetMapping("/buildings")
    ResponseEntity<List<HostelBuilding>> buildings(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @RequestParam(defaultValue="false") boolean includeInactive,
            @RequestParam(defaultValue="40") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return ok(inventory.buildings(SchoolDirectory.subject(jwt),school,includeInactive,limit,after));
    }

    @GetMapping(BUILDING)
    ResponseEntity<HostelBuilding> building(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID building,
            @RequestParam(defaultValue="false") boolean includeInactive) {
        return ok(inventory.building(SchoolDirectory.subject(jwt),school,building,includeInactive));
    }

    @PostMapping("/buildings")
    ResponseEntity<HostelBuilding> newBuilding(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @Valid @RequestBody NewHostelBuilding input) {
        return created(inventory.newBuilding(SchoolDirectory.subject(jwt),school,input));
    }

    @PutMapping(BUILDING)
    ResponseEntity<HostelBuilding> saveBuilding(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID building,
            @Valid @RequestBody SaveHostelBuilding input) {
        return ok(inventory.saveBuilding(SchoolDirectory.subject(jwt),school,building,input));
    }

    @GetMapping(ROOMS)
    ResponseEntity<List<HostelRoom>> rooms(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID building,
            @RequestParam(defaultValue="false") boolean includeInactive,
            @RequestParam(defaultValue="40") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return ok(inventory.rooms(SchoolDirectory.subject(jwt),school,building,includeInactive,limit,after));
    }

    @GetMapping(ROOM)
    ResponseEntity<HostelRoom> room(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID building,
            @PathVariable UUID room,@RequestParam(defaultValue="false") boolean includeInactive) {
        return ok(inventory.room(SchoolDirectory.subject(jwt),school,building,room,includeInactive));
    }

    @PostMapping(ROOMS)
    ResponseEntity<HostelRoom> newRoom(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID building,
            @Valid @RequestBody NewHostelRoom input) {
        return created(inventory.newRoom(SchoolDirectory.subject(jwt),school,building,input));
    }

    @PutMapping(ROOM)
    ResponseEntity<HostelRoom> saveRoom(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID building,
            @PathVariable UUID room,@Valid @RequestBody SaveHostelRoom input) {
        return ok(inventory.saveRoom(SchoolDirectory.subject(jwt),school,building,room,input));
    }

    @GetMapping(BEDS)
    ResponseEntity<List<HostelBed>> beds(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID building,
            @PathVariable UUID room,@RequestParam(defaultValue="false") boolean includeInactive,
            @RequestParam(defaultValue="40") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return ok(inventory.beds(SchoolDirectory.subject(jwt),school,building,room,includeInactive,limit,after));
    }

    @GetMapping(BED)
    ResponseEntity<HostelBed> bed(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID building,
            @PathVariable UUID room,@PathVariable UUID bed,@RequestParam(defaultValue="false") boolean includeInactive) {
        return ok(inventory.bed(SchoolDirectory.subject(jwt),school,building,room,bed,includeInactive));
    }

    @PostMapping(BEDS)
    ResponseEntity<HostelBed> newBed(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID building,
            @PathVariable UUID room,@Valid @RequestBody NewHostelBed input) {
        return created(inventory.newBed(SchoolDirectory.subject(jwt),school,building,room,input));
    }

    @PutMapping(BED)
    ResponseEntity<HostelBed> saveBed(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID building,
            @PathVariable UUID room,@PathVariable UUID bed,@Valid @RequestBody SaveHostelBed input) {
        return ok(inventory.saveBed(SchoolDirectory.subject(jwt),school,building,room,bed,input));
    }

    private static <T> ResponseEntity<T> ok(T data) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(data);
    }
    private static <T> ResponseEntity<T> created(T data) {
        return ResponseEntity.status(HttpStatus.CREATED).cacheControl(CacheControl.noStore()).body(data);
    }
}

record HostelInventoryCapabilities(boolean canRead,boolean canManage) {}
record HostelBuilding(UUID id,String code,String label,boolean active,long revision) {}
record HostelRoom(UUID id,UUID buildingId,String code,String label,String floorLabel,int capacity,boolean active,long revision) {}
record HostelBed(UUID id,UUID buildingId,UUID roomId,String code,boolean active,long revision) {}
record NewHostelBuilding(@NotBlank @Size(max=32) String code,@NotBlank @Size(max=120) String label) {}
record SaveHostelBuilding(@NotBlank @Size(max=120) String label,@NotNull Boolean active,
        @NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision) {}
record NewHostelRoom(@NotBlank @Size(max=32) String code,@NotBlank @Size(max=120) String label,
        @NotBlank @Size(max=40) String floorLabel,@NotNull @Min(1) @Max(30) Integer capacity) {}
record SaveHostelRoom(@NotBlank @Size(max=120) String label,@NotBlank @Size(max=40) String floorLabel,
        @NotNull @Min(1) @Max(30) Integer capacity,@NotNull Boolean active,
        @NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision) {}
record NewHostelBed(@NotBlank @Size(max=32) String code) {}
record SaveHostelBed(@NotNull Boolean active,@NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision) {}

@Service
class SchoolHostelInventoryService {
    private static final String READ = "hostel.inventory.read", MANAGE = "hostel.inventory.manage";
    private static final String BUILDING_FIELDS = "id,code,label,active,revision";
    private static final String ROOM_FIELDS = "id,building_id,code,label,floor_label,capacity,active,revision";
    private static final String BED_FIELDS = "id,building_id,room_id,code,active,revision";
    private static final String SCHOOL = " school_id=:school";
    private static final String BUILDING_SCOPE = SCHOOL+" and building_id=:building";
    private static final String ROOM_SCOPE = BUILDING_SCOPE+" and room_id=:room";
    private static final String BUILDINGS = "select "+BUILDING_FIELDS+" from hostel_building where"+SCHOOL;
    private static final String ROOMS = "select "+ROOM_FIELDS+" from hostel_room where"+BUILDING_SCOPE;
    private static final String BEDS = "select "+BED_FIELDS+" from hostel_bed where"+ROOM_SCOPE;
    private final JdbcClient db;
    private final SchoolService schools;
    SchoolHostelInventoryService(JdbcClient db,SchoolService schools) { this.db=db; this.schools=schools; }

    @Transactional
    HostelInventoryCapabilities capabilities(String actor,UUID school) {
        scope(school);
        boolean read=schools.hasPermission(actor,school,READ);
        boolean manage=schools.hasPermission(actor,school,MANAGE);
        if(!read&&!manage) throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        return new HostelInventoryCapabilities(read,manage);
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    List<HostelBuilding> buildings(String actor,UUID school,boolean inactive,int limit,UUID after) {
        beginCurrentRead(actor,school,inactive);
        return checkedRead(actor,school,inactive,()->page(BUILDINGS,HostelBuilding.class,school,null,null,inactive,limit,after));
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    HostelBuilding building(String actor,UUID school,UUID building,boolean inactive) {
        beginCurrentRead(actor,school,inactive);
        return checkedRead(actor,school,inactive,()->building(school,building,inactive,""));
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    List<HostelRoom> rooms(String actor,UUID school,UUID building,boolean inactive,int limit,UUID after) {
        beginCurrentRead(actor,school,inactive);
        checkedRead(actor,school,inactive,()->building(school,building,inactive," for share"));
        return checkedRead(actor,school,inactive,()->page(ROOMS,HostelRoom.class,school,building,null,inactive,limit,after));
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    HostelRoom room(String actor,UUID school,UUID building,UUID room,boolean inactive) {
        beginCurrentRead(actor,school,inactive);
        checkedRead(actor,school,inactive,()->building(school,building,inactive," for share"));
        return checkedRead(actor,school,inactive,()->room(school,building,room,inactive,""));
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    List<HostelBed> beds(String actor,UUID school,UUID building,UUID room,boolean inactive,int limit,UUID after) {
        beginCurrentRead(actor,school,inactive);
        checkedRead(actor,school,inactive,()->building(school,building,inactive," for share"));
        checkedRead(actor,school,inactive,()->room(school,building,room,inactive," for share"));
        return checkedRead(actor,school,inactive,()->page(BEDS,HostelBed.class,school,building,room,inactive,limit,after));
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    HostelBed bed(String actor,UUID school,UUID building,UUID room,UUID bed,boolean inactive) {
        beginCurrentRead(actor,school,inactive);
        checkedRead(actor,school,inactive,()->building(school,building,inactive," for share"));
        checkedRead(actor,school,inactive,()->room(school,building,room,inactive," for share"));
        return checkedRead(actor,school,inactive,()->bed(school,building,room,bed,inactive));
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    HostelBuilding newBuilding(String actor,UUID school,NewHostelBuilding input) {
        beginCreate(actor,school);
        var id=UUID.randomUUID();
        var code=canonical(input.code());
        var name=label(input.label());
        var inserted=db.sql("""
            insert into hostel_building(school_id,id,code,label) values(:school,:id,:code,:label)
                on conflict do nothing returning
            """+BUILDING_FIELDS).param("school",school).param("id",id)
            .param("code",code).param("label",name)
            .query(HostelBuilding.class).optional();
        schools.require(actor,school,MANAGE);
        var item=inserted.orElseThrow(SchoolHostelInventoryService::conflict);
        audit(actor,school,"hostel.building.created",item.id(),null);
        return checkedCreateReceipt(actor,school,item,new HostelBuilding(id,code,name,true,0),
            ()->building(school,id,true,""));
    }

    @Transactional
    HostelBuilding saveBuilding(String actor,UUID school,UUID building,SaveHostelBuilding input) {
        write(actor,school);
        var current=building(school,building,true," for update");
        schools.require(actor,school,MANAGE);
        revision(current.revision(),input.expectedRevision());
        if(!input.active()&&occupied(school,building,null,null)) throw conflict();
        var item=db.sql("update hostel_building set label=:label,active=:active,revision=revision+1 where"+SCHOOL
            +" and id=:id returning "+BUILDING_FIELDS).param("school",school).param("id",building)
            .param("label",label(input.label())).param("active",input.active()).query(HostelBuilding.class).single();
        audit(actor,school,"hostel.building.updated",item.id(),null);
        return item;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    HostelRoom newRoom(String actor,UUID school,UUID building,NewHostelRoom input) {
        beginCreate(actor,school);
        var parent=checkedCreateRead(actor,school,()->building(school,building,true," for share"));
        requireActive(parent.active());
        var id=UUID.randomUUID();
        var code=canonical(input.code());
        var name=label(input.label());
        var floor=label(input.floorLabel());
        var inserted=db.sql("""
            insert into hostel_room(school_id,building_id,id,code,label,floor_label,capacity)
                values(:school,:building,:id,:code,:label,:floor,:capacity) on conflict do nothing returning
            """+ROOM_FIELDS).param("school",school).param("building",building).param("id",id)
            .param("code",code).param("label",name)
            .param("floor",floor).param("capacity",input.capacity())
            .query(HostelRoom.class).optional();
        schools.require(actor,school,MANAGE);
        var item=inserted.orElseThrow(SchoolHostelInventoryService::conflict);
        audit(actor,school,"hostel.room.created",item.id(),building);
        return checkedCreateReceipt(actor,school,item,new HostelRoom(id,building,code,name,floor,input.capacity(),true,0),
            ()->room(school,building,id,true,""));
    }

    @Transactional
    HostelRoom saveRoom(String actor,UUID school,UUID building,UUID room,SaveHostelRoom input) {
        write(actor,school);
        var parent=building(school,building,true," for share");
        var current=room(school,building,room,true," for update");
        schools.require(actor,school,MANAGE);
        requireActive(parent.active());
        revision(current.revision(),input.expectedRevision());
        if(!input.active()&&occupied(school,building,room,null)) throw conflict();
        if(activeBeds(school,building,room)>input.capacity()) throw conflict();
        var item=db.sql("""
            update hostel_room set label=:label,floor_label=:floor,capacity=:capacity,active=:active,revision=revision+1
            where
            """+BUILDING_SCOPE+" and id=:id returning "+ROOM_FIELDS)
            .param("school",school).param("building",building).param("id",room)
            .param("label",label(input.label())).param("floor",label(input.floorLabel()))
            .param("capacity",input.capacity()).param("active",input.active()).query(HostelRoom.class).single();
        audit(actor,school,"hostel.room.updated",item.id(),building);
        return item;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    HostelBed newBed(String actor,UUID school,UUID building,UUID room,NewHostelBed input) {
        beginCreate(actor,school);
        // Keep exactly the existing building-share/room-update hierarchy.
        var root=checkedCreateRead(actor,school,()->building(school,building,true," for share"));
        var parent=checkedCreateRead(actor,school,()->room(school,building,room,true," for update"));
        requireActive(root.active()&&parent.active());
        var count=checkedCreateRead(actor,school,()->activeBeds(school,building,room));
        if(count>=parent.capacity()) throw conflict();
        var id=UUID.randomUUID();
        var code=canonical(input.code());
        var inserted=db.sql("""
            insert into hostel_bed(school_id,building_id,room_id,id,code) values(:school,:building,:room,:id,:code)
                on conflict do nothing returning
            """+BED_FIELDS).param("school",school).param("building",building).param("room",room)
            .param("id",id).param("code",code)
            .query(HostelBed.class).optional();
        schools.require(actor,school,MANAGE);
        var item=inserted.orElseThrow(SchoolHostelInventoryService::conflict);
        audit(actor,school,"hostel.bed.created",item.id(),room);
        return checkedCreateReceipt(actor,school,item,new HostelBed(id,building,room,code,true,0),
            ()->bed(school,building,room,id,true));
    }

    @Transactional
    HostelBed saveBed(String actor,UUID school,UUID building,UUID room,UUID bed,SaveHostelBed input) {
        write(actor,school);
        var parent=activeLockedRoom(actor,school,building,room);
        var current=bed(school,building,room,bed,true);
        revision(current.revision(),input.expectedRevision());
        if(!input.active()&&occupied(school,building,room,bed)) throw conflict();
        if(input.active()&&!current.active()&&activeBeds(school,building,room)>=parent.capacity()) throw conflict();
        var item=db.sql("update hostel_bed set active=:active,revision=revision+1 where"+ROOM_SCOPE
            +" and id=:id returning "+BED_FIELDS).param("school",school).param("building",building).param("room",room)
            .param("id",bed).param("active",input.active()).query(HostelBed.class).single();
        audit(actor,school,"hostel.bed.updated",item.id(),room);
        return item;
    }

    // Every mutation that changes active bed count or capacity locks the exact room.
    // Lock hierarchy is module -> building -> room; the building share lock prevents
    // concurrent parent deactivation. Every query binds the full supplied ancestry.
    private HostelRoom activeLockedRoom(String actor,UUID school,UUID building,UUID room) {
        var root=building(school,building,true," for share");
        var parent=room(school,building,room,true," for update");
        schools.require(actor,school,MANAGE);
        requireActive(root.active()&&parent.active());
        return parent;
    }

    private boolean occupied(UUID school,UUID building,UUID room,UUID bed) {
        // Caller already holds the ancestor lock that serializes with allocation.
        var query=db.sql("""
            select exists(select 1 from hostel_allocation where school_id=:school and building_id=:building and released_at is null
            """+(room==null?"":" and room_id=:room")+(bed==null?"":" and bed_id=:bed")+")")
            .param("school",school).param("building",building);
        if(room!=null) query.param("room",room);
        if(bed!=null) query.param("bed",bed);
        return query.query(Boolean.class).single();
    }
    private long activeBeds(UUID school,UUID building,UUID room) {
        return db.sql("select count(*) from hostel_bed where"+ROOM_SCOPE+" and active")
            .param("school",school).param("building",building).param("room",room).query(Long.class).single();
    }

    private HostelBuilding building(UUID school,UUID building,boolean inactive,String lock) {
        return find(BUILDINGS,HostelBuilding.class,school,null,null,building,inactive,lock);
    }
    private HostelRoom room(UUID school,UUID building,UUID room,boolean inactive,String lock) {
        return find(ROOMS,HostelRoom.class,school,building,null,room,inactive,lock);
    }
    private HostelBed bed(UUID school,UUID building,UUID room,UUID bed,boolean inactive) {
        return find(BEDS,HostelBed.class,school,building,room,bed,inactive,"");
    }
    private <T> T find(String prefix,Class<T> kind,UUID school,UUID building,UUID room,UUID id,boolean inactive,String lock) {
        return query(prefix+" and id=:id"+(inactive?"":" and active")+lock,school,building,room).param("id",id)
            .query(kind).optional().orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
    }
    private <T> List<T> page(String prefix,Class<T> kind,UUID school,UUID building,UUID room,boolean inactive,int limit,UUID after) {
        var query=query(prefix+(inactive?"":" and active")+(after==null?"":" and id>:after")+" order by id limit :limit",
            school,building,room).param("limit",limit);
        if(after!=null) query.param("after",after);
        return query.query(kind).list();
    }
    private JdbcClient.StatementSpec query(String sql,UUID school,UUID building,UUID room) {
        var query=db.sql(sql).param("school",school);
        if(building!=null) query.param("building",building);
        if(room!=null) query.param("room",room);
        return query;
    }
    private void beginCurrentRead(String actor,UUID school,boolean inactive) {
        schools.scope(school);
        currentReadAuthority(actor,school,inactive);
        SchoolModuleService.lock(db,school,"hostel",true);
        currentReadAuthority(actor,school,inactive);
    }
    private void currentReadAuthority(String actor,UUID school,boolean inactive) {
        boolean allowed=db.sql("""
            select count(distinct rp.permission)=:required from school_membership m
            join school s on s.id=m.school_id and s.active
            join membership_role mr on mr.school_id=m.school_id and mr.subject=m.subject
            join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
            where m.school_id=:school and m.subject=:actor and m.active
              and (rp.permission='hostel.inventory.read' or (:inactive and rp.permission='hostel.inventory.manage'))
              and not exists (
                select 1 from school_module_catalog module
                left join school_module_setting setting on setting.school_id=m.school_id and setting.module_key=module.module_key
                where module.module_key='hostel' and not coalesce(setting.enabled,module.default_enabled))
            """).param("school",school).param("actor",actor).param("inactive",inactive)
            .param("required",inactive?2:1).query(Boolean.class).single();
        if(!allowed)throw new ResponseStatusException(HttpStatus.FORBIDDEN);
    }
    // Each existing hierarchy/leaf read can wait. Absence also requires current authority.
    private <T> T checkedRead(String actor,UUID school,boolean inactive,java.util.function.Supplier<T> query) {
        T value;
        try { value=query.get(); }
        catch(ResponseStatusException absent) {
            if(absent.getStatusCode()==HttpStatus.NOT_FOUND) currentReadAuthority(actor,school,inactive);
            throw absent;
        }
        currentReadAuthority(actor,school,inactive);
        return value;
    }
    // Only create routes use this exact current-authority boundary.
    private void beginCreate(String actor,UUID school) {
        schools.scope(school);
        schools.require(actor,school,MANAGE);
        SchoolModuleService.lock(db,school,"hostel",true);
        schools.require(actor,school,MANAGE);
    }
    private <T> T checkedCreateRead(String actor,UUID school,java.util.function.Supplier<T> query) {
        T value;
        try { value=query.get(); }
        catch(ResponseStatusException absent) {
            if(absent.getStatusCode()==HttpStatus.NOT_FOUND)schools.require(actor,school,MANAGE);
            throw absent;
        }
        schools.require(actor,school,MANAGE);
        return value;
    }
    private <T> T checkedCreateReceipt(String actor,UUID school,T saved,T expected,java.util.function.Supplier<T> query) {
        schools.require(actor,school,MANAGE);
        var current=checkedCreateRead(actor,school,query);
        if(!saved.equals(expected)||!current.equals(expected))throw conflict();
        return current;
    }
    private void write(String actor,UUID school) {
        scope(school);
        schools.require(actor,school,MANAGE);
    }
    private void scope(UUID school) {
        schools.scope(school);
        SchoolModuleService.lock(db,school,"hostel",true);
    }
    private void audit(String actor,UUID school,String action,UUID id,UUID parent) {
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id)
            values(:audit,:school,:actor,:action,:id,:parent)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor)
            .param("action",action).param("id",id).param("parent",parent).update();
    }
    private static String canonical(String input) {
        var value=input.strip();
        if(!value.matches("[A-Za-z0-9][A-Za-z0-9_-]{0,31}")) throw invalid();
        return value.toUpperCase(Locale.ROOT);
    }
    private static String label(String input) {
        var value=input.strip();
        if(value.isEmpty()||value.codePoints().anyMatch(Character::isISOControl)) throw invalid();
        return value;
    }
    private static void revision(long actual,long expected) {
        if(actual!=expected) throw conflict();
    }
    private static void requireActive(boolean active) {
        if(!active) throw conflict();
    }
    private static ResponseStatusException invalid() { return new ResponseStatusException(HttpStatus.BAD_REQUEST); }
    private static ResponseStatusException conflict() { return new ResponseStatusException(HttpStatus.CONFLICT); }
}
