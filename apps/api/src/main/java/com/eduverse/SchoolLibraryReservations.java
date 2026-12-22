package com.eduverse;

import com.fasterxml.jackson.annotation.JsonInclude;
import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import java.io.IOException;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.util.List;
import java.util.UUID;
import org.springframework.http.CacheControl;
import org.springframework.beans.factory.annotation.Value;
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
class SchoolLibraryReservations {
    static final String MINE="/my-library/reservations", BOOKS="/my-library/books/{book}/reservations",
        STAFF="/library/books/{book}/reservations";
    private final SchoolLibraryReservationService reservations;
    SchoolLibraryReservations(SchoolLibraryReservationService reservations){this.reservations=reservations;}

    @GetMapping(MINE+"/capabilities")
    ResponseEntity<LibraryReservationMemberCapability> memberCapabilities(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school) {
        return ok(reservations.memberCapability(SchoolDirectory.subject(jwt),school));
    }
    @GetMapping("/library/reservation-capabilities")
    ResponseEntity<LibraryReservationStaffCapability> staffCapabilities(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school) {
        return ok(reservations.staffCapability(SchoolDirectory.subject(jwt),school));
    }
    @GetMapping(MINE)
    ResponseEntity<List<PrivateLibraryReservation>> mine(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @RequestParam(defaultValue="30") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after){
        return ok(reservations.member(SchoolDirectory.subject(jwt),school,null,limit,after));
    }
    @GetMapping(MINE+"/children/{child}")
    ResponseEntity<List<PrivateLibraryReservation>> child(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID child,
        @RequestParam(defaultValue="30") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after){
        return ok(reservations.member(SchoolDirectory.subject(jwt),school,child,limit,after));
    }
    @PostMapping(BOOKS)
    ResponseEntity<LibraryReservationReceipt> reserve(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID book,
        @RequestBody LibraryReservationInput input){
        if(input.operationId()==null)throw SchoolLibraryReservationService.invalid();
        var result=reservations.reserve(SchoolDirectory.subject(jwt),school,book,input.operationId());
        return ResponseEntity.status(result.created()?HttpStatus.CREATED:HttpStatus.OK).cacheControl(CacheControl.noStore()).body(result.receipt());
    }
    @PutMapping(BOOKS+"/{reservation}/cancellation")
    ResponseEntity<LibraryReservationReceipt> cancelOwn(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID book,
        @PathVariable UUID reservation,@RequestBody LibraryReservationInput input) {
        if(input.revision()==null)throw SchoolLibraryReservationService.invalid();
        return ok(reservations.cancel(SchoolDirectory.subject(jwt),school,book,reservation,input.revision(),false));
    }
    @GetMapping(STAFF)
    ResponseEntity<List<StaffLibraryReservation>> queue(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID book,
        @RequestParam(defaultValue="30") @Min(1) @Max(100) int limit,@RequestParam(defaultValue="0") @Min(0) @Max(9007199254740991L) long after){
        return ok(reservations.queue(SchoolDirectory.subject(jwt),school,book,limit,after));
    }
    @PutMapping(STAFF+"/{reservation}/cancellation")
    ResponseEntity<LibraryReservationReceipt> staffCancel(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID book,
        @PathVariable UUID reservation,@RequestBody LibraryReservationInput input) {
        if(input.revision()==null)throw SchoolLibraryReservationService.invalid();
        return ok(reservations.cancel(SchoolDirectory.subject(jwt),school,book,reservation,input.revision(),true));
    }
    private static <T> ResponseEntity<T> ok(T body) {return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(body);}
}

record LibraryReservationMemberCapability(boolean enabled,boolean canReadLinkedChildren) {}
record LibraryReservationStaffCapability(boolean canRead,boolean canManage) {}
record PrivateLibraryReservation(UUID id,UUID bookId,String title,String state,@JsonInclude(JsonInclude.Include.ALWAYS) Long position,
    LocalDate expiresOn,long revision) {}
