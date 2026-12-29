package com.eduverse;

import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import jakarta.servlet.http.HttpServletResponse;
import jakarta.validation.Valid;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;
import java.time.OffsetDateTime;
import java.util.List;
import java.util.UUID;
import org.springframework.dao.DuplicateKeyException;
import org.springframework.http.HttpStatus;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.http.ProblemDetail;
import org.springframework.http.CacheControl;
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
@RequestMapping("/api/v1/schools/{school}/admission-cases")
class AdmissionCases {
    private final AdmissionCaseService cases;
    AdmissionCases(AdmissionCaseService cases) { this.cases=cases; }

    @GetMapping
    ResponseEntity<List<AdmissionCase>> list(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(cases.list(SchoolDirectory.subject(jwt),school,limit,after));
    }
    @GetMapping("/{id}")
    ResponseEntity<AdmissionCase> read(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID id) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(cases.read(SchoolDirectory.subject(jwt),school,id));
    }
    @GetMapping("/{id}/history")
    ResponseEntity<List<CaseHistory>> history(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID id,
            @RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,
            @RequestParam(defaultValue="-1") @Min(-1) long after) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(cases.history(SchoolDirectory.subject(jwt),school,id,limit,after));
    }
    @PostMapping
    ResponseEntity<?> create(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@Valid @RequestBody NewAdmissionCase body) {
        try {
            return ResponseEntity.status(HttpStatus.CREATED).cacheControl(CacheControl.noStore())
                .contentType(MediaType.APPLICATION_JSON).body(cases.create(SchoolDirectory.subject(jwt),school,body));
        } catch (DuplicateKeyException error) {
            return privateIntakeDenial(HttpStatus.CONFLICT);
        } catch (ResponseStatusException denied) {
            return privateIntakeDenial(denied.getStatusCode());
        }
    }
    private static ResponseEntity<ProblemDetail> privateIntakeDenial(org.springframework.http.HttpStatusCode status) {
        return ResponseEntity.status(status).cacheControl(CacheControl.noStore())
            .contentType(MediaType.APPLICATION_PROBLEM_JSON).body(ProblemDetail.forStatus(status));
    }
    @PostMapping("/{id}/moves")
    ResponseEntity<AdmissionCase> move(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID id,
            @Valid @RequestBody AdmissionMove body,HttpServletResponse response) {
        response.setHeader(HttpHeaders.CACHE_CONTROL,CacheControl.noStore().getHeaderValue());
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).contentType(MediaType.APPLICATION_JSON)
            .body(cases.move(SchoolDirectory.subject(jwt),school,id,body));
    }
}

record AdmissionCase(UUID id,UUID pipelineId,String reference,String applicantName,String stageKey,String stageLabel,String outcome,long revision) {}
record NewAdmissionCase(@NotNull UUID pipelineId,@NotBlank @Pattern(regexp="^[A-Za-z0-9][A-Za-z0-9._-]{0,39}$") String reference,
                        @NotBlank @Size(max=160) String applicantName) {}
record AdmissionMove(@NotBlank @Pattern(regexp="^[a-z][a-z0-9-]{0,23}$") String targetStage,
                     @JsonDeserialize(using=EnrollAdmission.RevisionToken.class)
                     @NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision) {}
record CaseHistory(long revision,String previousStage,String nextStage,OffsetDateTime occurredAt) {}

