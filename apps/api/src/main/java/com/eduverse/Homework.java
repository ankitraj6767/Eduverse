package com.eduverse;

import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.Valid;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;
import java.time.LocalDate;
import java.util.List;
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
@RequestMapping("/api/v1/schools/{school}")
class Homework {
    private final HomeworkService homework;
    Homework(HomeworkService homework) { this.homework=homework; }

    @GetMapping("/academic-years/{year}/classes/{cls}/homework")
    ResponseEntity<List<HomeworkView>> items(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,@PathVariable UUID cls,
            @RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(homework.items(SchoolDirectory.subject(jwt),school,year,cls,limit,after));
    }

    @GetMapping("/academic-years/{year}/classes/{cls}/homework-options")
    ResponseEntity<HomeworkOptions> options(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable UUID year,@PathVariable UUID cls) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(homework.options(SchoolDirectory.subject(jwt),school,year,cls));
    }

    @PostMapping("/academic-years/{year}/classes/{cls}/homework")
    ResponseEntity<HomeworkView> create(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,@PathVariable UUID cls,
            @Valid @RequestBody NewHomework body) {
        return ResponseEntity.status(HttpStatus.CREATED).cacheControl(CacheControl.noStore())
            .body(homework.create(SchoolDirectory.subject(jwt),school,year,cls,body));
    }

    @GetMapping("/academic-years/{year}/classes/{cls}/homework/{id}")
    ResponseEntity<HomeworkView> item(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,@PathVariable UUID cls,
            @PathVariable UUID id,HttpServletRequest request) {
        noQuery(request);
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(homework.item(SchoolDirectory.subject(jwt),school,year,cls,id));
    }

    @PutMapping("/academic-years/{year}/classes/{cls}/homework/{id}/publication")
    ResponseEntity<HomeworkView> publish(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,@PathVariable UUID cls,
            @PathVariable UUID id,@Valid @RequestBody HomeworkPublication body,HttpServletRequest request) {
        noQuery(request);
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(homework.publish(SchoolDirectory.subject(jwt),school,year,cls,id,body));
    }

    private static void noQuery(HttpServletRequest request){
        if(request.getQueryString()!=null||!request.getParameterMap().isEmpty())throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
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

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    List<HomeworkView> items(String actor,UUID school,UUID year,UUID cls,int limit,UUID after) {
        boolean canManage=access(actor,school,year,cls,false);
        var rows=page(school,year,cls,limit,after,canManage);
        boolean currentManage=observeAccess(actor,school,year,cls,false);
        if(canManage&&!currentManage){
            // Reapply visibility before the original cursor and limit. Dropping
            // private rows after paging would disclose draft presence via gaps.
            rows=page(school,year,cls,limit,after,false);
            observeAccess(actor,school,year,cls,false);
        }
        return rows;
    }
    private List<HomeworkView> page(UUID school,UUID year,UUID cls,int limit,UUID after,boolean canManage){
        var query=scope(SELECT+" and (:canManage or h.published)"+(after==null?"":" and h.id>:after")+
            " order by h.id limit :limit",school,year,cls).param("canManage",canManage).param("limit",limit);
        if(after!=null) query.param("after",after);
        return query.query(HomeworkView.class).list();
    }

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    HomeworkOptions options(String actor,UUID school,UUID year,UUID cls) {
        boolean initialManage=access(actor,school,year,cls,false);
        var terms=db.sql("""
            select id,label,starts_on,ends_on from academic_term where school_id=:school and year_id=:year
            order by starts_on,id limit 100
            """).param("school",school).param("year",year).query(AcademicTerm.class).list();
        var subjects=db.sql("""
            select id,code,label from academic_subject where school_id=:school and year_id=:year
            order by code,id limit 400
            """).param("school",school).param("year",year).query(AcademicSubject.class).list();
        boolean currentManage=observeAccess(actor,school,year,cls,false);
        return new HomeworkOptions(terms,subjects,initialManage&&currentManage);
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    HomeworkView create(String actor,UUID school,UUID year,UUID cls,NewHomework body) {
        beginCreate(actor,school,year,cls);
        return createWithIds(actor,school,year,cls,body,null,null);
    }

    void requireCreateEntry(String actor,UUID school,UUID year,UUID cls){
        schools.scope(school);
        observeAccess(actor,school,year,cls,true);
    }

    void beginCreate(String actor,UUID school,UUID year,UUID cls){
        schools.scope(school);
        var initial=accessBasis(actor,school,year,cls);
        requireBasis(initial,true);
        if(!initial.wideManage()){
            ClassStaffService.scopedLock(db,school,year,cls,actor,true);
            observeAccess(actor,school,year,cls,true);
        }
    }

    AcademicTerm reviewCreateContext(String actor,UUID school,UUID year,UUID cls,NewHomework body){
        var term=db.sql("""
            select id,label,starts_on,ends_on from academic_term where school_id=:school and year_id=:year and id=:term
            """).param("school",school).param("year",year).param("term",body.termId()).query(AcademicTerm.class).optional();
        observeAccess(actor,school,year,cls,true);
        var selectedTerm=term.orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
        if(body.dueOn().isBefore(selectedTerm.startsOn())||body.dueOn().isAfter(selectedTerm.endsOn()))
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        boolean subject=db.sql("""
            select exists(select 1 from academic_subject where school_id=:school and year_id=:year and id=:subject)
            """).param("school",school).param("year",year).param("subject",body.subjectId()).query(Boolean.class).single();
        observeAccess(actor,school,year,cls,true);
        if(!subject) throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        observeCreateContext(actor,school,year,cls,body);
        return selectedTerm;
    }

    // Called only in an existing READ_COMMITTED transaction after beginCreate.
    // The legacy path still uses random identities at the original write points.
    HomeworkView createWithIds(String actor,UUID school,UUID year,UUID cls,NewHomework body,UUID requestedId,UUID requestedAudit){
        reviewCreateContext(actor,school,year,cls,body);
        UUID item=requestedId==null?UUID.randomUUID():requestedId;
        scope("""
            insert into class_homework(school_id,year_id,class_id,term_id,subject_id,id,title,instructions,due_on)
            values(:school,:year,:class,:term,:subject,:id,:title,:instructions,:due)
            """,school,year,cls).param("term",body.termId()).param("subject",body.subjectId()).param("id",item)
            .param("title",body.title().strip()).param("instructions",body.instructions().strip()).param("due",body.dueOn()).update();
        observeCreateContext(actor,school,year,cls,body);
        auditWithId(actor,school,cls,item,"academic.homework.created",requestedAudit);
        observeCreateContext(actor,school,year,cls,body);
        var saved=find(school,year,cls,item);
        observeCreateContext(actor,school,year,cls,body);
        return saved;
    }

    void observeCreateContext(String actor,UUID school,UUID year,UUID cls,NewHomework body){
        // Re-evaluate the existing due-date and subject predicates, without
        // imposing immutability on term labels or still-valid date changes.
        // A previously valid context that becomes invalid cannot commit.
        boolean valid=db.sql("""
            select exists(select 1 from academic_term t
                join academic_subject s on s.school_id=t.school_id and s.year_id=t.year_id and s.id=:subject
                where t.school_id=:school and t.year_id=:year and t.id=:term and :due between t.starts_on and t.ends_on)
            """).param("school",school).param("year",year).param("term",body.termId())
            .param("subject",body.subjectId()).param("due",body.dueOn()).query(Boolean.class).single();
        // This fresh authority observation follows any relation wait in the
        // context statement, without taking a new class key after DML.
        observeAccess(actor,school,year,cls,true);
        if(!valid)throw new ResponseStatusException(HttpStatus.CONFLICT);
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    HomeworkView item(String actor,UUID school,UUID year,UUID cls,UUID id){
        boolean manage=access(actor,school,year,cls,false);
        var initial=findVisible(school,year,cls,id,manage);
        boolean currentManage=observeAccess(actor,school,year,cls,false);
        var current=findVisible(school,year,cls,id,currentManage);
        boolean finalManage=observeAccess(actor,school,year,cls,false);
        if(!finalManage&&!current.published())throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        if(!initial.equals(current))throw new ResponseStatusException(HttpStatus.CONFLICT);
        return current;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    HomeworkView publish(String actor,UUID school,UUID year,UUID cls,UUID id,HomeworkPublication body) {
        access(actor,school,year,cls,true);
        int count=scope("""
            update class_homework set published=:published,revision=revision+1
            where school_id=:school and year_id=:year and class_id=:class and id=:id and revision=:revision
            """,school,year,cls).param("id",id).param("published",body.published()).param("revision",body.expectedRevision()).update();
        observeAccess(actor,school,year,cls,true);
        var view=find(school,year,cls,id);
        if(count==0) throw new ResponseStatusException(HttpStatus.CONFLICT);
        audit(actor,school,cls,id,body.published()?"academic.homework.published":"academic.homework.unpublished");
        // The row update and audit may wait separately. Reprove the exact
        // current management scope and read back the unchanged content.
        observeAccess(actor,school,year,cls,true);
        var current=find(school,year,cls,id);
        observeAccess(actor,school,year,cls,true);
        if(!view.equals(current)||current.revision()!=body.expectedRevision()+1||current.published()!=body.published())
            throw new ResponseStatusException(HttpStatus.CONFLICT);
        return current;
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

    private record AccessBasis(boolean wideManage,boolean broadRead,boolean mayManage,boolean mayRead,boolean assigned,boolean classExists){}
    boolean access(String actor,UUID school,UUID year,UUID cls,boolean write) {
        schools.scope(school);
        var basis=accessBasis(actor,school,year,cls);
        // Preserve the existing initial conditional class-staff gate. Its
        // acquisition may wait; all grants and assignment are re-read once
        // together afterwards, rather than combining separate observations.
        if(((write&&!basis.wideManage())||(!write&&!basis.broadRead())||(basis.mayManage()&&!basis.wideManage()))&&basis.assigned()){
            ClassStaffService.scopedLock(db,school,year,cls,actor,true);
            basis=accessBasis(actor,school,year,cls);
        }
        return requireBasis(basis,write);
    }
    private boolean observeAccess(String actor,UUID school,UUID year,UUID cls,boolean write){
        // Rows may already be locked by the mutation. Never acquire a new
        // class advisory lock while re-proving current alternative scope.
        return requireBasis(accessBasis(actor,school,year,cls),write);
    }
    private static boolean requireBasis(AccessBasis basis,boolean write){
        boolean manager=basis.mayManage()&&(basis.wideManage()||basis.assigned());
        if((write&&!manager)||(!write&&(!basis.mayRead()||(!basis.broadRead()&&!basis.assigned()))))
            throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        if(!basis.classExists())throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        return manager;
    }
    private AccessBasis accessBasis(String actor,UUID school,UUID year,UUID cls){
        return scope("""
            with effective as (
                select rp.permission from school_membership m
                join school s on s.id=m.school_id and s.active
                join membership_role mr on mr.school_id=m.school_id and mr.subject=m.subject
                join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                where m.school_id=:school and m.subject=:actor and m.active
                  and not exists (
                    select 1 from school_module_catalog module
                    left join school_module_setting setting on setting.school_id=m.school_id and setting.module_key=module.module_key
                    where module.module_key=split_part(rp.permission,'.',1) and not coalesce(setting.enabled,module.default_enabled))
            )
            select exists(select 1 from effective where permission='academics.manage') as wide_manage,
                   exists(select 1 from effective where permission in ('academics.manage','academics.read')) as broad_read,
                   exists(select 1 from effective where permission='academics.assignments.manage') as may_manage,
                   exists(select 1 from effective where permission in ('academics.assignments.manage','academics.assignments.read')) as may_read,
                   exists(select 1 from class_staff a
                     join school_membership m on m.school_id=a.school_id and m.subject=a.subject and m.active
                     join school s on s.id=a.school_id and s.active
                     where a.school_id=:school and a.year_id=:year and a.class_id=:class and a.subject=:actor) as assigned,
                   exists(select 1 from academic_class where school_id=:school and year_id=:year and id=:class) as class_exists
            """,school,year,cls).param("actor",actor).query(AccessBasis.class).single();
    }

    private JdbcClient.StatementSpec scope(String sql,UUID school,UUID year,UUID cls) {
        return db.sql(sql).param("school",school).param("year",year).param("class",cls);
    }

    private HomeworkView findVisible(UUID school,UUID year,UUID cls,UUID id,boolean manage){
        return scope(SELECT+" and h.id=:id and (:canManage or h.published)",school,year,cls)
            .param("id",id).param("canManage",manage).query(HomeworkView.class).optional()
            .orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
    }

    private HomeworkView find(UUID school,UUID year,UUID cls,UUID id) {
        return scope(SELECT+" and h.id=:id",school,year,cls).param("id",id).query(HomeworkView.class).optional()
            .orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
    }

    private void audit(String actor,UUID school,UUID cls,UUID id,String verb) {
        auditWithId(actor,school,cls,id,verb,null);
    }
    private void auditWithId(String actor,UUID school,UUID cls,UUID id,String verb,UUID requestedAudit) {
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id)
            values(:audit,:school,:actor,:action,:id,:class)
            """).param("audit",requestedAudit==null?UUID.randomUUID():requestedAudit).param("school",school).param("actor",actor)
            .param("action",verb).param("id",id).param("class",cls).update();
    }
}