record StaffLibraryReservation(UUID id,UUID studentId,long cursor,long position,String state,LocalDate expiresOn,long revision) {}
record LibraryReservationReceipt(UUID id,long revision) {}
record LibraryReserveResult(LibraryReservationReceipt receipt,boolean created) {}
record LibraryReservationLink(UUID studentId,OffsetDateTime linkedAt) {}
record LibraryReservationTime(LocalDate schoolToday,LocalDate expiresOn,OffsetDateTime nowAt,OffsetDateTime expiresAt) {}
record LibraryReservationPrior(UUID id,boolean sameActorAndLink) {}
record LibraryReservationSeat(UUID readyForStudent,boolean hasSurplus) {}
record LibraryCancellationTarget(String state,long revision,OffsetDateTime expiresAt) {}

@JsonDeserialize(using=LibraryReservationInput.Decoder.class)
record LibraryReservationInput(UUID operationId,Long revision) {
    static class Decoder extends JsonDeserializer<LibraryReservationInput> {
        @Override public LibraryReservationInput deserialize(JsonParser parser,DeserializationContext context)throws IOException {
            if(!parser.isExpectedStartObjectToken()||parser.nextToken()!=JsonToken.FIELD_NAME)return invalid(context);
            var field=parser.currentName();
            var token=parser.nextToken();
            LibraryReservationInput result;
            if(field.equals("operationId")&&token==JsonToken.VALUE_STRING) {
                var id=parser.getText();
                if(!id.matches("[a-fA-F0-9]{8}(?:-[a-fA-F0-9]{4}){3}-[a-fA-F0-9]{12}"))return invalid(context);
                result=new LibraryReservationInput(UUID.fromString(id),null);
            } else if(field.equals("expectedRevision")&&token==JsonToken.VALUE_NUMBER_INT) {
                var revision=parser.getBigIntegerValue();
                if(revision.signum()<0||revision.bitLength()>53)return invalid(context);
                result=new LibraryReservationInput(null,revision.longValue());
            } else return invalid(context);
            if(parser.nextToken()!=JsonToken.END_OBJECT)return invalid(context);
            return result;
        }
        private static LibraryReservationInput invalid(DeserializationContext context)throws IOException{
            return context.reportInputMismatch(LibraryReservationInput.class,"Expected exact, strictly typed reservation input");
        }
    }
}

@Service
class SchoolLibraryReservationService {
    private static final String MODULE="library_reservations", READ=MODULE+".staff.read", MANAGE=MODULE+".staff.manage";
    private static final String BOOK_SCOPE=" where school_id=:school and book_id=:book";
    private static final String TARGET_SCOPE=BOOK_SCOPE+" and id=:reservation";
    // Aliases r, parameters :day and :now. A revoked/relinked account, expired
    // request, ended placement or open same-title loan relinquishes its claim.
    private static final String LIVE="""
        r.state='WAITING' and r.expires_at>:now
        and exists(select 1 from student_account sa join school_membership m
            on m.school_id=sa.school_id and m.subject=sa.subject and m.active
            where sa.school_id=r.school_id and sa.student_id=r.student_id and sa.subject=r.actor_subject
                and sa.linked_at=r.linked_at and sa.revoked_at is null)
        and exists(select 1 from student_placement p join academic_year y
            on y.school_id=p.school_id and y.id=p.year_id where p.school_id=r.school_id and p.student_id=r.student_id
              and :day between y.starts_on and y.ends_on)
        and not exists(select 1 from library_loan l where l.school_id=r.school_id and l.book_id=r.book_id
            and l.student_id=r.student_id and l.returned_at is null)
        """;
    // Parameters :school and :book. Called under the exact book write lock for issue.
    private static final String FREE="""
        select count(*) from library_copy c where c.school_id=:school and c.book_id=:book and c.status='ACTIVE'
            and not exists(select 1 from library_loan l where l.school_id=c.school_id and l.book_id=c.book_id and l.copy_id=c.id
                and l.returned_at is null)
        """;
    private static final String RANKED="""
        select r.id,r.student_id,r.ordinal,r.expires_on,r.revision,row_number() over(order by r.ordinal) position
        from library_reservation r where r.school_id=:school and r.book_id=:book and
        """+LIVE;
    private final JdbcClient db;
    private final SchoolService schools;
    @Value("${eduverse.withdrawal.library-reservation-guard-enabled:false}")
    private boolean withdrawalLibraryReservationGuardEnabled;
    @Value("${eduverse.withdrawal.cross-domain-gates-approved:false}")
    private boolean withdrawalCrossDomainGatesApproved;
    SchoolLibraryReservationService(JdbcClient db,SchoolService schools){this.db=db;this.schools=schools;}

