package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import java.time.LocalDate;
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
import org.springframework.transaction.annotation.Isolation;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/v1/schools/{school}/academic-years/{year}/classes/{classId}/activity-log/{day}/{category}/students/{student}/participation")
class ClassActivityParticipation {
    private final ClassActivityParticipationService service;
    ClassActivityParticipation(ClassActivityParticipationService service){this.service=service;}

    @GetMapping
    ResponseEntity<ParticipationMarker> read(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID year,@PathVariable UUID classId,@PathVariable @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate day,
        @PathVariable ClassActivityCategory category,@PathVariable UUID student) {
        var scope=new ParticipationScope(school,year,classId,day,category,student);
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(service.read(SchoolDirectory.subject(jwt),scope));
    }

    @PutMapping(consumes="application/json")
    ResponseEntity<Void> record(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID year,@PathVariable UUID classId,@PathVariable @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate day,
        @PathVariable ClassActivityCategory category,@PathVariable UUID student,@RequestBody JsonNode body) {
        if(!body.isObject()||!body.isEmpty())throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        service.record(SchoolDirectory.subject(jwt),new ParticipationScope(school,year,classId,day,category,student));
        return ResponseEntity.noContent().cacheControl(CacheControl.noStore()).build();
    }
}

record ParticipationMarker(boolean recorded) {}
record ParticipationScope(UUID school,UUID year,UUID classId,LocalDate day,ClassActivityCategory category,UUID student) {}
record ParticipationCalendar(LocalDate schoolToday,LocalDate startsOn,LocalDate endsOn) {}

@Service
class ClassActivityParticipationService {
    private static final String MODULE="class_activity_participation";
    private final JdbcClient db;
    private final SchoolService schools;
    @Value("${eduverse.withdrawal.class-activity-participation-guard-enabled:false}")
    private boolean withdrawalParticipationGuardEnabled;
    @Value("${eduverse.withdrawal.cross-domain-gates-approved:false}")
    private boolean withdrawalCrossDomainGatesApproved;
    ClassActivityParticipationService(JdbcClient db,SchoolService schools){this.db=db;this.schools=schools;}

    @Transactional(isolation=Isolation.READ_COMMITTED)
    ParticipationMarker read(String actor,ParticipationScope s){
        prospectiveGate(actor,s,false);
        check(actor,s,false);
        boolean recorded=recorded(s);
        if(withdrawalParticipationGuardEnabled){
            if(!recorded)guardNewMarker(s);
            reprove(actor,s,false);
        }
        return new ParticipationMarker(recorded);
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    void record(String actor,ParticipationScope s){
        prospectiveGate(actor,s,true);
        check(actor,s,true);
        if(withdrawalParticipationGuardEnabled){
            // The exact existing recorded marker is a receipt, not a new
            // assertion. Keep same-day access/replay without prospective ACL.
            if(recorded(s)){reprove(actor,s,true);return;}
            guardNewMarker(s);
            reprove(actor,s,true);
        }
        UUID id=UUID.randomUUID();
        if(exact("""
            insert into school_class_activity_participation(school_id,year_id,class_id,student_id,activity_on,category,id)
            values(:school,:year,:class,:student,:day,:category,:id)
            on conflict(school_id,year_id,class_id,activity_on,category,student_id) do nothing
            """,s).param("id",id).update()==1)
            db.sql("""
                insert into audit_event(id,school_id,actor_subject,action,resource_id)
                values(:audit,:school,:actor,'class.activity.participation.recorded',:id)
                """).param("audit",UUID.randomUUID()).param("school",s.school()).param("actor",actor).param("id",id).update();
        if(withdrawalParticipationGuardEnabled){
            guardNewMarker(s);
            reprove(actor,s,true);
        }
    }

    private boolean recorded(ParticipationScope s){
        return exact("""
            select exists(select 1 from school_class_activity_participation
              where school_id=:school and year_id=:year and class_id=:class and student_id=:student
                and activity_on=:day and category=:category)
            """,s).query(Boolean.class).single();
    }
    private void prospectiveGate(String actor,ParticipationScope s,boolean writing){
        if(!withdrawalParticipationGuardEnabled)return;
        schools.scope(s.school());require(actor,s.school(),writing);
        // Before the existing module, class staff and placement lock order.
        EnrollmentCutoverLock.prospectiveWriter(db,s.school());
    }
    private void guardNewMarker(ParticipationScope s){
        if(!withdrawalCrossDomainGatesApproved||!db.sql("""
            select has_table_privilege(current_user,'school_withdrawal_intent','SELECT')
               and has_table_privilege(current_user,'school_withdrawal_intent_revision','SELECT')
               and has_table_privilege(current_user,'school_withdrawal_approval_evidence','SELECT')
            """).query(Boolean.class).single())throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE);
        // This is a dated marker: use the exact school-local activity day,
        // not an instant or an inferred active enrollment.
        switch(WithdrawalParticipationEvidence.onSchoolDate(db,
                new WithdrawalParticipationEvidence.Scope(s.school(),s.student(),s.year(),s.classId()),s.day())){
            case NO_RECORDED_CUTOFF,BEFORE_RECORDED_CUTOFF -> {}
            case SCOPE_ABSENT -> throw notFound();
            case EXCLUDED_BY_CUTOFF,UNVERIFIED_RECORDED_EVIDENCE -> throw new ResponseStatusException(HttpStatus.CONFLICT);
        }
    }

