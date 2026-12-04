package com.eduverse;

import com.fasterxml.jackson.annotation.JsonAnySetter;
import com.fasterxml.jackson.annotation.JsonCreator;
import com.fasterxml.jackson.databind.JsonNode;
import jakarta.validation.Valid;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotNull;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.util.List;
import java.util.Map;
import java.util.Optional;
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
@RequestMapping("/api/v1/schools/{school}/hostel/buildings/{building}/rooms/{room}/attendance")
class SchoolHostelAttendance {
    private final HostelAttendanceService service;
    SchoolHostelAttendance(HostelAttendanceService service){this.service=service;}

    @GetMapping("/capabilities")
    ResponseEntity<HostelAttendanceCapability> capabilities(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID building,@PathVariable UUID room) {
        return result(HttpStatus.OK,service.capabilities(SchoolDirectory.subject(jwt),school,building,room));
    }

    @GetMapping("/roster")
    ResponseEntity<List<HostelRollCallBed>> roster(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID building,@PathVariable UUID room,
        @RequestParam(defaultValue="30") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return result(HttpStatus.OK,service.roster(SchoolDirectory.subject(jwt),school,building,room,limit,after));
    }

    @GetMapping
    ResponseEntity<List<HostelAttendanceMark>> history(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID building,@PathVariable UUID room,
        @RequestParam @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate day,
        @RequestParam(defaultValue="30") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return result(HttpStatus.OK,service.history(SchoolDirectory.subject(jwt),school,building,room,day,limit,after));
    }

    @PutMapping("/allocations/{allocation}")
    ResponseEntity<HostelAttendanceReceipt> mark(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID building,@PathVariable UUID room,@PathVariable UUID allocation,@Valid @RequestBody MarkHostelAttendance input) {
        var recorded=service.mark(SchoolDirectory.subject(jwt),school,building,room,allocation,input);
        return result(recorded.created()?HttpStatus.CREATED:HttpStatus.OK,recorded.receipt());
    }

    // Read-only POST keeps the original operation, status and date out of URLs.
    @PostMapping(path="/allocations/{allocation}/recorded-operation",consumes="application/json")
    ResponseEntity<HostelAttendanceReceipt> recordedOperation(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID building,@PathVariable UUID room,@PathVariable UUID allocation,
        @RequestParam Map<String,String> query,@Valid @RequestBody MarkHostelAttendance original) {
        if(!query.isEmpty())throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        return service.recordedOperation(SchoolDirectory.subject(jwt),school,building,room,allocation,original)
            .map(receipt->result(HttpStatus.OK,receipt))
            .orElseGet(()->result(HttpStatus.NOT_FOUND,null));
    }

    private static <T> ResponseEntity<T> result(HttpStatus status,T data) {
        return ResponseEntity.status(status).cacheControl(CacheControl.noStore()).body(data);
    }
}

record HostelAttendanceCapability(boolean canRead,boolean canManage,LocalDate schoolToday,LocalDate earliestDay,String timezone) {}
record HostelRollCallBed(UUID allocationId,String bedCode,String status) {}
record HostelAttendanceMark(UUID id,UUID allocationId,String bedCode,LocalDate attendanceDay,String status,OffsetDateTime recordedAt) {}
record HostelAttendanceReceipt(UUID id,LocalDate attendanceDay) {}
record RecordedHostelAttendance(HostelAttendanceReceipt receipt,boolean created) {}
record HostelAttendanceReplay(UUID id,LocalDate attendanceDay,boolean matches) {}
record HostelAttendanceClock(LocalDate schoolDay,OffsetDateTime happenedAt,String timezone) {}
record HostelAttendanceAllocation(UUID studentId,UUID bedId,boolean active,LocalDate allocatedOn) {}
enum HostelAttendanceStatus {
    PRESENT, ABSENT;
    @JsonCreator
    static HostelAttendanceStatus parse(JsonNode status) {
        if(!status.isTextual())throw new IllegalArgumentException("Expected attendance status");
        return valueOf(status.textValue());
    }
}
record MarkHostelAttendance(@NotNull HostelAttendanceStatus status,@NotNull UUID operationId,@NotNull LocalDate expectedDay) {
    @JsonAnySetter
    void rejectUnexpected(String field,JsonNode ignored) {throw new IllegalArgumentException("Unexpected attendance field");}
}

@Service
class HostelAttendanceService {
    private static final String READ="hostel.attendance.read", MANAGE="hostel.attendance.manage";
    private final JdbcClient db;
    private final SchoolService schools;
    HostelAttendanceService(JdbcClient db,SchoolService schools){this.db=db;this.schools=schools;}