    // Callers already hold the original library advisory lock; all callers take
    // the new advisory key second, then the exact book, then any copy/row below.
    static boolean lockEnabled(JdbcClient db,UUID school) {
        SchoolModuleService.lock(db,school,MODULE,true);
        return db.sql("""
            select coalesce(s.enabled,c.default_enabled) from school_module_catalog c
            left join school_module_setting s on s.school_id=:school and s.module_key=c.module_key
            where c.module_key=:module
            """).param("school",school).param("module",MODULE).query(Boolean.class).single();
    }
    static String bookLock(JdbcClient db,UUID school,UUID book,boolean exclusive) {
        return db.sql("select state from library_book where school_id=:school and id=:book for "+(exclusive?"update":"share"))
            .param("school",school).param("book",book).query(String.class).optional().orElseThrow(SchoolLibraryReservationService::notFound);
    }
    // Circulation invokes only after book and copy are locked, and prior V45
    // operation replay handled. Returns exact reservation to fulfil if any.
    static UUID chooseForNewLoan(JdbcClient db,UUID school,UUID book,UUID student,LibraryReservationTime time) {
        var allocation=db.sql("""
            with supply as (
            """+FREE+"""
            ), queue as (
            """+RANKED+"""
            ) select (select id from queue where student_id=:student and position<=(select count from supply)) ready_for_student,
                (select count from supply)>(select count(*) from queue) has_surplus
            """).param("school",school).param("book",book).param("student",student).param("day",time.schoolToday())
            .param("now",time.nowAt()).query(LibraryReservationSeat.class).single();
        if(allocation.readyForStudent()==null&&!allocation.hasSurplus())throw conflict();
        return allocation.readyForStudent();
    }
    static void fulfil(JdbcClient db,UUID school,UUID book,UUID student,UUID reservation,UUID loan) {
        int changed=db.sql("update library_reservation set state='FULFILLED',revision=1,fulfilled_loan_id=:loan"+
            TARGET_SCOPE+" and student_id=:student and state='WAITING'").param("school",school).param("book",book)
            .param("reservation",reservation).param("student",student).param("loan",loan).update();
        if(changed!=1)throw conflict();
    }
    @Transactional
    LibraryReservationMemberCapability memberCapability(String actor,UUID school) {
        if(!scope(school))return new LibraryReservationMemberCapability(false,false);
        return db.sql("""
            select
                exists(select 1 from student_account a where a.school_id=:school and a.subject=:actor and a.revoked_at is null
                    and m.active) enabled,
                exists(select 1 from guardian_relationship g where g.school_id=:school and g.subject=:actor
                    and g.revoked_at is null and m.active) can_read_linked_children
            from school_membership m join school s on s.id=m.school_id and s.active
            where m.school_id=:school and m.subject=:actor
            """).param("school",school).param("actor",actor).query(LibraryReservationMemberCapability.class)
            .optional().orElseGet(()->new LibraryReservationMemberCapability(false,false));
    }
    @Transactional
    LibraryReservationStaffCapability staffCapability(String actor,UUID school) {
        requiredModule(school);
        boolean read=schools.hasPermission(actor,school,READ),manage=schools.hasPermission(actor,school,MANAGE);
        if(!read&&!manage)throw forbidden();
        return new LibraryReservationStaffCapability(read,manage);
    }

