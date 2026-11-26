package com.eduverse;

import com.fasterxml.jackson.core.type.TypeReference;
import com.fasterxml.jackson.databind.ObjectMapper;
import jakarta.validation.Valid;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;
import java.time.OffsetDateTime;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import org.springframework.dao.DuplicateKeyException;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/v1")
class PublicAdmissionForms {
    private final PublicAdmissionFormService forms;
    PublicAdmissionForms(PublicAdmissionFormService forms) { this.forms=forms; }

    @GetMapping("/schools/{school}/admission-forms")
    List<ManagedAdmissionForm> list(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school) {
        return forms.list(SchoolDirectory.subject(jwt),school);
    }

    @PostMapping("/schools/{school}/admission-forms")
    @ResponseStatus(HttpStatus.CREATED)
    ManagedAdmissionForm create(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@Valid @RequestBody NewPublicForm body) {
        try { return forms.create(SchoolDirectory.subject(jwt),school,body); }
        catch(DuplicateKeyException error) { throw new ResponseStatusException(HttpStatus.CONFLICT); }
    }

    @PutMapping("/schools/{school}/admission-forms/{form}/publication")
    ManagedAdmissionForm publish(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID form,
            @Valid @RequestBody FormPublication body) {
        return forms.publish(SchoolDirectory.subject(jwt),school,form,body);
    }

    @GetMapping("/public/schools/{slug}/admission-forms")
    List<PublishedFormSummary> published(@PathVariable String slug) {
        return forms.publicForms(slug);
    }

    @GetMapping("/schools/{school}/admission-cases/{caseId}/form-answers")
    List<ApplicantAnswer> answers(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID caseId) {
        return forms.answers(SchoolDirectory.subject(jwt),school,caseId);
    }

    @GetMapping("/public/schools/{slug}/admission-forms/{key}")
    PublicFormView publicForm(@PathVariable String slug,@PathVariable String key) {
        return forms.publicForm(slug,key);
    }

    @PostMapping("/public/schools/{slug}/admission-forms/{key}/applications")
    ApplicantReceipt apply(@AuthenticationPrincipal Jwt jwt,@PathVariable String slug,@PathVariable String key,
            @Valid @RequestBody PublicApplication body) {
        return forms.apply(jwt,slug,key,body);
    }

    @GetMapping("/public/schools/{slug}/admission-forms/{key}/my-application")
    ApplicantReceipt track(@AuthenticationPrincipal Jwt jwt,@PathVariable String slug,@PathVariable String key) {
        return forms.track(SchoolDirectory.subject(jwt),slug,key);
    }
}

record AdmissionQuestion(@NotBlank @Pattern(regexp="^[a-z][a-z0-9-]{0,23}$") String key,
                         @NotBlank @Size(max=100) String label, @NotNull Boolean required,
                         @NotNull @Size(min=2,max=10) List<@NotBlank @Size(max=60) String> options) {}
record NewPublicForm(@NotNull UUID pipelineId,@NotBlank @Size(max=48) @Pattern(regexp="^[a-z0-9]+(-[a-z0-9]+)*$") String formKey,
                     @NotBlank @Size(max=100) String title,@NotNull @Size(max=600) String guidance,
                     @NotNull @Size(max=8) List<@NotNull @Valid AdmissionQuestion> questions) {}
record FormPublication(@NotNull Boolean enabled,@NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision) {}
record ManagedAdmissionForm(UUID id,UUID pipelineId,String formKey,String title,String guidance,List<AdmissionQuestion> questions,
                            boolean enabled,long revision) {}
record StoredAdmissionForm(UUID id,UUID pipelineId,String formKey,String title,String guidance,String questions,boolean enabled,long revision) {}
record PublicFormView(String formKey,String title,String guidance,List<AdmissionQuestion> questions) {}
record PublicApplication(@NotBlank @Size(max=160) String applicantName,
                         @NotNull @Size(max=8) Map<@NotBlank @Size(max=24) String,@NotBlank @Size(max=60) String> answers) {}
record PublishedFormSummary(String formKey,String title) {}
record ApplicantAnswer(String label,String selected) {}
record CaseAnswers(String questions,String answers) {}
record ApplicantReceipt(String reference,String outcome,OffsetDateTime submittedAt) {}

@Service
class PublicAdmissionFormService {
    private static final String SELECT="""
        select id,pipeline_id,form_key,title,guidance,questions::text as questions,enabled,revision
        from public_admission_form where school_id=:school
        """;
    private final JdbcClient db;
    private final SchoolService schools;
    private final ObjectMapper json;

    PublicAdmissionFormService(JdbcClient db,SchoolService schools,ObjectMapper json) {
        this.db=db; this.schools=schools; this.json=json;
    }

