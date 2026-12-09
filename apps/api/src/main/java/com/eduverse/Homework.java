package com.eduverse;

import jakarta.validation.Valid;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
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
class Homework {
    private final HomeworkService homework;
    Homework(HomeworkService homework) { this.homework=homework; }

    @GetMapping("/academic-years/{year}/classes/{cls}/homework")
    List<HomeworkView> items(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,@PathVariable UUID cls,
            @RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return homework.items(SchoolDirectory.subject(jwt),school,year,cls,limit,after);
    }

    @GetMapping("/academic-years/{year}/classes/{cls}/homework-options")
    HomeworkOptions options(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable UUID year,@PathVariable UUID cls) {
        return homework.options(SchoolDirectory.subject(jwt),school,year,cls);
    }

    @PostMapping("/academic-years/{year}/classes/{cls}/homework")
    @ResponseStatus(HttpStatus.CREATED)
    HomeworkView create(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,@PathVariable UUID cls,
            @Valid @RequestBody NewHomework body) {
        return homework.create(SchoolDirectory.subject(jwt),school,year,cls,body);
    }

    @PutMapping("/academic-years/{year}/classes/{cls}/homework/{id}/publication")
    HomeworkView publish(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,@PathVariable UUID cls,
            @PathVariable UUID id,@Valid @RequestBody HomeworkPublication body) {
        return homework.publish(SchoolDirectory.subject(jwt),school,year,cls,id,body);
    }

    @GetMapping("/my-homework")
    List<FamilyHomework> family(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return homework.family(SchoolDirectory.subject(jwt),school,limit,after);
    }
}

record HomeworkOptions(List<AcademicTerm> terms,List<AcademicSubject> subjects,boolean canManage) {}
record HomeworkView(UUID id,UUID termId,UUID subjectId,String subjectLabel,String title,String instructions,LocalDate dueOn,
                    boolean published,long revision) {}
record FamilyHomework(UUID id,String classLabel,String section,String subjectLabel,String title,String instructions,LocalDate dueOn) {}
record NewHomework(@NotNull UUID termId,@NotNull UUID subjectId,@NotBlank @Size(max=140) String title,
                   @NotBlank @Size(max=4000) String instructions,@NotNull LocalDate dueOn) {}
record HomeworkPublication(@NotNull Boolean published,@NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision) {}

@Service
class HomeworkService {
    private static final String READ="academics.assignments.read";
    private static final String MANAGE="academics.assignments.manage";
    private static final String SELECT="""
        select h.id,h.term_id,h.subject_id,s.label as subject_label,h.title,h.instructions,h.due_on,h.published,h.revision
        from class_homework h join academic_subject s on s.school_id=h.school_id and s.year_id=h.year_id and s.id=h.subject_id
        where h.school_id=:school and h.year_id=:year and h.class_id=:class
        """;
    private final JdbcClient db;
    private final SchoolService schools;
    private final ClassStaffService staff;
    HomeworkService(JdbcClient db,SchoolService schools,ClassStaffService staff) {
        this.db=db; this.schools=schools; this.staff=staff;
    }

    @Transactional
    List<HomeworkView> items(String actor,UUID school,UUID year,UUID cls,int limit,UUID after) {
        boolean canManage=access(actor,school,year,cls,false);
        var query=scope(SELECT+" and (:canManage or h.published)"+(after==null?"":" and h.id>:after")+
            " order by h.id limit :limit",school,year,cls).param("canManage",canManage).param("limit",limit);
        if(after!=null) query.param("after",after);
        return query.query(HomeworkView.class).list();
    }

    @Transactional
    HomeworkOptions options(String actor,UUID school,UUID year,UUID cls) {
        boolean manage=access(actor,school,year,cls,false);
        var terms=db.sql("""
            select id,label,starts_on,ends_on from academic_term where school_id=:school and year_id=:year
            order by starts_on,id limit 100
            """).param("school",school).param("year",year).query(AcademicTerm.class).list();
        var subjects=db.sql("""
            select id,code,label from academic_subject where school_id=:school and year_id=:year
            order by code,id limit 400
            """).param("school",school).param("year",year).query(AcademicSubject.class).list();
        return new HomeworkOptions(terms,subjects,manage);
    }

