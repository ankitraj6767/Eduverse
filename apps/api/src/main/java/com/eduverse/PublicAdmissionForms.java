package com.eduverse;

import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.core.type.TypeReference;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import com.fasterxml.jackson.databind.ObjectMapper;
import jakarta.validation.Valid;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;
import java.io.IOException;
import java.time.OffsetDateTime;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import org.springframework.dao.DuplicateKeyException;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.ProblemDetail;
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
    Object published(@PathVariable String slug,@RequestParam org.springframework.util.MultiValueMap<String,String> query) {
        var mode=query.get("pagination");
        var after=query.get("after");
        if(mode==null&&after==null)return forms.publicForms(slug);
        if(!List.of("keyset").equals(mode)||(after!=null&&(after.size()!=1||after.getFirst().length()>48
            ||!after.getFirst().matches("[a-z0-9]+(-[a-z0-9]+)*"))))throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        return forms.publicFormsPage(slug,after==null?null:after.getFirst());
    }

    @GetMapping("/schools/{school}/admission-cases/{caseId}/form-answers")
    ResponseEntity<?> answers(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID caseId) {
        try {
            return ResponseEntity.ok().cacheControl(CacheControl.noStore()).contentType(MediaType.APPLICATION_JSON)
                .body(forms.answers(SchoolDirectory.subject(jwt),school,caseId));
        } catch(ResponseStatusException unavailable) {
            return ResponseEntity.status(unavailable.getStatusCode()).cacheControl(CacheControl.noStore())
                .contentType(MediaType.APPLICATION_PROBLEM_JSON).body(ProblemDetail.forStatus(unavailable.getStatusCode()));
        }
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

    @GetMapping("/public/schools/{slug}/admission-forms/{key}/my-application/verified-status")
    ResponseEntity<VerifiedApplicantStatus> verifiedStatus(@AuthenticationPrincipal Jwt jwt,@PathVariable String slug,
            @PathVariable String key) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(forms.verifiedStatus(jwt,slug,key));
    }

    @GetMapping("/public/schools/{slug}/admission-forms/{key}/my-application/cancellation")
    ResponseEntity<ApplicantCancellationContext> cancellation(@AuthenticationPrincipal Jwt jwt,@PathVariable String slug,
            @PathVariable String key) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(forms.cancellation(jwt,slug,key));
    }

    @PutMapping("/public/schools/{slug}/admission-forms/{key}/my-application/cancellation")
    ResponseEntity<ApplicantCancellationReceipt> cancel(@AuthenticationPrincipal Jwt jwt,@PathVariable String slug,
            @PathVariable String key,@RequestBody ApplicantCancellationInput input) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(forms.cancel(jwt,slug,key,input.expectedRevision()));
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
@JsonDeserialize(using=PublicApplication.Decode.class)
record PublicApplication(@NotBlank @Size(max=160) String applicantName,
                         @NotNull @Size(max=8) Map<@NotBlank @Size(max=24) String,@NotBlank @Size(max=60) String> answers) {
    static final class Decode extends JsonDeserializer<PublicApplication> {
        @Override public PublicApplication deserialize(JsonParser p,DeserializationContext c) throws IOException {
            if(!p.isExpectedStartObjectToken())return invalid(c);
            String name=null;
            Map<String,String> answers=null;
            while(p.nextToken()==JsonToken.FIELD_NAME) {
                String field=p.currentName();
                var token=p.nextToken();
                switch(field) {
                    case "applicantName" -> {
                        if(name!=null||token!=JsonToken.VALUE_STRING)return invalid(c);
                        name=p.getText();
                    }
                    case "answers" -> {
                        if(answers!=null||token!=JsonToken.START_OBJECT)return invalid(c);
                        answers=new java.util.HashMap<>();
                        while(p.nextToken()==JsonToken.FIELD_NAME) {
                            String question=p.currentName();
                            if(answers.size()>=8||p.nextToken()!=JsonToken.VALUE_STRING
                                ||answers.putIfAbsent(question,p.getText())!=null)return invalid(c);
                        }
                        if(p.currentToken()!=JsonToken.END_OBJECT)return invalid(c);
                    }
                    default -> c.handleUnknownProperty(p,this,PublicApplication.class,field);
                }
            }
            // Do not let a repeated or coerced field replace the reviewed selection.
            if(p.currentToken()!=JsonToken.END_OBJECT||name==null||answers==null)return invalid(c);
            return new PublicApplication(name,Map.copyOf(answers));
        }
        private static PublicApplication invalid(DeserializationContext c) throws IOException {
            return c.reportInputMismatch(PublicApplication.class,"Expected one applicant name and distinct text answers");
        }
    }
}
record PublishedFormSummary(String formKey,String title) {}
record PublishedFormPage(List<PublishedFormSummary> items,
    @com.fasterxml.jackson.annotation.JsonInclude(com.fasterxml.jackson.annotation.JsonInclude.Include.ALWAYS) String nextAfter) {}
