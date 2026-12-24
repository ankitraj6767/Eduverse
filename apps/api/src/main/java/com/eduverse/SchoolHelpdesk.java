package com.eduverse;

import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import java.io.IOException;
import java.io.ByteArrayOutputStream;
import java.io.DataOutputStream;
import java.nio.ByteBuffer;
import java.security.MessageDigest;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import java.time.OffsetDateTime;
import java.util.List;
import java.util.Locale;
import java.util.Optional;
import java.util.UUID;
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
@RequestMapping("/api/v1/schools/{school}")
class SchoolHelpdesk {
    private static final String CATEGORIES="/helpdesk/categories";
    private static final String MINE="/my-helpdesk/tickets";
    private static final String QUEUE="/helpdesk/queue";
    private final HelpdeskService service;
    SchoolHelpdesk(HelpdeskService service) { this.service=service; }

    @GetMapping("/helpdesk/capabilities")
    ResponseEntity<StaffHelpdeskCapability> staffCapabilities(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school) {
        return ok(service.staffCapabilities(SchoolDirectory.subject(jwt),school));
    }

    @GetMapping("/my-helpdesk/capabilities")
    ResponseEntity<MemberHelpdeskCapability> memberCapabilities(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school) {
        return ok(service.memberCapabilities(SchoolDirectory.subject(jwt),school));
    }

    @GetMapping(CATEGORIES)
    ResponseEntity<List<StaffHelpdeskCategory>> staffCategories(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @RequestParam(defaultValue="30") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return ok(service.staffCategories(SchoolDirectory.subject(jwt),school,limit,after));
    }

    @GetMapping(CATEGORIES+"/{category}")
    ResponseEntity<StaffHelpdeskCategory> staffCategory(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID category,HttpServletRequest request) {
        if(request.getQueryString()!=null||!request.getParameterMap().isEmpty()
            ||request.getContentLengthLong()>0||request.getHeader("Transfer-Encoding")!=null)
            return ResponseEntity.badRequest().cacheControl(CacheControl.noStore()).build();
        try {
            return ok(service.staffCategory(SchoolDirectory.subject(jwt),school,category));
        } catch(ResponseStatusException unavailable) {
            if(unavailable.getStatusCode().equals(HttpStatus.FORBIDDEN)||unavailable.getStatusCode().equals(HttpStatus.NOT_FOUND))
                return ResponseEntity.status(unavailable.getStatusCode()).cacheControl(CacheControl.noStore()).build();
            throw unavailable;
        }
    }

    @PostMapping(CATEGORIES)
    ResponseEntity<?> addCategory(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @Valid @RequestBody NewHelpdeskCategory input) {
        try {
            return ResponseEntity.status(HttpStatus.CREATED).cacheControl(CacheControl.noStore()).contentType(MediaType.APPLICATION_JSON)
                .body(service.addCategory(SchoolDirectory.subject(jwt),school,input));
        } catch(ResponseStatusException unavailable) {
            return ResponseEntity.status(unavailable.getStatusCode()).cacheControl(CacheControl.noStore())
                .contentType(MediaType.APPLICATION_PROBLEM_JSON).body(ProblemDetail.forStatus(unavailable.getStatusCode()));
        }
    }

    @PutMapping(CATEGORIES+"/{category}")
    ResponseEntity<StaffHelpdeskCategory> saveCategory(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID category,@Valid @RequestBody SaveHelpdeskCategory input) {
        return ok(service.saveCategory(SchoolDirectory.subject(jwt),school,category,input));
    }

    @GetMapping("/my-helpdesk/categories")
    ResponseEntity<List<MemberHelpdeskCategory>> categories(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @RequestParam(defaultValue="30") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return ok(service.categories(SchoolDirectory.subject(jwt),school,limit,after));
    }

    @GetMapping(MINE)
    ResponseEntity<List<MemberHelpdeskTicket>> mine(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @RequestParam(defaultValue="30") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return ok(service.mine(SchoolDirectory.subject(jwt),school,limit,after));
    }

    @PostMapping(MINE)
    ResponseEntity<MemberHelpdeskTicket> open(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @Valid @RequestBody OpenHelpdeskTicket input) {
        var result=service.open(SchoolDirectory.subject(jwt),school,input);
        return reply(result.created()?HttpStatus.CREATED:HttpStatus.OK,result.ticket());
    }

    @GetMapping(MINE+"/{ticket}")
    ResponseEntity<MemberHelpdeskTicket> own(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID ticket) {
        return ok(service.own(SchoolDirectory.subject(jwt),school,ticket));
    }

    @PutMapping(MINE+"/{ticket}/cancellation")
    ResponseEntity<MemberHelpdeskTicket> cancel(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID ticket,
        @Valid @RequestBody HelpdeskRevision input) {
        return ok(service.cancel(SchoolDirectory.subject(jwt),school,ticket,input.expectedRevision()));
    }

