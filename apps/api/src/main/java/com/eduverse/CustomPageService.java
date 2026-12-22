package com.eduverse;

import com.fasterxml.jackson.annotation.JsonInclude;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.io.ByteArrayOutputStream;
import java.io.DataOutputStream;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.List;
import java.util.UUID;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Isolation;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

record CustomPageScope(UUID school,String pageKey){}
enum CustomPageChange { PUBLISH, WITHDRAW }
@JsonInclude(JsonInclude.Include.ALWAYS)
record CustomPageDraftView(UUID schoolId,String pageKey,long revision,CustomPageDocument document){}
@JsonInclude(JsonInclude.Include.ALWAYS)
record CustomPagePublicationView(UUID schoolId,String pageKey,long publicationRevision,Long publishedDraftRevision,
        CustomPageDocument publishedDocument,Long draftRevision,CustomPageDocument draftDocument,boolean canPublish,boolean canWithdraw){}
@JsonInclude(JsonInclude.Include.ALWAYS)
record CustomPagePublicationReview(UUID schoolId,String pageKey,CustomPageChange action,long expectedPublicationRevision,
        long expectedDraftRevision,CustomPageDocument document,UUID eventId){}
record CustomPagePublicationReceipt(UUID schoolId,String pageKey,long recordedPublicationRevision,
        long recordedDraftRevision,CustomPageChange recordedAction,UUID eventId){}
record CustomPagePublicationResult(boolean created,CustomPagePublicationReceipt receipt){}
record CustomPublicPageView(String slug,String pageKey,int schemaVersion,String title,List<CustomPageBlock> blocks){}

@Service
class CustomPageService {
    static final String DRAFT="website.custom-pages.draft",PUBLISH="website.custom-pages.publish";
    private static final String DRAFTED="website.custom-page.drafted",PUBLISHED="website.custom-page.published",
        WITHDRAWN="website.custom-page.withdrawn";
    @Value("${eduverse.website.custom-pages.enabled:false}") private boolean enabled;
    @Value("${eduverse.website.custom-pages.public-enabled:false}") private boolean publicEnabled;
    private final JdbcClient db;
    private final SchoolService schools;
    private final ObjectMapper json;
    CustomPageService(JdbcClient db,SchoolService schools,ObjectMapper json){this.db=db;this.schools=schools;this.json=json;}
    private record Draft(UUID id,long revision,String authorSubject,String raw){}
    private record Event(UUID id,long revision,Long predecessorRevision,String changeKind,long reviewedDraftRevision,
        String reviewedAuthorSubject,String reviewerSubject){}
    private record Basis(boolean publicBrand,Draft draft,Event event){}
    private static final String EVENTS="""
        select id,revision,predecessor_revision,change_kind,reviewed_draft_revision,reviewed_author_subject,reviewer_subject
        from school_custom_page_publication where school_id=:school and page_key=:page
        """;