@Service
class AdmissionCaseService {
    private static final String SELECT="""
        select a.id,a.pipeline_id,a.reference,a.applicant_name,a.stage_key,s.label as stage_label,s.outcome,a.revision
        from admission_case a join admission_stage s on s.school_id=a.school_id and s.pipeline_id=a.pipeline_id
            and s.stage_key=a.stage_key
        where a.school_id=:school
        """;
    private final JdbcClient db;
    private final SchoolService schools;
    AdmissionCaseService(JdbcClient db,SchoolService schools) { this.db=db; this.schools=schools; }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    List<AdmissionCase> list(String actor,UUID school,int limit,UUID after) {
        authorize(actor,school,"admissions.read");
        var query=db.sql(SELECT+(after==null?"":" and a.id>:after")+" order by a.id limit :limit")
            .param("school",school).param("limit",limit);
        if(after!=null) query.param("after",after);
        var result=query.query(AdmissionCase.class).list();
        schools.require(actor,school,"admissions.read");
        return result;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    AdmissionCase read(String actor,UUID school,UUID id) {
        authorize(actor,school,"admissions.read");
        return currentRead(actor,school,id);
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    List<CaseHistory> history(String actor,UUID school,UUID id,int limit,long after) {
        authorize(actor,school,"admissions.read");
        currentRead(actor,school,id);
        var result=db.sql("""
            select revision,previous_stage,next_stage,occurred_at from admission_case_history
            where school_id=:school and case_id=:case and revision>:after order by revision limit :limit
            """).param("school",school).param("case",id).param("after",after).param("limit",limit)
            .query(CaseHistory.class).list();
        schools.require(actor,school,"admissions.read");
        return result;
    }

    private AdmissionCase currentRead(String actor,UUID school,UUID id) {
        final AdmissionCase result;
        try {
            result=find(school,id);
        } catch(ResponseStatusException absent) {
            if(absent.getStatusCode()==HttpStatus.NOT_FOUND) schools.require(actor,school,"admissions.read");
            throw absent;
        }
        schools.require(actor,school,"admissions.read");
        return result;
    }

    private record IntakeEntry(String stageKey,String stageLabel,String outcome) {}

    @Transactional(isolation=Isolation.READ_COMMITTED)
    AdmissionCase create(String actor,UUID school,NewAdmissionCase body) {
        intakeAuthority(actor,school);
        var selected=db.sql("""
            select stage_key,label as stage_label,outcome from admission_stage
            where school_id=:school and pipeline_id=:pipeline and entry_point
            """).param("school",school).param("pipeline",body.pipelineId()).query(IntakeEntry.class).optional();
        intakeAuthority(actor,school);
        var entry=selected.orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
        UUID id=UUID.randomUUID();
        String name=body.applicantName().strip();
        int inserted=db.sql("""
            insert into admission_case(school_id,id,pipeline_id,reference,applicant_name,stage_key)
            values(:school,:id,:pipeline,:reference,:name,:stage) on conflict do nothing
            """).param("school",school).param("id",id).param("pipeline",body.pipelineId()).param("reference",body.reference())
            .param("name",name).param("stage",entry.stageKey()).update();
        // Uniqueness and FK waits can occur here. Neither a conflict nor a
        // successful creation may disclose the outcome after current grant loss.
        intakeAuthority(actor,school);
        if(inserted!=1)throw new ResponseStatusException(HttpStatus.CONFLICT);
        record(actor,school,id,0,null,entry.stageKey(),"admissions.case.created",()->intakeAuthority(actor,school));
        var recorded=db.sql(SELECT+" and a.id=:id").param("school",school).param("id",id)
            .query(AdmissionCase.class).optional();
        intakeAuthority(actor,school);
        var expected=new AdmissionCase(id,body.pipelineId(),body.reference(),name,entry.stageKey(),entry.stageLabel(),entry.outcome(),0);
        if(recorded.isEmpty()||!recorded.get().equals(expected))throw new ResponseStatusException(HttpStatus.CONFLICT);
        return recorded.get();
    }

    private void intakeAuthority(String actor,UUID school) {
        if(actor.codePoints().anyMatch(cp->cp==0||Character.getType(cp)==Character.SURROGATE))
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED);
        schools.scope(school);
        boolean allowed=db.sql("""
            select exists(select 1 from school_membership m join school s on s.id=m.school_id and s.active
                where m.school_id=:school and m.subject=:actor and m.active and (
                    select count(distinct rp.permission) from membership_role mr
                    join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                    left join school_module_catalog mod on mod.module_key=split_part(rp.permission,'.',1)
                    left join school_module_setting pref on pref.school_id=mr.school_id and pref.module_key=mod.module_key
                    where mr.school_id=m.school_id and mr.subject=:actor
                        and rp.permission in ('admissions.read','admissions.intake')
                        and coalesce(pref.enabled,mod.default_enabled,true)
                )=2)
            """).param("school",school).param("actor",actor).query(Boolean.class).single();
        if(!allowed)throw new ResponseStatusException(HttpStatus.FORBIDDEN);
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    AdmissionCase move(String actor,UUID school,UUID id,AdmissionMove body) {
        moveAuthority(actor,school,false);
        db.sql("select id from admission_case where school_id=:school and id=:id for update")
            .param("school",school).param("id",id).query(UUID.class).optional()
            .orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
        // The exact case may have waited behind enrollment, another move or a
        // document action. Reprove current authority and read the joined stage
        // in a NEW statement so a competing stage change is a stale revision,
        // not a disappeared result from the locking query's old join.
        moveAuthority(actor,school,false);
        var previous=find(school,id);
        if (previous.revision()!=body.expectedRevision()) conflict();
        String outcome=db.sql("""
            select target.outcome from admission_transition e join admission_stage target
                on target.school_id=e.school_id and target.pipeline_id=e.pipeline_id and target.stage_key=e.to_stage
            where e.school_id=:school and e.pipeline_id=:pipeline and e.from_stage=:origin and e.to_stage=:target
            """).param("school",school).param("pipeline",previous.pipelineId()).param("origin",previous.stageKey())
            .param("target",body.targetStage()).query(String.class).optional()
            .orElseThrow(()->new ResponseStatusException(HttpStatus.UNPROCESSABLE_ENTITY,"Transition not permitted"));
        boolean terminal=!outcome.equals("OPEN");
        moveAuthority(actor,school,terminal);
        int updated=db.sql("""
            update admission_case set stage_key=:target,revision=revision+1
            where school_id=:school and id=:id and pipeline_id=:pipeline and stage_key=:previous and revision=:expected
            """).param("school",school).param("id",id).param("target",body.targetStage())
            .param("pipeline",previous.pipelineId()).param("previous",previous.stageKey())
            .param("expected",body.expectedRevision()).update();
        if (updated==0) conflict();
        record(actor,school,id,previous.revision()+1,previous.stageKey(),body.targetStage(),
            terminal?"admissions.case.decided":"admissions.case.moved");
        var current=find(school,id);
        if(!current.id().equals(previous.id())||!current.pipelineId().equals(previous.pipelineId())||
            !current.reference().equals(previous.reference())||!current.applicantName().equals(previous.applicantName())||
            !current.stageKey().equals(body.targetStage())||!current.outcome().equals(outcome)||
            current.revision()!=previous.revision()+1)conflict();
        // UPDATE can wait on the exact target-stage FK; history and audit can
        // wait independently. Denial here rolls back every row, not just the
        // receipt. Do not authorize separate grants from different snapshots.
        moveAuthority(actor,school,terminal);
        return current;
    }

    private void moveAuthority(String actor,UUID school,boolean terminal){
        if(actor.codePoints().anyMatch(cp->cp==0||Character.getType(cp)==Character.SURROGATE))
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED);
        schools.scope(school);
        boolean allowed=db.sql("""
            select exists(select 1 from school_membership m join school s on s.id=m.school_id and s.active
                where m.school_id=:school and m.subject=:actor and m.active and (
                    select count(distinct rp.permission) from membership_role mr
                    join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                    left join school_module_catalog mod on mod.module_key=split_part(rp.permission,'.',1)
                    left join school_module_setting pref on pref.school_id=mr.school_id and pref.module_key=mod.module_key
                    where mr.school_id=m.school_id and mr.subject=m.subject
                        and rp.permission in ('admissions.read','admissions.transition','admissions.decide')
                        and (:terminal or rp.permission<>'admissions.decide')
                        and coalesce(pref.enabled,mod.default_enabled,true)
                )=:required)
            """).param("school",school).param("actor",actor).param("terminal",terminal)
            .param("required",terminal?3:2).query(Boolean.class).single();
        if(!allowed)throw new ResponseStatusException(HttpStatus.FORBIDDEN);
    }

    private void authorize(String actor,UUID school,String permission) {
        schools.require(actor,school,"admissions.read");
        if (!permission.equals("admissions.read")) schools.require(actor,school,permission);
        schools.scope(school);
    }

    private AdmissionCase find(UUID school,UUID id) {
        return db.sql(SELECT+" and a.id=:id").param("school",school).param("id",id).query(AdmissionCase.class).optional()
            .orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
    }

    private void record(String actor,UUID school,UUID id,long revision,String from,String to,String action) {
        record(actor,school,id,revision,from,to,action,()->{});
    }

    private void record(String actor,UUID school,UUID id,long revision,String from,String to,String action,Runnable reprove) {
        db.sql("""
            insert into admission_case_history(school_id,case_id,revision,actor_subject,previous_stage,next_stage)
            values(:school,:case,:revision,:actor,:previous,:next)
            """).param("school",school).param("case",id).param("revision",revision).param("actor",actor)
            .param("previous",from).param("next",to).update();
        reprove.run();
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id) values(:audit,:school,:actor,:action,:case)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor)
            .param("action",action).param("case",id).update();
        reprove.run();
    }

    private void conflict() {
        throw new ResponseStatusException(HttpStatus.CONFLICT,"Admission case changed; reload before moving");
    }
}