    @GetMapping(QUEUE)
    ResponseEntity<List<StaffHelpdeskTicket>> queue(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @RequestParam(required=false) HelpdeskState state,@RequestParam(defaultValue="30") @Min(1) @Max(100) int limit,
        @RequestParam(required=false) UUID after) {
        return ok(service.queue(SchoolDirectory.subject(jwt),school,state,limit,after));
    }

    @GetMapping(QUEUE+"/{ticket}")
    ResponseEntity<StaffHelpdeskTicket> queueItem(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID ticket) {
        return ok(service.queueItem(SchoolDirectory.subject(jwt),school,ticket));
    }

    @PutMapping(QUEUE+"/{ticket}/claim")
    ResponseEntity<HelpdeskActionReceipt> claim(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID ticket,
        @Valid @RequestBody HelpdeskRevision input) {
        return ok(service.claim(SchoolDirectory.subject(jwt),school,ticket,input.expectedRevision()));
    }

    @PutMapping(QUEUE+"/{ticket}/resolution")
    ResponseEntity<HelpdeskActionReceipt> resolve(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID ticket,
        @Valid @RequestBody ResolveHelpdeskTicket input) {
        return ok(service.resolve(SchoolDirectory.subject(jwt),school,ticket,input));
    }

    @GetMapping(QUEUE+"/{ticket}/recovery")
    ResponseEntity<HelpdeskRecoveryContext> recoveryContext(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID ticket) {
        return ok(service.recoveryContext(SchoolDirectory.subject(jwt),school,ticket));
    }

    @PutMapping(QUEUE+"/{ticket}/recovery")
    ResponseEntity<HelpdeskRecoveryReceipt> returnToQueue(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID ticket,@RequestBody HelpdeskRecoveryRevision input) {
        return ok(service.returnToQueue(SchoolDirectory.subject(jwt),school,ticket,input.expectedRevision()));
    }

    @GetMapping(QUEUE+"/{ticket}/own-claim-release")
    ResponseEntity<HelpdeskOwnClaimReview> ownClaimReleaseReview(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,
        @PathVariable String ticket,HttpServletRequest request) {
        noQuery(request);
        return ok(service.ownClaimReleaseReview(ownClaimActor(jwt),exactId(school),exactId(ticket)));
    }
    @PostMapping(QUEUE+"/{ticket}/own-claim-release")
    ResponseEntity<HelpdeskOwnClaimReceipt> ownClaimRelease(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,
        @PathVariable String ticket,@RequestBody HelpdeskRecoveryRevision input,HttpServletRequest request) {
        noQuery(request);
        var result=service.releaseOwnClaim(ownClaimActor(jwt),exactId(school),exactId(ticket),input.expectedRevision());
        return reply(result.created()?HttpStatus.CREATED:HttpStatus.OK,result.receipt());
    }
    @GetMapping(QUEUE+"/{ticket}/own-claim-release/receipt/{revision}")
    ResponseEntity<HelpdeskOwnClaimReceipt> ownClaimReleaseReceipt(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,
        @PathVariable String ticket,@PathVariable String revision,HttpServletRequest request) {
        noQuery(request);
        return ok(service.ownClaimReleaseReceipt(ownClaimActor(jwt),exactId(school),exactId(ticket),exactRevision(revision)));
    }
    private static void noQuery(HttpServletRequest request){
        if(request.getQueryString()!=null||!request.getParameterMap().isEmpty())throw badRequest();
    }
    private static UUID exactId(String raw){
        if(raw==null||raw.length()!=36)throw badRequest();
        try{
            UUID id=UUID.fromString(raw);
            if(!id.toString().equals(raw)||(id.getMostSignificantBits()==0&&id.getLeastSignificantBits()==0))throw badRequest();
            return id;
        }catch(IllegalArgumentException invalid){throw badRequest();}
    }
    private static long exactRevision(String raw){
        if(raw==null||!raw.matches("0|[1-9][0-9]{0,15}"))throw badRequest();
        try{
            long revision=Long.parseLong(raw);
            if(revision>HelpdeskService.MAX_RECOVERY_REVISION)throw badRequest();
            return revision;
        }catch(NumberFormatException bad){throw badRequest();}
    }
    private static String ownClaimActor(Jwt jwt){
        String actor=SchoolDirectory.subject(jwt);
        if(actor.codePoints().anyMatch(cp->cp==0||Character.getType(cp)==Character.SURROGATE))
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED);
        return actor;
    }
    private static ResponseStatusException badRequest(){return new ResponseStatusException(HttpStatus.BAD_REQUEST);}
    private static <T> ResponseEntity<T> ok(T body) { return reply(HttpStatus.OK,body); }
    private static <T> ResponseEntity<T> reply(HttpStatus status,T body) {
        return ResponseEntity.status(status).cacheControl(CacheControl.noStore()).body(body);
    }
}

