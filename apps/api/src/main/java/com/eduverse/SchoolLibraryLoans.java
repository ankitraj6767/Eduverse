package com.eduverse;

import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import org.springframework.beans.factory.annotation.Value;
import java.time.ZoneId;
import java.util.List;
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
import org.springframework.transaction.annotation.Isolation;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/v1/schools/{school}")
class SchoolLibraryLoans {
    private final SchoolLibraryLoanService loans;
    SchoolLibraryLoans(SchoolLibraryLoanService loans) { this.loans=loans; }
    @GetMapping("/library/loan-capabilities")
    ResponseEntity<LibraryLoanCapabilities> capabilities(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school) {
        return privateBody(loans.capabilities(SchoolDirectory.subject(jwt),school));
    }
    @GetMapping("/library/lendable-copies")
    ResponseEntity<List<LendableLibraryCopy>> lendable(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after,
        @RequestParam(required=false) @Size(max=80) String search) {
        return privateBody(loans.lendable(SchoolDirectory.subject(jwt),school,limit,after,search));
    }
    @GetMapping("/library/loans")
    ResponseEntity<List<StaffLibraryLoan>> staff(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return privateBody(loans.staff(SchoolDirectory.subject(jwt),school,limit,after));
    }
    @GetMapping("/library/loans/{loan}")
    ResponseEntity<StaffLibraryLoan> exact(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID loan) {
        return privateBody(loans.exact(SchoolDirectory.subject(jwt),school,loan));
    }
    @GetMapping("/library/books/{book}/copies/{copy}/current-loan")
    ResponseEntity<StaffCopyLoanPointer> currentCopyLoan(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable UUID book,@PathVariable UUID copy) {
        return loans.currentCopyLoan(SchoolDirectory.subject(jwt),school,book,copy).map(SchoolLibraryLoans::privateBody)
            .orElseGet(()->ResponseEntity.notFound().cacheControl(CacheControl.noStore()).build());
    }
    @GetMapping("/library/borrowers")
    ResponseEntity<List<LibraryBorrower>> eligible(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after,
        @RequestParam(required=false) @Size(max=80) String search) {
        return privateBody(loans.borrowers(SchoolDirectory.subject(jwt),school,limit,after,search));
    }
    @PostMapping("/library/books/{book}/copies/{copy}/loans")
    ResponseEntity<StaffLibraryLoan> issue(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID book,
        @PathVariable UUID copy,@Valid @RequestBody IssueLibraryLoan request) {
        var result=loans.issue(SchoolDirectory.subject(jwt),school,book,copy,request);
        return ResponseEntity.status(result.created()?HttpStatus.CREATED:HttpStatus.OK).cacheControl(CacheControl.noStore()).body(result.loan());
    }
    @PutMapping("/library/loans/{loan}/return")
    ResponseEntity<StaffLibraryLoan> markReturn(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID loan) {
        return privateBody(loans.markReturn(SchoolDirectory.subject(jwt),school,loan));
    }
    @GetMapping("/my-library/loans")
    ResponseEntity<List<MemberLibraryLoan>> mine(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return privateBody(loans.member(SchoolDirectory.subject(jwt),school,null,limit,after));
    }
    @GetMapping("/my-library/loans/{loan}")
    ResponseEntity<MemberLibraryLoan> ownLoan(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable UUID loan) {
        return loans.ownLoan(SchoolDirectory.subject(jwt),school,loan).map(SchoolLibraryLoans::privateBody)
            .orElseGet(()->ResponseEntity.notFound().cacheControl(CacheControl.noStore()).build());
    }
    @GetMapping("/my-library/loans/children/{child}")
    ResponseEntity<List<MemberLibraryLoan>> child(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID child,
        @RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return privateBody(loans.member(SchoolDirectory.subject(jwt),school,child,limit,after));
    }
    @GetMapping("/my-library/loans/children/{child}/{loan}")
    ResponseEntity<MemberLibraryLoan> childLoan(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID child,@PathVariable UUID loan) {
        return loans.linkedChildLoan(SchoolDirectory.subject(jwt),school,child,loan).map(SchoolLibraryLoans::privateBody)
            .orElseGet(()->ResponseEntity.notFound().cacheControl(CacheControl.noStore()).build());
    }
    private static <T> ResponseEntity<T> privateBody(T body) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(body);
    }
}
record IssueLibraryLoan(@NotNull UUID operationId,@NotNull UUID studentId,@NotNull LocalDate dueOn) {}
record StaffLibraryLoan(UUID id,UUID bookId,UUID copyId,UUID studentId,String title,String accessionCode,
                        String studentName,LocalDate issuedOn,LocalDate dueOn,LocalDate returnedOn) {}