    @Transactional
    HomeworkView create(String actor,UUID school,UUID year,UUID cls,NewHomework body) {
        access(actor,school,year,cls,true);
        var term=db.sql("""
            select id,label,starts_on,ends_on from academic_term where school_id=:school and year_id=:year and id=:term
            """).param("school",school).param("year",year).param("term",body.termId()).query(AcademicTerm.class).optional()
            .orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
        if(body.dueOn().isBefore(term.startsOn())||body.dueOn().isAfter(term.endsOn()))
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        boolean subject=db.sql("""
            select exists(select 1 from academic_subject where school_id=:school and year_id=:year and id=:subject)
            """).param("school",school).param("year",year).param("subject",body.subjectId()).query(Boolean.class).single();
        if(!subject) throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        UUID item=UUID.randomUUID();
        scope("""
            insert into class_homework(school_id,year_id,class_id,term_id,subject_id,id,title,instructions,due_on)
            values(:school,:year,:class,:term,:subject,:id,:title,:instructions,:due)
            """,school,year,cls).param("term",body.termId()).param("subject",body.subjectId()).param("id",item)
            .param("title",body.title().strip()).param("instructions",body.instructions().strip()).param("due",body.dueOn()).update();
        audit(actor,school,cls,item,"academic.homework.created");
        return find(school,year,cls,item);
    }

    @Transactional
    HomeworkView publish(String actor,UUID school,UUID year,UUID cls,UUID id,HomeworkPublication body) {
        access(actor,school,year,cls,true);
        int count=scope("""
            update class_homework set published=:published,revision=revision+1
            where school_id=:school and year_id=:year and class_id=:class and id=:id and revision=:revision
            """,school,year,cls).param("id",id).param("published",body.published()).param("revision",body.expectedRevision()).update();
        var view=find(school,year,cls,id);
        if(count==0) throw new ResponseStatusException(HttpStatus.CONFLICT);
        audit(actor,school,cls,id,body.published()?"academic.homework.published":"academic.homework.unpublished");
        return view;
    }

    @Transactional
    List<FamilyHomework> family(String actor,UUID school,int limit,UUID after) {
        schools.scope(school);
        // Keep membership, publication and placement in the same read snapshot.
        // A left-join sentinel distinguishes an eligible empty page from denial.
        String query="""
            with active_member as (
                select m.school_id,m.subject from school_membership m
                join school s on s.id=m.school_id and s.active
                where m.school_id=:school and m.subject=:actor and m.active
            )
            select item.id,item.class_label,item.section,item.subject_label,item.title,item.instructions,item.due_on
            from active_member
            left join lateral (
                select h.id,c.label as class_label,c.section,s.label as subject_label,h.title,h.instructions,h.due_on
                from class_homework h join academic_subject s on s.school_id=h.school_id and s.year_id=h.year_id and s.id=h.subject_id
                join academic_class c on c.school_id=h.school_id and c.year_id=h.year_id and c.id=h.class_id
                where h.school_id=active_member.school_id and h.published and exists (
                    select 1 from guardian_relationship g join student_placement p
                      on p.school_id=g.school_id and p.student_id=g.student_id
                    where g.school_id=active_member.school_id and g.subject=active_member.subject and g.revoked_at is null
                      and p.year_id=h.year_id and p.class_id=h.class_id)
            """;
        var list=db.sql(query+(after==null?"":" and h.id>:after")
                +" order by h.id limit :limit) item on true order by item.id")
            .param("school",school).param("actor",actor).param("limit",limit);
        if(after!=null) list.param("after",after);
        var rows=list.query(FamilyHomework.class).list();
        if(rows.isEmpty()) throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        return rows.getFirst().id()==null?List.of():rows;
    }

    boolean access(String actor,UUID school,UUID year,UUID cls,boolean write) {
        schools.scope(school);
        boolean wideManage=schools.hasPermission(actor,school,"academics.manage");
        boolean broadRead=wideManage||schools.hasPermission(actor,school,"academics.read");
        boolean mayManage=schools.hasPermission(actor,school,MANAGE);
        boolean mayRead=mayManage||schools.hasPermission(actor,school,READ);
        boolean assigned=false;
        if((write&&!wideManage)||(!write&&!broadRead)||(mayManage&&!wideManage)) {
            if(staff.assigned(actor,school,year,cls,false)) {
                ClassStaffService.scopedLock(db,school,year,cls,actor,true);
                assigned=staff.assigned(actor,school,year,cls,false);
            }
        }
        boolean manager=mayManage&&(wideManage||assigned);
        if((write&&!manager)||(!write&&(!mayRead||(!broadRead&&!assigned))))
            throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        if(!scope("""
            select exists(select 1 from academic_class where school_id=:school and year_id=:year and id=:class)
            """,school,year,cls).query(Boolean.class).single()) throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        return manager;
    }

    private JdbcClient.StatementSpec scope(String sql,UUID school,UUID year,UUID cls) {
        return db.sql(sql).param("school",school).param("year",year).param("class",cls);
    }

    private HomeworkView find(UUID school,UUID year,UUID cls,UUID id) {
        return scope(SELECT+" and h.id=:id",school,year,cls).param("id",id).query(HomeworkView.class).optional()
            .orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
    }

    private void audit(String actor,UUID school,UUID cls,UUID id,String verb) {
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id)
            values(:audit,:school,:actor,:action,:id,:class)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor)
            .param("action",verb).param("id",id).param("class",cls).update();
    }
}
