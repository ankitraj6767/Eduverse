package com.eduverse;

import jakarta.validation.Valid;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;
import java.time.LocalDate;
import java.util.List;
import java.util.UUID;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/v1/schools/{school}")
class ClassStaff {
    private final ClassStaffService staff;
    ClassStaff(ClassStaffService staff) { this.staff=staff; }

    @GetMapping("/my-classes")
    List<AssignedClass> myClasses(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school) {
        return staff.myClasses(SchoolDirectory.subject(jwt),school);
    }

    @PutMapping("/academic-years/{year}/classes/{classId}/staff")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    void assign(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,
                @PathVariable UUID classId,@Valid @RequestBody ClassStaffGrant body) {
        staff.change(SchoolDirectory.subject(jwt),school,year,classId,body.subject(),body.canMarkAttendance());
    }

    @DeleteMapping("/academic-years/{year}/classes/{classId}/staff")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    void revoke(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,
                @PathVariable UUID classId,@Valid @RequestBody RoleMember body) {
        staff.change(SchoolDirectory.subject(jwt),school,year,classId,body.subject(),null);
    }
}

record ClassStaffGrant(@NotBlank @Size(max=255) String subject,@NotNull Boolean canMarkAttendance) {}
record AssignedClass(UUID yearId,String yearLabel,LocalDate startsOn,LocalDate endsOn,UUID classId,
                     String label,String section,boolean attendanceAvailable,boolean canMarkAttendance) {}

@Service
class ClassStaffService {
    private final JdbcClient db;
    private final SchoolService schools;
    ClassStaffService(JdbcClient db,SchoolService schools) { this.db=db; this.schools=schools; }

    @Transactional
    List<AssignedClass> myClasses(String actor,UUID school) {
        if (!activeMember(actor,school)) throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        schools.scope(school);
        return db.sql("""
            select y.id as year_id,y.label as year_label,y.starts_on,y.ends_on,c.id as class_id,c.label,c.section,
                coalesce(settings.enabled,true) as attendance_available,
                (a.can_mark_attendance and coalesce(settings.enabled,true)) as can_mark_attendance
            from class_staff a
            join academic_class c on c.school_id=a.school_id and c.year_id=a.year_id and c.id=a.class_id
            join academic_year y on y.school_id=a.school_id and y.id=a.year_id
            left join school_module_setting settings on settings.school_id=a.school_id and settings.module_key='attendance'
            where a.school_id=:school and a.subject=:subject
            order by y.starts_on desc,c.label,c.section,c.id limit 400
            """).param("school",school).param("subject",actor).query(AssignedClass.class).list();
    }

    @Transactional
    void change(String actor,UUID school,UUID year,UUID classId,String subject,Boolean marking) {
        requireManager(actor,school,marking);
        if (marking!=null) SchoolModuleService.lock(db,school,"attendance",true);
        scopedLock(db,school,year,classId,subject,false);
        requireManager(actor,school,marking);
        schools.scope(school);
        boolean classExists=db.sql("""
            select exists(select 1 from academic_class where school_id=:school and year_id=:year and id=:class)
            """).param("school",school).param("year",year).param("class",classId).query(Boolean.class).single();
        if (!classExists || (marking!=null && !activeMember(subject,school))) {
            throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        }
        var sql=marking==null ? """
            delete from class_staff where school_id=:school and year_id=:year and class_id=:class and subject=:subject
            """ : """
            insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance)
            values(:school,:year,:class,:subject,:marking)
            on conflict(school_id,year_id,class_id,subject) do update set can_mark_attendance=excluded.can_mark_attendance
            where class_staff.can_mark_attendance is distinct from excluded.can_mark_attendance
            """;
        var statement=db.sql(sql).param("school",school).param("year",year).param("class",classId).param("subject",subject);
        if (marking!=null) statement.param("marking",marking);
        if (statement.update()==0) return;
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_subject)
            values(:id,:school,:actor,:action,:class,:subject)
            """).param("id",UUID.randomUUID()).param("school",school).param("actor",actor).param("class",classId)
            .param("subject",subject).param("action",marking==null?"academic.class-staff.revoked":
                marking?"academic.class-staff.granted-marking":"academic.class-staff.granted-view").update();
    }

    private void requireManager(String actor,UUID school,Boolean marking) {
        schools.require(actor,school,"academics.class-staff.manage");
        schools.require(actor,school,"academics.manage");
        if (marking!=null) {
            schools.require(actor,school,"academics.read");
            schools.require(actor,school,"students.read");
            schools.require(actor,school,"attendance.read");
            if (marking) schools.require(actor,school,"attendance.manage");
        }
    }

    boolean assigned(String subject,UUID school,UUID year,UUID classId,boolean needsMarking) {
        return db.sql("""
            select exists(select 1 from class_staff a
                join school_membership m on m.school_id=a.school_id and m.subject=a.subject and m.active
                join school s on s.id=a.school_id and s.active
                where a.school_id=:school and a.year_id=:year and a.class_id=:class and a.subject=:subject
                and (not :mark or a.can_mark_attendance))
            """).param("school",school).param("year",year).param("class",classId).param("subject",subject)
            .param("mark",needsMarking).query(Boolean.class).single();
    }

    private boolean activeMember(String actor,UUID school) {
        return db.sql("""
            select exists(select 1 from school_membership m join school s on s.id=m.school_id and s.active
                where m.school_id=:school and m.subject=:subject and m.active)
            """).param("school",school).param("subject",actor).query(Boolean.class).single();
    }

    static void scopedLock(JdbcClient db,UUID school,UUID year,UUID cls,String subject,boolean shared) {
        String operation=shared?"pg_advisory_xact_lock_shared":"pg_advisory_xact_lock";
        db.sql("select 1 from (select "+operation+"(hashtextextended(:key,0))) as classroom_lock")
            .param("key","eduverse:class-staff:"+school+":"+year+":"+cls+":"+subject).query(Integer.class).single();
    }
}
