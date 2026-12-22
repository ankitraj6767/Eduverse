package com.eduverse;

import java.time.DateTimeException;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.time.ZoneId;
import java.time.ZoneOffset;
import java.util.List;
import java.util.Optional;
import java.util.UUID;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Isolation;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

/** Exact immutable scope; no inferred school enrollment from a placement. */
record WithdrawalScope(UUID school,UUID student,WithdrawalScopeKind kind,UUID year,UUID clazz){
    WithdrawalScope {
        if(!validId(school)||!validId(student)||kind==null||
            (kind==WithdrawalScopeKind.SCHOOL&&(year!=null||clazz!=null))||
            (kind==WithdrawalScopeKind.PLACEMENT&&(!validId(year)||!validId(clazz))))
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
    }
    UUID key(){return kind==WithdrawalScopeKind.SCHOOL?student:year;}
    static boolean validId(UUID value){return value!=null&&(value.getMostSignificantBits()!=0||value.getLeastSignificantBits()!=0);}
}
enum WithdrawalScopeKind { SCHOOL,PLACEMENT }
record WithdrawalReview(WithdrawalScope scope,UUID intentId,long revision,String authorSubject,LocalDate reviewedOn,
    String reviewedTimezone,OffsetDateTime recordedAt,LocalDate effectiveOn,OffsetDateTime effectiveOnset){}
record WithdrawalApprovalReceipt(WithdrawalReview review,UUID approvalId,String reviewerSubject,OffsetDateTime approvedAt){}
record WithdrawalApprovalResult(boolean created,WithdrawalApprovalReceipt receipt){}
record WithdrawalReviewClock(LocalDate schoolDay,String timezone,OffsetDateTime observedAt){}

/**
 * Inactive service candidate. No catalog grant, module registration or
 * runtime table ACL is supplied. Optional controller routes remain separately
 * disabled. Both operator assertions must remain
 * false until every prospective domain and historical obligation is proven
 * on the same release. Only V127 append-only evidence and one terminal
 * approval audit can be written; no domain/placement/account history changes.
 */
@Service
class SchoolWithdrawalLifecycleService {
    private static final String MODULE="enrollment_withdrawal";
    private static final String DRAFT=MODULE+".draft",APPROVE=MODULE+".approve";
    private static final int MAX_SOURCE_LOCKS=100;
    private static final long MAX_REVISION=9007199254740991L;
    private final JdbcClient db;
    private final SchoolService schools;
    @Value("${eduverse.withdrawal.lifecycle-enabled:false}")
    private boolean lifecycleEnabled;
    @Value("${eduverse.withdrawal.cross-domain-gates-approved:false}")
    private boolean crossDomainGatesApproved;
    SchoolWithdrawalLifecycleService(JdbcClient db,SchoolService schools){this.db=db;this.schools=schools;}

