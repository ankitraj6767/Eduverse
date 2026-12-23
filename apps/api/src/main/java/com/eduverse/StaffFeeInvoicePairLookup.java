package com.eduverse;

import jakarta.servlet.http.HttpServletRequest;
import java.util.Optional;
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
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/v1/schools/{school}/fee-plans/{plan}/draft-invoices/{student}")
class StaffFeeInvoicePairLookup {
    private static final String SCOPE_HEADER="X-Eduverse-Fee-Invoice-Pair-Scope";
    private final StaffFeeInvoicePairLookupService service;
    StaffFeeInvoicePairLookup(StaffFeeInvoicePairLookupService service){this.service=service;}

    @GetMapping
    ResponseEntity<StaffFeeInvoicePairLocator> read(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable UUID plan,@PathVariable UUID student,HttpServletRequest request){
        if(request.getQueryString()!=null||!request.getParameterMap().isEmpty()||
            request.getContentLengthLong()>0||request.getHeader("Transfer-Encoding")!=null)
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        var found=service.read(SchoolDirectory.subject(jwt),school,plan,student);
        return found.map(locator->ResponseEntity.ok().cacheControl(CacheControl.noStore())
                .header(SCOPE_HEADER,"current-v1").body(locator))
            .orElseGet(()->ResponseEntity.status(HttpStatus.NOT_FOUND).cacheControl(CacheControl.noStore())
                .header(SCOPE_HEADER,"current-v1").build());
    }
}

record StaffFeeInvoicePairLocator(UUID schoolId,UUID planId,UUID studentId,UUID invoiceId){}

@Service
class StaffFeeInvoicePairLookupService {
    private final JdbcClient db;
    private final SchoolService schools;
    StaffFeeInvoicePairLookupService(JdbcClient db,SchoolService schools){this.db=db;this.schools=schools;}

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    Optional<StaffFeeInvoicePairLocator> read(String actor,UUID school,UUID plan,UUID student){
        schools.require(actor,school,"fees.read");
        schools.scope(school);
        requireCurrentIssuer(actor,school);
        // Same exact key used by the existing draft writer's exclusive lock.
        // Read-only lookup never competes with another pair or creates a receipt.
        db.sql("select 1 from (select pg_advisory_xact_lock_shared(hashtextextended(:key,0))) as pair_lock")
            .param("key","eduverse:fee-invoice:"+school+":"+plan+":"+student).query(Integer.class).single();
        requireCurrentIssuer(actor,school);
        var existing=db.sql("""
            select id from fee_invoice where school_id=:school and plan_id=:plan and student_id=:student
            """).param("school",school).param("plan",plan).param("student",student).query(UUID.class).optional();
        requireCurrentIssuer(actor,school);
        if(existing.isPresent()){
            // The existing native PUT returns its prior exact pair first.
            // Subsequent plan publication/revision/placement changes do not
            // invalidate this observed locator or prove who created it.
            return Optional.of(new StaffFeeInvoicePairLocator(school,plan,student,existing.get()));
        }
        // Only distinguish absence for one exact extant published plan and
        // already-known student with the existing applicable placement.
        // This is a point-in-time read, NOT proof of eligibility to create
        // an invoice, a reservation, a plan review or withdrawal approval.
        boolean extantPair=db.sql("""
            select exists(select 1 from fee_plan f
                join student st on st.school_id=f.school_id and st.id=:student
                join student_placement p on p.school_id=f.school_id and p.year_id=f.year_id and p.student_id=st.id
                    and (f.class_id is null or p.class_id=f.class_id)
                where f.school_id=:school and f.id=:plan and f.published)
            """).param("school",school).param("plan",plan).param("student",student).query(Boolean.class).single();
        requireCurrentIssuer(actor,school);
        if(!extantPair)throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        return Optional.empty();
    }

    // Equivalent current joint authority to the existing staff draft/issue
    // policy. No student-directory, academic, payment or new permission.
    private void requireCurrentIssuer(String actor,UUID school){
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
}
