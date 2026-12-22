package com.eduverse;

import jakarta.validation.Valid;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotNull;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import org.springframework.beans.factory.annotation.Value;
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
class SchoolTransportAssignments {
    private static final String STAFF="/transport/students/{student}/assignment";
    private final SchoolTransportAssignmentService assignments;
    SchoolTransportAssignments(SchoolTransportAssignmentService assignments) { this.assignments=assignments; }
    @GetMapping("/transport/assignment-capabilities")
    ResponseEntity<TransportAssignmentCapability> capability(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school) {
        return result(HttpStatus.OK,assignments.capability(SchoolDirectory.subject(jwt),school));
    }
    @GetMapping("/transport/assignment-route-options")
    ResponseEntity<List<TransportAssignmentRouteOption>> routeOptions(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @RequestParam(defaultValue="40") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return result(HttpStatus.OK,assignments.routeOptions(SchoolDirectory.subject(jwt),school,limit,after));
    }
    @GetMapping("/transport/assignment-route-options/{route}/stops")
    ResponseEntity<List<TransportStop>> stopOptions(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID route) {
        return result(HttpStatus.OK,assignments.stopOptions(SchoolDirectory.subject(jwt),school,route));
    }
    @GetMapping("/transport/students/{student}/assignment-options")
    ResponseEntity<TransportStudentEligibility> studentEligibility(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID student) {
        return result(HttpStatus.OK,assignments.eligibility(SchoolDirectory.subject(jwt),school,student));
    }
    @GetMapping(STAFF)
    ResponseEntity<StaffTransportAssignment> staff(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID student) {
        return result(HttpStatus.OK,assignments.staff(SchoolDirectory.subject(jwt),school,student));
    }
    @PostMapping(STAFF)
    ResponseEntity<StaffTransportAssignment> assign(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID student,
        @Valid @RequestBody NewTransportAssignment body) {
        return result(HttpStatus.CREATED,assignments.assign(SchoolDirectory.subject(jwt),school,student,body));
    }
    @PutMapping(STAFF+"/{assignment}/revoke")
    ResponseEntity<StaffTransportAssignment> revoke(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID student,
        @PathVariable UUID assignment) {
        return result(HttpStatus.OK,assignments.revoke(SchoolDirectory.subject(jwt),school,student,assignment));
    }
    @GetMapping("/my-transport/capabilities")
    ResponseEntity<PrivateTransportCapability> memberCapability(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school) {
        return result(HttpStatus.OK,assignments.memberCapability(SchoolDirectory.subject(jwt),school));
    }
    @GetMapping({"/my-transport/assignment","/my-transport/children/{child}/assignment"})
    ResponseEntity<PrivateTransportStop> member(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable(required=false) UUID child) {
        return result(HttpStatus.OK,assignments.member(SchoolDirectory.subject(jwt),school,child));
    }
    private static <T> ResponseEntity<T> result(HttpStatus status,T body) {
        return ResponseEntity.status(status).cacheControl(CacheControl.noStore()).body(body);
    }
}
record TransportAssignmentCapability(boolean canManage) {}
record TransportAssignmentRouteOption(UUID id,String code,String label) {}
record TransportStudentEligibility(boolean eligible) {}
record NewTransportAssignment(@NotNull UUID routeId,@NotNull UUID stopId) {}
record StaffTransportAssignment(UUID id,UUID routeId,UUID stopId,String routeLabel,String stopLabel,
                                String pickup,String dropOff,String timezone,LocalDate assignedOn,boolean active) {}
record PrivateTransportCapability(boolean enabled) {}
record PrivateTransportStop(String routeLabel,String stopLabel,String pickup,String dropOff,String timezone) {}