    @Transactional
    LibraryReserveResult reserve(String actor,UUID school,UUID book,UUID operation) {
        LibraryReservationLink initial=null;
        if(withdrawalLibraryReservationGuardEnabled){
            schools.scope(school);
            // requiredModule takes both module advisory keys; initial
            // scope/account checks must not take them before cutover.
            if(!db.sql("""
                select count(*)=2 from school_module_catalog c
                left join school_module_setting s on s.school_id=:school and s.module_key=c.module_key
                where c.module_key in ('library','library_reservations') and coalesce(s.enabled,c.default_enabled)
                """).param("school",school).query(Boolean.class).single())throw forbidden();
            initial=link(actor,school,null,true);
            EnrollmentCutoverLock.prospectiveWriter(db,school);
        }
        requiredModule(school);
        link(actor,school,null,true);
        String state=bookLock(db,school,book,true);
        var linked=link(actor,school,null,true);
        if(withdrawalLibraryReservationGuardEnabled&&!initial.equals(linked))throw notFound();
        var time=time(db,school);
        var prior=exact(db.sql("select id,(actor_subject=:actor and student_id=:student and linked_at=:link) same_actor_and_link"+
            " from library_reservation"+BOOK_SCOPE+" and operation_id=:op"),school,book).param("actor",actor)
            .param("student",linked.studentId()).param("link",linked.linkedAt()).param("op",operation).query(LibraryReservationPrior.class).optional();
        if(prior.isPresent()) {
            if(!prior.get().sameActorAndLink())throw conflict();
            // Original exact creation receipt, never current queue state or
            // a new request. No prospective ACL/evidence lookup on replay.
            if(withdrawalLibraryReservationGuardEnabled&&!linked.equals(link(actor,school,null,true)))throw notFound();
            return new LibraryReserveResult(new LibraryReservationReceipt(prior.get().id(),0),false);
        }
        if(!state.equals("PUBLISHED"))throw notFound();
        var placement=withdrawalLibraryReservationGuardEnabled?prospectiveReservation(actor,school,book,linked):null;
        if(placement!=null)time=new LibraryReservationTime(placement.schoolToday(),placement.expiresOn(),placement.nowAt(),placement.expiresAt());
        else{
            if(!exact(db.sql("""
                select exists(select 1 from library_copy where school_id=:school and book_id=:book and status='ACTIVE')
                    and not exists(select 1 from library_loan where school_id=:school and book_id=:book and student_id=:student and returned_at is null)
                    and exists(select 1 from student_placement p join academic_year y
                        on y.school_id=p.school_id and y.id=p.year_id where p.school_id=:school and p.student_id=:student
                        and :day between y.starts_on and y.ends_on)
                """),school,book).param("student",linked.studentId()).param("day",time.schoolToday()).query(Boolean.class).single())throw conflict();
        }
        exact(db.sql("update library_reservation set state='EXPIRED',revision=1"+BOOK_SCOPE+
            " and student_id=:student and state='WAITING' and (expires_at<=:now or linked_at<>:link or actor_subject<>:actor)"),
            school,book).param("student",linked.studentId()).param("now",time.nowAt()).param("link",linked.linkedAt()).param("actor",actor).update();
        // Monotone ordinal scoped to this exact book; never leak catalogue
        // activity counts from another title or school through a queue cursor.
        var saved=exact(db.sql("""
            insert into library_reservation(school_id,book_id,id,student_id,actor_subject,linked_at,operation_id,ordinal,
                requested_at,expires_at,expires_on)
            select :school,:book,:id,:student,:actor,:link,:op,ordinal+1,:now,:expiry,:date
            from (select coalesce(max(ordinal),0) ordinal from library_reservation where school_id=:school and book_id=:book) cursor
            where ordinal<9007199254740991 on conflict do nothing returning id,revision
            """),school,book).param("id",UUID.randomUUID()).param("student",linked.studentId()).param("actor",actor)
            .param("link",linked.linkedAt()).param("op",operation).param("now",time.nowAt()).param("expiry",time.expiresAt())
            .param("date",time.expiresOn()).query(LibraryReservationReceipt.class).optional().orElseThrow(SchoolLibraryReservationService::conflict);
        audit(actor,school,saved.id(),book,"library.reservation.requested");
        if(withdrawalLibraryReservationGuardEnabled){
            // Native same-learner expiry and queue insertion, including all
            // possible FK/audit waits, commit only with current authority
            // and eligibility. No queue sweep from withdrawal evidence.
            var fresh=prospectiveReservation(actor,school,book,linked);
            if(!placement.yearId().equals(fresh.yearId())||!placement.classId().equals(fresh.classId())||
                !placement.schoolToday().equals(fresh.schoolToday())||!placement.expiresOn().equals(fresh.expiresOn())||
                !placement.expiresAt().toInstant().equals(fresh.expiresAt().toInstant()))throw conflict();
        }
        return new LibraryReserveResult(saved,true);
    }

