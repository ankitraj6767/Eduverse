package com.eduverse;

import com.fasterxml.jackson.annotation.JsonProperty;
import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import jakarta.validation.Valid;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotNull;
import java.io.IOException;
import java.time.OffsetDateTime;
import java.util.List;
import java.util.Locale;
import java.util.Optional;
import java.util.UUID;
import org.springframework.beans.factory.annotation.Value;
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
class FeeInvoices {
    private final FeeInvoiceService service;
    FeeInvoices(FeeInvoiceService service) { this.service=service; }

    @GetMapping("/fee-invoices")
    ResponseEntity<List<FeeDraftSummary>> list(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(service.list(SchoolDirectory.subject(jwt),school,limit,after));
    }

    @GetMapping("/fee-invoices/{id}")
    ResponseEntity<FeeDraft> read(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID id) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(service.read(SchoolDirectory.subject(jwt),school,id));
    }

    // Read-only body lookup: the issued reference does not enter URL or proxy query logs.
    @PostMapping(path="/fee-invoices/issued/reference-lookup",consumes="application/json",produces="application/json")
    ResponseEntity<IssuedFeeInvoiceLocator> locateIssued(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @RequestBody IssuedFeeReference input) {
        return service.locateIssued(SchoolDirectory.subject(jwt),school,input.reference())
            .map(row->ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(row))
            .orElseGet(()->ResponseEntity.status(HttpStatus.NOT_FOUND).cacheControl(CacheControl.noStore()).build());
    }

    @PutMapping("/fee-invoices/{id}/issue")
    FeeDraft issue(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID id,
                   @Valid @RequestBody IssueInvoice body) {
        return service.issue(SchoolDirectory.subject(jwt),school,id,body.expectedRevision());
    }

    @PutMapping("/fee-plans/{plan}/draft-invoices/{student}")
    FeeDraft draft(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID plan,
                   @PathVariable UUID student,@Valid @RequestBody DraftInvoice body) {
        return service.draft(SchoolDirectory.subject(jwt),school,plan,student,body.expectedPlanRevision());
    }
}

record FeeDraftSummary(UUID id,UUID planId,UUID studentId,String reference,String currency,String state,OffsetDateTime createdAt,long revision,OffsetDateTime issuedAt) {
    @JsonProperty("currencyMinorDigits") public int currencyMinorDigits() {
        return java.util.Currency.getInstance(currency).getDefaultFractionDigits();
    }
}
record FeeDraft(FeeDraftSummary invoice,List<FeeLine> lines,long totalMinor) {}
record IssuedFeeInvoiceLocator(UUID id,UUID planId,OffsetDateTime issuedAt) {}
@JsonDeserialize(using=IssuedFeeReference.Decoder.class)
record IssuedFeeReference(String reference) {
    static final class Decoder extends JsonDeserializer<IssuedFeeReference> {
        @Override public IssuedFeeReference deserialize(JsonParser parser,DeserializationContext context)throws IOException {
            if(!parser.isExpectedStartObjectToken()||parser.nextToken()!=JsonToken.FIELD_NAME||
                !"reference".equals(parser.currentName())||parser.nextToken()!=JsonToken.VALUE_STRING) return invalid(context);
            String value=parser.getText();
            if(value.length()>40||parser.nextToken()!=JsonToken.END_OBJECT||parser.nextToken()!=null) return invalid(context);
            String trimmed=value.strip();
            if(!trimmed.matches("[Ff][Ee][Ee]-[0-9A-Fa-f]{32}"))return invalid(context);
            return new IssuedFeeReference(trimmed.toUpperCase(Locale.ROOT));
        }
        private static IssuedFeeReference invalid(DeserializationContext context)throws IOException {
            return context.reportInputMismatch(IssuedFeeReference.class,"Expected exactly one generated fee invoice reference");
        }
    }
}
record IssueInvoice(@JsonDeserialize(using=FeeInvoiceRevisionToken.class)
                    @NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision) {}
record DraftInvoice(@JsonDeserialize(using=FeeInvoiceRevisionToken.class)
                    @NotNull @Min(0) @Max(9007199254740991L) Long expectedPlanRevision) {}
final class FeeInvoiceRevisionToken extends JsonDeserializer<Long> {
    @Override public Long deserialize(JsonParser parser,DeserializationContext context) throws IOException {
        if(!parser.hasToken(JsonToken.VALUE_NUMBER_INT))
            return context.reportInputMismatch(Long.class,"Expected an exact fee invoice revision integer");
        return parser.getLongValue();
    }
}
record BillablePlan(UUID yearId,UUID classId,String currency,boolean published,long revision) {}