    private record CurrentBasis(boolean permitted,LocalDate schoolToday,LocalDate startsOn,LocalDate endsOn,boolean applicable){}
    private void reprove(String actor,ParticipationScope s,boolean writing){
        // One fresh READ COMMITTED observation after potentially blocking
        // INSERT/audit. No new lock order or broader permission.
        var current=exact("""
            with current_member as materialized (
                select sc.id,(clock_timestamp() at time zone sc.timezone)::date school_today
                from school sc join school_membership m on m.school_id=sc.id and m.subject=:actor and m.active
                where sc.id=:school and sc.active
            ), exact_assignment as materialized (
                select y.starts_on,y.ends_on from class_staff a
                join academic_year y on y.school_id=a.school_id and y.id=a.year_id
                where a.school_id=:school and a.year_id=:year and a.class_id=:class and a.subject=:actor
            )
            select exists(select 1 from current_member m where (
                select count(distinct rp.permission) from membership_role mr
                join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                where mr.school_id=m.id and mr.subject=:actor
                  and (rp.permission in ('students.read','class_activities.read','class_activity_participation.read')
                       or (:writing and rp.permission='class_activity_participation.record'))
                  and not exists(select 1 from school_module_catalog mod
                      left join school_module_setting pref on pref.school_id=m.id and pref.module_key=mod.module_key
                      where mod.module_key=split_part(rp.permission,'.',1) and not coalesce(pref.enabled,mod.default_enabled))
                )=case when :writing then 4 else 3 end) permitted,
                (select school_today from current_member) school_today,(select starts_on from exact_assignment) starts_on,
                (select ends_on from exact_assignment) ends_on,
                exists(select 1 from student_placement p
                    join school_class_activity a on a.school_id=p.school_id and a.year_id=p.year_id and a.class_id=p.class_id
                    where p.school_id=:school and p.year_id=:year and p.class_id=:class and p.student_id=:student
                      and p.placed_at<=statement_timestamp() and a.activity_on=:day and a.category=:category
                      and not exists(select 1 from student_promotion m where m.school_id=p.school_id
                          and m.source_year_id=p.year_id and m.student_id=p.student_id)) applicable
            """,s).param("actor",actor).param("writing",writing).query(CurrentBasis.class).single();
        if(!current.permitted())throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        if(current.schoolToday()==null||current.startsOn()==null||current.endsOn()==null||!current.applicable())throw notFound();
        if(!s.day().equals(current.schoolToday())||s.day().getYear()<1900||s.day().getYear()>9999||
            s.day().isBefore(current.startsOn())||s.day().isAfter(current.endsOn()))
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
    }

    private void check(String actor,ParticipationScope s,boolean writing){
        schools.scope(s.school());
        require(actor,s.school(),writing);
        SchoolModuleService.lock(db,s.school(),"class_activities",true);
        SchoolModuleService.lock(db,s.school(),MODULE,true);
        require(actor,s.school(),writing);
        ClassStaffService.scopedLock(db,s.school(),s.year(),s.classId(),actor,true);
        boolean assigned=classScope("""
            select exists(select 1 from class_staff
                where school_id=:school and year_id=:year and class_id=:class and subject=:actor)
            """,s).param("actor",actor).query(Boolean.class).single();
        if(!assigned)throw notFound();
        PlacementWriterLock.acquire(db,s.school(),s.student());
        var calendar=classScope("""
            select (statement_timestamp() at time zone sc.timezone)::date as school_today,y.starts_on,y.ends_on
            from class_staff a join academic_year y on y.school_id=a.school_id and y.id=a.year_id
            join school sc on sc.id=a.school_id and sc.active
            where a.school_id=:school and a.year_id=:year and a.class_id=:class and a.subject=:actor
            for share of a,sc
            """,s).param("actor",actor).query(ParticipationCalendar.class).optional()
            .orElseThrow(ClassActivityParticipationService::notFound);
        if(!s.day().equals(calendar.schoolToday())||s.day().getYear()<1900||s.day().getYear()>9999||
            s.day().isBefore(calendar.startsOn())||s.day().isAfter(calendar.endsOn()))
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        boolean applicable=exact("""
            select exists(
                select 1 from student_placement p
                join school_class_activity a on a.school_id=p.school_id and a.year_id=p.year_id and a.class_id=p.class_id
                where p.school_id=:school and p.year_id=:year and p.class_id=:class and p.student_id=:student
                  and p.placed_at<=statement_timestamp() and a.activity_on=:day and a.category=:category
                  and not exists(select 1 from student_promotion m where m.school_id=p.school_id
                      and m.source_year_id=p.year_id and m.student_id=p.student_id))
            """,s).query(Boolean.class).single();
        if(!applicable)throw notFound();
        require(actor,s.school(),writing);
    }

    private void require(String actor,UUID school,boolean writing){
        schools.require(actor,school,"students.read");
        schools.require(actor,school,"class_activities.read");
        schools.require(actor,school,MODULE+".read");
        if(writing)schools.require(actor,school,MODULE+".record");
    }
    private JdbcClient.StatementSpec classScope(String sql,ParticipationScope s){
        return db.sql(sql).param("school",s.school()).param("year",s.year()).param("class",s.classId());
    }
    private JdbcClient.StatementSpec exact(String sql,ParticipationScope s){
        return classScope(sql,s).param("student",s.student()).param("day",s.day()).param("category",s.category().name());
    }
    private static ResponseStatusException notFound(){return new ResponseStatusException(HttpStatus.NOT_FOUND);}
}