    @Transactional
    HostelAttendanceCapability capabilities(String actor,UUID school,UUID building,UUID room) {
        schoolScope(school);
        boolean read=schools.hasPermission(actor,school,READ),manage=schools.hasPermission(actor,school,MANAGE);
        if(!read&&!manage)throw forbidden();
        requireRoom(school,building,room);
        var when=clock(school);
        return new HostelAttendanceCapability(read,manage,when.schoolDay(),when.schoolDay().minusDays(30),when.timezone());
    }

    @Transactional
    List<HostelRollCallBed> roster(String actor,UUID school,UUID building,UUID room,int limit,UUID after) {
        access(actor,school,READ);
        requireRoom(school,building,room);
        var when=clock(school);
        var query=scope(db.sql("""
            select a.id as allocation_id,d.code as bed_code,
                case when m.id is null then 'UNMARKED'
                     when m.allocation_id<>a.id then 'MARKED_ELSEWHERE' else m.status end as status
            from hostel_allocation a
            join hostel_building b on b.school_id=a.school_id and b.id=a.building_id and b.active
            join hostel_room r on r.school_id=a.school_id and r.building_id=a.building_id and r.id=a.room_id and r.active
            join hostel_bed d on d.school_id=a.school_id and d.building_id=a.building_id and d.room_id=a.room_id and d.id=a.bed_id and d.active
            left join hostel_resident_attendance m on m.school_id=a.school_id and m.student_id=a.student_id and m.attendance_day=:day
            where a.school_id=:school and a.building_id=:building and a.room_id=:room and a.released_at is null
            """+(after==null?"":" and a.id>:after")+" order by a.id limit :limit"),school,building,room)
            .param("day",when.schoolDay()).param("limit",limit);
        if(after!=null)query.param("after",after);
        return query.query(HostelRollCallBed.class).list();
    }

    @Transactional
    List<HostelAttendanceMark> history(String actor,UUID school,UUID building,UUID room,LocalDate day,int limit,UUID after) {
        access(actor,school,READ);
        requireRoom(school,building,room);
        var when=clock(school);
        if(day.isBefore(when.schoolDay().minusDays(30))||day.isAfter(when.schoolDay()))
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        var query=scope(db.sql("""
            select m.id,m.allocation_id,d.code as bed_code,m.attendance_day,m.status,m.recorded_at
            from hostel_resident_attendance m
            join hostel_bed d on d.school_id=m.school_id and d.building_id=m.building_id and d.room_id=m.room_id and d.id=m.bed_id
            where m.school_id=:school and m.building_id=:building and m.room_id=:room and m.attendance_day=:day
            """+(after==null?"":" and m.allocation_id>:after")+" order by m.allocation_id limit :limit"),school,building,room)
            .param("day",day).param("limit",limit);
        if(after!=null)query.param("after",after);
        return query.query(HostelAttendanceMark.class).list();
    }

    @Transactional
    Optional<HostelAttendanceReceipt> recordedOperation(String actor,UUID school,UUID building,UUID room,UUID allocation,
        MarkHostelAttendance original) {
        access(actor,school,MANAGE);
        // Match the mutation's lock order: no building, room or bed lock while holding this one.
        // A competing release must finish before this read can confirm that the allocation is active.
        var resident=scope(db.sql("""
            select student_id,bed_id,released_at is null as active,allocated_on from hostel_allocation
            where school_id=:school and building_id=:building and room_id=:room and id=:allocation for share
            """),school,building,room).param("allocation",allocation).query(HostelAttendanceAllocation.class).optional();
        schools.require(actor,school,MANAGE);
        if(resident.isEmpty()||!resident.get().active()||!schoolBedActive(school,building,room,resident.get().bedId()))
            return Optional.empty();
        var day=original.expectedDay();
        if(day.getYear()<1||day.getYear()>9999)throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        var schoolDay=clock(school).schoolDay();
        if(day.isBefore(resident.get().allocatedOn())||day.isBefore(schoolDay.minusDays(30))||day.isAfter(schoolDay))
            return Optional.empty();
        var receipt=scope(db.sql("""
            select id,attendance_day from hostel_resident_attendance
            where school_id=:school and building_id=:building and room_id=:room and allocation_id=:allocation
              and actor_subject=:actor and operation_id=:operation and attendance_day=:day and status=:status
            """),school,building,room).param("allocation",allocation).param("actor",actor)
            .param("operation",original.operationId()).param("day",day).param("status",original.status().name())
            .query(HostelAttendanceReceipt.class).optional();
        schools.require(actor,school,MANAGE);
        return receipt;
    }

