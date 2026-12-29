package com.eduverse;

import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import java.io.IOException;
import java.time.LocalDate;
import java.time.DateTimeException;
import java.time.temporal.ChronoUnit;
import java.util.List;
import java.util.HashMap;
import java.util.Map;
import java.util.Set;
import java.util.Locale;
import java.util.Optional;
import java.util.UUID;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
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
class SchoolStaffLeave {
    private static final String CONFIG="/staff-leave/categories";
    private static final String OWN="/my-staff-leave/requests";
    private static final String REVIEW="/staff-leave/review";
    private final StaffLeaveService service;
    SchoolStaffLeave(StaffLeaveService service) { this.service=service; }

    @GetMapping("/staff-leave/capabilities")
    ResponseEntity<StaffLeaveCapability> capabilities(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school) {
        return ok(service.capabilities(SchoolDirectory.subject(jwt),school));
    }

    @GetMapping(CONFIG)
    ResponseEntity<List<StaffLeaveCategory>> managedCategories(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @RequestParam(defaultValue="30") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return ok(service.managedCategories(SchoolDirectory.subject(jwt),school,limit,after));
    }
    @PostMapping(CONFIG)
    ResponseEntity<StaffLeaveCategory> addCategory(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @Valid @RequestBody NewStaffLeaveCategory input) {
        return reply(HttpStatus.CREATED,service.addCategory(SchoolDirectory.subject(jwt),school,input));
    }
    @PutMapping(CONFIG+"/{category}")
    ResponseEntity<StaffLeaveCategory> saveCategory(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID category,@Valid @RequestBody EditStaffLeaveCategory input) {
        return ok(service.saveCategory(SchoolDirectory.subject(jwt),school,category,input));
    }
    @GetMapping("/my-staff-leave/categories")
    ResponseEntity<List<AvailableStaffLeaveCategory>> categories(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @RequestParam(defaultValue="30") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return ok(service.categories(SchoolDirectory.subject(jwt),school,limit,after));
    }
    @GetMapping(OWN)
    ResponseEntity<List<PrivateStaffLeave>> mine(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @RequestParam(defaultValue="30") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return ok(service.mine(SchoolDirectory.subject(jwt),school,limit,after));
    }
    @PostMapping(OWN)
    ResponseEntity<PrivateStaffLeave> request(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @Valid @RequestBody NewStaffLeave input) {
        String actor=SchoolDirectory.subject(jwt);
        var result=service.request(actor,school,input,jwt.getClaims().get("name"));
        return reply(result.created()?HttpStatus.CREATED:HttpStatus.OK,result.leave());
    }
    @PostMapping(value=OWN+"/recorded-observation",consumes=MediaType.APPLICATION_JSON_VALUE)
    ResponseEntity<PrivateStaffLeave> recordedObservation(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @RequestBody RecordedStaffLeaveInput input,HttpServletRequest request) {
        if(request.getQueryString()!=null||!request.getParameterMap().isEmpty())
            return ResponseEntity.badRequest().cacheControl(CacheControl.noStore()).build();
        return service.recordedObservation(SchoolDirectory.subject(jwt),school,input.exact())
            .map(SchoolStaffLeave::ok).orElseGet(()->ResponseEntity.notFound().cacheControl(CacheControl.noStore()).build());
    }
    @GetMapping(OWN+"/{leave}")
    ResponseEntity<PrivateStaffLeave> own(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID leave) {
        return ok(service.own(SchoolDirectory.subject(jwt),school,leave));
    }
    @PutMapping(OWN+"/{leave}/withdrawal")
    ResponseEntity<PrivateStaffLeave> withdraw(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID leave,
        @Valid @RequestBody StaffLeaveRevision input) {
        return ok(service.withdraw(SchoolDirectory.subject(jwt),school,leave,input.expectedRevision()));
    }
    @GetMapping(REVIEW)
    ResponseEntity<List<ReviewStaffLeave>> queue(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @RequestParam(defaultValue="30") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return ok(service.queue(SchoolDirectory.subject(jwt),school,limit,after));
    }
    @GetMapping(REVIEW+"/{leave}")
    ResponseEntity<ReviewStaffLeave> reviewItem(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID leave) {
        return ok(service.reviewItem(SchoolDirectory.subject(jwt),school,leave));
    }
    @PutMapping(REVIEW+"/{leave}/decision")
    ResponseEntity<ReviewStaffLeave> decision(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID leave,
        @Valid @RequestBody StaffLeaveDecisionInput input) {
        return ok(service.decision(SchoolDirectory.subject(jwt),school,leave,input));
    }
    private static <T> ResponseEntity<T> ok(T data) {return reply(HttpStatus.OK,data);}
    private static <T> ResponseEntity<T> reply(HttpStatus status,T data) {
        return ResponseEntity.status(status).cacheControl(CacheControl.noStore()).body(data);
    }
}