    @Transactional
    List<PrivateLibraryReservation> member(String actor,UUID school,UUID child,int limit,UUID after) {
        requiredModule(school);
        var linked=link(actor,school,child,true);
        var time=time(db,school);
        // Only read the selected learner's bounded page, and correlate ranks
        // against eligible rows without returning any competitor details.
        String linkedTable=child==null?"student_account":"guardian_relationship";
        String linkTime=child==null?"linked_at":"verified_at";
        // An own reservation is bound to its requesting account/link stamp.
        // A guardian is independently bounded by the existing verified-at rule.
        String ownRequest=child==null?" and r.actor_subject=:actor and r.linked_at=:link":"";
        var command=db.sql("""
            with page as (
                select r.*,b.title,b.state book_state from library_reservation r join library_book b
                    on b.school_id=r.school_id and b.id=r.book_id
                where r.school_id=:school and r.student_id=:student and r.requested_at>=:link
            """+ownRequest+"""
                    and exists(select 1 from
            """+linkedTable+" l join school_membership m on m.school_id=l.school_id and m.subject=l.subject and m.active"+
                " where l.school_id=r.school_id and l.student_id=r.student_id and l.subject=:actor and l.revoked_at is null"+
                " and l."+linkTime+"=:link)"+(after==null?"":" and r.id>:after")+"""
                order by r.id limit :limit
            )
            select p.id,p.book_id,p.title,case when p.state<>'WAITING' then p.state
                when p.expires_at<=:now then 'EXPIRED' when ranked.position is null then 'WAITING'
                when ranked.position<=free.physical then 'READY' else 'WAITING' end state,
                ranked.position,p.expires_on,p.revision
            from page p
            left join lateral (
                select count(*) position from library_reservation r where r.school_id=p.school_id and r.book_id=p.book_id
                    and r.ordinal<=p.ordinal and
            """+LIVE+"""
                having bool_or(r.id=p.id)
            ) ranked on p.book_state='PUBLISHED'
            left join lateral (
                select count(*) physical from library_copy c where c.school_id=p.school_id and c.book_id=p.book_id and c.status='ACTIVE'
                    and not exists(select 1 from library_loan l where l.school_id=c.school_id and l.book_id=c.book_id
                      and l.copy_id=c.id and l.returned_at is null)
            ) free on ranked.position is not null
            order by p.id
            """).param("school",school).param("student",linked.studentId()).param("link",linked.linkedAt()).param("actor",actor)
            .param("day",time.schoolToday()).param("now",time.nowAt()).param("limit",limit);
        if(after!=null)command.param("after",after);
        return command.query(PrivateLibraryReservation.class).list();
    }

    @Transactional
    List<StaffLibraryReservation> queue(String actor,UUID school,UUID book,int limit,long after) {
        requiredModule(school);
        schools.require(actor,school,READ);
        var state=bookLock(db,school,book,false);
        schools.require(actor,school,READ);
        if(!state.equals("PUBLISHED"))return List.of();
        var time=time(db,school);
        return exact(db.sql("""
            with supply as (
            """+FREE+"""
            ), queue as (
            """+RANKED+"""
            ) select id,student_id,ordinal cursor,position,case when position<=(select count from supply)
                then 'READY' else 'WAITING' end state,expires_on,revision
            from queue where ordinal>:after order by ordinal limit :limit
            """),school,book).param("day",time.schoolToday()).param("now",time.nowAt()).param("after",after)
            .param("limit",limit).query(StaffLibraryReservation.class).list();
    }