@Service
class FeeInvoiceService {
    private static final String VIEW="""
        select id,plan_id,student_id,reference,currency,state,created_at,revision,issued_at from fee_invoice where school_id=:school
        """;
    private final JdbcClient db;
    private final SchoolService schools;
    @Value("${eduverse.withdrawal.fees-guard-enabled:false}")
    private boolean withdrawalFeesGuardEnabled;
    @Value("${eduverse.withdrawal.cross-domain-gates-approved:false}")
    private boolean withdrawalCrossDomainGatesApproved;
    FeeInvoiceService(JdbcClient db,SchoolService schools) { this.db=db; this.schools=schools; }

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    List<FeeDraftSummary> list(String actor,UUID school,int limit,UUID after) {
        access(actor,school);
        var query=db.sql(VIEW+(after==null?"":" and id>:after")+" order by id limit :limit")
            .param("school",school).param("limit",limit);
        if(after!=null) query.param("after",after);
        var rows=query.query(FeeDraftSummary.class).list();
        // The relation read may wait. Prove current effective fees.read before disclosure.
        schools.require(actor,school,"fees.read");
        return rows;
    }

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    FeeDraft read(String actor,UUID school,UUID id) {
        access(actor,school);
        final FeeDraft result;
        try {
            result=view(school,id);
        } catch(ResponseStatusException unavailable) {
            // A missing exact invoice can itself follow a relation wait.
            // Do not reveal even its absence to a no-longer authorized reader.
            schools.require(actor,school,"fees.read");
            throw unavailable;
        }
        schools.require(actor,school,"fees.read");
        return result;
    }