    @Transactional(isolation=Isolation.READ_COMMITTED)
    CustomPageDraftView draft(String actor,CustomPageScope scope){
        boolean brand=open(actor,scope,DRAFT);
        var row=latestDraft(scope);
        var view=draftView(scope,row);
        if(!java.util.Objects.equals(row,latestDraft(scope)))throw conflict();
        reprove(actor,scope,DRAFT,brand);
        return view;
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    CustomPageDraftView save(String actor,CustomPageScope scope,CustomPageDraftInput input){
        boolean brand=open(actor,scope,DRAFT);
        if(!scope.pageKey().equals(input.pageKey())||input.expectedRevision()<0||input.expectedRevision()>=CustomPageInput.MAX_REVISION)
            throw new CustomPageInput.Invalid();
        String document=canonical(input.document());
        var prior=latestDraft(scope);
        long revision=prior==null?0:prior.revision();
        if(revision!=input.expectedRevision())throw conflict();
        if(prior==null){
            long keys=db.sql("select count(distinct page_key) from school_custom_page_draft where school_id=:school")
                .param("school",scope.school()).query(Long.class).single();
            if(keys>=CustomPageInput.MAX_PAGES)throw conflict();
        }else if(stored(prior.raw(),false).equals(input.document()))throw conflict();
        long next=revision+1;UUID id=UUID.randomUUID();
        db.sql("""
            insert into school_custom_page_draft(school_id,page_key,revision,predecessor_revision,id,author_subject,document)
            values(:school,:page,:revision,:prior,:id,:actor,cast(:document as jsonb))
            """).param("school",scope.school()).param("page",scope.pageKey()).param("revision",next)
            .param("prior",revision==0?null:revision,java.sql.Types.BIGINT).param("id",id)
            .param("actor",actor).param("document",document).update();
        reprove(actor,scope,DRAFT,brand);
        audit(actor,scope,UUID.randomUUID(),DRAFTED,id);
        var recorded=latestDraft(scope);
        if(recorded==null||!recorded.id().equals(id)||recorded.revision()!=next||!recorded.authorSubject().equals(actor)||
            !stored(recorded.raw(),false).equals(input.document()))throw conflict();
        reprove(actor,scope,DRAFT,brand);
        return draftView(scope,recorded);
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    CustomPagePublicationView publication(String actor,CustomPageScope scope){
        boolean brand=open(actor,scope,PUBLISH);
        var basis=basis(scope,brand);
        var published=published(scope,basis.event());
        var publishedBody=published==null?null:safePreview(published.raw());
        var draftBody=basis.draft()==null?null:safePreview(basis.draft().raw());
        var view=new CustomPagePublicationView(scope.school(),scope.pageKey(),revision(basis.event()),
            published==null?null:published.revision(),publishedBody,
            basis.draft()==null?null:basis.draft().revision(),draftBody,
            draftBody!=null&&canPublish(actor,basis),published!=null);
        requireSame(actor,scope,basis);
        return view;
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    CustomPagePublicationReview review(String actor,CustomPageScope scope,CustomPageChange action){
        boolean brand=open(actor,scope,PUBLISH);
        var basis=basis(scope,brand);
        var selected=selected(actor,scope,basis,action);
        var input=new CustomPagePublicationInput(revision(basis.event()),selected.revision());
        var result=new CustomPagePublicationReview(scope.school(),scope.pageKey(),action,input.expectedPublicationRevision(),
            input.expectedDraftRevision(),action==CustomPageChange.PUBLISH?stored(selected.raw(),false):safePreview(selected.raw()),eventId(actor,scope,action,input));
        requireSame(actor,scope,basis);
        return result;
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    CustomPagePublicationResult change(String actor,CustomPageScope scope,CustomPageChange action,CustomPagePublicationInput input,UUID reviewedEvent){
        boolean brand=open(actor,scope,PUBLISH);
        validate(input);
        UUID id=eventId(actor,scope,action,input),marker=markerId(actor,scope,action,input);
        if(!id.equals(reviewedEvent))throw conflict();
        var prior=eventById(scope,id);var priorAudit=auditAction(scope,marker);
        if(prior!=null||priorAudit!=null){
            if(prior==null||priorAudit==null)throw conflict();
            return new CustomPagePublicationResult(false,recorded(actor,scope,action,input,prior,priorAudit,brand));
        }
        var basis=basis(scope,brand);
        if(revision(basis.event())!=input.expectedPublicationRevision())throw conflict();
        var selected=selected(actor,scope,basis,action);
        if(selected.revision()!=input.expectedDraftRevision())throw conflict();
        var predecessor=basis.event();
        long next=input.expectedPublicationRevision()+1;
        db.sql("""
            insert into school_custom_page_publication(school_id,page_key,revision,predecessor_revision,predecessor_kind,
                predecessor_draft_revision,id,change_kind,reviewed_draft_revision,reviewed_author_subject,reviewer_subject)
            values(:school,:page,:revision,:prior,:prior_kind,:prior_draft,:id,:kind,:selected,:author,:reviewer)
            """).param("school",scope.school()).param("page",scope.pageKey()).param("revision",next)
            .param("prior",predecessor==null?null:predecessor.revision(),java.sql.Types.BIGINT)
            .param("prior_kind",predecessor==null?null:predecessor.changeKind(),java.sql.Types.VARCHAR)
            .param("prior_draft",predecessor==null?null:predecessor.reviewedDraftRevision(),java.sql.Types.BIGINT)
            .param("id",id).param("kind",action.name()).param("selected",selected.revision())
            .param("author",selected.authorSubject()).param("reviewer",actor).update();
        reprove(actor,scope,PUBLISH,brand);
        audit(actor,scope,marker,auditName(action),id);
        var saved=eventById(scope,id);
        if(saved==null||!saved.equals(latestEvent(scope))||!java.util.Objects.equals(basis.draft(),latestDraft(scope))||
            !selected.equals(draftRevision(scope,selected.revision())))throw conflict();
        return new CustomPagePublicationResult(true,recorded(actor,scope,action,input,saved,auditAction(scope,marker),brand));
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    CustomPagePublicationReceipt receipt(String actor,CustomPageScope scope,CustomPageChange action,CustomPagePublicationInput input,UUID event){
        boolean brand=open(actor,scope,PUBLISH);
        validate(input);
        if(!eventId(actor,scope,action,input).equals(event))throw notFound();
        var row=eventById(scope,event);var marker=auditAction(scope,markerId(actor,scope,action,input));
        if(row==null&&marker==null)throw notFound();
        if(row==null||marker==null)throw conflict();
        return recorded(actor,scope,action,input,row,marker,brand);
    }

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    CustomPublicPageView publicPage(String slug,String page){
        if(!enabled||!publicEnabled)throw notFound();
        // Invalid/reserved public keys and malformed slugs are indistinguishable
        // from absent exact pages; private key validation remains 400.
        try{
            CustomPageInput.pageKey(page);
            CustomPageInput.linkPath(slug,CustomPageLinkTarget.HOME);
        }catch(CustomPageInput.Invalid malformed){throw notFound();}
        UUID school=db.sql("select id from school where slug=:slug and active and public_enabled")
            .param("slug",slug).query(UUID.class).optional().orElseThrow(CustomPageService::notFound);
        schools.scope(school);
        String document=db.sql("""
            select d.document::text from school s
            join school_module_catalog c on c.module_key='website'
            left join school_module_setting pref on pref.school_id=s.id and pref.module_key=c.module_key
            join lateral (select change_kind,reviewed_draft_revision,reviewed_author_subject from school_custom_page_publication
                where school_id=s.id and page_key=:page order by revision desc limit 1) e on true
            join school_custom_page_draft d on d.school_id=s.id and d.page_key=:page and d.revision=e.reviewed_draft_revision
                and d.author_subject=e.reviewed_author_subject
            where s.id=:school and s.slug=:slug and s.active and s.public_enabled and coalesce(pref.enabled,c.default_enabled,false)
                and e.change_kind='PUBLISH'
            """).param("school",school).param("slug",slug).param("page",page).query(String.class).optional()
            .orElseThrow(CustomPageService::notFound);
        var body=stored(document,true);
        return new CustomPublicPageView(slug,page,body.schemaVersion(),body.title(),body.blocks());
    }

    private static void validate(CustomPagePublicationInput input){
        if(input.expectedPublicationRevision()<0||input.expectedPublicationRevision()>=CustomPageInput.MAX_REVISION||
           input.expectedDraftRevision()<1||input.expectedDraftRevision()>CustomPageInput.MAX_REVISION)throw new CustomPageInput.Invalid();
    }
    private boolean open(String actor,CustomPageScope scope,String permission){
        if(!enabled)throw notFound();
        CustomPageInput.pageKey(scope.pageKey());
        if(actor==null||actor.isBlank()||actor.length()>255||actor.codePoints().anyMatch(cp->cp==0||Character.getType(cp)==Character.SURROGATE))
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED);
        authority(actor,scope,permission);
        db.sql("select 1 from (select pg_advisory_xact_lock_shared(hashtextextended(:key,0))) as role_lock")
            .param("key","roles:"+scope.school()).query(Integer.class).single();
        SchoolModuleService.lock(db,scope.school(),"website",true);
        db.sql("select 1 from (select pg_advisory_xact_lock(hashtextextended(:key,0))) as custom_page_lock")
            .param("key","eduverse:custom-pages:"+scope.school()).query(Integer.class).single();
        db.sql("select id from school where id=:school and active for share").param("school",scope.school())
            .query(UUID.class).optional().orElseThrow(CustomPageService::forbidden);
        return authority(actor,scope,permission);
    }
    private boolean authority(String actor,CustomPageScope scope,String permission){
        schools.scope(scope.school());
        return db.sql("""
            select s.public_enabled from school s
            join school_membership m on m.school_id=s.id and m.subject=:actor and m.active
            join school_module_catalog c on c.module_key='website'
            left join school_module_setting pref on pref.school_id=s.id and pref.module_key=c.module_key
            where s.id=:school and s.active and coalesce(pref.enabled,c.default_enabled,false)
            and exists(select 1 from membership_role mr join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                where mr.school_id=m.school_id and mr.subject=m.subject and rp.permission=:permission)
            """).param("school",scope.school()).param("actor",actor).param("permission",permission)
            .query(Boolean.class).optional().orElseThrow(CustomPageService::forbidden);
    }
    private void reprove(String actor,CustomPageScope scope,String permission,boolean brand){
        if(authority(actor,scope,permission)!=brand)throw conflict();
    }
    private Basis basis(CustomPageScope scope,boolean brand){return new Basis(brand,latestDraft(scope),latestEvent(scope));}
    private void requireSame(String actor,CustomPageScope scope,Basis basis){
        if(!basis.equals(basis(scope,basis.publicBrand())))throw conflict();
        reprove(actor,scope,PUBLISH,basis.publicBrand());
    }
    private Draft latestDraft(CustomPageScope scope){
        return db.sql("""
            select id,revision,author_subject,document::text as raw from school_custom_page_draft
            where school_id=:school and page_key=:page order by revision desc limit 1
            """).param("school",scope.school()).param("page",scope.pageKey()).query(Draft.class).optional().orElse(null);
    }
    private Draft draftRevision(CustomPageScope scope,long revision){
        return db.sql("""
            select id,revision,author_subject,document::text as raw from school_custom_page_draft
            where school_id=:school and page_key=:page and revision=:revision
            """).param("school",scope.school()).param("page",scope.pageKey()).param("revision",revision)
            .query(Draft.class).optional().orElseThrow(CustomPageService::conflict);
    }
    private Event latestEvent(CustomPageScope scope){
        return db.sql(EVENTS+" order by revision desc limit 1").param("school",scope.school()).param("page",scope.pageKey())
            .query(Event.class).optional().orElse(null);
    }
    private Event eventById(CustomPageScope scope,UUID id){
        return db.sql(EVENTS+" and id=:id").param("school",scope.school()).param("page",scope.pageKey()).param("id",id)
            .query(Event.class).optional().orElse(null);
    }
    private static long revision(Event e){return e==null?0:e.revision();}
    private Draft published(CustomPageScope scope,Event e){
        if(e==null||!e.changeKind().equals(CustomPageChange.PUBLISH.name()))return null;
        var draft=draftRevision(scope,e.reviewedDraftRevision());
        if(!draft.authorSubject().equals(e.reviewedAuthorSubject())||e.reviewerSubject().equals(draft.authorSubject()))throw conflict();
        return draft;
    }
    private static boolean canPublish(String actor,Basis b){
        if(!b.publicBrand()||b.draft()==null||actor.equals(b.draft().authorSubject()))return false;
        return b.event()==null||(b.event().changeKind().equals(CustomPageChange.PUBLISH.name())?
            b.draft().revision()>b.event().reviewedDraftRevision():b.draft().revision()>=b.event().reviewedDraftRevision());
    }
    private Draft selected(String actor,CustomPageScope scope,Basis b,CustomPageChange action){
        if(revision(b.event())>=CustomPageInput.MAX_REVISION)throw conflict();
        if(action==CustomPageChange.PUBLISH){
            if(!canPublish(actor,b))throw conflict();
            stored(b.draft().raw(),false);
            return b.draft();
        }
        var published=published(scope,b.event());
        if(published==null)throw conflict();
        // A formerly published malformed document may still be withdrawn
        // for safety. Review/receipt never disclose its raw content.
        return published;
    }
    private CustomPageDraftView draftView(CustomPageScope scope,Draft row){
        return new CustomPageDraftView(scope.school(),scope.pageKey(),row==null?0:row.revision(),row==null?null:stored(row.raw(),false));
    }
    private String canonical(CustomPageDocument document){
        try{
            byte[] bytes=json.writeValueAsBytes(document);
            if(!CustomPageInput.stored(bytes).equals(document))throw new CustomPageInput.Invalid();
            String raw=new String(bytes,StandardCharsets.UTF_8);
            if(db.sql("select octet_length(cast(:document as jsonb)::text)").param("document",raw).query(Integer.class).single()>CustomPageInput.MAX_BYTES)
                throw new CustomPageInput.TooLarge();
            return raw;
        }catch(IOException malformed){throw new CustomPageInput.Invalid();}
    }
    private CustomPageDocument stored(String raw,boolean anonymous){
        try{
            var document=CustomPageInput.stored(raw.getBytes(StandardCharsets.UTF_8));
            JsonNode canonical=json.valueToTree(document);
            if(!canonical.equals(json.readTree(raw)))throw new CustomPageInput.Invalid();
            return document;
        }catch(IOException|CustomPageInput.Invalid|CustomPageInput.TooLarge malformed){
            if(anonymous)throw notFound();
            throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE);
        }
    }
    private CustomPageDocument safePreview(String raw){
        try{return stored(raw,false);}catch(ResponseStatusException unavailable){return null;}
    }
    private CustomPagePublicationReceipt recorded(String actor,CustomPageScope scope,CustomPageChange action,
            CustomPagePublicationInput input,Event row,String marker,boolean brand){
        long expected=input.expectedPublicationRevision();
        if(!row.id().equals(eventId(actor,scope,action,input))||!row.reviewerSubject().equals(actor)||!row.changeKind().equals(action.name())||
            row.revision()!=expected+1||!java.util.Objects.equals(row.predecessorRevision(),expected==0?null:expected)||
            row.reviewedDraftRevision()!=input.expectedDraftRevision()||!auditName(action).equals(marker))throw conflict();
        var selected=draftRevision(scope,row.reviewedDraftRevision());
        if(!selected.authorSubject().equals(row.reviewedAuthorSubject())||
            (action==CustomPageChange.PUBLISH&&actor.equals(selected.authorSubject())))throw conflict();
        if(action==CustomPageChange.PUBLISH)stored(selected.raw(),false);
        if(!row.equals(eventById(scope,row.id()))||!selected.equals(draftRevision(scope,selected.revision()))||
            !auditName(action).equals(auditAction(scope,markerId(actor,scope,action,input))))throw conflict();
        reprove(actor,scope,PUBLISH,brand);
        return new CustomPagePublicationReceipt(scope.school(),scope.pageKey(),row.revision(),row.reviewedDraftRevision(),action,row.id());
    }
    private String auditAction(CustomPageScope scope,UUID id){
        // V43 redacted audit SELECT only. Deterministic marker binds exact
        // scope/issuer/action/revision, not typed authored content.
        return db.sql("select action from audit_event where school_id=:school and id=:id").param("school",scope.school())
            .param("id",id).query(String.class).optional().orElse(null);
    }
    private void audit(String actor,CustomPageScope scope,UUID id,String action,UUID resource){
        db.sql("insert into audit_event(id,school_id,actor_subject,action,resource_id) values(:id,:school,:actor,:action,:resource)")
            .param("id",id).param("school",scope.school()).param("actor",actor).param("action",action).param("resource",resource).update();
    }
    private static String auditName(CustomPageChange change){return change==CustomPageChange.PUBLISH?PUBLISHED:WITHDRAWN;}
    static UUID eventId(String actor,CustomPageScope scope,CustomPageChange change,CustomPagePublicationInput input){
        return derived("event",actor,scope,change,input);
    }
    static UUID markerId(String actor,CustomPageScope scope,CustomPageChange change,CustomPagePublicationInput input){
        return derived("audit",actor,scope,change,input);
    }
    private static UUID derived(String kind,String actor,CustomPageScope scope,CustomPageChange change,CustomPagePublicationInput input){
        try{
            var bytes=new ByteArrayOutputStream();
            try(var out=new DataOutputStream(bytes)){
                for(String field:List.of("eduverse-custom-public-page-"+kind+"-v1",actor,scope.school().toString(),scope.pageKey(),change.name())){
                    byte[] raw=field.getBytes(StandardCharsets.UTF_8);out.writeInt(raw.length);out.write(raw);
                }
                out.writeLong(input.expectedPublicationRevision());out.writeLong(input.expectedDraftRevision());
            }
            byte[] d=MessageDigest.getInstance("SHA-256").digest(bytes.toByteArray());
            d[6]=(byte)((d[6]&15)|128);d[8]=(byte)((d[8]&63)|128);
            var b=ByteBuffer.wrap(d);return new UUID(b.getLong(),b.getLong());
        }catch(IOException|java.security.NoSuchAlgorithmException impossible){throw new IllegalStateException(impossible);}
    }
    private static ResponseStatusException forbidden(){return new ResponseStatusException(HttpStatus.FORBIDDEN);}
    private static ResponseStatusException conflict(){return new ResponseStatusException(HttpStatus.CONFLICT);}
    private static ResponseStatusException notFound(){return new ResponseStatusException(HttpStatus.NOT_FOUND);}
}