@Service
class SchoolTransportAssignmentService {
    private static final String MANAGE="transport.assignments.manage";
    private static final String ASSIGNMENT="""
        from transport_assignment a join transport_stop st on st.school_id=a.school_id and st.route_id=a.route_id and st.id=a.stop_id
        join transport_route r on r.school_id=a.school_id and r.id=a.route_id
        join school sc on sc.id=a.school_id and sc.active
        where a.school_id=:school
        """;
    private static final String LABELS="""
        r.label as route_label,st.label as stop_label,
        to_char(date '2000-01-01'+st.pickup,'HH24:MI') as pickup,to_char(date '2000-01-01'+st.drop_off,'HH24:MI') as drop_off,
        sc.timezone
        """;
    private static final String CURRENT="""
        select 1 from student_placement p join academic_year y on y.school_id=p.school_id and y.id=p.year_id
        where p.school_id=a.school_id and p.student_id=a.student_id and
        (now() at time zone sc.timezone)::date between y.starts_on and y.ends_on
        """;
    private final JdbcClient db;
    private final SchoolService schools;
    @Value("${eduverse.withdrawal.transport-assignment-guard-enabled:false}")
    private boolean withdrawalTransportGuardEnabled;
    @Value("${eduverse.withdrawal.cross-domain-gates-approved:false}")
    private boolean withdrawalCrossDomainGatesApproved;
    SchoolTransportAssignmentService(JdbcClient db,SchoolService schools) { this.db=db; this.schools=schools; }
    @Transactional
    TransportAssignmentCapability capability(String actor,UUID school) {
        staffAccess(actor,school);
        return new TransportAssignmentCapability(true);
    }
    @Transactional
    List<TransportAssignmentRouteOption> routeOptions(String actor,UUID school,int limit,UUID after) {
        staffAccess(actor,school);
        var q=db.sql("select id,code,label from transport_route where school_id=:school and state='PUBLISHED'"+
            (after==null?"":" and id>:after")+" order by id limit :limit").param("school",school).param("limit",limit);
        if(after!=null) q.param("after",after);
        return q.query(TransportAssignmentRouteOption.class).list();
    }
    @Transactional
    List<TransportStop> stopOptions(String actor,UUID school,UUID route) {
        staffAccess(actor,school);
        var published=db.sql("select id from transport_route where school_id=:school and id=:route and state='PUBLISHED' for share")
            .param("school",school).param("route",route).query(UUID.class).optional();
        if(published.isEmpty()) throw notFound();
        return db.sql("""
            select id,position,label,to_char(date '2000-01-01'+pickup,'HH24:MI') as pickup,
               to_char(date '2000-01-01'+drop_off,'HH24:MI') as drop_off
            from transport_stop where school_id=:school and route_id=:route order by position
            """).param("school",school).param("route",route).query(TransportStop.class).list();
    }
    @Transactional
    TransportStudentEligibility eligibility(String actor,UUID school,UUID student) {
        staffAccess(actor,school);
        boolean eligible=db.sql("""
            select exists(select 1 from student_placement p
               join academic_year y on y.school_id=p.school_id and y.id=p.year_id
               where p.school_id=st.school_id and p.student_id=st.id
                 and (now() at time zone sc.timezone)::date between y.starts_on and y.ends_on)
            from student st join school sc on sc.id=st.school_id and sc.active
            where st.school_id=:school and st.id=:student
            """).param("school",school).param("student",student).query(Boolean.class).optional()
            .orElseThrow(SchoolTransportAssignmentService::notFound);
        return new TransportStudentEligibility(eligible);
    }
    @Transactional
    StaffTransportAssignment staff(String actor,UUID school,UUID student) {
        staffAccess(actor,school);
        return find(school,student,null);
    }
    @Transactional
    StaffTransportAssignment assign(String actor,UUID school,UUID student,NewTransportAssignment input) {
        if(withdrawalTransportGuardEnabled){
            schools.scope(school);
            schools.require(actor,school,MANAGE);
            schools.require(actor,school,"students.read");
            // Scope/initial grants only. staffAccess acquires the transport
            // module key, so it must follow the common school cutover gate.
            EnrollmentCutoverLock.prospectiveWriter(db,school);
        }
        staffAccess(actor,school);
        var state=db.sql("select state from transport_route where school_id=:school and id=:route for share")
            .param("school",school).param("route",input.routeId()).query(String.class).optional()
            .orElseThrow(SchoolTransportAssignmentService::notFound);
        if(!state.equals("PUBLISHED")) throw conflict();
        boolean exact=db.sql("select exists(select 1 from transport_stop where school_id=:school and route_id=:route and id=:stop)")
            .param("school",school).param("route",input.routeId()).param("stop",input.stopId()).query(Boolean.class).single();
        if(!exact) throw notFound();
        staffAccess(actor,school);
        var placement=withdrawalTransportGuardEnabled?prospectiveAssignment(actor,school,student,input):null;
        LocalDate today=placement!=null?placement.schoolToday():db.sql("""
            select (now() at time zone sc.timezone)::date
            from school sc where sc.id=:school and sc.active and exists (
              select 1 from student_placement p join academic_year y on y.school_id=p.school_id and y.id=p.year_id
              where p.school_id=sc.id and p.student_id=:student and (now() at time zone sc.timezone)::date between y.starts_on and y.ends_on)
            """).param("school",school).param("student",student).query(LocalDate.class).optional()
            .orElseThrow(SchoolTransportAssignmentService::notFound);
        UUID assignment=UUID.randomUUID();
        var write=db.sql(placement==null?"""
            insert into transport_assignment(school_id,id,student_id,route_id,stop_id,assigned_on)
            values(:school,:id,:student,:route,:stop,:today) on conflict do nothing
            """:"""
            insert into transport_assignment(school_id,id,student_id,route_id,stop_id,assigned_on,assigned_at)
            values(:school,:id,:student,:route,:stop,:today,:instant) on conflict do nothing
            """).param("school",school).param("id",assignment).param("student",student).param("route",input.routeId())
            .param("stop",input.stopId()).param("today",today);
        if(placement!=null)write.param("instant",placement.observedAt());
        if(write.update()!=1)throw conflict();
        audit(actor,school,student,assignment,"transport.assignment.created");
        var saved=find(school,student,assignment);
        if(withdrawalTransportGuardEnabled){
            // Reprove both effective grants and exact current placement,
            // route/stop and fresh school day/onset after possible FK waits.
            var fresh=prospectiveAssignment(actor,school,student,input);
            if(!placement.yearId().equals(fresh.yearId())||!placement.classId().equals(fresh.classId())||
                !placement.schoolToday().equals(fresh.schoolToday())||!saved.assignedOn().equals(fresh.schoolToday()))
                throw conflict();
        }
        return saved;
    }
    @Transactional
    StaffTransportAssignment revoke(String actor,UUID school,UUID student,UUID assignment) {
        staffAccess(actor,school);
        int changed=db.sql("""
            update transport_assignment set revoked_at=now() where school_id=:school and student_id=:student and id=:id and revoked_at is null
            """).param("school",school).param("student",student).param("id",assignment).update();
        if(changed==1) audit(actor,school,student,assignment,"transport.assignment.revoked");
        return find(school,student,assignment);
    }
    @Transactional
    PrivateTransportCapability memberCapability(String actor,UUID school) {
        schools.scope(school);
        SchoolModuleService.lock(db,school,"transport",true);
        if(!db.sql("""
            select exists(select 1 from school_membership m join school s on s.id=m.school_id and s.active
                where m.school_id=:school and m.subject=:actor and m.active)
            """).param("school",school).param("actor",actor).query(Boolean.class).single()) throw forbidden();
        return new PrivateTransportCapability(enabled(school));
    }
    @Transactional
    PrivateTransportStop member(String actor,UUID school,UUID child) {
        schools.scope(school);
        SchoolModuleService.lock(db,school,"transport",true);
        if(!enabled(school)) throw forbidden();
        String relation=child==null?"student_account":"guardian_relationship";
        String link="""
            exists(select 1 from
            """+relation+" "+"""
            link join school_membership m on m.school_id=link.school_id and m.subject=link.subject and m.active
            where link.school_id=a.school_id and link.student_id=a.student_id and link.subject=:actor and link.revoked_at is null)
            """;
        var q=db.sql("select "+LABELS+ASSIGNMENT+" and a.revoked_at is null and r.state='PUBLISHED' and "+link+
            " and exists("+CURRENT+")"+(child==null?"":" and a.student_id=:child")).param("school",school).param("actor",actor);
        if(child!=null) q.param("child",child);
        return q.query(PrivateTransportStop.class).optional().orElseThrow(SchoolTransportAssignmentService::notFound);
    }
    private record ProspectiveAssignment(UUID yearId,UUID classId,LocalDate schoolToday,OffsetDateTime observedAt,
        String routeState,UUID stopId){}
    private ProspectiveAssignment prospectiveAssignment(String actor,UUID school,UUID student,NewTransportAssignment input){
        if(!withdrawalCrossDomainGatesApproved||!db.sql("""
            select has_table_privilege(current_user,'school_withdrawal_intent','SELECT')
               and has_table_privilege(current_user,'school_withdrawal_intent_revision','SELECT')
               and has_table_privilege(current_user,'school_withdrawal_approval_evidence','SELECT')
            """).query(Boolean.class).single())throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE);
        // Current school-wide assignment is not bound to a placement in V49.
        // Only a unique current placement can provide an unambiguous dated
        // eligibility basis. Never pick an arbitrary first or infer policy
        // from "any placement" if multiple current years overlap.
        var rows=db.sql("""
            with wall_clock as materialized (select clock_timestamp() as observed_at),
            permitted as materialized (
                select sc.id,(wall_clock.observed_at at time zone sc.timezone)::date as school_today,wall_clock.observed_at
                from school sc join school_membership m on m.school_id=sc.id and m.subject=:actor and m.active
                cross join wall_clock
                where sc.id=:school and sc.active and (
                    select count(distinct rp.permission) from membership_role mr
                    join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                    left join school_module_catalog mod on mod.module_key=split_part(rp.permission,'.',1)
                    left join school_module_setting pref on pref.school_id=mr.school_id and pref.module_key=mod.module_key
                    where mr.school_id=m.school_id and mr.subject=m.subject
                      and rp.permission in ('transport.assignments.manage','students.read')
                      and coalesce(pref.enabled,mod.default_enabled,true)
                )=2
            )
            select selected.year_id,selected.class_id,p.school_today,p.observed_at,r.state as route_state,st.id as stop_id
            from permitted p
            left join transport_route r on r.school_id=p.id and r.id=:route
            left join transport_stop st on st.school_id=r.school_id and st.route_id=r.id and st.id=:stop
            left join lateral (
                select placement.year_id,placement.class_id from student_placement placement
                join academic_year y on y.school_id=placement.school_id and y.id=placement.year_id
                join academic_class c on c.school_id=placement.school_id and c.year_id=placement.year_id and c.id=placement.class_id
                where placement.school_id=p.id and placement.student_id=:student
                    and p.school_today between y.starts_on and y.ends_on
                order by placement.year_id,placement.class_id limit 2
            ) selected on true
            """).param("actor",actor).param("school",school).param("student",student)
            .param("route",input.routeId()).param("stop",input.stopId()).query(ProspectiveAssignment.class).list();
        if(rows.isEmpty())throw forbidden();
        if(rows.size()!=1)throw conflict();
        var scope=rows.getFirst();
        if(scope.routeState()==null||scope.stopId()==null||scope.yearId()==null||scope.classId()==null)throw notFound();
        if(!scope.routeState().equals("PUBLISHED"))throw conflict();
        var exact=new WithdrawalParticipationEvidence.Scope(school,student,scope.yearId(),scope.classId());
        accept(WithdrawalParticipationEvidence.onSchoolDate(db,exact,scope.schoolToday()));
        accept(WithdrawalParticipationEvidence.atInstant(db,exact,scope.observedAt().toInstant()));
        return scope;
    }
    private static void accept(WithdrawalParticipationEvidence.Observation evidence){
        switch(evidence){
            case NO_RECORDED_CUTOFF,BEFORE_RECORDED_CUTOFF -> {}
            case SCOPE_ABSENT -> throw notFound();
            case UNVERIFIED_RECORDED_EVIDENCE,EXCLUDED_BY_CUTOFF -> throw conflict();
        }
    }
    private StaffTransportAssignment find(UUID school,UUID student,UUID id) {
        var q=db.sql("select a.id,a.route_id,a.stop_id,a.assigned_on,a.revoked_at is null as active,"+LABELS+ASSIGNMENT+
            " and a.student_id=:student "+(id==null?"and a.revoked_at is null":"and a.id=:id"))
            .param("school",school).param("student",student);
        if(id!=null) q.param("id",id);
        return q.query(StaffTransportAssignment.class).optional().orElseThrow(SchoolTransportAssignmentService::notFound);
    }
    private boolean enabled(UUID school) {
        return db.sql("""
            select coalesce(s.enabled,c.default_enabled) from school_module_catalog c
            left join school_module_setting s on s.school_id=:school and s.module_key=c.module_key
            where c.module_key='transport'
            """).param("school",school).query(Boolean.class).single();
    }
    private void staffAccess(String actor,UUID school) {
        schools.scope(school);
        SchoolModuleService.lock(db,school,"transport",true);
        schools.require(actor,school,MANAGE);
        schools.require(actor,school,"students.read");
    }
    private void audit(String actor,UUID school,UUID student,UUID assignment,String action) {
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id)
            values(:audit,:school,:actor,:action,:resource,:target)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor).param("action",action)
            .param("resource",assignment).param("target",student).update();
    }
    private static ResponseStatusException conflict() { return new ResponseStatusException(HttpStatus.CONFLICT); }
    private static ResponseStatusException notFound() { return new ResponseStatusException(HttpStatus.NOT_FOUND); }
    private static ResponseStatusException forbidden() { return new ResponseStatusException(HttpStatus.FORBIDDEN); }
}
