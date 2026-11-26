package com.eduverse;

import com.fasterxml.jackson.annotation.JsonProperty;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import java.time.OffsetDateTime;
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
@RequestMapping("/api/v1/schools/{school}/my-fee-invoices")
class FamilyFees {
    private final FamilyFeeService family;
    FamilyFees(FamilyFeeService family) { this.family=family; }

    @GetMapping
    List<FamilyInvoice> invoices(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return family.list(SchoolDirectory.subject(jwt),school,limit,after);
    }

    @GetMapping("/{id}")
    FamilyInvoiceDetail invoice(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID id) {
        return family.detail(SchoolDirectory.subject(jwt),school,id);
    }
}

record FamilyInvoice(UUID id,String reference,String studentName,String currency,OffsetDateTime issuedAt,long totalMinor) {
    @JsonProperty("currencyMinorDigits") public int currencyMinorDigits() {
        return java.util.Currency.getInstance(currency).getDefaultFractionDigits();
    }
}
record FamilyInvoiceDetail(FamilyInvoice invoice,List<FeeLine> lines) {}

@Service
class FamilyFeeService {
    private static final String GROUP=" group by i.school_id,i.id,s.display_name ";
    private static final String OWNED="""
        select i.id,i.reference,s.display_name as student_name,i.currency,i.issued_at,sum(l.amount_minor)::bigint as total_minor
        from fee_invoice i
        join fee_invoice_line l on l.school_id=i.school_id and l.invoice_id=i.id
        join student s on s.school_id=i.school_id and s.id=i.student_id
        join guardian_relationship g on g.school_id=i.school_id and g.student_id=i.student_id and g.revoked_at is null
        join school_membership m on m.school_id=g.school_id and m.subject=g.subject and m.active
        join school sh on sh.id=m.school_id and sh.active
        where i.school_id=:school and g.subject=:actor and i.state='ISSUED'
        """;
    private final JdbcClient db;
    private final SchoolService schools;
    FamilyFeeService(JdbcClient db,SchoolService schools) { this.db=db; this.schools=schools; }

    @Transactional
    List<FamilyInvoice> list(String actor,UUID school,int limit,UUID after) {
        scope(actor,school);
        var query=db.sql(OWNED+(after==null?"":" and i.id>:after")+GROUP+" order by i.id limit :limit")
            .param("school",school).param("actor",actor).param("limit",limit);
        if(after!=null) query.param("after",after);
        return query.query(FamilyInvoice.class).list();
    }

    @Transactional
    FamilyInvoiceDetail detail(String actor,UUID school,UUID id) {
        scope(actor,school);
        var summary=db.sql(OWNED+" and i.id=:id"+GROUP)
            .param("school",school).param("actor",actor).param("id",id).query(FamilyInvoice.class).optional()
            .orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
        var lines=db.sql("""
            select l.label,l.amount_minor,l.due_on from fee_invoice_line l
            join fee_invoice i on i.school_id=l.school_id and i.id=l.invoice_id and i.state='ISSUED'
            join guardian_relationship g on g.school_id=i.school_id and g.student_id=i.student_id and g.revoked_at is null
            join school_membership m on m.school_id=g.school_id and m.subject=g.subject and m.active
            join school sh on sh.id=m.school_id and sh.active
            where l.school_id=:school and l.invoice_id=:id and g.subject=:actor order by l.position
            """).param("school",school).param("id",id).param("actor",actor).query(FeeLine.class).list();
        if(lines.isEmpty()) throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        return new FamilyInvoiceDetail(summary,lines);
    }

    void requireInvoice(String actor,UUID school,UUID invoice) {
        scope(actor,school);
        boolean authorized=db.sql("""
            select exists(select 1 from fee_invoice i join guardian_relationship g on g.school_id=i.school_id
                and g.student_id=i.student_id and g.subject=:actor and g.revoked_at is null
                join school_membership m on m.school_id=g.school_id and m.subject=g.subject and m.active
                join school sh on sh.id=m.school_id and sh.active
                where i.school_id=:school and i.id=:invoice and i.state='ISSUED')
            """).param("school",school).param("actor",actor).param("invoice",invoice).query(Boolean.class).single();
        if(!authorized) throw new ResponseStatusException(HttpStatus.NOT_FOUND);
    }

    private void scope(String actor,UUID school) {
        boolean member=db.sql("""
            select exists(select 1 from school_membership m join school s on s.id=m.school_id and s.active
                where m.school_id=:school and m.subject=:actor and m.active)
            """).param("school",school).param("actor",actor).query(Boolean.class).single();
        if(!member) throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        schools.scope(school);
    }
}