    @Transactional(isolation=Isolation.READ_COMMITTED)
    WithdrawalReview draft(String actor,WithdrawalScope scope,LocalDate effectiveOn){
        enter(actor,scope,DRAFT);
        if(currentIntent(scope).isPresent())throw conflict();
        var when=clock(scope.school());
        var review=newReview(scope,UUID.randomUUID(),1,actor,effectiveOn,when);
        eligibility(scope,effectiveOn,when.schoolDay());
        db.sql("""
            insert into school_withdrawal_intent(school_id,student_id,id,scope,scope_key,year_id,class_id)
            values(:school,:student,:id,:scope,:key,:year,:class)
            """).param("school",scope.school()).param("student",scope.student()).param("id",review.intentId())
            .param("scope",scope.kind().name()).param("key",scope.key()).param("year",scope.year(),java.sql.Types.OTHER)
            .param("class",scope.clazz(),java.sql.Types.OTHER).update();
        append(review,null);
        reprove(review,actor,DRAFT,null);
        return review;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    WithdrawalReview revise(String actor,WithdrawalScope scope,UUID intentId,long expectedRevision,LocalDate newEffectiveOn){
        if(!WithdrawalScope.validId(intentId)||expectedRevision<1||expectedRevision>=MAX_REVISION)throw invalid();
        enter(actor,scope,DRAFT);
        var old=requireCurrent(scope,intentId);
        validateRecorded(old);
        if(old.revision()!=expectedRevision||approval(old).isPresent())throw conflict();
        var when=clock(scope.school());
        var review=newReview(scope,intentId,expectedRevision+1,actor,newEffectiveOn,when);
        eligibility(scope,newEffectiveOn,when.schoolDay());
        append(review,expectedRevision);
        reprove(review,actor,DRAFT,null);
        return review;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    WithdrawalApprovalReceipt approve(String actor,WithdrawalReview expected,boolean confirmed){
        if(!confirmed||expected==null||expected.scope()==null||!WithdrawalScope.validId(expected.intentId())||
            expected.revision()<1||expected.revision()>MAX_REVISION)throw invalid();
        var scope=expected.scope();
        enter(actor,scope,APPROVE);
        var review=requireCurrent(scope,expected.intentId());
        if(!review.equals(expected))throw conflict();
        return approveCurrent(actor,review).receipt();
    }

    /** Exact unapproved reviewer read; no listing, authority reservation or evidence write. */
    @Transactional(isolation=Isolation.READ_COMMITTED)
    WithdrawalReview reviewForApproval(String actor,WithdrawalScope scope,UUID intentId){
        if(!WithdrawalScope.validId(intentId))throw invalid();
        enter(actor,scope,APPROVE);
        var review=requireCurrent(scope,intentId);
        validateRecorded(review);
        if(actor.equals(review.authorSubject())||approval(review).isPresent())throw conflict();
        // The same exact fresh basis required by approval, under the same
        // ordering. This read does not reserve authority beyond its return.
        reprove(review,actor,APPROVE,review.authorSubject());
        return review;
    }

    /** Read the latest exact authored evidence, not its current eligibility or approval status. */
    @Transactional(isolation=Isolation.READ_COMMITTED)
    WithdrawalReview currentAuthoredIntent(String actor,WithdrawalScope scope){
        enter(actor,scope,DRAFT);
        var review=requireCurrent(scope,currentIntent(scope).orElseThrow(SchoolWithdrawalLifecycleService::notFound));
        if(!actor.equals(review.authorSubject()))throw notFound();
        validateRecorded(review);
        requireAuthority(actor,scope.school(),DRAFT,null);
        return review;
    }

    /** Recovery is read-only and never refreshes a historical proof. */
    @Transactional(isolation=Isolation.READ_COMMITTED)
    WithdrawalApprovalReceipt recordedApproval(String actor,WithdrawalScope scope,UUID intentId,long revision){
        if(!WithdrawalScope.validId(intentId)||revision<1||revision>MAX_REVISION)throw invalid();
        enter(actor,scope,APPROVE);
        var review=requireCurrent(scope,intentId);
        if(review.revision()!=revision)throw notFound();
        validateRecorded(review);
        var prior=approval(review).orElseThrow(SchoolWithdrawalLifecycleService::notFound);
        if(!actor.equals(prior.reviewerSubject()))throw notFound();
        requireAuthority(actor,scope.school(),APPROVE,null);
        return prior;
    }

    /** Current action/scope availability only, never an eligibility or intent-existence probe. */
    @Transactional(isolation=Isolation.READ_COMMITTED)
    void draftAvailability(String actor,WithdrawalScope scope){
        availability(actor,scope,DRAFT);
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    void reviewAvailability(String actor,WithdrawalScope scope){
        availability(actor,scope,APPROVE);
    }

    private void availability(String actor,WithdrawalScope scope,String action){
        enter(actor,scope,action);
        boolean present=scope.kind()==WithdrawalScopeKind.SCHOOL?db.sql("""
            select exists(select 1 from student where school_id=:school and id=:student)
            """).param("school",scope.school()).param("student",scope.student()).query(Boolean.class).single():
            db.sql("""
            select exists(select 1 from student_placement p
                join academic_year y on y.school_id=p.school_id and y.id=p.year_id
                join academic_class c on c.school_id=p.school_id and c.year_id=p.year_id and c.id=p.class_id
                where p.school_id=:school and p.student_id=:student and p.year_id=:year and p.class_id=:class)
            """).param("school",scope.school()).param("student",scope.student()).param("year",scope.year())
            .param("class",scope.clazz()).query(Boolean.class).single();
        if(!present)throw notFound();
        requireAuthority(actor,scope.school(),action,null);
    }

    /** HTTP proof is a caller-bound digest, not a bearer grant or posted actor. */
    @Transactional(isolation=Isolation.READ_COMMITTED)
    WithdrawalApprovalResult approveReviewed(String actor,WithdrawalScope scope,UUID intentId,long expectedRevision,
            String fingerprint,boolean confirmed){
        if(!confirmed||!WithdrawalScope.validId(intentId)||expectedRevision<1||expectedRevision>MAX_REVISION||
            fingerprint==null||!fingerprint.matches("[0-9a-f]{64}"))throw invalid();
        enter(actor,scope,APPROVE);
        var review=requireCurrent(scope,intentId);
        validateRecorded(review);
        if(review.revision()!=expectedRevision||!WithdrawalReviewFingerprint.matches(actor,review,fingerprint))throw conflict();
        return approveCurrent(actor,review);
    }

    private WithdrawalApprovalResult approveCurrent(String actor,WithdrawalReview review){
        var scope=review.scope();
        if(actor.equals(review.authorSubject()))throw conflict();
        validateRecorded(review);
        var prior=approval(review);
        if(prior.isPresent()){
            // Exact same reviewer may confirm the historical receipt under
            // current approval authority; no new review/time/domain mutation.
            if(!prior.get().reviewerSubject().equals(actor))throw conflict();
            requireAuthority(actor,scope.school(),APPROVE,null);
            return new WithdrawalApprovalResult(false,prior.get());
        }
        var when=clock(scope.school());
        requireAuthority(actor,scope.school(),APPROVE,review.authorSubject());
        validateFresh(review,when);
        eligibility(scope,review.effectiveOn(),when.schoolDay());
        UUID approvalId=UUID.randomUUID();
        int inserted=db.sql("""
            insert into school_withdrawal_approval_evidence(school_id,student_id,intent_id,id,scope,scope_key,intent_revision,
                author_subject,reviewed_on,reviewed_timezone,intent_recorded_at,reviewer_subject,approved_at)
            values(:school,:student,:intent,:id,:scope,:key,:revision,:author,:day,:zone,:recorded,:reviewer,:approved)
            on conflict do nothing
            """).param("school",scope.school()).param("student",scope.student()).param("intent",review.intentId())
            .param("id",approvalId).param("scope",scope.kind().name()).param("key",scope.key()).param("revision",review.revision())
            .param("author",review.authorSubject()).param("day",review.reviewedOn()).param("zone",review.reviewedTimezone())
            .param("recorded",review.recordedAt()).param("reviewer",actor).param("approved",when.observedAt()).update();
        if(inserted!=1)throw conflict();
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id)
            values(:audit,:school,:actor,'academic.withdrawal.approved',:student,:approval)
            """).param("audit",UUID.randomUUID()).param("school",scope.school()).param("actor",actor)
            .param("student",scope.student()).param("approval",approvalId).update();
        // A late lost grant, invalidated scope, changed day/zone or newly
        // conflicting state rolls back the approval and its only audit.
        reprove(review,actor,APPROVE,review.authorSubject());
        var receipt=approval(review).orElseThrow(SchoolWithdrawalLifecycleService::conflict);
        if(!receipt.approvalId().equals(approvalId)||!receipt.reviewerSubject().equals(actor)||
            !receipt.approvedAt().isEqual(when.observedAt()))throw conflict();
        return new WithdrawalApprovalResult(true,receipt);
    }

    private void enter(String actor,WithdrawalScope scope,String action){
        if(!lifecycleEnabled||!crossDomainGatesApproved)throw unavailable();
        if(scope==null||!validSubject(actor))throw invalid();
        schools.scope(scope.school());
        requireAuthority(actor,scope.school(),action,null);
        // Refuse elevated/mutable table roles. Each necessary SELECT/INSERT
        // privilege must be individually present; no ACL is provided here.
        if(!db.sql("""
            select bool_and(has_table_privilege(current_user,rel,'SELECT')
                and has_table_privilege(current_user,rel,'INSERT')
                and not has_table_privilege(current_user,rel,'UPDATE')
                and not has_any_column_privilege(current_user,rel,'UPDATE')
                and not has_table_privilege(current_user,rel,'DELETE')
                and not has_table_privilege(current_user,rel,'TRUNCATE'))
            from (values ('school_withdrawal_intent'),('school_withdrawal_intent_revision'),
                ('school_withdrawal_approval_evidence')) tables(rel)
            """).query(Boolean.class).single())throw unavailable();
        // Exclusive gate is outermost and is never upgraded from a shared
        // writer. All future participating domains must be proven first.
        EnrollmentCutoverLock.transitionWriter(db,scope.school());
        db.sql("select 1 from (select pg_advisory_xact_lock_shared(hashtextextended(:key,0))) as withdrawal_role_lock")
            .param("key","roles:"+scope.school()).query(Integer.class).single();
        SchoolModuleService.lock(db,scope.school(),MODULE,true);
        AcademicCatalogueLock.sharedReadCommitted(db,scope.school());
        requireAuthority(actor,scope.school(),action,null);
        PlacementWriterLock.acquire(db,scope.school(),scope.student());
        // All relevant existing school-wide source keys use deterministic
        // order. Exact placement uses just its single V24 source key.
        List<UUID> years=scope.kind()==WithdrawalScopeKind.PLACEMENT?List.of(scope.year()):db.sql("""
            select year_id from student_placement where school_id=:school and student_id=:student
                order by year_id limit 101
            """).param("school",scope.school()).param("student",scope.student()).query(UUID.class).list();
        if(years.size()>MAX_SOURCE_LOCKS)throw conflict();
        for(UUID year:years)db.sql("select 1 from (select pg_advisory_xact_lock(hashtextextended(:key,0))) as withdrawal_source_lock")
            .param("key","eduverse:promotion:"+scope.school()+":"+year+":"+scope.student()).query(Integer.class).single();
        if(db.sql("select id from school where id=:school and active for share").param("school",scope.school())
            .query(UUID.class).optional().isEmpty())throw forbidden();
        requireAuthority(actor,scope.school(),action,null);
    }

    private static final String AUTHORITY="""
        select count(distinct rp.permission) from school_membership m
        join school s on s.id=m.school_id and s.active
        join membership_role mr on mr.school_id=m.school_id and mr.subject=m.subject
        join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
        left join school_module_catalog mod on mod.module_key=split_part(rp.permission,'.',1)
        left join school_module_setting pref on pref.school_id=m.school_id and pref.module_key=mod.module_key
        where m.school_id=:school and m.subject=:actor and m.active
          and rp.permission in ('academics.manage','students.read',:action)
          and coalesce(pref.enabled,mod.default_enabled,true)
        """;
    private void requireAuthority(String actor,UUID school,String action,String author){
        // Both action and existing grants coexist in one snapshot; approval
        // can additionally reprove the exact original draft author's grant.
        String query="select ("+AUTHORITY+")=3"+
            (author==null?"":" and ("+AUTHORITY.replace(":actor",":author").replace(":action",":draft")+")=3")+
            """
             and exists(select 1 from school_module_catalog c left join school_module_setting s
                on s.school_id=:school and s.module_key=c.module_key
                where c.module_key=:module and coalesce(s.enabled,c.default_enabled))
            """;
        var statement=db.sql(query).param("school",school).param("actor",actor).param("action",action).param("module",MODULE);
        if(author!=null)statement.param("author",author).param("draft",DRAFT);
        if(!statement.query(Boolean.class).single())throw forbidden();
    }

    private WithdrawalReviewClock clock(UUID school){
        return db.sql("""
            with wall as materialized(select clock_timestamp() observed_at)
            select (wall.observed_at at time zone s.timezone)::date school_day,s.timezone,wall.observed_at
            from school s cross join wall where s.id=:school and s.active
            """).param("school",school).query(WithdrawalReviewClock.class).optional().orElseThrow(SchoolWithdrawalLifecycleService::forbidden);
    }
    private static WithdrawalReview newReview(WithdrawalScope scope,UUID id,long rev,String actor,LocalDate effective,WithdrawalReviewClock when){
        OffsetDateTime onset=onset(effective,when);
        return new WithdrawalReview(scope,id,rev,actor,when.schoolDay(),when.timezone(),when.observedAt(),effective,onset);
    }
    private static OffsetDateTime onset(LocalDate effective,WithdrawalReviewClock when){
        if(effective==null||effective.getYear()>9999||!effective.isAfter(when.schoolDay()))throw invalid();
        try{
            var first=effective.atStartOfDay(ZoneId.of(when.timezone()));
            if(!first.toLocalDate().equals(effective)||!first.toInstant().isAfter(when.observedAt().toInstant()))throw invalid();
            return first.toInstant().atOffset(ZoneOffset.UTC);
        }catch(DateTimeException bad){throw invalid();}
    }
    private static void validateFresh(WithdrawalReview review,WithdrawalReviewClock when){
        validateRecorded(review);
        if(!review.reviewedOn().equals(when.schoolDay())||!review.reviewedTimezone().equals(when.timezone())||
            !review.effectiveOn().isAfter(when.schoolDay())||review.recordedAt().isAfter(when.observedAt()))throw conflict();
        try{
            if(!onset(review.effectiveOn(),when).isEqual(review.effectiveOnset()))throw conflict();
        }catch(ResponseStatusException bad){throw conflict();}
    }

    private static void validateRecorded(WithdrawalReview review){
        if(!validSubject(review.authorSubject())||review.reviewedOn()==null||review.recordedAt()==null||
            review.effectiveOn()==null||review.effectiveOnset()==null||review.reviewedTimezone()==null||
            !review.effectiveOn().isAfter(review.reviewedOn())||!review.effectiveOnset().isAfter(review.recordedAt()))
            throw conflict();
        try{
            var zone=ZoneId.of(review.reviewedTimezone());
            var first=review.effectiveOn().atStartOfDay(zone);
            if(!first.toLocalDate().equals(review.effectiveOn())||
                !first.toInstant().equals(review.effectiveOnset().toInstant())||
                !review.recordedAt().atZoneSameInstant(zone).toLocalDate().equals(review.reviewedOn()))throw conflict();
        }catch(DateTimeException bad){throw conflict();}
    }

    private Optional<UUID> currentIntent(WithdrawalScope scope){
        var ids=db.sql("""
            select id from school_withdrawal_intent where school_id=:school and student_id=:student
                and scope=:scope and scope_key=:key order by id limit 2
            """).param("school",scope.school()).param("student",scope.student()).param("scope",scope.kind().name())
            .param("key",scope.key()).query(UUID.class).list();
        if(ids.size()>1)throw conflict();
        return ids.stream().findFirst();
    }
    private WithdrawalReview requireCurrent(WithdrawalScope scope,UUID id){
        if(!currentIntent(scope).filter(id::equals).isPresent())throw notFound();
        var review=db.sql("""
            select i.year_id,i.class_id,i.scope,r.intent_id,r.revision,r.author_subject,r.reviewed_on,r.reviewed_timezone,
                r.recorded_at,r.effective_on,r.effective_onset from school_withdrawal_intent i
            join school_withdrawal_intent_revision r on r.school_id=i.school_id and r.student_id=i.student_id and r.intent_id=i.id
            where i.school_id=:school and i.student_id=:student and i.id=:intent order by r.revision desc limit 1
            """).param("school",scope.school()).param("student",scope.student()).param("intent",id)
            .query((row,n)->new WithdrawalReview(new WithdrawalScope(scope.school(),scope.student(),
                WithdrawalScopeKind.valueOf(row.getString("scope")),row.getObject("year_id",UUID.class),row.getObject("class_id",UUID.class)),
                row.getObject("intent_id",UUID.class),row.getLong("revision"),row.getString("author_subject"),
                row.getObject("reviewed_on",LocalDate.class),row.getString("reviewed_timezone"),row.getObject("recorded_at",OffsetDateTime.class),
                row.getObject("effective_on",LocalDate.class),row.getObject("effective_onset",OffsetDateTime.class)))
            .optional().orElseThrow(SchoolWithdrawalLifecycleService::conflict);
        if(!review.scope().equals(scope))throw notFound();
        return review;
    }
    private void append(WithdrawalReview review,Long prior){
        var scope=review.scope();
        db.sql("""
            insert into school_withdrawal_intent_revision(school_id,student_id,intent_id,revision,prior_revision,
                author_subject,reviewed_on,reviewed_timezone,recorded_at,effective_on,effective_onset)
            values(:school,:student,:intent,:revision,:prior,:author,:day,:zone,:recorded,:effective,:onset)
            """).param("school",scope.school()).param("student",scope.student()).param("intent",review.intentId())
            .param("revision",review.revision()).param("prior",prior,java.sql.Types.BIGINT).param("author",review.authorSubject())
            .param("day",review.reviewedOn()).param("zone",review.reviewedTimezone()).param("recorded",review.recordedAt())
            .param("effective",review.effectiveOn()).param("onset",review.effectiveOnset()).update();
    }
    private Optional<WithdrawalApprovalReceipt> approval(WithdrawalReview review){
        var scope=review.scope();
        return db.sql("""
            select id,intent_revision,reviewer_subject,approved_at from school_withdrawal_approval_evidence
            where school_id=:school and student_id=:student and intent_id=:intent and scope=:scope and scope_key=:key
            """).param("school",scope.school()).param("student",scope.student()).param("intent",review.intentId())
            .param("scope",scope.kind().name()).param("key",scope.key()).query((row,n)->{
                if(row.getLong("intent_revision")!=review.revision())throw conflict();
                var reviewer=row.getString("reviewer_subject");
                var approved=row.getObject("approved_at",OffsetDateTime.class);
                if(!validSubject(reviewer)||reviewer.equals(review.authorSubject())||approved==null||
                    approved.isBefore(review.recordedAt())||!approved.isBefore(review.effectiveOnset())||
                    !approved.atZoneSameInstant(ZoneId.of(review.reviewedTimezone())).toLocalDate().equals(review.reviewedOn()))throw conflict();
                return new WithdrawalApprovalReceipt(review,row.getObject("id",UUID.class),reviewer,approved);
            }).optional();
    }
    private void reprove(WithdrawalReview review,String actor,String action,String author){
        var scope=review.scope();
        requireAuthority(actor,scope.school(),action,author);
        var when=clock(scope.school());
        validateFresh(review,when);
        eligibility(scope,review.effectiveOn(),when.schoolDay());
        if(!requireCurrent(scope,review.intentId()).equals(review))throw conflict();
        if(action.equals(DRAFT)&&approval(review).isPresent())throw conflict();
    }

    private record ExactPlacementWindow(LocalDate startsOn,LocalDate endsOn,boolean outgoingPromotion){}
    private void eligibility(WithdrawalScope scope,LocalDate effectiveOn,LocalDate reviewedOn){
        if(!effectiveOn.isAfter(reviewedOn))throw invalid();
        if(!db.sql("select exists(select 1 from student where school_id=:school and id=:student)")
            .param("school",scope.school()).param("student",scope.student()).query(Boolean.class).single())throw notFound();
        // SCHOOL scope requires the exact extant school learner, not a
        // current placement. Prior/future recorded placements and promotions
        // remain historical facts and are not rewritten or rejected.
        if(scope.kind()==WithdrawalScopeKind.SCHOOL)return;
        var window=db.sql("""
            select y.starts_on,y.ends_on,exists(select 1 from student_promotion pr
                where pr.school_id=p.school_id and pr.student_id=p.student_id and pr.source_year_id=p.year_id) outgoing_promotion
            from student_placement p join academic_year y on y.school_id=p.school_id and y.id=p.year_id
            join academic_class c on c.school_id=p.school_id and c.year_id=p.year_id and c.id=p.class_id
            where p.school_id=:school and p.student_id=:student and p.year_id=:year and p.class_id=:class
            """).param("school",scope.school()).param("student",scope.student()).param("year",scope.year())
            .param("class",scope.clazz()).query(ExactPlacementWindow.class).optional().orElseThrow(SchoolWithdrawalLifecycleService::notFound);
        if(effectiveOn.isBefore(window.startsOn())||effectiveOn.isAfter(window.endsOn()))throw invalid();
        // Conservative HOLD for the ambiguous exact outgoing transition:
        // V127 cannot bind an outgoing-promotion snapshot. Do not infer
        // enrollment or rewrite that immutable V24 history. School-wide
        // action is distinct and does not have this limitation.
        if(window.outgoingPromotion())throw conflict();
    }

    private static boolean validSubject(String value){
        return value!=null&&!value.isBlank()&&value.length()<=255&&value.codePoints().noneMatch(cp->
            cp==0||Character.getType(cp)==Character.SURROGATE||Character.isISOControl(cp));
    }
    private static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST);}
    private static ResponseStatusException unavailable(){return new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE);}
    private static ResponseStatusException forbidden(){return new ResponseStatusException(HttpStatus.FORBIDDEN);}
    private static ResponseStatusException notFound(){return new ResponseStatusException(HttpStatus.NOT_FOUND);}
    private static ResponseStatusException conflict(){return new ResponseStatusException(HttpStatus.CONFLICT);}
}