    @Transactional(readOnly=true)
    Optional<IssuedFeeInvoiceLocator> locateIssued(String actor,UUID school,String reference) {
        access(actor,school);
        var match=db.sql("""
            select id,plan_id,issued_at from fee_invoice
            where school_id=:school and reference=:reference and state='ISSUED' and issued_at is not null
            """).param("school",school).param("reference",reference).query(IssuedFeeInvoiceLocator.class).optional();
        schools.require(actor,school,"fees.read");
        return match;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    FeeDraft draft(String actor,UUID school,UUID plan,UUID student,long expected) {
        access(actor,school);
        requireCurrentIssuer(actor,school);
        prospectiveGate(school);
        db.sql("select 1 from (select pg_advisory_xact_lock(hashtextextended(:key,0))) as draft_lock")
            .param("key","eduverse:fee-invoice:"+school+":"+plan+":"+student).query(Integer.class).single();
        // Require current authority again before reading any prior issued or draft invoice.
        requireCurrentIssuer(actor,school);
        var existing=db.sql("""
            select id from fee_invoice where school_id=:school and plan_id=:plan and student_id=:student
            """).param("school",school).param("plan",plan).param("student",student).query(UUID.class).optional();
        requireCurrentIssuer(actor,school);
        if(existing.isPresent()) return viewForIssuer(actor,school,existing.get());
        var reviewedPlan=db.sql("""
            select year_id,class_id,currency,published,revision from fee_plan
            where school_id=:school and id=:plan for share
            """).param("school",school).param("plan",plan).query(BillablePlan.class).optional();
        requireCurrentIssuer(actor,school);
        var schedule=reviewedPlan.orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
        if(schedule.revision()!=expected) throw new ResponseStatusException(HttpStatus.CONFLICT);
        if(!schedule.published()) throw new ResponseStatusException(HttpStatus.UNPROCESSABLE_ENTITY);
        String eligible="""
            select exists(select 1 from student_placement
              where school_id=:school and year_id=:year and student_id=:student
            """;
        var placement=db.sql(eligible+(schedule.classId()==null?")":" and class_id=:class)"))
            .param("school",school).param("year",schedule.yearId()).param("student",student);
        if(schedule.classId()!=null) placement.param("class",schedule.classId());
        boolean eligiblePlacement=placement.query(Boolean.class).single();
        requireCurrentIssuer(actor,school);
        if(!eligiblePlacement) throw new ResponseStatusException(HttpStatus.UNPROCESSABLE_ENTITY);
        var exact=withdrawalFeesGuardEnabled?guardNewBilling(actor,school,plan,student,schedule,null):null;
        UUID id=UUID.randomUUID();
        String ref="FEE-"+UUID.randomUUID().toString().replace("-","").toUpperCase(Locale.ROOT);
        db.sql("""
            insert into fee_invoice(school_id,id,plan_id,student_id,reference,currency)
            values(:school,:id,:plan,:student,:ref,:currency)
            """).param("school",school).param("id",id).param("plan",plan).param("student",student)
            .param("ref",ref).param("currency",schedule.currency()).update();
        int copied=db.sql("""
            insert into fee_invoice_line(school_id,invoice_id,position,label,amount_minor,due_on)
            select school_id,:id,position,label,amount_minor,due_on from fee_plan_line
            where school_id=:school and plan_id=:plan
            """).param("school",school).param("id",id).param("plan",plan).update();
        requireCurrentIssuer(actor,school);
        if(copied==0) throw new ResponseStatusException(HttpStatus.UNPROCESSABLE_ENTITY);
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id)
            values(:audit,:school,:actor,'fees.invoice.drafted',:id,:student)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor)
            .param("id",id).param("student",student).update();
        if(withdrawalFeesGuardEnabled)guardNewBilling(actor,school,plan,student,schedule,exact);
        return viewForIssuer(actor,school,id);
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    FeeDraft issue(String actor,UUID school,UUID id,long expected) {
        access(actor,school);
        requireCurrentIssuer(actor,school);
        prospectiveGate(school);
        var before=viewForIssuer(actor,school,id);
        if(before.invoice().revision()!=expected || !before.invoice().state().equals("DRAFT"))
            throw new ResponseStatusException(HttpStatus.CONFLICT);
        if(before.lines().isEmpty())
            throw new ResponseStatusException(HttpStatus.CONFLICT,"A fee invoice needs at least one line before issue");
        // A pre-existing draft is not an issued obligation. When activated,
        // verify current exact scope without changing its historical snapshot.
        BillablePlan schedule=null;
        WithdrawalParticipationEvidence.Scope exact=null;
        if(withdrawalFeesGuardEnabled){
            var reviewedPlan=db.sql("""
                select year_id,class_id,currency,published,revision from fee_plan
                where school_id=:school and id=:plan for share
                """).param("school",school).param("plan",before.invoice().planId()).query(BillablePlan.class).optional();
            requireCurrentIssuer(actor,school);
            schedule=reviewedPlan.orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
            exact=guardNewBilling(actor,school,before.invoice().planId(),before.invoice().studentId(),schedule,null);
        }
        int changed=db.sql("""
            update fee_invoice set state='ISSUED',issued_at=now(),revision=revision+1
            where school_id=:school and id=:id and state='DRAFT' and revision=:expected
            """).param("school",school).param("id",id).param("expected",expected).update();
        requireCurrentIssuer(actor,school);
        if(changed==0) throw new ResponseStatusException(HttpStatus.CONFLICT);
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id)
            values(:audit,:school,:actor,'fees.invoice.issued',:invoice,:student)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor)
            .param("invoice",id).param("student",before.invoice().studentId()).update();
        if(withdrawalFeesGuardEnabled)
            guardNewBilling(actor,school,before.invoice().planId(),before.invoice().studentId(),schedule,exact);
        return viewForIssuer(actor,school,id);
    }

    private void prospectiveGate(UUID school){
        // The cutover gate is outermost and never upgraded. Existing exact
        // historical draft/issued replay still checks its original authority.
        if(withdrawalFeesGuardEnabled)EnrollmentCutoverLock.prospectiveWriter(db,school);
    }

    private record BillingObservation(UUID planId,UUID yearId,UUID classId,String currency,Boolean published,Long revision,
        UUID learnerClass,OffsetDateTime observedAt){}

    private WithdrawalParticipationEvidence.Scope guardNewBilling(String actor,UUID school,UUID plan,UUID student,
            BillablePlan schedule,WithdrawalParticipationEvidence.Scope prior){
        // Operator approval is a prerequisite, not cross-domain completion
        // proof. No read grant is installed by this staged candidate.
        if(!withdrawalCrossDomainGatesApproved||!db.sql("""
            select has_table_privilege(current_user,'school_withdrawal_intent','SELECT')
               and has_table_privilege(current_user,'school_withdrawal_intent_revision','SELECT')
               and has_table_privilege(current_user,'school_withdrawal_approval_evidence','SELECT')
            """).query(Boolean.class).single())throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE);
        // One fresh statement proves both current effective grants together
        // with active school/member, exact plan and actual placement. Two
        // separate role reads could both pass across concurrent grant swaps.
        // The existing plan FOR SHARE lock protects its publication/revision.
        var row=db.sql("""
            with permitted as materialized (
                select sc.id from school sc
                join school_membership m on m.school_id=sc.id and m.subject=:actor and m.active
                where sc.id=:school and sc.active and (
                    select count(distinct rp.permission) from membership_role mr
                    join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                    left join school_module_catalog mod on mod.module_key=split_part(rp.permission,'.',1)
                    left join school_module_setting pref on pref.school_id=mr.school_id and pref.module_key=mod.module_key
                    where mr.school_id=m.school_id and mr.subject=m.subject
                      and rp.permission in ('fees.read','fees.issue')
                      and coalesce(pref.enabled,mod.default_enabled,true)
                )=2
            )
            select f.id plan_id,f.year_id,f.class_id,f.currency,f.published,f.revision,
                p.class_id learner_class,clock_timestamp() observed_at
            from permitted a
            left join fee_plan f on f.school_id=a.id and f.id=:plan
            left join student_placement p on p.school_id=f.school_id and p.year_id=f.year_id and p.student_id=:student
            """).param("actor",actor).param("school",school).param("plan",plan).param("student",student)
            .query(BillingObservation.class).optional().orElseThrow(()->new ResponseStatusException(HttpStatus.FORBIDDEN));
        if(row.planId()==null)throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        if(!new BillablePlan(row.yearId(),row.classId(),row.currency(),row.published(),row.revision()).equals(schedule))
            throw new ResponseStatusException(HttpStatus.CONFLICT);
        if(row.learnerClass()==null||(schedule.classId()!=null&&!schedule.classId().equals(row.learnerClass())))
            throw new ResponseStatusException(HttpStatus.UNPROCESSABLE_ENTITY);
        var exact=new WithdrawalParticipationEvidence.Scope(school,student,schedule.yearId(),row.learnerClass());
        if(prior!=null&&!prior.equals(exact))throw new ResponseStatusException(HttpStatus.CONFLICT);
        // Billing is an undated prospective action. Neither invoice-line due
        // dates nor year starts imply participation. The DB wall clock above
        // is fresh even after the final domain/audit write waits.
        var observed=row.observedAt().toInstant();
        switch(WithdrawalParticipationEvidence.atInstant(db,exact,observed)){
            case NO_RECORDED_CUTOFF,BEFORE_RECORDED_CUTOFF -> {}
            case SCOPE_ABSENT -> throw new ResponseStatusException(HttpStatus.NOT_FOUND);
            case UNVERIFIED_RECORDED_EVIDENCE,EXCLUDED_BY_CUTOFF -> throw new ResponseStatusException(HttpStatus.CONFLICT);
        }
        return exact;
    }

    private FeeDraft view(UUID school,UUID id) {
        var summary=db.sql(VIEW+" and id=:id").param("school",school).param("id",id).query(FeeDraftSummary.class)
            .optional().orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
        var lines=db.sql("""
            select label,amount_minor,due_on from fee_invoice_line
            where school_id=:school and invoice_id=:id order by position
            """).param("school",school).param("id",id).query(FeeLine.class).list();
        return new FeeDraft(summary,lines,lines.stream().mapToLong(FeeLine::amountMinor).sum());
    }

    private FeeDraft viewForIssuer(String actor,UUID school,UUID invoice) {
        final FeeDraft result;
        try {
            result=view(school,invoice);
        }catch(ResponseStatusException unavailable){
            requireCurrentIssuer(actor,school);
            throw unavailable;
        }
        // Includes the exact replay branch and the final readback after all
        // row, line and audit writes. A denial rolls the entire transaction back.
        requireCurrentIssuer(actor,school);
        return result;
    }

    private void requireCurrentIssuer(String actor,UUID school) {
        // Both effective grants must exist in the same current statement.
        // Preserve the existing module-availability semantics and tenant scope.
        boolean current=db.sql("""
            select exists(select 1 from school sc
                join school_membership m on m.school_id=sc.id and m.subject=:actor and m.active
                where sc.id=:school and sc.active and (
                    select count(distinct rp.permission) from membership_role mr
                    join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                    left join school_module_catalog mod on mod.module_key=split_part(rp.permission,'.',1)
                    left join school_module_setting pref on pref.school_id=mr.school_id and pref.module_key=mod.module_key
                    where mr.school_id=m.school_id and mr.subject=m.subject
                      and rp.permission in ('fees.read','fees.issue')
                      and coalesce(pref.enabled,mod.default_enabled,true)
                )=2)
            """).param("actor",actor).param("school",school).query(Boolean.class).single();
        if(!current)throw new ResponseStatusException(HttpStatus.FORBIDDEN);
    }

    private void access(String actor,UUID school) {
        schools.require(actor,school,"fees.read");
        schools.scope(school);
    }
}
