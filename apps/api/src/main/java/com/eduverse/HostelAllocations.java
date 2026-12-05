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
import java.util.HashMap;
import java.util.List;
import java.util.Map;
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
class HostelAllocations {
    private static final String STAFF="/hostel/students/{student}/allocation";
    private final HostelAllocationService allocations;
    HostelAllocations(HostelAllocationService allocations) { this.allocations=allocations; }
    @GetMapping("/hostel/allocation-capabilities")
    ResponseEntity<HostelAllocationCapability> capability(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school) {
        return result(HttpStatus.OK,allocations.capability(SchoolDirectory.subject(jwt),school));
    }
    @GetMapping("/hostel/available-beds")
    ResponseEntity<List<AvailableHostelBed>> beds(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @RequestParam(defaultValue="40") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return result(HttpStatus.OK,allocations.available(SchoolDirectory.subject(jwt),school,limit,after));
    }
    @GetMapping(STAFF)
    ResponseEntity<StaffHostelAllocation> staff(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID student) {
        return result(HttpStatus.OK,allocations.staff(SchoolDirectory.subject(jwt),school,student));
    }
    @GetMapping(STAFF+"-options")
    ResponseEntity<HostelEligibility> eligibility(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID student) {
        return result(HttpStatus.OK,allocations.eligible(SchoolDirectory.subject(jwt),school,student));
    }
    @PostMapping(STAFF)
    ResponseEntity<StaffHostelAllocation> allocate(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID student,
        @Valid @RequestBody NewHostelAllocation body) {
        return result(HttpStatus.CREATED,allocations.allocate(SchoolDirectory.subject(jwt),school,student,body));
    }
    @PostMapping(path=STAFF+"/{allocation}/transfer",consumes="application/json")
    ResponseEntity<StaffHostelAllocation> transfer(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID student,@PathVariable UUID allocation,@RequestParam Map<String,String> query,
        @RequestBody TransferHostelAllocation body) {
        if(!query.isEmpty()) throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        return result(HttpStatus.CREATED,allocations.transfer(SchoolDirectory.subject(jwt),school,student,allocation,body.destination()));
    }
    @PutMapping(STAFF+"/{allocation}/release")
    ResponseEntity<StaffHostelAllocation> release(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID student,
        @PathVariable UUID allocation) {
        return result(HttpStatus.OK,allocations.release(SchoolDirectory.subject(jwt),school,student,allocation));
    }
    @GetMapping("/my-hostel/capabilities")
    ResponseEntity<MemberHostelCapability> memberCapability(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school) {
        return result(HttpStatus.OK,allocations.memberCapability(SchoolDirectory.subject(jwt),school));
    }
    @GetMapping({"/my-hostel/allocation","/my-hostel/children/{child}/allocation"})
    ResponseEntity<PrivateHostelAllocation> member(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable(required=false) UUID child) {
        return result(HttpStatus.OK,allocations.member(SchoolDirectory.subject(jwt),school,child));
    }
    private static <T> ResponseEntity<T> result(HttpStatus status,T body) {
        return ResponseEntity.status(status).cacheControl(CacheControl.noStore()).body(body);
    }
}
record HostelAllocationCapability(boolean canManage) {}
record MemberHostelCapability(boolean enabled) {}
record HostelEligibility(boolean eligible) {}
record NewHostelAllocation(@NotNull UUID buildingId,@NotNull UUID roomId,@NotNull UUID bedId) {}
@JsonDeserialize(using=TransferHostelAllocation.Decoder.class)
record TransferHostelAllocation(NewHostelAllocation destination) {
    static final class Decoder extends JsonDeserializer<TransferHostelAllocation> {
        @Override public TransferHostelAllocation deserialize(JsonParser parser,DeserializationContext context) throws IOException {
            if(!parser.isExpectedStartObjectToken()) return invalid(context);
            Map<String,UUID> values=new HashMap<>();
            for(int i=0;i<3;i++){
                if(parser.nextToken()!=JsonToken.FIELD_NAME) return invalid(context);
                String field=parser.currentName();
                if(!field.equals("buildingId")&&!field.equals("roomId")&&!field.equals("bedId")) return invalid(context);
                if(values.containsKey(field)||parser.nextToken()!=JsonToken.VALUE_STRING||parser.getTextLength()!=36)
                    return invalid(context);
                String value=parser.getText();
                try {
                    UUID id=UUID.fromString(value);
                    if(!id.toString().equalsIgnoreCase(value)) return invalid(context);
                    values.put(field,id);
                } catch(IllegalArgumentException ex) {
                    return invalid(context);
                }
            }
            if(parser.nextToken()!=JsonToken.END_OBJECT||parser.nextToken()!=null) return invalid(context);
            return new TransferHostelAllocation(new NewHostelAllocation(values.get("buildingId"),values.get("roomId"),values.get("bedId")));
        }
        private static TransferHostelAllocation invalid(DeserializationContext context) throws IOException {
            return context.reportInputMismatch(TransferHostelAllocation.class,"Expected exactly three destination UUIDs");
        }
    }
}
record LockedHostelTransferSource(UUID buildingId,UUID roomId,LocalDate allocatedOn,boolean active) {}
record AvailableHostelBed(UUID buildingId,UUID roomId,UUID bedId,String buildingLabel,String roomLabel,String bedCode) {}
record StaffHostelAllocation(UUID id,UUID buildingId,UUID roomId,UUID bedId,String buildingLabel,String roomLabel,
                             String bedCode,LocalDate allocatedOn,LocalDate releasedOn,boolean active) {}