    @Transactional
    List<ManagedAdmissionForm> list(String actor,UUID school) {
        manager(actor,school);
        return db.sql(SELECT+" order by form_key limit 100").param("school",school)
            .query(StoredAdmissionForm.class).list().stream().map(this::view).toList();
    }

    @Transactional
    ManagedAdmissionForm create(String actor,UUID school,NewPublicForm input) {
        manager(actor,school);
        var keys=new HashSet<String>();
        var questions=input.questions().stream().map(q -> {
            var options=q.options().stream().map(String::strip).toList();
            if (!keys.add(q.key()) || options.stream().anyMatch(String::isEmpty)
                || new HashSet<>(options).size()!=options.size()) throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
            return new AdmissionQuestion(q.key(),q.label().strip(),q.required(),options);
        }).toList();
        entry(school,input.pipelineId());
        UUID id=UUID.randomUUID();
        db.sql("""
            insert into public_admission_form(school_id,id,pipeline_id,form_key,title,guidance,questions)
            values(:school,:id,:pipeline,:key,:title,:guidance,cast(:questions as jsonb))
            """).param("school",school).param("id",id).param("pipeline",input.pipelineId()).param("key",input.formKey())
            .param("title",input.title().strip()).param("guidance",input.guidance().strip())
            .param("questions",encode(questions)).update();
        audit(actor,school,id,"admissions.form.created");
        return view(byId(school,id));
    }

    @Transactional
    ManagedAdmissionForm publish(String actor,UUID school,UUID form,FormPublication input) {
        manager(actor,school);
        int result=db.sql("""
            update public_admission_form set enabled=:enabled,revision=revision+1
            where school_id=:school and id=:form and revision=:expected
            """).param("school",school).param("form",form).param("enabled",input.enabled())
            .param("expected",input.expectedRevision()).update();
        var current=byId(school,form);
        if (result==0) throw new ResponseStatusException(HttpStatus.CONFLICT);
        audit(actor,school,form,input.enabled()?"admissions.form.opened":"admissions.form.closed");
        return view(current);
    }

    @Transactional
    List<PublishedFormSummary> publicForms(String slug) {
        UUID school=resolveSchool(slug,true,false);
        return db.sql("""
            select form_key,title from public_admission_form
            where school_id=:school and enabled order by form_key limit 100
            """).param("school",school).query(PublishedFormSummary.class).list();
    }

    @Transactional
    List<ApplicantAnswer> answers(String actor,UUID school,UUID caseId) {
        schools.require(actor,school,"admissions.read");
        schools.scope(school);
        var data=db.sql("""
            select f.questions::text as questions,s.answers::text as answers
            from public_admission_submission s join public_admission_form f on f.school_id=s.school_id and f.id=s.form_id
            where s.school_id=:school and s.case_id=:case
            """).param("school",school).param("case",caseId).query(CaseAnswers.class).optional()
            .orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
        Map<String,String> choices;
        try { choices=json.readValue(data.answers(),new TypeReference<>(){}); }
        catch(Exception e) { throw new IllegalStateException("Unreadable admission application",e); }
        return decode(data.questions()).stream().filter(question->choices.containsKey(question.key()))
            .map(question->new ApplicantAnswer(question.label(),choices.get(question.key()))).toList();
    }

    @Transactional
    PublicFormView publicForm(String slug,String key) {
        UUID school=resolveSchool(slug,true,false);
        var form=byKey(school,key,true,false);
        return new PublicFormView(form.formKey(),form.title(),form.guidance(),decode(form.questions()));
    }

    @Transactional
    ApplicantReceipt apply(Jwt jwt,String slug,String key,PublicApplication input) {
        String subject=SchoolDirectory.subject(jwt);
        Object email=jwt.getClaim("email");
        if (!Boolean.TRUE.equals(jwt.getClaim("email_verified")) || !(email instanceof String address) || address.isBlank())
            throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        UUID school=resolveSchool(slug,true,true);
        var form=byKey(school,key,true,true);
        db.sql("select 1 from (select pg_advisory_xact_lock(hashtextextended(:key,0))) as applicant_lock")
            .param("key","eduverse:admission-form:"+school+":"+form.id()+":"+subject).query(Integer.class).single();
        var prior=receipt(school,form.id(),subject);
        if (prior.isPresent()) return prior.get();
        validateChoices(decode(form.questions()),input.answers());
        String entry=entry(school,form.pipelineId());
        UUID admission=UUID.randomUUID();
        String reference="APP-"+UUID.randomUUID().toString().replace("-","").toUpperCase(java.util.Locale.ROOT);
        db.sql("""
            insert into admission_case(school_id,id,pipeline_id,reference,applicant_name,stage_key)
            values(:school,:id,:pipeline,:ref,:name,:stage)
            """).param("school",school).param("id",admission).param("pipeline",form.pipelineId()).param("ref",reference)
            .param("name",input.applicantName().strip()).param("stage",entry).update();
        db.sql("""
            insert into admission_case_history(school_id,case_id,revision,actor_subject,next_stage)
            values(:school,:id,0,:subject,:stage)
            """).param("school",school).param("id",admission).param("subject",subject).param("stage",entry).update();
        db.sql("""
            insert into public_admission_submission(school_id,form_id,case_id,applicant_subject,answers)
            values(:school,:form,:case,:subject,cast(:answers as jsonb))
            """).param("school",school).param("form",form.id()).param("case",admission).param("subject",subject)
            .param("answers",encode(input.answers())).update();
        audit(subject,school,admission,"admissions.application.submitted");
        return receipt(school,form.id(),subject).orElseThrow();
    }