record StaffLeaveCapability(boolean canRequest,boolean canReview,boolean canConfigure,LocalDate schoolToday) {}
record StaffLeaveCategory(UUID id,String code,String label,boolean enabled,long revision) {}
record AvailableStaffLeaveCategory(UUID id,String code,String label) {}
record PrivateStaffLeave(UUID id,UUID categoryId,String categoryLabel,LocalDate startsOn,LocalDate endsOn,String state,long revision) {}
record ReviewStaffLeave(UUID id,UUID categoryId,String categoryLabel,LocalDate startsOn,LocalDate endsOn,String state,long revision,String staffLabel) {}
record ProposedStaffLeave(PrivateStaffLeave leave,boolean created) {}
record StaffLeaveReplay(UUID id,boolean matches) {}
record StaffLeaveState(String state,long revision) {}
enum StaffLeaveDecision { APPROVE, REJECT }
record NewStaffLeaveCategory(@NotBlank @Size(max=32) String code,@NotBlank @Size(max=120) String label) {}
record EditStaffLeaveCategory(@NotBlank @Size(max=120) String label,@NotNull Boolean enabled,
    @NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision) {}
record NewStaffLeave(@NotNull UUID categoryId,@NotNull LocalDate startsOn,@NotNull LocalDate endsOn,@NotNull UUID operationId) {}
// Closed exact point input, without altering the existing request/replay wire.
@JsonDeserialize(using=RecordedStaffLeaveInput.Decoder.class)
record RecordedStaffLeaveInput(NewStaffLeave exact) {
    static class Decoder extends JsonDeserializer<RecordedStaffLeaveInput> {
        @Override public RecordedStaffLeaveInput deserialize(JsonParser p,DeserializationContext ctx)throws IOException {
            if(!p.isExpectedStartObjectToken())return invalid(ctx);
            Map<String,String> values=new HashMap<>();
            while(p.nextToken()==JsonToken.FIELD_NAME){
                String key=p.currentName();
                if(!Set.of("operationId","categoryId","startsOn","endsOn").contains(key)||values.containsKey(key)||
                    p.nextToken()!=JsonToken.VALUE_STRING||p.getTextLength()>36)return invalid(ctx);
                values.put(key,p.getText());
            }
            if(p.currentToken()!=JsonToken.END_OBJECT||values.size()!=4||p.nextToken()!=null)return invalid(ctx);
            try{
                return new RecordedStaffLeaveInput(new NewStaffLeave(uuid(values.get("categoryId")),
                    date(values.get("startsOn")),date(values.get("endsOn")),uuid(values.get("operationId"))));
            }catch(IllegalArgumentException|DateTimeException malformed){return invalid(ctx);}
        }
        private static UUID uuid(String value){
            UUID id=UUID.fromString(value);
            if(!id.toString().equals(value))throw new IllegalArgumentException();
            return id;
        }
        private static LocalDate date(String value){
            if(!value.matches("[0-9]{4}-[0-9]{2}-[0-9]{2}"))throw new IllegalArgumentException();
            LocalDate day=LocalDate.parse(value);
            if(day.getYear()<1||day.getYear()>9999)throw new IllegalArgumentException();
            return day;
        }
        private static RecordedStaffLeaveInput invalid(DeserializationContext ctx)throws IOException{
            return ctx.reportInputMismatch(RecordedStaffLeaveInput.class,"Expected exact recorded staff leave fields");
        }
    }
}
record StaffLeaveRevision(@NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision) {}
record StaffLeaveDecisionInput(@NotNull StaffLeaveDecision decision,@NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision) {}

@Service
class StaffLeaveService {
    private static final String CONFIG="leave.categories.manage", REQUEST="leave.request", REVIEW="leave.review";
    private static final String CATEGORY_FIELDS="id,code,label,enabled,revision";
    private static final String CATEGORIES=" from school_leave_category where school_id=:school";
    private static final String FIELDS="id,category_id,category_label,starts_on,ends_on,state,revision";
    private static final String LEAVE=" from school_staff_leave where school_id=:school";
    private static final String OWN=" and staff_subject=:actor", OTHER=" and staff_subject<>:actor";
    private final JdbcClient db;
    private final SchoolService schools;
    StaffLeaveService(JdbcClient db,SchoolService schools) {this.db=db;this.schools=schools;}

