package com.eduverse;

import com.fasterxml.jackson.annotation.JsonAnySetter;
import com.fasterxml.jackson.annotation.JsonInclude;
import com.fasterxml.jackson.databind.JsonNode;
import jakarta.validation.Valid;
import jakarta.validation.constraints.NotNull;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.util.List;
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
@RequestMapping("/api/v1/schools/{school}/my-staff-time")
class SchoolStaffTime {
    private static final String DAY="/days/{day}";
    private final SchoolStaffTimeService service;
    SchoolStaffTime(SchoolStaffTimeService service){this.service=service;}

    @GetMapping("/capabilities")
    ResponseEntity<StaffTimeCapability> capabilities(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school){
        return response(HttpStatus.OK,service.capabilities(SchoolDirectory.subject(jwt),school));
    }
    @GetMapping("/recorded-days")
    ResponseEntity<StaffTimeRecordedDays> recordedDays(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school){
        return response(HttpStatus.OK,service.recordedDays(SchoolDirectory.subject(jwt),school));
    }
    @GetMapping(DAY)
    ResponseEntity<OwnStaffTimeDay> own(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate day){
        return response(HttpStatus.OK,service.own(SchoolDirectory.subject(jwt),school,day));
    }
    @PutMapping(DAY+"/check-in")
    ResponseEntity<StaffTimeReceipt> checkIn(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate day,@Valid @RequestBody StaffTimeOperation input){
        return punch(service.punch(SchoolDirectory.subject(jwt),school,day,StaffTimeAction.CHECK_IN,input.operationId()));
    }
    @PutMapping(DAY+"/check-out")
    ResponseEntity<StaffTimeReceipt> checkOut(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate day,@Valid @RequestBody StaffTimeOperation input){
        return punch(service.punch(SchoolDirectory.subject(jwt),school,day,StaffTimeAction.CHECK_OUT,input.operationId()));
    }
    private static ResponseEntity<StaffTimeReceipt> punch(StaffTimeSave save){
        return response(save.created()?HttpStatus.CREATED:HttpStatus.OK,save.receipt());
    }
    private static <T> ResponseEntity<T> response(HttpStatus status,T body){
        return ResponseEntity.status(status).cacheControl(CacheControl.noStore()).body(body);
    }
}

enum StaffTimeAction { CHECK_IN,CHECK_OUT }
record StaffTimeOperation(@NotNull UUID operationId){
    @JsonAnySetter void unexpected(String ignored,JsonNode value){throw new IllegalArgumentException("Unexpected time record field");}
}
record StaffTimeCapability(boolean enabled,LocalDate schoolToday,String timezone){}
record StaffTimeRecordedDays(LocalDate schoolToday,List<LocalDate> days){}
record StaffTimeHistoryWindow(LocalDate schoolToday,String timezone){}
record OwnStaffTimeDay(UUID id,LocalDate day,String timezone,String state,OffsetDateTime checkedInAt,
    @JsonInclude(JsonInclude.Include.ALWAYS) OffsetDateTime checkedOutAt){}
record StaffTimeReceipt(UUID id,UUID operationId,LocalDate day,String action,OffsetDateTime occurredAt){}
record StaffTimeSave(boolean created,StaffTimeReceipt receipt){}
record StaffTimeClock(OffsetDateTime occurredAt,LocalDate schoolDay){}
record StaffTimePunch(UUID dayId,UUID operationId,LocalDate schoolDay,String timezone,String action,OffsetDateTime occurredAt){
    StaffTimeReceipt receipt(){return new StaffTimeReceipt(dayId,operationId,schoolDay,action,occurredAt);}
}

@Service
class SchoolStaffTimeService {
    private static final String MODULE="staff_time", SELF=MODULE+".self";
    private static final String PUNCHES="""
        select day_id,operation_id,school_day,timezone,action,occurred_at
        from school_staff_time_punch where school_id=:school and staff_subject=:actor
        """;
    private final JdbcClient db;
    private final SchoolService schools;
    SchoolStaffTimeService(JdbcClient db,SchoolService schools){this.db=db;this.schools=schools;}

    @Transactional(readOnly=true)
    StaffTimeCapability capabilities(String actor,UUID school){
        access(actor,school);
        var zone=zone(school,false);
        var clock=clock(zone);
        schools.require(actor,school,SELF);
        return new StaffTimeCapability(true,clock.schoolDay(),zone);
    }

    @Transactional(readOnly=true)
    StaffTimeRecordedDays recordedDays(String actor,UUID school){
        access(actor,school);
        var window=historyWindow(school);
        bindActor(actor);
        // One CHECK_IN is possible per school/account/date. No absent dates or alternate subject.
        var days=scope("""
            select school_day from school_staff_time_punch
            where school_id=:school and staff_subject=:actor and action='CHECK_IN'
              and school_day between :earliest and :today
            order by school_day desc
            """,actor,school).param("earliest",window.schoolToday().minusDays(30))
            .param("today",window.schoolToday()).query(LocalDate.class).list();
        schools.require(actor,school,SELF);
        if(!window.equals(historyWindow(school)))throw conflict();
        return new StaffTimeRecordedDays(window.schoolToday(),List.copyOf(days));
    }
    private StaffTimeHistoryWindow historyWindow(UUID school){
        return db.sql("""
            select (clock_timestamp() at time zone timezone)::date as school_today,timezone
            from school where id=:school and active
            """).param("school",school).query(StaffTimeHistoryWindow.class).optional()
            .orElseThrow(SchoolStaffTimeService::forbidden);
    }