    @Transactional
    RecordedHostelAttendance mark(String actor,UUID school,UUID building,UUID room,UUID allocation,MarkHostelAttendance input) {
        access(actor,school,MANAGE);
        // V54 release locks just this allocation row. Do not acquire any
        // building, room or bed write/share lock while holding it.
        var resident=scope(db.sql("""
            select student_id,bed_id,released_at is null as active,allocated_on from hostel_allocation
            where school_id=:school and building_id=:building and room_id=:room and id=:allocation for update
            """),school,building,room).param("allocation",allocation).query(HostelAttendanceAllocation.class).optional()
            .orElseThrow(HostelAttendanceService::notFound);
        schools.require(actor,school,MANAGE);
        if(!resident.active())throw conflict();
        if(!schoolBedActive(school,building,room,resident.bedId()))throw conflict();
        if(input.expectedDay().getYear()<1||input.expectedDay().getYear()>9999)
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        var replay=scope(db.sql("""
            select id,attendance_day,(actor_subject=:actor and status=:status and attendance_day=:expectedDay) matches from hostel_resident_attendance
            where school_id=:school and building_id=:building and room_id=:room and allocation_id=:allocation and operation_id=:operation
            """),school,building,room).param("allocation",allocation).param("operation",input.operationId())
            .param("actor",actor).param("status",input.status().name()).param("expectedDay",input.expectedDay())
            .query(HostelAttendanceReplay.class).optional();
        if(replay.isPresent()){
            var saved=replay.get();
            if(!saved.matches())throw conflict();
            return new RecordedHostelAttendance(new HostelAttendanceReceipt(saved.id(),saved.attendanceDay()),false);
        }
        var when=clock(school);
        if(!when.schoolDay().equals(input.expectedDay())||when.schoolDay().isBefore(resident.allocatedOn()))throw conflict();
        UUID id=UUID.randomUUID();
        var saved=scope(db.sql("""
            insert into hostel_resident_attendance(school_id,id,student_id,building_id,room_id,bed_id,
                allocation_id,attendance_day,status,actor_subject,operation_id,recorded_at)
            values(:school,:id,:student,:building,:room,:bed,:allocation,:day,:status,:actor,:operation,:when)
            on conflict do nothing returning id,attendance_day
            """),school,building,room).param("id",id).param("student",resident.studentId()).param("bed",resident.bedId())
            .param("allocation",allocation).param("day",when.schoolDay()).param("status",input.status().name()).param("actor",actor)
            .param("operation",input.operationId()).param("when",when.happenedAt()).query(HostelAttendanceReceipt.class).optional()
            .orElseThrow(HostelAttendanceService::conflict);
        schools.require(actor,school,MANAGE);
        audit(actor,school,allocation,id,when.happenedAt());
        return new RecordedHostelAttendance(saved,true);
    }
    private void requireRoom(UUID school,UUID building,UUID room) {
        if(!scope(db.sql("""
            select exists(select 1 from hostel_room where school_id=:school and building_id=:building and id=:room)
            """),school,building,room).query(Boolean.class).single())throw notFound();
    }
    private boolean schoolBedActive(UUID school,UUID building,UUID room,UUID bed) {
        return scope(db.sql("""
            select exists(select 1 from hostel_bed d
                join hostel_building b on b.school_id=d.school_id and b.id=d.building_id and b.active
                join hostel_room r on r.school_id=d.school_id and r.building_id=d.building_id and r.id=d.room_id and r.active
                where d.school_id=:school and d.building_id=:building and d.room_id=:room and d.id=:bed and d.active)
            """),school,building,room).param("bed",bed).query(Boolean.class).single();
    }
    private HostelAttendanceClock clock(UUID school) {
        return db.sql("""
            select op.happened_at,(op.happened_at at time zone s.timezone)::date as school_day,s.timezone
            from school s cross join (select clock_timestamp() happened_at) op where s.id=:school and s.active
            """).param("school",school).query(HostelAttendanceClock.class).optional().orElseThrow(HostelAttendanceService::forbidden);
    }
    private void access(String actor,UUID school,String permission) {
        schoolScope(school);
        schools.require(actor,school,permission);
    }
    private void schoolScope(UUID school) {
        schools.scope(school);
        SchoolModuleService.lock(db,school,"hostel",true);
    }
    private static JdbcClient.StatementSpec scope(JdbcClient.StatementSpec q,UUID school,UUID building,UUID room) {
        return q.param("school",school).param("building",building).param("room",room);
    }
    private void audit(String actor,UUID school,UUID allocation,UUID id,OffsetDateTime occurredAt) {
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id,occurred_at)
            values(:audit,:school,:actor,'hostel.attendance.recorded',:id,:allocation,:when)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor).param("id",id)
            .param("allocation",allocation).param("when",occurredAt).update();
    }
    private static ResponseStatusException forbidden(){return new ResponseStatusException(HttpStatus.FORBIDDEN);}
    private static ResponseStatusException notFound(){return new ResponseStatusException(HttpStatus.NOT_FOUND);}
    private static ResponseStatusException conflict(){return new ResponseStatusException(HttpStatus.CONFLICT);}
}