    @Transactional
    StaffLeaveCapability capabilities(String actor,UUID school) {
        scope(school);
        boolean request=schools.hasPermission(actor,school,REQUEST);
        boolean review=schools.hasPermission(actor,school,REVIEW);
        boolean configure=schools.hasPermission(actor,school,CONFIG);
        if(!request&&!review&&!configure)throw forbidden();
        var day=db.sql("select (statement_timestamp() at time zone timezone)::date from school where id=:school and active")
            .param("school",school).query(LocalDate.class).optional().orElseThrow(StaffLeaveService::forbidden);
        return new StaffLeaveCapability(request,review,configure,day);
    }

    @Transactional
    List<StaffLeaveCategory> managedCategories(String actor,UUID school,int limit,UUID after) {
        active(actor,school,CONFIG);
        return page("select "+CATEGORY_FIELDS+CATEGORIES,school,limit,after).query(StaffLeaveCategory.class).list();
    }
    @Transactional
    List<AvailableStaffLeaveCategory> categories(String actor,UUID school,int limit,UUID after) {
        active(actor,school,REQUEST);
        return page("select id,code,label"+CATEGORIES+" and enabled",school,limit,after).query(AvailableStaffLeaveCategory.class).list();
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    StaffLeaveCategory addCategory(String actor,UUID school,NewStaffLeaveCategory input) {
        active(actor,school,CONFIG);
        var code=input.code().strip();
        if(!code.matches("[A-Za-z0-9][A-Za-z0-9_-]{0,31}")) throw invalid();
        UUID id=UUID.randomUUID();
        String normalized=code.toUpperCase(Locale.ROOT),name=label(input.label());
        var result=exact(db.sql("""
            insert into school_leave_category(school_id,id,code,label) values(:school,:id,:code,:label)
            on conflict do nothing returning
            """+CATEGORY_FIELDS),school,id).param("code",normalized)
            .param("label",name).query(StaffLeaveCategory.class).optional();
        schools.require(actor,school,CONFIG);
        var created=result.orElseThrow(StaffLeaveService::conflict);
        var expected=new StaffLeaveCategory(id,normalized,name,true,0);
        if(!expected.equals(created)) throw conflict();
        audit(actor,school,id,"leave.category.created");
        schools.require(actor,school,CONFIG);
        var receipt=exact(db.sql("select "+CATEGORY_FIELDS+CATEGORIES+" and id=:id"),school,id)
            .query(StaffLeaveCategory.class).optional();
        // Current configuration authority and the exact recorded metadata
        // are both required before returning the existing creation receipt.
        schools.require(actor,school,CONFIG);
        if(receipt.isEmpty()||!expected.equals(receipt.get())) throw conflict();
        return receipt.get();
    }
    @Transactional
    StaffLeaveCategory saveCategory(String actor,UUID school,UUID category,EditStaffLeaveCategory input) {
        active(actor,school,CONFIG);
        long revision=exact(db.sql("select revision"+CATEGORIES+" and id=:id for update"),school,category)
            .query(Long.class).optional().orElseThrow(StaffLeaveService::notFound);
        schools.require(actor,school,CONFIG);
        if(revision!=input.expectedRevision()) throw conflict();
        var changed=exact(db.sql("""
            update school_leave_category set label=:label,enabled=:enabled,revision=revision+1
            where school_id=:school and id=:id returning
            """+CATEGORY_FIELDS),school,category).param("label",label(input.label())).param("enabled",input.enabled())
            .query(StaffLeaveCategory.class).single();
        audit(actor,school,category,"leave.category.updated");
        return changed;
    }
    @Transactional
    List<PrivateStaffLeave> mine(String actor,UUID school,int limit,UUID after) {
        active(actor,school,REQUEST);
        return page("select "+FIELDS+LEAVE+OWN,school,limit,after).param("actor",actor).query(PrivateStaffLeave.class).list();
    }
    @Transactional
    PrivateStaffLeave own(String actor,UUID school,UUID id) {
        active(actor,school,REQUEST);
        return ownItem(actor,school,id);
    }
    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    Optional<PrivateStaffLeave> recordedObservation(String actor,UUID school,NewStaffLeave input){
        if(actor==null||actor.isBlank()||actor.length()>255||
            actor.codePoints().anyMatch(cp->cp==0||Character.getType(cp)==Character.SURROGATE))
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED);
        active(actor,school,REQUEST);
        // Same person key as the existing request/withdraw/review writer.
        // Shared mode observes committed state without reserving or creating it.
        personLock(school,actor,true);
        schools.require(actor,school,REQUEST);
        var row=db.sql("select "+FIELDS+LEAVE+OWN+"""
             and operation_id=:operation and category_id=:category and starts_on=:from and ends_on=:to
            """).param("school",school).param("actor",actor).param("operation",input.operationId())
            .param("category",input.categoryId()).param("from",input.startsOn()).param("to",input.endsOn())
            .query(PrivateStaffLeave.class).optional();
        schools.require(actor,school,REQUEST);
        // Absence and mismatched inputs are deliberately indistinguishable.
        // No current eligibility, category status, or permission to retry.
        return row;
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    ProposedStaffLeave request(String actor,UUID school,NewStaffLeave input,Object name) {
        active(actor,school,REQUEST);
        personLock(school,actor);
        schools.require(actor,school,REQUEST);
        var prior=replay(actor,school,input);
        if(prior.isPresent()){
            schools.require(actor,school,REQUEST);
            return new ProposedStaffLeave(prior.get(),false);
        }
        var category=exact(db.sql("select label"+CATEGORIES+" and id=:id and enabled for share"),school,input.categoryId())
            .query(String.class).optional().orElseThrow(StaffLeaveService::notFound);
        schools.require(actor,school,REQUEST);
        var today=db.sql("select (clock_timestamp() at time zone timezone)::date from school where id=:school and active")
            .param("school",school).query(LocalDate.class).optional().orElseThrow(StaffLeaveService::forbidden);
        var from=input.startsOn();var to=input.endsOn();
        if(from.isBefore(today)||to.isBefore(from)||to.getYear()>9999||ChronoUnit.DAYS.between(from,to)>29) throw invalid();
        if(db.sql("""
            select exists(select 1 from school_staff_leave where school_id=:school and staff_subject=:actor
              and state in ('PENDING','APPROVED') and starts_on<=:to and ends_on>=:from)
            """).param("school",school).param("actor",actor).param("from",from).param("to",to).query(Boolean.class).single())
            throw conflict();
        UUID id=UUID.randomUUID();
        exact(db.sql("""
            insert into school_staff_leave(school_id,id,staff_subject,staff_label,operation_id,category_id,category_label,starts_on,ends_on,title)
            values(:school,:id,:actor,:staffLabel,:operation,:category,:label,:from,:to,'Staff leave request')
            """),school,id).param("actor",actor).param("staffLabel",staffName(actor,name)).param("operation",input.operationId())
            .param("category",input.categoryId()).param("label",category).param("from",from).param("to",to).update();
        audit(actor,school,id,"leave.request.created");
        schools.require(actor,school,REQUEST);
        var saved=replay(actor,school,input).orElseThrow(StaffLeaveService::conflict);
        schools.require(actor,school,REQUEST);
        if(!saved.id().equals(id)||!saved.categoryId().equals(input.categoryId())||
            !saved.categoryLabel().equals(category)||!saved.startsOn().equals(from)||!saved.endsOn().equals(to)||
            !saved.state().equals("PENDING")||saved.revision()!=0)throw conflict();
        return new ProposedStaffLeave(saved,true);
    }
    @Transactional
    PrivateStaffLeave withdraw(String actor,UUID school,UUID id,long expected) {
        active(actor,school,REQUEST);
        personLock(school,actor);
        var state=lock(school,id," and staff_subject=:staff",actor);
        schools.require(actor,school,REQUEST);
        pending(state,expected);
        exact(db.sql("update school_staff_leave set state='WITHDRAWN',revision=revision+1 where school_id=:school and id=:id"+OWN),
            school,id).param("actor",actor).update();
        audit(actor,school,id,"leave.request.withdrawn");
        return ownItem(actor,school,id);
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    List<ReviewStaffLeave> queue(String actor,UUID school,int limit,UUID after) {
        active(actor,school,REVIEW);
        var page=page("select "+FIELDS+",staff_label"+LEAVE+OTHER+" and state='PENDING'",school,limit,after)
            .param("actor",actor).query(ReviewStaffLeave.class).list();
        // The underlying table read can wait. Never return another staff
        // member's private request listing on a revoked review grant.
        schools.require(actor,school,REVIEW);
        return page;
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    ReviewStaffLeave reviewItem(String actor,UUID school,UUID id) {
        active(actor,school,REVIEW);
        var result=exact(db.sql("select "+FIELDS+",staff_label"+LEAVE+" and id=:id"+OTHER),school,id).param("actor",actor)
            .query(ReviewStaffLeave.class).optional();
        requireReviewTarget(actor,school,id,null);
        return result.orElseThrow(StaffLeaveService::notFound);
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    ReviewStaffLeave decision(String actor,UUID school,UUID id,StaffLeaveDecisionInput input) {
        active(actor,school,REVIEW);
        var requested=exact(db.sql("select staff_subject"+LEAVE+" and id=:id"),school,id).query(String.class).optional();
        schools.require(actor,school,REVIEW);
        String target=requested.orElseThrow(StaffLeaveService::notFound);
        if(actor.equals(target)) throw forbidden();
        // Use the same ordering as creation and withdrawal. The subject is
        // immutable, so this lock guards overlap changes without a row-lock cycle.
        personLock(school,target);
        var state=lock(school,id," and staff_subject=:staff",target);
        requireReviewTarget(actor,school,id,target);
        pending(state,input.expectedRevision());
        var before=reviewedItem(actor,school,id);
        boolean approved=input.decision()==StaffLeaveDecision.APPROVE;
        String next=approved?"APPROVED":"REJECTED";
        int changed=exact(db.sql("""
            update school_staff_leave set state=:state,revision=revision+1,reviewer_subject=:actor,
              reviewed_at=greatest(clock_timestamp(),created_at)
            where school_id=:school and id=:id and staff_subject=:staff and staff_subject<>:actor
              and state='PENDING' and revision=:expected
            """),school,id).param("state",next).param("actor",actor).param("staff",target)
            .param("expected",input.expectedRevision()).update();
        if(changed!=1)throw conflict();
        audit(actor,school,id,approved?"leave.request.approved":"leave.request.rejected");
        // Reviewer membership FK and audit may wait independently of the
        // request lock. Current joint authority is needed after those waits,
        // not a stale permission captured at the start of the transaction.
        requireReviewTarget(actor,school,id,target);
        var saved=reviewedItem(actor,school,id);
        boolean exactDecision=exact(db.sql("""
            select exists(select 1 from school_staff_leave
              where school_id=:school and id=:id and staff_subject=:staff and staff_subject<>:actor
                and reviewer_subject=:actor and reviewed_at is not null and revision=:revision and state=:state)
            """),school,id).param("staff",target).param("actor",actor).param("revision",input.expectedRevision()+1)
            .param("state",next).query(Boolean.class).single();
        requireReviewTarget(actor,school,id,target);
        if(!exactDecision||!saved.state().equals(next)||saved.revision()!=input.expectedRevision()+1||!sameRequest(before,saved))throw conflict();
        return saved;
    }
    private record ReviewScope(boolean permitted,boolean another){}
    private void requireReviewTarget(String actor,UUID school,UUID id,String target){
        // Single fresh observation; no new module or person locks after the
        // exact request row. The existing policy intentionally does not
        // require the applicant to remain an active school member.
        var current=exact(db.sql("""
            select exists(
                select 1 from school_membership m
                join school s on s.id=m.school_id and s.active
                join membership_role mr on mr.school_id=m.school_id and mr.subject=m.subject
                join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                join school_module_catalog c on c.module_key='leave'
                left join school_module_setting pref on pref.school_id=m.school_id and pref.module_key=c.module_key
                where m.school_id=:school and m.subject=:actor and m.active and rp.permission='leave.review'
                  and coalesce(pref.enabled,c.default_enabled,false)
            ) as permitted,exists(
                select 1 from school_staff_leave
                where school_id=:school and id=:id and staff_subject<>:actor
                  and (cast(:staff as text) is null or staff_subject=:staff)
            ) as another
            """),school,id).param("actor",actor).param("staff",target,java.sql.Types.VARCHAR).query(ReviewScope.class).single();
        if(!current.permitted())throw forbidden();
        if(!current.another())throw notFound();
    }
    private static boolean sameRequest(ReviewStaffLeave a,ReviewStaffLeave b){
        return a.id().equals(b.id())&&a.categoryId().equals(b.categoryId())&&a.categoryLabel().equals(b.categoryLabel())&&
            a.startsOn().equals(b.startsOn())&&a.endsOn().equals(b.endsOn())&&a.staffLabel().equals(b.staffLabel());
    }
    private Optional<PrivateStaffLeave> replay(String actor,UUID school,NewStaffLeave input) {
        // Dates embedded in untrusted input must be representable in the
        // database even when a request only checks its idempotency receipt.
        if(input.startsOn().getYear()<1||input.endsOn().getYear()<1||input.startsOn().getYear()>9999||input.endsOn().getYear()>9999)
            throw invalid();
        var prior=db.sql("""
            select id,(category_id=:category and starts_on=:from and ends_on=:to) as matches
            from school_staff_leave where school_id=:school and staff_subject=:actor and operation_id=:operation
            """).param("school",school).param("actor",actor).param("operation",input.operationId())
            .param("category",input.categoryId()).param("from",input.startsOn()).param("to",input.endsOn())
            .query(StaffLeaveReplay.class).optional();
        if(prior.isEmpty())return Optional.empty();
        if(!prior.get().matches()) throw conflict();
        return Optional.of(ownItem(actor,school,prior.get().id()));
    }
    private StaffLeaveState lock(UUID school,UUID id,String guard,String target) {
        return exact(db.sql("select state,revision"+LEAVE+" and id=:id"+guard+" for update"),school,id).param("staff",target)
            .query(StaffLeaveState.class).optional().orElseThrow(StaffLeaveService::notFound);
    }
    private PrivateStaffLeave ownItem(String actor,UUID school,UUID id) {
        return exact(db.sql("select "+FIELDS+LEAVE+" and id=:id"+OWN),school,id).param("actor",actor)
            .query(PrivateStaffLeave.class).optional().orElseThrow(StaffLeaveService::notFound);
    }
    private ReviewStaffLeave reviewedItem(String actor,UUID school,UUID id) {
        return exact(db.sql("select "+FIELDS+",staff_label"+LEAVE+" and id=:id"+OTHER),school,id).param("actor",actor)
            .query(ReviewStaffLeave.class).optional().orElseThrow(StaffLeaveService::notFound);
    }
    private void active(String actor,UUID school,String permission) {
        scope(school);
        schools.require(actor,school,permission);
    }
    private void scope(UUID school) {
        schools.scope(school);
        SchoolModuleService.lock(db,school,"leave",true);
    }
    private void personLock(UUID school,String actor) {personLock(school,actor,false);}
    private void personLock(UUID school,String actor,boolean shared) {
        db.sql("select 1 from (select "+(shared?"pg_advisory_xact_lock_shared":"pg_advisory_xact_lock")+"(hashtextextended(:key,0))) l")
            .param("key","eduverse:leave:"+school+":"+actor).query(Integer.class).single();
    }
    private JdbcClient.StatementSpec page(String sql,UUID school,int limit,UUID after) {
        var result=db.sql(sql+(after==null?"":" and id>:after")+" order by id limit :limit").param("school",school).param("limit",limit);
        if(after!=null)result.param("after",after);
        return result;
    }
    private static JdbcClient.StatementSpec exact(JdbcClient.StatementSpec q,UUID school,UUID id) {
        return q.param("school",school).param("id",id);
    }
    private static void pending(StaffLeaveState state,long expected) {
        if(!state.state().equals("PENDING")||state.revision()!=expected) throw conflict();
    }
    private static String label(String raw) {
        if(raw.strip().isEmpty()||raw.codePoints().anyMatch(Character::isISOControl))throw invalid();
        return raw.strip();
    }
    private static String staffName(String actor,Object value) {
        if(!(value instanceof String name))return "Staff member";
        var text=name.strip();
        if(text.length()>120||text.isEmpty()||text.equalsIgnoreCase(actor)||
            !text.matches("[\\p{L}\\p{M} .’'-]+")||!Character.isLetter(text.codePointAt(0)))return "Staff member";
        return text;
    }
    private void audit(String actor,UUID school,UUID id,String action) {
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,occurred_at)
            values(:audit,:school,:actor,:action,:id,clock_timestamp())
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor)
            .param("id",id).param("action",action).update();
    }
    private static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST);}
    private static ResponseStatusException forbidden(){return new ResponseStatusException(HttpStatus.FORBIDDEN);}
    private static ResponseStatusException notFound(){return new ResponseStatusException(HttpStatus.NOT_FOUND);}
    private static ResponseStatusException conflict(){return new ResponseStatusException(HttpStatus.CONFLICT);}
}