record StaffCopyLoanPointer(UUID loanId) {}
record MemberLibraryLoan(UUID cursor,String title,String author,LocalDate issuedOn,LocalDate dueOn,LocalDate returnedOn) {}
record LibraryLoanCapabilities(boolean canIssue,boolean canRead,LocalDate schoolToday) {}
record LendableLibraryCopy(UUID bookId,UUID copyId,String title,String accessionCode) {}
record LibraryBorrower(UUID studentId,String studentName) {}
record LibraryLoanResult(StaffLibraryLoan loan,boolean created) {}
record ExistingLoanOperation(UUID id,UUID bookId,UUID copyId,UUID studentId,LocalDate dueOn) {}

@Service
class SchoolLibraryLoanService {
    private static final String MANAGE="library.loans.manage";
    private static final String STAFF="""
        select l.id,l.book_id,l.copy_id,l.student_id,b.title,c.accession_code,s.display_name as student_name,
            l.issued_on,l.due_on,l.returned_on
        from library_loan l join library_book b on b.school_id=l.school_id and b.id=l.book_id
        join library_copy c on c.school_id=l.school_id and c.book_id=l.book_id and c.id=l.copy_id
        join student s on s.school_id=l.school_id and s.id=l.student_id where l.school_id=:school
        """;
    private static final String ELIGIBLE="""
        exists(select 1 from student_placement p join academic_year y on y.school_id=p.school_id and y.id=p.year_id
            where p.school_id=s.school_id and p.student_id=s.id and :today between y.starts_on and y.ends_on)
        """;
    private final JdbcClient db;
    private final SchoolService schools;
    @Value("${eduverse.withdrawal.library-loan-guard-enabled:false}")
    private boolean withdrawalLibraryLoanGuardEnabled;
    @Value("${eduverse.withdrawal.cross-domain-gates-approved:false}")
    private boolean withdrawalCrossDomainGatesApproved;
    SchoolLibraryLoanService(JdbcClient db,SchoolService schools) { this.db=db; this.schools=schools; }

    @Transactional
    LibraryLoanCapabilities capabilities(String actor,UUID school) {
        schools.scope(school);
        SchoolModuleService.lock(db,school,"library",true);
        boolean canIssue=schools.hasPermission(actor,school,MANAGE);
        if(!canIssue&&!schools.hasPermission(actor,school,"library.loans.read"))
            throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        return new LibraryLoanCapabilities(canIssue,true,today(school));
    }