record StaffHelpdeskCapability(boolean canRead,boolean canManage,boolean canConfigure) {}
record MemberHelpdeskCapability(boolean enabled) {}
record StaffHelpdeskCategory(UUID id,String code,String label,boolean enabled,long revision) {}
record MemberHelpdeskCategory(UUID id,String code,String label) {}
record MemberHelpdeskTicket(UUID id,UUID categoryId,String categoryLabel,String title,String body,String state,String resolution,
    OffsetDateTime createdAt,OffsetDateTime closedAt,long revision) {}
record StaffHelpdeskTicket(UUID id,UUID categoryId,String categoryLabel,String title,String body,String state,String resolution,
    OffsetDateTime createdAt,OffsetDateTime closedAt,long revision,boolean assignedToMe) {}
@JsonDeserialize(using=HelpdeskRecoveryRevision.Decoder.class)
record HelpdeskRecoveryRevision(long expectedRevision) {
    static class Decoder extends JsonDeserializer<HelpdeskRecoveryRevision> {
        @Override
        public HelpdeskRecoveryRevision deserialize(JsonParser input,DeserializationContext context) throws IOException {
            // Stream the single expected field. Even two equal field names are rejected
            // rather than being collapsed by a tree reader or accepted as "last wins".
            if(input.currentToken()!=JsonToken.START_OBJECT||input.nextToken()!=JsonToken.FIELD_NAME
                ||!"expectedRevision".equals(input.currentName())||input.nextToken()!=JsonToken.VALUE_NUMBER_INT)
                return context.reportInputMismatch(HelpdeskRecoveryRevision.class,"One integer expectedRevision required");
            long revision=input.getLongValue();
            if(revision<0||revision>HelpdeskService.MAX_RECOVERY_REVISION
                ||input.nextToken()!=JsonToken.END_OBJECT||input.nextToken()!=null)
                return context.reportInputMismatch(HelpdeskRecoveryRevision.class,"Invalid exact expectedRevision");
            return new HelpdeskRecoveryRevision(revision);
        }
    }
}
record HelpdeskRecoveryContext(long revision,boolean canReturnToQueue) {}
record HelpdeskRecoveryReceipt(UUID id,String state,long revision) {}
record HelpdeskActionReceipt(UUID id,String state,long revision,boolean assignedToMe) {}
record HelpdeskOwnClaimReview(UUID ticketId,long reviewedRevision) {}
record HelpdeskOwnClaimReceipt(UUID ticketId,long reviewedRevision,long recordedOpenRevision) {}
record HelpdeskOwnClaimResult(boolean created,HelpdeskOwnClaimReceipt receipt) {}
record OpenHelpdeskResult(MemberHelpdeskTicket ticket,boolean created) {}
record HelpdeskReplay(UUID id,boolean matches) {}
record HelpdeskTicketState(String state,long revision,String assignedSubject) {}
enum HelpdeskState { OPEN, IN_PROGRESS, RESOLVED, CANCELLED }
record NewHelpdeskCategory(@NotBlank @Size(max=32) String code,@NotBlank @Size(max=120) String label) {}
record SaveHelpdeskCategory(@NotBlank @Size(max=120) String label,@NotNull Boolean enabled,
    @NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision) {}
record OpenHelpdeskTicket(@NotNull UUID categoryId,@NotBlank @Size(max=160) String title,
    @NotBlank @Size(max=5000) String body,UUID operationId) {}
record HelpdeskRevision(@NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision) {}
record ResolveHelpdeskTicket(@NotBlank @Size(max=2400) String resolution,
    @NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision) {}

@Service
class HelpdeskService {
    private static final String CATEGORIES="helpdesk.categories.manage", READ="helpdesk.queue.read", MANAGE="helpdesk.queue.manage";
    private static final String RECOVER="helpdesk.queue.recover";
    static final long MAX_RECOVERY_REVISION=9007199254740990L;
    private static final String CATEGORY_FIELDS="id,code,label,enabled,revision";
    private static final String CATEGORY=" from helpdesk_category where school_id=:school";
    private static final String TICKET_FIELDS="id,category_id,category_label,title,body,state,resolution,created_at,closed_at,revision";
    private static final String TICKET=" from helpdesk_ticket where school_id=:school";
    private static final String OWNER=" and creator_subject=:actor";
    private static final String STAFF_FIELDS=TICKET_FIELDS+",coalesce(assigned_subject=:actor,false) as assigned_to_me";
    private final JdbcClient db;
    private final SchoolService schools;
    HelpdeskService(JdbcClient db,SchoolService schools) { this.db=db; this.schools=schools; }

    @Transactional
    StaffHelpdeskCapability staffCapabilities(String actor,UUID school) {
        module(school);
        boolean read=schools.hasPermission(actor,school,READ);
        boolean manage=schools.hasPermission(actor,school,MANAGE);
        boolean configure=schools.hasPermission(actor,school,CATEGORIES);
        if(!read&&!manage&&!configure) throw forbidden();
        return new StaffHelpdeskCapability(read,manage,configure);
    }