    @Transactional(readOnly=true)
    OwnStaffTimeDay own(String actor,UUID school,LocalDate day){
        access(actor,school);
        var schoolToday=clock(zone(school,false)).schoolDay();
        if(day.isAfter(schoolToday)||day.isBefore(schoolToday.minusDays(30)))throw notFound();
        bindActor(actor);
        var row=scope("""
            select i.day_id as id,i.school_day as day,i.timezone,
                case when o.occurred_at is null then 'OPEN' else 'CLOSED' end as state,
                i.occurred_at as checked_in_at,o.occurred_at as checked_out_at
            from school_staff_time_punch i left join school_staff_time_punch o
              on o.school_id=i.school_id and o.staff_subject=i.staff_subject and o.school_day=i.school_day
                and o.action='CHECK_OUT'
            where i.school_id=:school and i.staff_subject=:actor and i.school_day=:day and i.action='CHECK_IN'
            """,actor,school).param("day",day).query(OwnStaffTimeDay.class).optional()
            .orElseThrow(SchoolStaffTimeService::notFound);
        schools.require(actor,school,SELF);
        return row;
    }

    @Transactional
    StaffTimeSave punch(String actor,UUID school,LocalDate day,StaffTimeAction action,UUID operation){
        // Bind at the last blocking actor lock, after taking a stable school timezone.
        // School branding only locks the school itself and module toggles take their own key.
        access(actor,school);
        var timezone=zone(school,true);
        db.sql("select 1 from (select pg_advisory_xact_lock(hashtextextended(:key,0))) as staff_time_actor_lock")
            .param("key","eduverse:staff-time:"+school+":"+actor).query(Integer.class).single();
        schools.require(actor,school,SELF);
        bindActor(actor);
        var now=clock(timezone);
        requireDay(day,now.schoolDay());

        var byOperation=scope(PUNCHES+" and operation_id=:operation",actor,school)
            .param("operation",operation).query(StaffTimePunch.class).optional();
        if(byOperation.isPresent()){
            var saved=byOperation.get();
            if(!saved.schoolDay().equals(day)||!saved.action().equals(action.name()))throw conflict();
            schools.require(actor,school,SELF);
            return new StaffTimeSave(false,saved.receipt());
        }

        var dayPunches=scope(PUNCHES+" and school_day=:day",actor,school).param("day",day).query(StaffTimePunch.class).list();
        UUID id;
        if(action==StaffTimeAction.CHECK_IN){
            if(!dayPunches.isEmpty())throw conflict();
            id=UUID.randomUUID();
        }else{
            if(dayPunches.size()!=1)throw conflict();
            var start=dayPunches.getFirst();
            if(!start.action().equals("CHECK_IN")||!start.timezone().equals(timezone)||now.occurredAt().isBefore(start.occurredAt()))
                throw conflict();
            id=start.dayId();
        }
        var row=scope("""
            insert into school_staff_time_punch(school_id,staff_subject,school_day,day_id,timezone,action,operation_id,occurred_at)
            values(:school,:actor,:day,:id,:zone,:action,:operation,:clicked)
            returning day_id,operation_id,school_day,timezone,action,occurred_at
            """,actor,school).param("day",day).param("id",id).param("zone",timezone).param("action",action.name())
            .param("operation",operation).param("clicked",now.occurredAt()).query(StaffTimePunch.class).single();
        schools.require(actor,school,SELF);
        requireDay(day,clock(timezone).schoolDay());
        scope("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,occurred_at)
            values(:audit,:school,:actor,:event,:id,:clicked)
            """,actor,school).param("audit",UUID.randomUUID()).param("id",id).param("clicked",row.occurredAt())
            .param("event",action==StaffTimeAction.CHECK_IN?"staff.time.checked-in":"staff.time.checked-out").update();
        return new StaffTimeSave(true,row.receipt());
    }

    private String zone(UUID school,boolean lock){
        return db.sql("select timezone from school where id=:school and active"+(lock?" for share":""))
            .param("school",school).query(String.class).optional().orElseThrow(SchoolStaffTimeService::forbidden);
    }
    private StaffTimeClock clock(String timezone){
        // MATERIALIZED ensures the trusted instant and school-local calendar date derive from the same clock sample.
        return db.sql("""
            with tick as materialized(select clock_timestamp() as occurred_at)
            select occurred_at,(occurred_at at time zone :zone)::date as school_day from tick
            """).param("zone",timezone).query(StaffTimeClock.class).single();
    }
    private void access(String actor,UUID school){
        schools.scope(school);SchoolModuleService.lock(db,school,MODULE,true);schools.require(actor,school,SELF);
    }
    private void bindActor(String actor){
        db.sql("select set_config('eduverse.staff_time_actor',:actor,true)").param("actor",actor).query(String.class).single();
    }
    private JdbcClient.StatementSpec scope(String sql,String actor,UUID school){
        return db.sql(sql).param("actor",actor).param("school",school);
    }
    private static void requireDay(LocalDate requested,LocalDate current){if(!requested.equals(current))throw conflict();}
    private static ResponseStatusException forbidden(){return new ResponseStatusException(HttpStatus.FORBIDDEN);}
    private static ResponseStatusException notFound(){return new ResponseStatusException(HttpStatus.NOT_FOUND);}
    private static ResponseStatusException conflict(){return new ResponseStatusException(HttpStatus.CONFLICT);}
}