    @Transactional
    ApplicantReceipt track(String subject,String slug,String key) {
        UUID school=resolveSchool(slug,false,false);
        var form=byKey(school,key,false,false);
        return receipt(school,form.id(),subject).orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
    }

    private UUID resolveSchool(String slug,boolean displayed,boolean lock) {
        if (slug.length()>63 || !slug.matches("[a-z0-9]+(-[a-z0-9]+)*")) throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        String sql="select id from school where slug=:slug and active"+(displayed?" and public_enabled":"");
        UUID school=db.sql(sql).param("slug",slug).query(UUID.class).optional()
            .orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
        schools.scope(school);
        if (lock) db.sql(sql+" and id=:school for share").param("slug",slug).param("school",school)
            .query(UUID.class).optional().orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
        return school;
    }

    private StoredAdmissionForm byKey(UUID school,String key,boolean visible,boolean lock) {
        if (key.length()>48 || !key.matches("[a-z0-9]+(-[a-z0-9]+)*")) throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        String sql=SELECT+" and form_key=:key"+(visible?" and enabled":"")+(lock?" for share":"");
        return db.sql(sql).param("school",school).param("key",key).query(StoredAdmissionForm.class).optional()
            .orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
    }

    private StoredAdmissionForm byId(UUID school,UUID form) {
        return db.sql(SELECT+" and id=:id").param("school",school).param("id",form)
            .query(StoredAdmissionForm.class).optional().orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
    }

    private java.util.Optional<ApplicantReceipt> receipt(UUID school,UUID form,String applicant) {
        return db.sql("""
            select c.reference,t.outcome,s.submitted_at from public_admission_submission s
            join admission_case c on c.school_id=s.school_id and c.id=s.case_id
            join admission_stage t on t.school_id=c.school_id and t.pipeline_id=c.pipeline_id and t.stage_key=c.stage_key
            where s.school_id=:school and s.form_id=:form and s.applicant_subject=:subject
            """).param("school",school).param("form",form).param("subject",applicant).query(ApplicantReceipt.class).optional();
    }

    private void validateChoices(List<AdmissionQuestion> questions,Map<String,String> answers) {
        int recognized=0;
        for (var question:questions) {
            String selected=answers.get(question.key());
            if (selected==null) {
                if (question.required()) throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
            } else {
                if (!question.options().contains(selected)) throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
                recognized++;
            }
        }
        if (recognized!=answers.size()) throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
    }

    private String entry(UUID school,UUID pipeline) {
        return db.sql("""
            select stage_key from admission_stage where school_id=:school and pipeline_id=:pipeline and entry_point
            """).param("school",school).param("pipeline",pipeline).query(String.class).optional()
            .orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
    }

    private ManagedAdmissionForm view(StoredAdmissionForm row) {
        return new ManagedAdmissionForm(row.id(),row.pipelineId(),row.formKey(),row.title(),row.guidance(),
            decode(row.questions()),row.enabled(),row.revision());
    }

    private String encode(Object data) {
        try { return json.writeValueAsString(data); } catch(Exception e) { throw new IllegalStateException("Invalid admissions data",e); }
    }

    private List<AdmissionQuestion> decode(String body) {
        try { return json.readValue(body,new TypeReference<>(){}); }
        catch(Exception e) { throw new IllegalStateException("Unreadable admission form configuration",e); }
    }

    private void manager(String actor,UUID school) {
        schools.require(actor,school,"admissions.configure");
        schools.scope(school);
    }

    private void audit(String actor,UUID school,UUID resource,String action) {
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id) values(:audit,:school,:actor,:action,:id)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor)
            .param("action",action).param("id",resource).update();
    }
}