record ApplicantAnswer(String label,String selected) {}
record CaseAnswers(boolean permitted,String questions,String answers) {}
record ApplicantReceipt(String reference,String outcome,OffsetDateTime submittedAt) {}
record VerifiedApplicantStatus(String outcome,OffsetDateTime submittedAt) {}
record ApplicantCancellationContext(String outcome,long revision,boolean canCancel) {}
record ApplicantCancellationReceipt(String outcome,long revision) {}
record ApplicantCancellationCase(UUID caseId,UUID formId,UUID pipelineId,String stageKey,long revision) {}

@JsonDeserialize(using=ApplicantCancellationInput.Decode.class)
record ApplicantCancellationInput(long expectedRevision) {
    static final long MAX_EXPECTED=9007199254740990L;
    static final class Decode extends JsonDeserializer<ApplicantCancellationInput> {
        @Override public ApplicantCancellationInput deserialize(JsonParser p,DeserializationContext c) throws IOException {
            if(p.currentToken()!=JsonToken.START_OBJECT||p.nextToken()!=JsonToken.FIELD_NAME||
                !"expectedRevision".equals(p.currentName())||p.nextToken()!=JsonToken.VALUE_NUMBER_INT)
                return c.reportInputMismatch(ApplicantCancellationInput.class,"One exact integer expectedRevision required");
            long revision=p.getLongValue();
            if(revision<0||revision>MAX_EXPECTED||p.nextToken()!=JsonToken.END_OBJECT||p.nextToken()!=null)
                return c.reportInputMismatch(ApplicantCancellationInput.class,"Invalid exact cancellation revision");
            return new ApplicantCancellationInput(revision);
        }
    }
}

@Service
class PublicAdmissionFormService {
    private static final String CANCELLATION="applicant_cancellation";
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