record PrivateHostelAllocation(String buildingLabel,String roomLabel,String bedCode,LocalDate allocatedOn) {}

@Service
class HostelAllocationService {
    private static final String MANAGE="hostel.allocations.manage";
    private static final String FROM="""
        from hostel_allocation a
        join hostel_building b on b.school_id=a.school_id and b.id=a.building_id
        join hostel_room r on r.school_id=a.school_id and r.building_id=a.building_id and r.id=a.room_id
        join hostel_bed d on d.school_id=a.school_id and d.building_id=a.building_id and d.room_id=a.room_id and d.id=a.bed_id
        join school sc on sc.id=a.school_id and sc.active where a.school_id=:school
        """;
    private static final String LABELS="b.label as building_label,r.label as room_label,d.code as bed_code,a.allocated_on";
    private static final String CURRENT="""
        exists(select 1 from student_placement p join academic_year y on y.school_id=p.school_id and y.id=p.year_id
          where p.school_id=sc.id and p.student_id=
        """;
    private static final String CURRENT_DAY=" and (now() at time zone sc.timezone)::date between y.starts_on and y.ends_on)";
    private final JdbcClient db;
    private final SchoolService schools;
    HostelAllocationService(JdbcClient db,SchoolService schools) { this.db=db; this.schools=schools; }
    @Transactional
    HostelAllocationCapability capability(String actor,UUID school) {
        access(actor,school);
        return new HostelAllocationCapability(true);
    }
    @Transactional
    HostelEligibility eligible(String actor,UUID school,UUID student) {
        access(actor,school);
        Boolean placed=db.sql("""
            select
            """+CURRENT+" st.id "+CURRENT_DAY+"""
            from student st join school sc on sc.id=st.school_id and sc.active
            where st.school_id=:school and st.id=:student
            """).param("school",school).param("student",student).query(Boolean.class).optional()
            .orElseThrow(HostelAllocationService::notFound);
        return new HostelEligibility(placed);
    }
    @Transactional
    List<AvailableHostelBed> available(String actor,UUID school,int limit,UUID after) {
        access(actor,school);
        var q=db.sql("""
            select b.id as building_id,r.id as room_id,d.id as bed_id,b.label as building_label,r.label as room_label,d.code as bed_code
            from hostel_bed d join hostel_building b on b.school_id=d.school_id and b.id=d.building_id
            join hostel_room r on r.school_id=d.school_id and r.building_id=d.building_id and r.id=d.room_id
            where d.school_id=:school and b.active and r.active and d.active and not exists(
                select 1 from hostel_allocation a where a.school_id=d.school_id and a.building_id=d.building_id
                  and a.room_id=d.room_id and a.bed_id=d.id and a.released_at is null)
            """+(after==null?"":" and d.id>:after")+" order by d.id limit :limit").param("school",school).param("limit",limit);
        if(after!=null) q.param("after",after);
        return q.query(AvailableHostelBed.class).list();
    }
    @Transactional
    StaffHostelAllocation staff(String actor,UUID school,UUID student) {
        access(actor,school);
        return find(school,student,null);
    }
    @Transactional
    StaffHostelAllocation allocate(String actor,UUID school,UUID student,NewHostelAllocation input) {
        access(actor,school);
        lockDestination(school,input);
        access(actor,school);
        LocalDate day=eligibleDay(school,student);
        UUID assignment=UUID.randomUUID();
        if(db.sql("""
            insert into hostel_allocation(school_id,id,student_id,building_id,room_id,bed_id,allocated_on)
            values(:school,:id,:student,:building,:room,:bed,:day) on conflict do nothing
            """).param("school",school).param("id",assignment).param("student",student).param("building",input.buildingId())
              .param("room",input.roomId()).param("bed",input.bedId()).param("day",day).update()!=1) throw conflict();
        audit(actor,school,student,assignment,"hostel.allocation.created");
        return find(school,student,assignment);
    }
    @Transactional
    StaffHostelAllocation transfer(String actor,UUID school,UUID student,UUID sourceId,NewHostelAllocation destination) {
        access(actor,school);
        // Same destination lock order as allocation. An occupied destination is rejected before
        // locking the source, so opposing transfers cannot wait on each other's allocated beds.
        lockDestination(school,destination);
        access(actor,school);
        if(db.sql("""
            select exists(select 1 from hostel_allocation where school_id=:school and building_id=:building
                and room_id=:room and bed_id=:bed and released_at is null)
            """).param("school",school).param("building",destination.buildingId())
              .param("room",destination.roomId()).param("bed",destination.bedId()).query(Boolean.class).single())
            throw conflict();
        // Release and roll call lock this same row. Acquire no additional location locks after it.
        var source=db.sql("""
            select building_id,room_id,allocated_on,released_at is null as active from hostel_allocation
              where school_id=:school and student_id=:student and id=:source for update
            """).param("school",school).param("student",student).param("source",sourceId)
              .query(LockedHostelTransferSource.class).optional().orElseThrow(HostelAllocationService::notFound);
        access(actor,school);
        if(!source.active()||(source.buildingId().equals(destination.buildingId())&&source.roomId().equals(destination.roomId())))
            throw conflict();
        LocalDate day=eligibleDay(school,student);
        if(day.isBefore(source.allocatedOn())) throw conflict();
        OffsetDateTime transition=db.sql("""
            update hostel_allocation set released_at=greatest(clock_timestamp(),allocated_at),released_on=:day
              where school_id=:school and student_id=:student and id=:source and released_at is null
              returning released_at
            """).param("school",school).param("student",student).param("source",sourceId).param("day",day)
              .query(OffsetDateTime.class).optional().orElseThrow(HostelAllocationService::conflict);
        UUID replacement=UUID.randomUUID();
        if(db.sql("""
            insert into hostel_allocation(school_id,id,student_id,building_id,room_id,bed_id,allocated_on,allocated_at)
              values(:school,:id,:student,:building,:room,:bed,:day,:transition) on conflict do nothing
            """).param("school",school).param("id",replacement).param("student",student)
              .param("building",destination.buildingId()).param("room",destination.roomId()).param("bed",destination.bedId())
              .param("day",day).param("transition",transition).update()!=1) throw conflict();
        // A failed replacement or reproof rolls back the release and both existing audit actions.
        access(actor,school);
        audit(actor,school,student,sourceId,"hostel.allocation.released");
        audit(actor,school,student,replacement,"hostel.allocation.created");
        return find(school,student,replacement);
    }
    @Transactional
    StaffHostelAllocation release(String actor,UUID school,UUID student,UUID assignment) {
        access(actor,school);
        int changed=db.sql("""
            update hostel_allocation a set released_at=greatest(clock_timestamp(),a.allocated_at),
                released_on=greatest((now() at time zone sc.timezone)::date,a.allocated_on)
            from school sc where sc.id=a.school_id and sc.active and a.school_id=:school and a.student_id=:student
                 and a.id=:id and a.released_at is null
            """).param("school",school).param("student",student).param("id",assignment).update();
        if(changed==1) audit(actor,school,student,assignment,"hostel.allocation.released");
        return find(school,student,assignment);
    }
    @Transactional
    MemberHostelCapability memberCapability(String actor,UUID school) {
        schools.scope(school);
        SchoolModuleService.lock(db,school,"hostel",true);
        if(!db.sql("""
            select exists(select 1 from school_membership m join school s on s.id=m.school_id and s.active
                where m.school_id=:school and m.subject=:actor and m.active)
            """).param("school",school).param("actor",actor).query(Boolean.class).single()) throw denied();
        return new MemberHostelCapability(enabled(school));
    }
    @Transactional
    PrivateHostelAllocation member(String actor,UUID school,UUID child) {
        schools.scope(school);
        SchoolModuleService.lock(db,school,"hostel",true);
        if(!enabled(school)) throw denied();
        String relation=child==null?"student_account":"guardian_relationship";
        var q=db.sql("select "+LABELS+" "+FROM+"""
            and a.released_at is null and b.active and r.active and d.active and exists(
             select 1 from
            """+relation+" "+"""
             link join school_membership m on m.school_id=link.school_id and m.subject=link.subject and m.active
             where link.school_id=a.school_id and link.student_id=a.student_id and link.subject=:actor and link.revoked_at is null)
            """+(child==null?"":" and a.student_id=:child")+" and "+CURRENT+" a.student_id "+CURRENT_DAY)
            .param("school",school).param("actor",actor);
        if(child!=null) q.param("child",child);
        return q.query(PrivateHostelAllocation.class).optional().orElseThrow(HostelAllocationService::notFound);
    }
    private void lockDestination(UUID school,NewHostelAllocation input) {
        if(!db.sql("select active from hostel_building where school_id=:school and id=:building for share")
            .param("school",school).param("building",input.buildingId()).query(Boolean.class).optional().orElseThrow(HostelAllocationService::notFound))
            throw conflict();
        if(!db.sql("select active from hostel_room where school_id=:school and building_id=:building and id=:room for share")
            .param("school",school).param("building",input.buildingId()).param("room",input.roomId()).query(Boolean.class).optional()
            .orElseThrow(HostelAllocationService::notFound)) throw conflict();
        if(!db.sql("select active from hostel_bed where school_id=:school and building_id=:building and room_id=:room and id=:bed for update")
            .param("school",school).param("building",input.buildingId()).param("room",input.roomId()).param("bed",input.bedId())
            .query(Boolean.class).optional().orElseThrow(HostelAllocationService::notFound)) throw conflict();
    }
    private LocalDate eligibleDay(UUID school,UUID student) {
        return db.sql("""
            select (now() at time zone sc.timezone)::date from school sc where sc.id=:school and sc.active and
            """+CURRENT+" :student "+CURRENT_DAY).param("school",school).param("student",student).query(LocalDate.class).optional()
            .orElseThrow(HostelAllocationService::notFound);
    }
    private StaffHostelAllocation find(UUID school,UUID student,UUID id) {
        var q=db.sql("select a.id,a.building_id,a.room_id,a.bed_id,"+LABELS+",a.released_on,a.released_at is null as active "+FROM+
            " and a.student_id=:student "+(id==null?"and a.released_at is null":"and a.id=:id"))
            .param("school",school).param("student",student);
        if(id!=null) q.param("id",id);
        return q.query(StaffHostelAllocation.class).optional().orElseThrow(HostelAllocationService::notFound);
    }
    private void access(String actor,UUID school) {
        schools.scope(school);
        SchoolModuleService.lock(db,school,"hostel",true);
        schools.require(actor,school,MANAGE);
        schools.require(actor,school,"students.read");
    }
    private boolean enabled(UUID school) {
        return db.sql("""
            select coalesce(s.enabled,c.default_enabled) from school_module_catalog c
            left join school_module_setting s on s.school_id=:school and s.module_key=c.module_key
            where c.module_key='hostel'
            """).param("school",school).query(Boolean.class).single();
    }
    private void audit(String actor,UUID school,UUID student,UUID id,String action) {
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id)
            values(:audit,:school,:actor,:action,:resource,:target)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor).param("action",action)
            .param("resource",id).param("target",student).update();
    }
    private static ResponseStatusException denied() { return new ResponseStatusException(HttpStatus.FORBIDDEN); }
    private static ResponseStatusException conflict() { return new ResponseStatusException(HttpStatus.CONFLICT); }
    private static ResponseStatusException notFound() { return new ResponseStatusException(HttpStatus.NOT_FOUND); }
}