    @Transactional
    LibraryReservationReceipt cancel(String actor,UUID school,UUID book,UUID id,long expected,boolean staff) {
        requiredModule(school);
        if(staff)schools.require(actor,school,MANAGE);else link(actor,school,null,true);
        bookLock(db,school,book,true);
        var owner=staff?null:link(actor,school,null,true);
        if(staff)schools.require(actor,school,MANAGE);
        var target=exact(db.sql("select state,revision,expires_at from library_reservation"+TARGET_SCOPE+
            (staff?"":" and student_id=:student and actor_subject=:actor and linked_at=:link")+" for update"),
            school,book).param("reservation",id);
        if(!staff)target.param("student",owner.studentId()).param("actor",actor).param("link",owner.linkedAt());
        var old=target.query(LibraryCancellationTarget.class).optional().orElseThrow(SchoolLibraryReservationService::notFound);
        if(staff)schools.require(actor,school,MANAGE);
        else if(!owner.equals(link(actor,school,null,true)))throw notFound();
        if(!old.state().equals("WAITING")||old.revision()!=expected||!old.expiresAt().isAfter(clock(db)))throw conflict();
        exact(db.sql("update library_reservation set state='CANCELLED',revision=1"+TARGET_SCOPE),
            school,book).param("reservation",id).update();
        audit(actor,school,id,book,"library.reservation.cancelled");
        return new LibraryReservationReceipt(id,1);
    }
    private record ProspectiveReservation(UUID yearId,UUID classId,LocalDate schoolToday,LocalDate expiresOn,
        OffsetDateTime nowAt,OffsetDateTime expiresAt,String bookState,boolean hasCopy,boolean hasOpenLoan){}
    private ProspectiveReservation prospectiveReservation(String actor,UUID school,UUID book,LibraryReservationLink linked){
        if(!withdrawalCrossDomainGatesApproved||!db.sql("""
            select has_table_privilege(current_user,'school_withdrawal_intent','SELECT')
               and has_table_privilege(current_user,'school_withdrawal_intent_revision','SELECT')
               and has_table_privilege(current_user,'school_withdrawal_approval_evidence','SELECT')
            """).query(Boolean.class).single())throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE);
        var rows=db.sql("""
            with wall_clock as materialized (select clock_timestamp() now_at),
            permitted as materialized (
                select sc.id,sc.timezone,(wall_clock.now_at at time zone sc.timezone)::date school_today,wall_clock.now_at
                from school sc join school_membership m on m.school_id=sc.id and m.subject=:actor and m.active
                join student_account a on a.school_id=m.school_id and a.subject=m.subject
                    and a.student_id=:student and a.linked_at=:link and a.revoked_at is null
                cross join wall_clock
                where sc.id=:school and sc.active and (
                    select count(*) from school_module_catalog c left join school_module_setting s
                    on s.school_id=sc.id and s.module_key=c.module_key
                    where c.module_key in ('library','library_reservations') and coalesce(s.enabled,c.default_enabled)
                )=2
            )
            select pl.year_id,pl.class_id,p.school_today,p.school_today+7 expires_on,p.now_at,
                ((p.school_today+7)::timestamp at time zone p.timezone) expires_at,b.state book_state,
                exists(select 1 from library_copy c where c.school_id=p.id and c.book_id=b.id and c.status='ACTIVE') has_copy,
                exists(select 1 from library_loan l where l.school_id=p.id and l.book_id=b.id and l.student_id=:student and l.returned_at is null) has_open_loan
            from permitted p left join library_book b on b.school_id=p.id and b.id=:book
            left join lateral (
                select x.year_id,x.class_id from student_placement x
                join academic_year y on y.school_id=x.school_id and y.id=x.year_id
                join academic_class c on c.school_id=x.school_id and c.year_id=x.year_id and c.id=x.class_id
                where x.school_id=p.id and x.student_id=:student and p.school_today between y.starts_on and y.ends_on
                order by x.year_id,x.class_id limit 2
            ) pl on true
            """).param("actor",actor).param("school",school).param("book",book).param("student",linked.studentId())
            .param("link",linked.linkedAt()).query(ProspectiveReservation.class).list();
        if(rows.isEmpty())throw notFound();
        if(rows.size()!=1)throw conflict();
        var scope=rows.getFirst();
        if(!"PUBLISHED".equals(scope.bookState()))throw notFound();
        if(scope.yearId()==null||scope.classId()==null||!scope.hasCopy()||scope.hasOpenLoan())throw conflict();
        var exact=new WithdrawalParticipationEvidence.Scope(school,linked.studentId(),scope.yearId(),scope.classId());
        accept(WithdrawalParticipationEvidence.onSchoolDate(db,exact,scope.schoolToday()));
        accept(WithdrawalParticipationEvidence.atInstant(db,exact,scope.nowAt().toInstant()));
        return scope;
    }
    private static void accept(WithdrawalParticipationEvidence.Observation evidence){
        switch(evidence){
            case NO_RECORDED_CUTOFF,BEFORE_RECORDED_CUTOFF -> {}
            case SCOPE_ABSENT -> throw notFound();
            case UNVERIFIED_RECORDED_EVIDENCE,EXCLUDED_BY_CUTOFF -> throw conflict();
        }
    }
    private LibraryReservationLink link(String actor,UUID school,UUID child,boolean required) {
        boolean guardian=child!=null;
        String table=guardian?"guardian_relationship":"student_account", stamped=guardian?"verified_at":"linked_at";
        var command=db.sql("select l.student_id,l."+stamped+" linked_at from "+table+"""
             l join school_membership m on m.school_id=l.school_id and m.subject=l.subject and m.active
             join school s on s.id=l.school_id and s.active
             where l.school_id=:school and l.subject=:actor and l.revoked_at is null
            """+(guardian?" and l.student_id=:child":"")).param("actor",actor).param("school",school);
        if(guardian)command.param("child",child);
        var found=command.query(LibraryReservationLink.class).optional();
        return required?found.orElseThrow(SchoolLibraryReservationService::notFound):found.orElse(null);
    }
    private boolean scope(UUID school) {
        schools.scope(school);
        SchoolModuleService.lock(db,school,"library",true);
        if(!lockEnabled(db,school))return false;
        return db.sql("""
            select coalesce(s.enabled,c.default_enabled) from school_module_catalog c
            left join school_module_setting s on s.school_id=:school and s.module_key=c.module_key where c.module_key='library'
            """).param("school",school).query(Boolean.class).single();
    }
    private void requiredModule(UUID school){if(!scope(school))throw forbidden();}
    private static OffsetDateTime clock(JdbcClient db){return db.sql("select clock_timestamp()").query(OffsetDateTime.class).single();}
    static LibraryReservationTime time(JdbcClient db,UUID school) {
        return db.sql("""
            select all_times.now_at,local_day school_today,local_day+7 expires_on,((local_day+7)::timestamp at time zone timezone) expires_at
            from (select s.timezone,t.now_at,(t.now_at at time zone s.timezone)::date local_day from school s
                 cross join(select clock_timestamp() now_at)t where s.id=:school and s.active) all_times
            """).param("school",school).query(LibraryReservationTime.class).optional().orElseThrow(SchoolLibraryReservationService::forbidden);
    }
    private static JdbcClient.StatementSpec exact(JdbcClient.StatementSpec statement,UUID school,UUID book) {
        return statement.param("school",school).param("book",book);
    }
    private void audit(String actor,UUID school,UUID id,UUID book,String action) {
        exact(db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id,occurred_at)
            values(:audit,:school,:actor,:action,:id,:book,clock_timestamp())
            """),school,book).param("audit",UUID.randomUUID()).param("actor",actor).param("action",action).param("id",id).update();
    }
    static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST);}
    private static ResponseStatusException forbidden(){return new ResponseStatusException(HttpStatus.FORBIDDEN);}
    private static ResponseStatusException notFound(){return new ResponseStatusException(HttpStatus.NOT_FOUND);}
    private static ResponseStatusException conflict(){return new ResponseStatusException(HttpStatus.CONFLICT);}
}