    @Transactional(isolation=Isolation.READ_COMMITTED)
    ManagedAdmissionForm createReviewedDraft(String actor,UUID school,NewPublicForm input) {
        input=ReviewedAdmissionFormDraftInput.exact(input);
        manager(actor,school);
        try { entry(school,input.pipelineId()); }
        catch(ResponseStatusException absent){manager(actor,school);throw absent;}
        manager(actor,school);
        UUID id=UUID.randomUUID();
        int inserted=db.sql("""
            insert into public_admission_form(school_id,id,pipeline_id,form_key,title,guidance,questions,enabled,revision)
            values(:school,:id,:pipeline,:key,:title,:guidance,cast(:questions as jsonb),false,0)
            on conflict do nothing
            """).param("school",school).param("id",id).param("pipeline",input.pipelineId()).param("key",input.formKey())
            .param("title",input.title()).param("guidance",input.guidance()).param("questions",encode(input.questions())).update();
        manager(actor,school);
        if(inserted!=1)throw new ResponseStatusException(HttpStatus.CONFLICT);
        audit(actor,school,id,"admissions.form.created");
        manager(actor,school);
        var saved=reviewedDraftPoint(actor,school,id);
        var expected=new ManagedAdmissionForm(id,input.pipelineId(),input.formKey(),input.title(),input.guidance(),input.questions(),false,0);
        if(!saved.equals(expected))throw new ResponseStatusException(HttpStatus.CONFLICT);
        manager(actor,school);
        return saved;
    }

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    ManagedAdmissionForm reviewedDraftPoint(String actor,UUID school,UUID id) {
        manager(actor,school);
        var found=db.sql(SELECT+" and id=:id and not enabled and revision=0")
            .param("school",school).param("id",id).query(StoredAdmissionForm.class).optional();
        manager(actor,school);
        var row=found.orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
        var result=view(row);
        try{
            ReviewedAdmissionFormDraftInput.exact(new NewPublicForm(result.pipelineId(),result.formKey(),result.title(),result.guidance(),result.questions()));
        }catch(ResponseStatusException invalid){throw new ResponseStatusException(HttpStatus.NOT_FOUND);}
        manager(actor,school);
        return result;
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
    PublishedFormPage publicFormsPage(String slug,String after) {
        UUID school=resolveSchool(slug,true,true);
        // A canonical ASCII order is independent of the database locale and matches both clients.
        String sql="select form_key,title from public_admission_form where school_id=:school and enabled"
            +(after==null?"":" and form_key collate \"C\">:after")+" order by form_key collate \"C\" limit 101";
        var statement=db.sql(sql).param("school",school);
        if(after!=null)statement=statement.param("after",after);
        var rows=statement.query(PublishedFormSummary.class).list();
        if(rows.size()<=100)return new PublishedFormPage(rows,null);
        return new PublishedFormPage(List.copyOf(rows.subList(0,100)),rows.get(99).formKey());
    }

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    List<ApplicantAnswer> answers(String actor,UUID school,UUID caseId) {
        schools.require(actor,school,"admissions.read");
        schools.scope(school);
        answerPoint(actor,school,caseId);
        // The first observation may wait on a relation with an older snapshot.
        // Return only the fresh exact projection and its coherent current grant.
        var data=answerPoint(actor,school,caseId);
        if(!data.permitted())throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        if(data.questions()==null||data.answers()==null)throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        Map<String,String> choices;
        try { choices=json.readValue(data.answers(),new TypeReference<>(){}); }
        catch(Exception e) { throw new IllegalStateException("Unreadable admission application",e); }
        return decode(data.questions()).stream().filter(question->choices.containsKey(question.key()))
            .map(question->new ApplicantAnswer(question.label(),choices.get(question.key()))).toList();
    }

    private CaseAnswers answerPoint(String actor,UUID school,UUID caseId) {
        // The literal effective admission grant matches SchoolService. No
        // form publication, applicant or unrelated module permission is added.
        return db.sql("""
            with answer_authority as materialized (
                select exists(
                    select 1 from school_membership m
                    join school sh on sh.id=m.school_id and sh.active
                    join membership_role mr on mr.school_id=m.school_id and mr.subject=m.subject
                    join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                    where m.school_id=:school and m.subject=:subject and m.active and rp.permission='admissions.read'
                        and not exists (
                            select 1 from school_module_catalog module
                            left join school_module_setting setting on setting.school_id=m.school_id and setting.module_key=module.module_key
                            where module.module_key=split_part(rp.permission,'.',1) and not coalesce(setting.enabled,module.default_enabled))
                ) as permitted
            ), answer_point as materialized (
                select f.questions::text as questions,s.answers::text as answers
                from public_admission_submission s
                join public_admission_form f on f.school_id=s.school_id and f.id=s.form_id
                join admission_case c on c.school_id=s.school_id and c.id=s.case_id and c.pipeline_id=f.pipeline_id
                cross join answer_authority a
                where s.school_id=:school and s.case_id=:case and a.permitted
            )
            select a.permitted,p.questions,p.answers from answer_authority a left join answer_point p on true
            """).param("school",school).param("subject",actor).param("case",caseId)
            .query(CaseAnswers.class).single();
    }

    @Transactional
    PublicFormView publicForm(String slug,String key) {
        UUID school=resolveSchool(slug,true,false);
        var form=byKey(school,key,true,false);
        return new PublicFormView(form.formKey(),form.title(),form.guidance(),decode(form.questions()));
    }

    @Transactional
    ApplicantReceipt apply(Jwt jwt,String slug,String key,PublicApplication input) {
        String subject=verifiedApplicant(jwt);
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

    @Transactional(readOnly=true)
    VerifiedApplicantStatus verifiedStatus(Jwt jwt,String slug,String key) {
        String subject=verifiedApplicant(jwt);
        if(key.length()>48||!key.matches("[a-z0-9]+(-[a-z0-9]+)*"))
            throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        UUID school=resolveSchool(slug,false,false);
        // This read deliberately has no membership, opt-in module, public branding or publication condition.
        // Only the original immutable submission binding can disclose these two fields.
        return db.sql("""
            select stage.outcome,app.submitted_at
            from public_admission_form form
            join school current_school on current_school.id=form.school_id and current_school.active and current_school.slug=:slug
            join public_admission_submission app on app.school_id=form.school_id and app.form_id=form.id
            join admission_case c on c.school_id=app.school_id and c.id=app.case_id and c.pipeline_id=form.pipeline_id
            join admission_stage stage on stage.school_id=c.school_id and stage.pipeline_id=c.pipeline_id and stage.stage_key=c.stage_key
            where form.school_id=:school and form.form_key=:key and app.applicant_subject=:subject
            """).param("school",school).param("slug",slug).param("key",key).param("subject",subject)
            .query(VerifiedApplicantStatus.class).optional().orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
    }

    @Transactional
    ApplicantCancellationContext cancellation(Jwt jwt,String slug,String key) {
        String subject=verifiedApplicant(jwt);
        UUID school=cancellationScope(slug,key);
        var current=ownedCancellationCase(school,key,subject,false);
        requireCancellationEnabled(school);
        var outcome = cancellationOutcome(school,current);
        return new ApplicantCancellationContext(outcome,current.revision(),withdrawalTarget(school,current,outcome)!=null);
    }

    @Transactional
    ApplicantCancellationReceipt cancel(Jwt jwt,String slug,String key,long expected) {
        String subject=verifiedApplicant(jwt);
        UUID school=cancellationScope(slug,key);
        // Module -> exact case, the same row on which staff transition and enrollment serialize.
        var current=ownedCancellationCase(school,key,subject,true);
        requireCancellationEnabled(school);
        if(current.revision()!=expected) throw cancellationConflict();
        String target=withdrawalTarget(school,current,cancellationOutcome(school,current));
        if(target==null) throw cancellationConflict();

        int updated=db.sql("""
            update admission_case a set stage_key=:target,revision=revision+1
            where a.school_id=:school and a.id=:case and a.pipeline_id=:pipeline and a.stage_key=:prior and a.revision=:expected
                and exists(select 1 from public_admission_submission app where app.school_id=a.school_id and app.case_id=a.id
                    and app.form_id=:form and app.applicant_subject=:subject)
                and not exists(select 1 from admission_enrollment seen where seen.school_id=a.school_id and seen.case_id=a.id)
            """).param("school",school).param("case",current.caseId()).param("pipeline",current.pipelineId())
            .param("prior",current.stageKey()).param("target",target).param("expected",expected)
            .param("form",current.formId()).param("subject",subject).update();
        if(updated!=1) throw cancellationConflict();

        db.sql("""
            insert into admission_case_history(school_id,case_id,revision,actor_subject,previous_stage,next_stage)
            values(:school,:case,:revision,:actor,:prior,:target)
            """).param("school",school).param("case",current.caseId()).param("revision",expected+1)
            .param("actor",subject).param("prior",current.stageKey()).param("target",target).update();
        audit(subject,school,current.caseId(),"admissions.application.cancelled");
        return new ApplicantCancellationReceipt("WITHDRAWN",expected+1);
    }

    private UUID cancellationScope(String slug,String key) {
        if(key.length()>48||!key.matches("[a-z0-9]+(-[a-z0-9]+)*")) throw cancellationNotFound();
        // An entry form being closed or hidden does not remove the original applicant's private receipt.
        UUID school=resolveSchool(slug,false,true);
        SchoolModuleService.lock(db,school,CANCELLATION,true);
        return school;
    }

    private ApplicantCancellationCase ownedCancellationCase(UUID school,String key,String subject,boolean write) {
        return db.sql("""
            select a.id as case_id,f.id as form_id,a.pipeline_id,a.stage_key,a.revision
            from public_admission_form f
            join public_admission_submission app on app.school_id=f.school_id and app.form_id=f.id
            join admission_case a on a.school_id=app.school_id and a.id=app.case_id and a.pipeline_id=f.pipeline_id
            where f.school_id=:school and f.form_key=:key and app.applicant_subject=:subject
            """+(write?" for update of a":" for share of a"))
            .param("school",school).param("key",key).param("subject",subject).query(ApplicantCancellationCase.class)
            .optional().orElseThrow(PublicAdmissionFormService::cancellationNotFound);
    }

    private void requireCancellationEnabled(UUID school) {
        if(!db.sql("""
            select coalesce(setting.enabled,catalog.default_enabled) from school_module_catalog catalog
            left join school_module_setting setting on setting.school_id=:school and setting.module_key=catalog.module_key
            where catalog.module_key=:module
            """).param("school",school).param("module",CANCELLATION).query(Boolean.class).single())
            throw new ResponseStatusException(HttpStatus.FORBIDDEN);
    }

    private String cancellationOutcome(UUID school,ApplicantCancellationCase candidate) {
        // No stage join in the locking SELECT; a staff move while waiting changes the case's
        // stage, not its original form ownership. Resolve the freshly locked stage afterwards.
        return db.sql("""
            select outcome from admission_stage where school_id=:school and pipeline_id=:pipeline and stage_key=:stage
            """).param("school",school).param("pipeline",candidate.pipelineId()).param("stage",candidate.stageKey())
            .query(String.class).single();
    }

    private String withdrawalTarget(UUID school,ApplicantCancellationCase candidate,String outcome) {
        if(!outcome.equals("OPEN")||candidate.revision()>ApplicantCancellationInput.MAX_EXPECTED) return null;
        var edges=db.sql("""
            select target.stage_key from admission_transition edge
            join admission_stage target on target.school_id=edge.school_id and target.pipeline_id=edge.pipeline_id
                and target.stage_key=edge.to_stage and target.outcome='WITHDRAWN'
            where edge.school_id=:school and edge.pipeline_id=:pipeline and edge.from_stage=:prior
              and not exists(select 1 from admission_transition exits where exits.school_id=target.school_id
                  and exits.pipeline_id=target.pipeline_id and exits.from_stage=target.stage_key)
              and not exists(select 1 from admission_enrollment e where e.school_id=edge.school_id and e.case_id=:case)
            order by target.stage_key limit 2
            """).param("school",school).param("pipeline",candidate.pipelineId()).param("prior",candidate.stageKey())
            .param("case",candidate.caseId()).query(String.class).list();
        return edges.size()==1?edges.getFirst():null;
    }

    private static String verifiedApplicant(Jwt jwt) {
        String subject=SchoolDirectory.subject(jwt);
        Object email=jwt.getClaim("email");
        if(!Boolean.TRUE.equals(jwt.getClaim("email_verified"))||!(email instanceof String address)||address.isBlank())
            throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        return subject;
    }

    private static ResponseStatusException cancellationNotFound() {return new ResponseStatusException(HttpStatus.NOT_FOUND);}
    private static ResponseStatusException cancellationConflict() {return new ResponseStatusException(HttpStatus.CONFLICT);}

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