    @Transactional
    MemberHelpdeskCapability memberCapabilities(String actor,UUID school) {
        lockModule(school);
        member(actor,school);
        return new MemberHelpdeskCapability(enabled(school));
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    List<StaffHelpdeskCategory> staffCategories(String actor,UUID school,int limit,UUID after) {
        beginCategory(actor,school);
        var selected=page("select "+CATEGORY_FIELDS+CATEGORY,school,limit,after).query(StaffHelpdeskCategory.class).list();
        categoryAuthority(actor,school);
        return selected;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    StaffHelpdeskCategory staffCategory(String actor,UUID school,UUID category) {
        beginCategory(actor,school);
        var selected=categoryRow(school,category,false);
        categoryAuthority(actor,school);
        return selected.orElseThrow(HelpdeskService::notFound);
    }

    @Transactional
    List<MemberHelpdeskCategory> categories(String actor,UUID school,int limit,UUID after) {
        module(school);
        member(actor,school);
        return page("select id,code,label"+CATEGORY+" and enabled",school,limit,after).query(MemberHelpdeskCategory.class).list();
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    StaffHelpdeskCategory addCategory(String actor,UUID school,NewHelpdeskCategory input) {
        beginCategory(actor,school);
        UUID id=UUID.randomUUID();
        String code=canonical(input.code()),label=plain(input.label(),false);
        var selected=db.sql("""
            insert into helpdesk_category(school_id,id,code,label) values(:school,:id,:code,:label)
            on conflict do nothing returning
            """+CATEGORY_FIELDS).param("school",school).param("id",id)
            .param("code",code).param("label",label)
            .query(StaffHelpdeskCategory.class).optional();
        // A duplicate code or blocking insertion cannot disclose current
        // category facts after the original grant or module is lost.
        categoryAuthority(actor,school);
        var item=selected.orElseThrow(HelpdeskService::conflict);
        var expected=new StaffHelpdeskCategory(id,code,label,true,0);
        if(!expected.equals(item))throw conflict();
        audit(actor,school,id,"helpdesk.category.created");
        categoryAuthority(actor,school);
        var saved=categoryRow(school,id,false);
        categoryAuthority(actor,school);
        if(saved.isEmpty()||!expected.equals(saved.get()))throw conflict();
        return saved.get();
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    StaffHelpdeskCategory saveCategory(String actor,UUID school,UUID category,SaveHelpdeskCategory input) {
        beginCategory(actor,school);
        var selected=categoryRow(school,category,true);
        categoryAuthority(actor,school);
        var previous=selected.orElseThrow(HelpdeskService::notFound);
        if(previous.revision()!=input.expectedRevision()) throw conflict();
        String label=plain(input.label(),false);
        var item=exact(db.sql("""
            update helpdesk_category set enabled=:enabled,label=:label,revision=revision+1
            where school_id=:school and id=:id returning
            """+CATEGORY_FIELDS),school,category).param("enabled",input.enabled()).param("label",label)
            .query(StaffHelpdeskCategory.class).single();
        categoryAuthority(actor,school);
        audit(actor,school,category,"helpdesk.category.updated");
        categoryAuthority(actor,school);
        var saved=categoryRow(school,category,false);
        categoryAuthority(actor,school);
        var expected=new StaffHelpdeskCategory(category,previous.code(),label,input.enabled(),previous.revision()+1);
        if(!expected.equals(item)||saved.isEmpty()||!expected.equals(saved.get()))throw conflict();
        return saved.get();
    }

    private Optional<StaffHelpdeskCategory> categoryRow(UUID school,UUID category,boolean lock) {
        return exact(db.sql("select "+CATEGORY_FIELDS+CATEGORY+" and id=:id"+(lock?" for update":"")),school,category)
            .query(StaffHelpdeskCategory.class).optional();
    }

    private void beginCategory(String actor,UUID school) {
        schools.scope(school);
        categoryAuthority(actor,school);
        // Preserve the existing module -> category row order. Never acquire a new
        // lock during final scope checks, including after an actual audit wait.
        SchoolModuleService.lock(db,school,"helpdesk",true);
        categoryAuthority(actor,school);
    }

    private void categoryAuthority(String actor,UUID school) {
        boolean permitted=db.sql("""
            select exists(
                select 1 from school_membership m
                join school s on s.id=m.school_id and s.active
                join membership_role mr on mr.school_id=m.school_id and mr.subject=m.subject
                join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                join school_module_catalog catalog on catalog.module_key='helpdesk'
                left join school_module_setting setting on setting.school_id=m.school_id and setting.module_key=catalog.module_key
                where m.school_id=:school and m.subject=:actor and m.active
                    and rp.permission='helpdesk.categories.manage' and coalesce(setting.enabled,catalog.default_enabled)
            )
            """).param("school",school).param("actor",actor).query(Boolean.class).single();
        if(!permitted)throw forbidden();
    }

    @Transactional
    List<MemberHelpdeskTicket> mine(String actor,UUID school,int limit,UUID after) {
        module(school);
        member(actor,school);
        return page("select "+TICKET_FIELDS+TICKET+OWNER,school,limit,after).param("actor",actor).query(MemberHelpdeskTicket.class).list();
    }

    @Transactional
    MemberHelpdeskTicket own(String actor,UUID school,UUID id) {
        module(school);
        member(actor,school);
        return ownItem(actor,school,id);
    }

    @Transactional
    OpenHelpdeskResult open(String actor,UUID school,OpenHelpdeskTicket input) {
        module(school);
        member(actor,school);
        var title=plain(input.title(),false);
        var body=plain(input.body(),true);
        var prior=replay(actor,school,input,title,body);
        if(prior.isPresent()) return new OpenHelpdeskResult(prior.get(),false);
        var label=exact(db.sql("select label"+CATEGORY+" and id=:id and enabled for share"),school,input.categoryId())
            .query(String.class).optional();
        member(actor,school);
        if(label.isEmpty()) {
            // A first request could have committed while this request was
            // waiting on the category, before it was disabled. Replay still wins.
            return new OpenHelpdeskResult(replay(actor,school,input,title,body).orElseThrow(HelpdeskService::notFound),false);
        }
        UUID id=UUID.randomUUID();
        int created=exact(db.sql("""
            insert into helpdesk_ticket(school_id,id,creator_subject,operation_id,category_id,category_label,title,body)
            values(:school,:id,:actor,:operation,:category,:label,:title,:body) on conflict do nothing
            """),school,id).param("actor",actor).param("operation",input.operationId(),java.sql.Types.OTHER)
            .param("category",input.categoryId()).param("label",label.get()).param("title",title).param("body",body).update();
        member(actor,school);
        if(created==0) return new OpenHelpdeskResult(replay(actor,school,input,title,body).orElseThrow(HelpdeskService::conflict),false);
        audit(actor,school,id,"helpdesk.ticket.opened");
        return new OpenHelpdeskResult(ownItem(actor,school,id),true);
    }

    @Transactional
    MemberHelpdeskTicket cancel(String actor,UUID school,UUID id,long expected) {
        module(school);
        member(actor,school);
        var item=lock(actor,school,id,true);
        member(actor,school);
        if(item.revision()!=expected||(!item.state().equals("OPEN")&&!item.state().equals("IN_PROGRESS"))) throw conflict();
        exact(db.sql("""
            update helpdesk_ticket set state='CANCELLED',closed_at=greatest(clock_timestamp(),created_at),revision=revision+1
            where school_id=:school and id=:id and creator_subject=:actor
            """),school,id).param("actor",actor).update();
        audit(actor,school,id,"helpdesk.ticket.cancelled");
        return ownItem(actor,school,id);
    }

    @Transactional
    List<StaffHelpdeskTicket> queue(String actor,UUID school,HelpdeskState state,int limit,UUID after) {
        module(school);
        schools.require(actor,school,READ);
        var q=page("select "+STAFF_FIELDS+TICKET+(state==null?"":" and state=:state"),school,limit,after).param("actor",actor);
        if(state!=null)q.param("state",state.name());
        return q.query(StaffHelpdeskTicket.class).list();
    }

    @Transactional
    StaffHelpdeskTicket queueItem(String actor,UUID school,UUID id) {
        module(school);
        schools.require(actor,school,READ);
        return staffItem(actor,school,id);
    }

    @Transactional
    HelpdeskActionReceipt claim(String actor,UUID school,UUID id,long expected) {
        module(school);
        schools.require(actor,school,MANAGE);
        var item=lock(actor,school,id,false);
        schools.require(actor,school,MANAGE);
        if(item.revision()!=expected||!item.state().equals("OPEN")) throw conflict();
        exact(db.sql("""
            update helpdesk_ticket set state='IN_PROGRESS',assigned_subject=:actor,revision=revision+1
            where school_id=:school and id=:id
            """),school,id).param("actor",actor).update();
        audit(actor,school,id,"helpdesk.ticket.claimed");
        return actionReceipt(actor,school,id);
    }

    @Transactional
    HelpdeskActionReceipt resolve(String actor,UUID school,UUID id,ResolveHelpdeskTicket input) {
        module(school);
        schools.require(actor,school,MANAGE);
        var item=lock(actor,school,id,false);
        schools.require(actor,school,MANAGE);
        if(item.revision()!=input.expectedRevision()||!item.state().equals("IN_PROGRESS")) throw conflict();
        if(!actor.equals(item.assignedSubject())) throw forbidden();
        exact(db.sql("""
            update helpdesk_ticket set state='RESOLVED',resolution=:resolution,
              closed_at=greatest(clock_timestamp(),created_at),revision=revision+1
            where school_id=:school and id=:id and assigned_subject=:actor
            """),school,id).param("actor",actor).param("resolution",plain(input.resolution(),true)).update();
        audit(actor,school,id,"helpdesk.ticket.resolved");
        return actionReceipt(actor,school,id);
    }

    @Transactional
    HelpdeskRecoveryContext recoveryContext(String actor,UUID school,UUID id) {
        module(school);
        schools.require(actor,school,RECOVER);
        var item=exact(db.sql("select state,revision,assigned_subject"+TICKET+" and id=:id for share"),school,id)
            .query(HelpdeskTicketState.class).optional().orElseThrow(HelpdeskService::notFound);
        boolean canReturn=orphaned(school,item);
        schools.require(actor,school,RECOVER);
        return new HelpdeskRecoveryContext(item.revision(),canReturn);
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    HelpdeskRecoveryReceipt returnToQueue(String actor,UUID school,UUID id,long expected) {
        schools.scope(school);
        requireRecoveryAuthority(actor,school,null);
        // Same module -> exact ticket order as claim, cancellation, resolve and message append.
        SchoolModuleService.lock(db,school,"helpdesk",true);
        requireRecoveryAuthority(actor,school,null);
        var selected=exact(db.sql("select state,revision,assigned_subject"+TICKET+" and id=:id for update"),school,id)
            .query(HelpdeskTicketState.class).optional();
        requireRecoveryAuthority(actor,school,null);
        var item=selected.orElseThrow(HelpdeskService::notFound);
        if(item.revision()!=expected||!item.state().equals("IN_PROGRESS")||item.assignedSubject()==null||
            item.revision()>MAX_RECOVERY_REVISION) throw conflict();
        String prior=item.assignedSubject();
        requireRecoveryAuthority(actor,school,prior);
        var result=exact(db.sql("""
            update helpdesk_ticket set state='OPEN',assigned_subject=null,revision=revision+1
            where school_id=:school and id=:id and state='IN_PROGRESS' and revision=:revision
              and assigned_subject=:previous
            returning id,state,revision
            """),school,id).param("revision",expected).param("previous",prior)
            .query(HelpdeskRecoveryReceipt.class).optional().orElseThrow(HelpdeskService::conflict);
        requireRecoveryAuthority(actor,school,prior);
        audit(actor,school,id,"helpdesk.ticket.requeued");
        requireRecoveryAuthority(actor,school,prior);
        var saved=exact(db.sql("select state,revision,assigned_subject"+TICKET+" and id=:id"),school,id)
            .query(HelpdeskTicketState.class).optional();
        requireRecoveryAuthority(actor,school,prior);
        var receipt=new HelpdeskRecoveryReceipt(id,"OPEN",expected+1);
        if(!receipt.equals(result)||saved.isEmpty()||!saved.get().equals(new HelpdeskTicketState("OPEN",expected+1,null)))
            throw conflict();
        return receipt;
    }

    private record RecoveryAuthority(boolean canRecover,boolean priorCanManage){}
    private void requireRecoveryAuthority(String actor,UUID school,String prior) {
        // Both current rights must be evaluated together, including after the
        // action's final audit/readback waits. A restored prior manager is not
        // an orphan. A late denial rolls back the exact transition and audit.
        var authority=db.sql("""
            with permitted as (
                select m.subject,rp.permission from school_membership m
                join school s on s.id=m.school_id and s.active
                join membership_role mr on mr.school_id=m.school_id and mr.subject=m.subject
                join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                join school_module_catalog catalog on catalog.module_key='helpdesk'
                left join school_module_setting setting on setting.school_id=m.school_id and setting.module_key=catalog.module_key
                where m.school_id=:school and m.active and coalesce(setting.enabled,catalog.default_enabled)
                    and m.subject in (:actor,:prior)
                    and rp.permission in ('helpdesk.queue.recover','helpdesk.queue.manage')
            )
            select exists(select 1 from permitted where subject=:actor and permission='helpdesk.queue.recover') as can_recover,
                exists(select 1 from permitted where subject=:prior and permission='helpdesk.queue.manage') as prior_can_manage
            """).param("school",school).param("actor",actor).param("prior",prior,java.sql.Types.VARCHAR)
            .query(RecoveryAuthority.class).single();
        if(!authority.canRecover())throw forbidden();
        if(authority.priorCanManage())throw conflict();
    }

    private static final String OWN_RELEASE_ACTION="helpdesk.ticket.own-claim-released";
    @Transactional(isolation=org.springframework.transaction.annotation.Isolation.READ_COMMITTED)
    HelpdeskOwnClaimReview ownClaimReleaseReview(String actor,UUID school,UUID id){
        module(school);
        schools.require(actor,school,MANAGE);
        // No broader discovery than an exact known ticket currently assigned
        // to this actor. No ticket text or assignee identity is returned.
        var item=exact(db.sql("select state,revision,assigned_subject"+TICKET+" and id=:id and assigned_subject=:actor for share"),school,id)
            .param("actor",actor).query(HelpdeskTicketState.class).optional().orElseThrow(HelpdeskService::notFound);
        schools.require(actor,school,MANAGE);
        if(!item.state().equals("IN_PROGRESS")||item.revision()>MAX_RECOVERY_REVISION)throw conflict();
        return new HelpdeskOwnClaimReview(id,item.revision());
    }
    @Transactional(isolation=org.springframework.transaction.annotation.Isolation.READ_COMMITTED)
    HelpdeskOwnClaimResult releaseOwnClaim(String actor,UUID school,UUID id,long expected){
        if(expected<0||expected>MAX_RECOVERY_REVISION)throw invalid();
        module(school);
        schools.require(actor,school,MANAGE);
        // Existing module -> exact ticket row ordering serializes claim,
        // resolution, orphan recovery, owner cancellation and message append.
        var item=lock(actor,school,id,false);
        schools.require(actor,school,MANAGE);
        UUID event=ownClaimReleaseAuditId(school,actor,id,expected);
        var recorded=ownClaimMarker(school,event);
        if(recorded.isPresent()){
            if(!recorded.get().equals(OWN_RELEASE_ACTION)||item.revision()<expected+1)throw conflict();
            schools.require(actor,school,MANAGE);
            return new HelpdeskOwnClaimResult(false,new HelpdeskOwnClaimReceipt(id,expected,expected+1));
        }
        if(!actor.equals(item.assignedSubject()))throw notFound();
        if(!item.state().equals("IN_PROGRESS")||item.revision()!=expected)throw conflict();
        if(exact(db.sql("""
            update helpdesk_ticket set state='OPEN',assigned_subject=null,revision=revision+1
            where school_id=:school and id=:id and state='IN_PROGRESS' and revision=:expected and assigned_subject=:actor
            """),school,id).param("expected",expected).param("actor",actor).update()!=1)throw conflict();
        // Preserve immutable requester, category, report and message history.
        // A separate deliberate claim by another existing manager is required.
        try{
            db.sql("""
                insert into audit_event(id,school_id,actor_subject,action,resource_id,occurred_at)
                values(:event,:school,:actor,:action,:ticket,clock_timestamp())
                """).param("event",event).param("school",school).param("actor",actor).param("action",OWN_RELEASE_ACTION)
                .param("ticket",id).update();
        }catch(org.springframework.dao.DuplicateKeyException collision){throw conflict();}
        // A late audit unique/FK wait may have outlived the caller's grant.
        // Reprove after all mutations so any denial rolls back both rows.
        schools.require(actor,school,MANAGE);
        return new HelpdeskOwnClaimResult(true,new HelpdeskOwnClaimReceipt(id,expected,expected+1));
    }
    @Transactional(isolation=org.springframework.transaction.annotation.Isolation.READ_COMMITTED)
    HelpdeskOwnClaimReceipt ownClaimReleaseReceipt(String actor,UUID school,UUID id,long expected){
        if(expected<0||expected>MAX_RECOVERY_REVISION)throw invalid();
        module(school);
        schools.require(actor,school,MANAGE);
        UUID event=ownClaimReleaseAuditId(school,actor,id,expected);
        // V43 redacted audit columns only; no private resource or actor
        // lookup grants. The action ID binds exact school/actor/ticket/revision
        // and records a transition, never the ticket's current state.
        boolean exact=db.sql("""
            select exists(select 1 from audit_event a join helpdesk_ticket t on t.school_id=a.school_id and t.id=:ticket
                where a.school_id=:school and a.id=:event and a.action=:action and t.revision>=:after)
            """).param("ticket",id).param("school",school).param("event",event).param("action",OWN_RELEASE_ACTION)
            .param("after",expected+1).query(Boolean.class).single();
        schools.require(actor,school,MANAGE);
        if(!exact)throw notFound();
        return new HelpdeskOwnClaimReceipt(id,expected,expected+1);
    }
    private Optional<String> ownClaimMarker(UUID school,UUID event){
        return db.sql("select action from audit_event where school_id=:school and id=:event")
            .param("school",school).param("event",event).query(String.class).optional();
    }
    private static UUID ownClaimReleaseAuditId(UUID school,String actor,UUID ticket,long revision){
        try(var bytes=new ByteArrayOutputStream();var out=new DataOutputStream(bytes)){
            out.writeUTF("eduverse-helpdesk-own-claim-release-v1");out.writeUTF(school.toString());
            out.writeUTF(actor);out.writeUTF(ticket.toString());out.writeLong(revision);out.flush();
            byte[] digest=MessageDigest.getInstance("SHA-256").digest(bytes.toByteArray());
            digest[6]=(byte)((digest[6]&15)|128);digest[8]=(byte)((digest[8]&63)|128);
            var b=ByteBuffer.wrap(digest);return new UUID(b.getLong(),b.getLong());
        }catch(IOException|java.security.NoSuchAlgorithmException impossible){throw new IllegalStateException(impossible);}
    }
    private boolean orphaned(UUID school,HelpdeskTicketState ticket) {
        return ticket.state().equals("IN_PROGRESS")&&ticket.assignedSubject()!=null
            &&ticket.revision()<=MAX_RECOVERY_REVISION&&!schools.hasPermission(ticket.assignedSubject(),school,MANAGE);
    }

    private Optional<MemberHelpdeskTicket> replay(String actor,UUID school,OpenHelpdeskTicket input,String title,String body) {
        if(input.operationId()==null) return Optional.empty();
        var prior=db.sql("""
            select id,(category_id=:category and title=:title and body=:body) as matches
            from helpdesk_ticket where school_id=:school and creator_subject=:actor and operation_id=:operation
            """).param("school",school).param("actor",actor).param("operation",input.operationId())
            .param("category",input.categoryId()).param("title",title).param("body",body).query(HelpdeskReplay.class).optional();
        if(prior.isEmpty()) return Optional.empty();
        if(!prior.get().matches()) throw conflict();
        return Optional.of(ownItem(actor,school,prior.get().id()));
    }
    private HelpdeskTicketState lock(String actor,UUID school,UUID id,boolean owner) {
        var q=exact(db.sql("select state,revision,assigned_subject"+TICKET+" and id=:id"+(owner?OWNER:"")+" for update"),school,id);
        if(owner)q.param("actor",actor);
        return q.query(HelpdeskTicketState.class).optional().orElseThrow(HelpdeskService::notFound);
    }
    private MemberHelpdeskTicket ownItem(String actor,UUID school,UUID id) {
        return exact(db.sql("select "+TICKET_FIELDS+TICKET+" and id=:id"+OWNER),school,id).param("actor",actor)
            .query(MemberHelpdeskTicket.class).optional().orElseThrow(HelpdeskService::notFound);
    }
    private StaffHelpdeskTicket staffItem(String actor,UUID school,UUID id) {
        return exact(db.sql("select "+STAFF_FIELDS+TICKET+" and id=:id"),school,id).param("actor",actor)
            .query(StaffHelpdeskTicket.class).optional().orElseThrow(HelpdeskService::notFound);
    }
    private HelpdeskActionReceipt actionReceipt(String actor,UUID school,UUID id) {
        // Queue management is independent of read. A write receipt must never
        // reveal the ticket body or resolution to a manage-only role.
        return exact(db.sql("select id,state,revision,coalesce(assigned_subject=:actor,false) as assigned_to_me"
            +TICKET+" and id=:id"),school,id).param("actor",actor).query(HelpdeskActionReceipt.class).single();
    }
    private JdbcClient.StatementSpec page(String sql,UUID school,int limit,UUID after) {
        var q=db.sql(sql+(after==null?"":" and id>:after")+" order by id limit :limit").param("school",school).param("limit",limit);
        if(after!=null)q.param("after",after);
        return q;
    }
    private static JdbcClient.StatementSpec exact(JdbcClient.StatementSpec q,UUID school,UUID id) {
        return q.param("school",school).param("id",id);
    }
    private void member(String actor,UUID school) {
        if(!db.sql("""
            select exists(select 1 from school_membership m join school s on s.id=m.school_id and s.active
            where m.school_id=:school and m.subject=:actor and m.active)
            """).param("school",school).param("actor",actor).query(Boolean.class).single()) throw forbidden();
    }
    private void module(UUID school) {
        lockModule(school);
        if(!enabled(school)) throw forbidden();
    }
    private void lockModule(UUID school) {
        schools.scope(school);
        SchoolModuleService.lock(db,school,"helpdesk",true);
    }
    private boolean enabled(UUID school) {
        return db.sql("""
            select coalesce(s.enabled,c.default_enabled) from school_module_catalog c left join school_module_setting s
              on s.school_id=:school and s.module_key=c.module_key where c.module_key='helpdesk'
            """).param("school",school).query(Boolean.class).single();
    }
    private static String canonical(String input) {
        var value=input.strip();
        if(!value.matches("[A-Za-z0-9][A-Za-z0-9_-]{0,31}")) throw invalid();
        return value.toUpperCase(Locale.ROOT);
    }
    private static String plain(String input,boolean multiline) {
        String value=multiline?input.replace("\r\n","\n"):input;
        if(value.strip().isEmpty()||value.codePoints().anyMatch(c->Character.isISOControl(c)&&!(multiline&&(c=='\n'||c=='\t'))))
            throw invalid();
        return value.strip();
    }
    private void audit(String actor,UUID school,UUID id,String action) {
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,occurred_at)
            values(:audit,:school,:actor,:action,:id,clock_timestamp())
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor)
            .param("id",id).param("action",action).update();
    }
    private static ResponseStatusException conflict() { return new ResponseStatusException(HttpStatus.CONFLICT); }
    private static ResponseStatusException forbidden() { return new ResponseStatusException(HttpStatus.FORBIDDEN); }
    private static ResponseStatusException invalid() { return new ResponseStatusException(HttpStatus.BAD_REQUEST); }
    private static ResponseStatusException notFound() { return new ResponseStatusException(HttpStatus.NOT_FOUND); }
}
