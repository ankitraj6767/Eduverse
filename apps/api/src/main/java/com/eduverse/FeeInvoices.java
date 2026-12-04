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
class FeeInvoices {
    private final FeeInvoiceService service;
    FeeInvoices(FeeInvoiceService service) { this.service=service; }

    @GetMapping("/fee-invoices")
    List<FeeDraftSummary> list(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return service.list(SchoolDirectory.subject(jwt),school,limit,after);
    }

    @GetMapping("/fee-invoices/{id}")
    FeeDraft read(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID id) {
        return service.read(SchoolDirectory.subject(jwt),school,id);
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
    FeeInvoiceService(JdbcClient db,SchoolService schools) { this.db=db; this.schools=schools; }

    @Transactional
    List<FeeDraftSummary> list(String actor,UUID school,int limit,UUID after) {
        access(actor,school);
        var query=db.sql(VIEW+(after==null?"":" and id>:after")+" order by id limit :limit")
            .param("school",school).param("limit",limit);
        if(after!=null) query.param("after",after);
        return query.query(FeeDraftSummary.class).list();
    }

    @Transactional
    FeeDraft read(String actor,UUID school,UUID id) {
        access(actor,school);
        return view(school,id);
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

    @Transactional
    FeeDraft draft(String actor,UUID school,UUID plan,UUID student,long expected) {
        access(actor,school);
        schools.require(actor,school,"fees.issue");
        db.sql("select 1 from (select pg_advisory_xact_lock(hashtextextended(:key,0))) as draft_lock")
            .param("key","eduverse:fee-invoice:"+school+":"+plan+":"+student).query(Integer.class).single();
        // Require current authority again before reading any prior issued or draft invoice.
        requireCurrentIssuer(actor,school);
        var existing=db.sql("""
            select id from fee_invoice where school_id=:school and plan_id=:plan and student_id=:student
            """).param("school",school).param("plan",plan).param("student",student).query(UUID.class).optional();
        if(existing.isPresent()) return view(school,existing.get());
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
        if(!placement.query(Boolean.class).single()) throw new ResponseStatusException(HttpStatus.UNPROCESSABLE_ENTITY);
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
        if(copied==0) throw new ResponseStatusException(HttpStatus.UNPROCESSABLE_ENTITY);
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id)
            values(:audit,:school,:actor,'fees.invoice.drafted',:id,:student)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor)
            .param("id",id).param("student",student).update();
        return view(school,id);
    }

    @Transactional
    FeeDraft issue(String actor,UUID school,UUID id,long expected) {
        access(actor,school);
        schools.require(actor,school,"fees.issue");
        var before=view(school,id);
        if(before.invoice().revision()!=expected || !before.invoice().state().equals("DRAFT"))
            throw new ResponseStatusException(HttpStatus.CONFLICT);
        if(before.lines().isEmpty())
            throw new ResponseStatusException(HttpStatus.CONFLICT,"A fee invoice needs at least one line before issue");
        int changed=db.sql("""
            update fee_invoice set state='ISSUED',issued_at=now(),revision=revision+1
            where school_id=:school and id=:id and state='DRAFT' and revision=:expected
            """).param("school",school).param("id",id).param("expected",expected).update();
        if(changed==0) throw new ResponseStatusException(HttpStatus.CONFLICT);
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id)
            values(:audit,:school,:actor,'fees.invoice.issued',:invoice,:student)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor)
            .param("invoice",id).param("student",before.invoice().studentId()).update();
        return view(school,id);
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

    private void requireCurrentIssuer(String actor,UUID school) {
        schools.require(actor,school,"fees.read");
        schools.require(actor,school,"fees.issue");
    }

    private void access(String actor,UUID school) {
        schools.require(actor,school,"fees.read");
        schools.scope(school);
    }
}