    @Transactional
    List<LendableLibraryCopy> lendable(String actor,UUID school,int limit,UUID after,String search) {
        staffAccess(actor,school,true);
        String normalized=searchTerm(search);
        var query=page("""
            select b.id as book_id,c.id as copy_id,b.title,c.accession_code
            from library_copy c join library_book b on b.school_id=c.school_id and b.id=c.book_id
            where c.school_id=:school and c.status='ACTIVE' and b.state='PUBLISHED'
                and not exists(select 1 from library_loan l where l.school_id=c.school_id
                    and l.book_id=c.book_id and l.copy_id=c.id and l.returned_at is null)
            """+(normalized.isEmpty()?"":" and (starts_with(lower(b.title),lower(:term)) or starts_with(lower(c.accession_code),lower(:term)))"),
            "c.id",school,limit,after);
        if(!normalized.isEmpty()) query.param("term",normalized);
        return query.query(LendableLibraryCopy.class).list();
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    List<StaffLibraryLoan> staff(String actor,UUID school,int limit,UUID after) {
        beginStaffRead(actor,school);
        var rows=page(STAFF,"l.id",school,limit,after).query(StaffLibraryLoan.class).list();
        reproveStaffRead(actor,school);
        return rows;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    StaffLibraryLoan exact(String actor,UUID school,UUID loan) {
        beginStaffRead(actor,school);
        var row=db.sql(STAFF+" and l.id=:loan").param("school",school).param("loan",loan)
            .query(StaffLibraryLoan.class).optional();
        reproveStaffRead(actor,school);
        return row.orElseThrow(SchoolLibraryLoanService::notFound);
    }

    private void beginStaffRead(String actor,UUID school) {
        schools.scope(school);
        reproveStaffRead(actor,school);
        SchoolModuleService.lock(db,school,"library",true);
        reproveStaffRead(actor,school);
    }

    // A relation wait can outlive a membership/grant/school change. The current
    // existing read-or-manage authority must coexist in a fresh snapshot even
    // when the list is empty or the exact loan is absent. Writers retain their
    // separate existing locks, helpers, and policy.
    private void reproveStaffRead(String actor,UUID school) {
        boolean allowed=db.sql("""
            select exists(
                select 1 from school_membership m
                join school s on s.id=m.school_id and s.active
                join membership_role mr on mr.school_id=m.school_id and mr.subject=m.subject
                join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                where m.school_id=:school and m.subject=:actor and m.active
                    and rp.permission in ('library.loans.read','library.loans.manage')
                    and not exists (
                        select 1 from school_module_catalog module
                        left join school_module_setting setting on setting.school_id=m.school_id and setting.module_key=module.module_key
                        where module.module_key='library' and not coalesce(setting.enabled,module.default_enabled))
            )
            """).param("school",school).param("actor",actor).query(Boolean.class).single();
        if(!allowed)throw new ResponseStatusException(HttpStatus.FORBIDDEN);
    }

    @Transactional(readOnly=true)
    Optional<StaffCopyLoanPointer> currentCopyLoan(String actor,UUID school,UUID book,UUID copy) {
        schools.scope(school);
        // Both existing permission families and the exact recorded loan must coexist in this snapshot.
        // V45's exact-edition FK and one-open-copy unique index bind the copy without reading borrower data.
        var matches=db.sql("""
            select l.id as loan_id from library_loan l
            join school s on s.id=l.school_id and s.active
            join school_module_catalog module on module.module_key='library'
            left join school_module_setting setting on setting.school_id=s.id and setting.module_key=module.module_key
            where l.school_id=:school and l.book_id=:book and l.copy_id=:copy and l.returned_at is null
                and coalesce(setting.enabled,module.default_enabled)
                and exists(
                    select 1 from school_membership m
                    join membership_role mr on mr.school_id=m.school_id and mr.subject=m.subject
                    join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                    where m.school_id=l.school_id and m.subject=:actor and m.active
                    group by m.school_id
                    having bool_or(rp.permission in ('library.read','library.manage'))
                       and bool_or(rp.permission in ('library.loans.read','library.loans.manage'))
                )
            limit 2
            """).param("school",school).param("book",book).param("copy",copy).param("actor",actor)
            .query(StaffCopyLoanPointer.class).list();
        return matches.size()==1?Optional.of(matches.getFirst()):Optional.empty();
    }

    @Transactional
    List<LibraryBorrower> borrowers(String actor,UUID school,int limit,UUID after,String search) {
        staffAccess(actor,school,true);
        String normalized=searchTerm(search);
        var sql=page("""
            select s.id as student_id,s.display_name as student_name from student s
            where s.school_id=:school and
            """+ELIGIBLE+(normalized.isEmpty()?"":" and starts_with(lower(s.display_name),lower(:name))"),
            "s.id",school,limit,after).param("today",today(school));
        if(!normalized.isEmpty()) sql.param("name",normalized);
        return sql.query(LibraryBorrower.class).list();
    }

    @Transactional
    LibraryLoanResult issue(String actor,UUID school,UUID book,UUID copy,IssueLibraryLoan input) {
        if(withdrawalLibraryLoanGuardEnabled){
            schools.scope(school);
            schools.require(actor,school,MANAGE);
            // Initial authority only; school cutover precedes native
            // library/reservation module, book, copy and operation locks.
            EnrollmentCutoverLock.prospectiveWriter(db,school);
        }
        staffAccess(actor,school,true);
        boolean reservations=SchoolLibraryReservationService.lockEnabled(db,school);
        String bookState=SchoolLibraryReservationService.bookLock(db,school,book,reservations);
        String copyStatus=lockCopy(school,book,copy);
        schools.require(actor,school,MANAGE);
        db.sql("select 1 from (select pg_advisory_xact_lock(hashtextextended(:key,0))) as library_issue")
            .param("key","eduverse:library-issue:"+school+":"+input.operationId()).query(Integer.class).single();
        if(reservations||withdrawalLibraryLoanGuardEnabled)schools.require(actor,school,MANAGE);
        var prior=db.sql("""
            select id,book_id,copy_id,student_id,due_on from library_loan where school_id=:school and operation_id=:operation
            """).param("school",school).param("operation",input.operationId()).query(ExistingLoanOperation.class).optional();
        if(prior.isPresent()) {
            var old=prior.get();
            if(!old.bookId().equals(book)||!old.copyId().equals(copy)||!old.studentId().equals(input.studentId())
                ||!old.dueOn().equals(input.dueOn())) throw conflict();
            var saved=staffLoan(school,old.id());
            if(withdrawalLibraryLoanGuardEnabled)schools.require(actor,school,MANAGE);
            return new LibraryLoanResult(saved,false);
        }
        if(!bookState.equals("PUBLISHED")||!copyStatus.equals("ACTIVE")) throw conflict();
        var placement=withdrawalLibraryLoanGuardEnabled?prospectiveLoan(actor,school,book,copy,input.studentId()):null;
        var reservationTime=reservations?SchoolLibraryReservationService.time(db,school):null;
        LocalDate date=placement!=null?placement.schoolToday():reservations?reservationTime.schoolToday():today(school);
        if(placement!=null&&reservations&&!date.equals(reservationTime.schoolToday()))throw conflict();
        if(input.dueOn().isBefore(date)||input.dueOn().isAfter(date.plusDays(365)))
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        if(placement==null){
            boolean eligible=db.sql("select exists(select 1 from student s where s.school_id=:school and s.id=:student and "+ELIGIBLE+")")
                .param("school",school).param("student",input.studentId()).param("today",date).query(Boolean.class).single();
            if(!eligible) throw notFound();
        }
        // No new ranking, pruning, expiry or cancellation. A legally
        // retained reservation may still hold this edition's available seat.
        UUID reservation=reservations?SchoolLibraryReservationService.chooseForNewLoan(db,school,book,input.studentId(),reservationTime):null;
        UUID loan=UUID.randomUUID();
        var write=db.sql(placement==null?"""
            insert into library_loan(school_id,id,book_id,copy_id,student_id,operation_id,issued_on,due_on)
            values(:school,:id,:book,:copy,:student,:operation,:day,:due) on conflict do nothing
            """:"""
            insert into library_loan(school_id,id,book_id,copy_id,student_id,operation_id,issued_on,due_on,issued_at)
            values(:school,:id,:book,:copy,:student,:operation,:day,:due,:instant) on conflict do nothing
            """).param("school",school).param("id",loan).param("book",book).param("copy",copy).param("student",input.studentId())
            .param("operation",input.operationId()).param("day",date).param("due",input.dueOn());
        if(placement!=null)write.param("instant",placement.observedAt());
        if(write.update()!=1)throw conflict();
        if(reservation!=null)SchoolLibraryReservationService.fulfil(db,school,book,input.studentId(),reservation,loan);
        audit(actor,school,loan,input.studentId(),"library.loan.issued");
        var saved=staffLoan(school,loan);
        if(withdrawalLibraryLoanGuardEnabled){
            // A late denial rolls back physical-copy issue, any native
            // reservation fulfillment and audit in the same transaction.
            var fresh=prospectiveLoan(actor,school,book,copy,input.studentId());
            if(!placement.yearId().equals(fresh.yearId())||!placement.classId().equals(fresh.classId())||
                !placement.schoolToday().equals(fresh.schoolToday())||!saved.issuedOn().equals(fresh.schoolToday()))throw conflict();
        }
        return new LibraryLoanResult(saved,true);
    }

    @Transactional
    StaffLibraryLoan markReturn(String actor,UUID school,UUID loan) {
        staffAccess(actor,school,true);
        boolean reservations=SchoolLibraryReservationService.lockEnabled(db,school);
        var initial=staffLoan(school,loan);
        if(reservations)SchoolLibraryReservationService.bookLock(db,school,initial.bookId(),true);
        lockCopy(school,initial.bookId(),initial.copyId());
        schools.require(actor,school,MANAGE);
        int changed=db.sql("""
            update library_loan set returned_on=:today,returned_at=now()
            where school_id=:school and id=:loan and returned_at is null
            """).param("school",school).param("loan",loan).param("today",today(school)).update();
        if(changed==1) audit(actor,school,loan,initial.studentId(),"library.loan.returned");
        return staffLoan(school,loan);
    }

    private record MemberLoanAuthority(boolean moduleEnabled,UUID studentId){}
    private record MemberLoanPageRow(boolean moduleEnabled,UUID studentId,UUID cursor,String title,String author,
            LocalDate issuedOn,LocalDate dueOn,LocalDate returnedOn){}

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    List<MemberLibraryLoan> member(String actor,UUID school,UUID child,int limit,UUID after) {
        schools.scope(school);
        SchoolModuleService.lock(db,school,"library",true);
        // The first authority observation can wait on a relation lock. Keep
        // its locks and bind only the fresh exact learner/child identity.
        memberLoanAuthority(actor,school,child);
        var granted=memberLoanAuthority(actor,school,child);
        if(!granted.moduleEnabled())throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        if(granted.studentId()==null)throw notFound();
        UUID student=granted.studentId();
        // The exact page may separately wait on loan/catalogue relations.
        // Discard that observation; reobserve both authority and the bounded
        // point-in-time page together after those relation locks are retained.
        memberLoanPage(actor,school,child,student,limit,after);
        var rows=memberLoanPage(actor,school,child,student,limit,after);
        var current=rows.getFirst(); // LEFT JOIN always includes an authority sentinel
        if(!current.moduleEnabled())throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        if(!student.equals(current.studentId()))throw notFound();
        return rows.stream().filter(row->row.cursor()!=null)
            .map(row->new MemberLibraryLoan(row.cursor(),row.title(),row.author(),row.issuedOn(),row.dueOn(),row.returnedOn()))
            .toList();
    }

    private String memberLoanAuthoritySql(UUID child){
        String relation=child==null?"student_account":"guardian_relationship";
        return """
            select available.module_enabled,linked.student_id from (
                select coalesce((select coalesce(setting.enabled,c.default_enabled) from school_module_catalog c
                    left join school_module_setting setting on setting.school_id=:school and setting.module_key=c.module_key
                    where c.module_key='library'),false) as module_enabled
            ) available left join lateral (
                select link.student_id from
                """+relation+"""
                 link join school_membership m on m.school_id=link.school_id and m.subject=link.subject and m.active
                 join school s on s.id=link.school_id and s.active
                 where available.module_enabled and link.school_id=:school and link.subject=:actor and link.revoked_at is null
                """+(child==null?"":" and link.student_id=:child")+") linked on true";
    }
    private MemberLoanAuthority memberLoanAuthority(String actor,UUID school,UUID child){
        var query=db.sql(memberLoanAuthoritySql(child)).param("school",school).param("actor",actor);
        if(child!=null)query.param("child",child);
        return query.query(MemberLoanAuthority.class).single();
    }
    private List<MemberLoanPageRow> memberLoanPage(String actor,UUID school,UUID child,UUID student,int limit,UUID after){
        var query=db.sql("with authority as materialized ("+memberLoanAuthoritySql(child)+")"+"""
            select a.module_enabled,a.student_id,p.cursor,p.title,p.author,p.issued_on,p.due_on,p.returned_on
            from authority a left join lateral (
                select l.id as cursor,b.title,b.author,l.issued_on,l.due_on,l.returned_on
                from library_loan l join library_book b on b.school_id=l.school_id and b.id=l.book_id
                where a.module_enabled and a.student_id=:student and l.school_id=:school and l.student_id=a.student_id
            """+(after==null?"":" and l.id>:after")+" order by l.id limit :limit) p on true order by p.cursor")
            .param("school",school).param("actor",actor).param("student",student).param("limit",limit);
        if(child!=null)query.param("child",child);
        if(after!=null)query.param("after",after);
        return query.query(MemberLoanPageRow.class).list();
    }

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    Optional<MemberLibraryLoan> linkedChildLoan(String actor,UUID school,UUID child,UUID loan) {
        schools.scope(school);
        SchoolModuleService.lock(db,school,"library",true);
        // Keep the existing linked-child history authority. This is an exact
        // previously selected loan, not a list seek, current placement check,
        // new circulation permission or return operation.
        memberLoanAuthority(actor,school,child);
        var granted=memberLoanAuthority(actor,school,child);
        if(!granted.moduleEnabled())throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        if(!child.equals(granted.studentId()))throw notFound();
        // Retain initial relation locks, then obtain the exact point and its
        // current authority together in a fresh READ COMMITTED snapshot.
        memberLoanPoint(actor,school,child,loan);
        var current=memberLoanPoint(actor,school,child,loan);
        if(!current.moduleEnabled())throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        if(!child.equals(current.studentId()))throw notFound();
        if(current.cursor()==null)return Optional.empty();
        return Optional.of(new MemberLibraryLoan(current.cursor(),current.title(),current.author(),
            current.issuedOn(),current.dueOn(),current.returnedOn()));
    }
    private MemberLoanPageRow memberLoanPoint(String actor,UUID school,UUID child,UUID loan) {
        return db.sql("with authority as materialized ("+memberLoanAuthoritySql(child)+")"+"""
            select a.module_enabled,a.student_id,p.cursor,p.title,p.author,p.issued_on,p.due_on,p.returned_on
            from authority a left join lateral (
                select l.id as cursor,b.title,b.author,l.issued_on,l.due_on,l.returned_on
                from library_loan l join library_book b on b.school_id=l.school_id and b.id=l.book_id
                where a.module_enabled and a.student_id=:child and l.school_id=:school
                  and l.student_id=a.student_id and l.id=:loan
            ) p on true
            """).param("school",school).param("actor",actor).param("child",child).param("loan",loan)
            .query(MemberLoanPageRow.class).single();
    }

    @Transactional(readOnly=true)
    Optional<MemberLibraryLoan> ownLoan(String actor,UUID school,UUID loan) {
        schools.scope(school);
        // The exact loan, current own relationship, and module must coexist in the same read snapshot.
        return db.sql("""
            select l.id as cursor,b.title,b.author,l.issued_on,l.due_on,l.returned_on
            from library_loan l join library_book b on b.school_id=l.school_id and b.id=l.book_id
            join student_account link on link.school_id=l.school_id and link.student_id=l.student_id
                and link.subject=:actor and link.revoked_at is null
            join school_membership m on m.school_id=link.school_id and m.subject=link.subject and m.active
            join school s on s.id=m.school_id and s.active
            join school_module_catalog module on module.module_key='library'
            left join school_module_setting setting on setting.school_id=s.id and setting.module_key=module.module_key
            where l.school_id=:school and l.id=:loan and coalesce(setting.enabled,module.default_enabled)
            """).param("school",school).param("actor",actor).param("loan",loan)
            .query(MemberLibraryLoan.class).optional();
    }

    private record ProspectiveLoan(UUID yearId,UUID classId,LocalDate schoolToday,OffsetDateTime observedAt,
        String bookState,String copyStatus){}
    private ProspectiveLoan prospectiveLoan(String actor,UUID school,UUID book,UUID copy,UUID student){
        if(!withdrawalCrossDomainGatesApproved||!db.sql("""
            select has_table_privilege(current_user,'school_withdrawal_intent','SELECT')
               and has_table_privilege(current_user,'school_withdrawal_intent_revision','SELECT')
               and has_table_privilege(current_user,'school_withdrawal_approval_evidence','SELECT')
            """).query(Boolean.class).single())throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE);
        var rows=db.sql("""
            with wall_clock as materialized (select clock_timestamp() observed_at),
            permitted as materialized (
                select sc.id,(wall_clock.observed_at at time zone sc.timezone)::date school_today,wall_clock.observed_at
                from school sc join school_membership m on m.school_id=sc.id and m.subject=:actor and m.active
                cross join wall_clock
                where sc.id=:school and sc.active and exists (
                    select 1 from membership_role mr join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                    left join school_module_catalog mod on mod.module_key=split_part(rp.permission,'.',1)
                    left join school_module_setting pref on pref.school_id=mr.school_id and pref.module_key=mod.module_key
                    where mr.school_id=m.school_id and mr.subject=m.subject and rp.permission='library.loans.manage'
                      and coalesce(pref.enabled,mod.default_enabled,true)
                )
            )
            select selected.year_id,selected.class_id,p.school_today,p.observed_at,b.state book_state,c.status copy_status
            from permitted p
            left join library_book b on b.school_id=p.id and b.id=:book
            left join library_copy c on c.school_id=b.school_id and c.book_id=b.id and c.id=:copy
            left join lateral (
                select pl.year_id,pl.class_id from student_placement pl
                join academic_year y on y.school_id=pl.school_id and y.id=pl.year_id
                join academic_class a on a.school_id=pl.school_id and a.year_id=pl.year_id and a.id=pl.class_id
                where pl.school_id=p.id and pl.student_id=:student and p.school_today between y.starts_on and y.ends_on
                order by pl.year_id,pl.class_id limit 2
            ) selected on true
            """).param("actor",actor).param("school",school).param("book",book).param("copy",copy)
            .param("student",student).query(ProspectiveLoan.class).list();
        if(rows.isEmpty())throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        if(rows.size()!=1)throw conflict();
        var scope=rows.getFirst();
        if(scope.bookState()==null||scope.copyStatus()==null||scope.yearId()==null||scope.classId()==null)throw notFound();
        if(!scope.bookState().equals("PUBLISHED")||!scope.copyStatus().equals("ACTIVE"))throw conflict();
        // V45 stores no placement binding. Never borrow eligibility from
        // an arbitrary overlapping year or infer participation from due_on.
        var exact=new WithdrawalParticipationEvidence.Scope(school,student,scope.yearId(),scope.classId());
        accept(WithdrawalParticipationEvidence.onSchoolDate(db,exact,scope.schoolToday()));
        accept(WithdrawalParticipationEvidence.atInstant(db,exact,scope.observedAt().toInstant()));
        return scope;
    }
    private static void accept(WithdrawalParticipationEvidence.Observation evidence){
        switch(evidence){
            case NO_RECORDED_CUTOFF,BEFORE_RECORDED_CUTOFF -> {}
            case SCOPE_ABSENT -> throw notFound();
            case UNVERIFIED_RECORDED_EVIDENCE,EXCLUDED_BY_CUTOFF -> throw conflict();
        }
    }
    private StaffLibraryLoan staffLoan(UUID school,UUID loan) {
        return db.sql(STAFF+" and l.id=:loan").param("school",school).param("loan",loan)
            .query(StaffLibraryLoan.class).optional().orElseThrow(SchoolLibraryLoanService::notFound);
    }
    private String lockCopy(UUID school,UUID book,UUID copy) {
        return db.sql("""
            select status from library_copy where school_id=:school and book_id=:book and id=:copy for update
            """).param("school",school).param("book",book).param("copy",copy).query(String.class).optional()
            .orElseThrow(SchoolLibraryLoanService::notFound);
    }
    private LocalDate today(UUID school) {
        String timezone=db.sql("select timezone from school where id=:school and active").param("school",school)
            .query(String.class).optional().orElseThrow(SchoolLibraryLoanService::notFound);
        return LocalDate.now(ZoneId.of(timezone));
    }
    private JdbcClient.StatementSpec page(String sql,String key,UUID school,int limit,UUID after) {
        var query=db.sql(sql+(after==null?"":" and "+key+">:after")+" order by "+key+" limit :limit")
            .param("school",school).param("limit",limit);
        if(after!=null) query.param("after",after);
        return query;
    }
    private static String searchTerm(String search) {
        if(search!=null&&search.codePoints().anyMatch(ch->Character.isISOControl(ch)||Character.getType(ch)==Character.FORMAT))
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        return search==null?"":search.strip();
    }
    private void staffAccess(String actor,UUID school,boolean write) {
        schools.scope(school);
        SchoolModuleService.lock(db,school,"library",true);
        if(write) schools.require(actor,school,MANAGE);
        else if(!schools.hasPermission(actor,school,MANAGE)&&!schools.hasPermission(actor,school,"library.loans.read"))
            throw new ResponseStatusException(HttpStatus.FORBIDDEN);
    }
    private void audit(String actor,UUID school,UUID loan,UUID student,String action) {
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id)
            values(:audit,:school,:actor,:action,:loan,:student)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor).param("action",action)
            .param("loan",loan).param("student",student).update();
    }
    private static ResponseStatusException conflict() { return new ResponseStatusException(HttpStatus.CONFLICT); }
    private static ResponseStatusException notFound() { return new ResponseStatusException(HttpStatus.NOT_FOUND); }
}
