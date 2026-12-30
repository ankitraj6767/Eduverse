package com.eduverse;

import com.fasterxml.jackson.annotation.JsonInclude;
import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.core.type.TypeReference;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import com.fasterxml.jackson.databind.node.JsonNodeFactory;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;
import java.io.IOException;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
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
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/v1")
class SchoolHomepageSnapshots {
    private static final String STAFF="/schools/{school}/website/homepage";
    private final SchoolHomepageService service;
    SchoolHomepageSnapshots(SchoolHomepageService service){this.service=service;}

    @GetMapping("/public/schools/{slug}/homepage")
    ResponseEntity<PublicHomepageSnapshot> publicHomepage(
        @PathVariable @Pattern(regexp="[a-z0-9]+(-[a-z0-9]+)*") @Size(max=63) String slug){
        return ok(service.publicHomepage(slug));
    }
    @GetMapping(STAFF+"/capabilities")
    ResponseEntity<HomepageCapability> capabilities(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school){
        return ok(service.capability(SchoolDirectory.subject(jwt),school));
    }
    @GetMapping(STAFF)
    ResponseEntity<HomepageWorkspace> workspace(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school){
        return ok(service.workspace(SchoolDirectory.subject(jwt),school));
    }
    @PutMapping(STAFF+"/draft")
    ResponseEntity<HomepageReceipt> save(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@RequestBody HomepageInput input){
        input.exact("blocks","expectedRevision");
        return ok(service.save(SchoolDirectory.subject(jwt),school,input.blocks(),input.revision()));
    }
    @PutMapping(STAFF+"/publish")
    ResponseEntity<HomepageReceipt> publish(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@RequestBody HomepageInput input){
        input.exact("snapshotId","expectedRevision");
        return ok(service.change(SchoolDirectory.subject(jwt),school,input.snapshotId(),input.revision(),true));
    }
    @PutMapping(STAFF+"/withdraw")
    ResponseEntity<HomepageReceipt> withdraw(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@RequestBody HomepageInput input){
        input.exact("snapshotId","expectedRevision");
        return ok(service.change(SchoolDirectory.subject(jwt),school,input.snapshotId(),input.revision(),false));
    }
    private static <T> ResponseEntity<T> ok(T data){return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(data);}
}

@JsonInclude(JsonInclude.Include.NON_NULL)
record HomepageBlock(String kind,String heading,String body,List<HomepageFaq> entries) {}
record HomepageFaq(String question,String answer) {}
record HomepageCapability(boolean enabled) {}
record PublicHomepageSnapshot(String slug,List<HomepageBlock> blocks) {}
record HomepageSnapshot(UUID id,List<HomepageBlock> blocks) {}
@JsonInclude(JsonInclude.Include.ALWAYS)
record HomepageWorkspace(long revision,HomepageSnapshot draft,HomepageSnapshot published,boolean canDraft,boolean canPublish,boolean canWithdraw) {}
@JsonInclude(JsonInclude.Include.ALWAYS)
record HomepageReceipt(long revision,UUID snapshotId) {}
record HomepagePointer(long revision,UUID draftId,UUID publishedId) {}
record HomepageWorkspaceRow(long revision,UUID draftId,UUID publishedId,String authorSubject,String draftBlocks,String publicBlocks) {}
record HomepageReady(String authorSubject,int blockCount) {}
record HomepageReadBasis(boolean draft,boolean publish,boolean publicBrand) {}

@JsonDeserialize(using=HomepageInput.Decoder.class)
record HomepageInput(JsonNode root) {
    // Blocks are plain text, not URL, contact/link, markup, or embedding containers.
    // The browser may derive a same-slug admissions route separately.
    private static final java.util.regex.Pattern LINK=java.util.regex.Pattern.compile(
        "(?i)(?:[a-z][a-z0-9+.-]*:\\s*//|(?:javascript|data|mailto|tel|sms|http|https):|\\bwww\\.|"
        +"(?<!:)/{2}\\s*[a-z0-9]|"
        +"\\b[a-z0-9-]+(?:\\.[a-z0-9-]+)*\\.(?:[a-z]{2,24}|xn--[a-z0-9-]+)(?:\\b|/)|"
        +"[a-z0-9._%+-]+@[a-z0-9.-]+\\.[a-z]{2,})");
    void exact(String...keys){exact(root,keys);}
    private static void exact(JsonNode node,String...keys){
        var names=new HashSet<String>();node.fieldNames().forEachRemaining(names::add);
        if(!node.isObject()||!names.equals(Set.of(keys)))throw SchoolHomepageService.invalid();
    }
    long revision(){
        var node=root.get("expectedRevision");
        if(node==null||!node.isIntegralNumber()||!node.canConvertToLong()||node.longValue()<0||node.longValue()>9_007_199_254_740_990L)
            throw SchoolHomepageService.invalid();
        return node.longValue();
    }
    UUID snapshotId(){
        var raw=text(root.get("snapshotId"),36);
        if(!raw.matches("[a-fA-F0-9]{8}(?:-[a-fA-F0-9]{4}){3}-[a-fA-F0-9]{12}"))throw SchoolHomepageService.invalid();
        return UUID.fromString(raw);
    }
    List<HomepageBlock> blocks(){
        var list=root.get("blocks");
        if(list==null||!list.isArray()||list.size()>3)throw SchoolHomepageService.invalid();
        var seen=new HashSet<String>();var result=new ArrayList<HomepageBlock>();
        for(var node:list){
            var kind=text(node.get("kind"),10);
            if(!seen.add(kind))throw SchoolHomepageService.invalid();
            var title=plain(node.get("heading"),100);
            switch(kind){
                case "ABOUT","ADMISSIONS" -> {
                    exact(node,"kind","heading","body");
                    result.add(new HomepageBlock(kind,title,plain(node.get("body"),600),null));
                }
                case "FAQ" -> {
                    exact(node,"kind","heading","entries");
                    var entries=node.get("entries");
                    if(!entries.isArray()||entries.isEmpty()||entries.size()>6)throw SchoolHomepageService.invalid();
                    var faq=new ArrayList<HomepageFaq>();
                    for(var entry:entries) {
                        exact(entry,"question","answer");
                        faq.add(new HomepageFaq(plain(entry.get("question"),120),plain(entry.get("answer"),400)));
                    }
                    result.add(new HomepageBlock(kind,title,null,List.copyOf(faq)));
                }
                default -> throw SchoolHomepageService.invalid();
            }
        }
        return List.copyOf(result);
    }
    private static String text(JsonNode node,int max) {
        if(node==null||!node.isTextual())throw SchoolHomepageService.invalid();
        var value=node.textValue();
        if(value.isBlank()||value.length()>max)throw SchoolHomepageService.invalid();
        return value.strip();
    }
    private static String plain(JsonNode node,int max) {
        var value=text(node,max);
        if(node.textValue().codePoints().anyMatch(c->Character.isISOControl(c)||c=='<'||c=='>'||
             Character.getType(c)==Character.FORMAT||Character.getType(c)==Character.LINE_SEPARATOR||Character.getType(c)==Character.PARAGRAPH_SEPARATOR)
             ||LINK.matcher(value).find())throw SchoolHomepageService.invalid();
        return value;
    }
    static class Decoder extends JsonDeserializer<HomepageInput> {
        @Override public HomepageInput deserialize(JsonParser p,DeserializationContext ctx)throws IOException {
            if(!p.isExpectedStartObjectToken())return invalid(ctx);
            return new HomepageInput(value(p,ctx,0,new int[]{0}));
        }
        private static JsonNode value(JsonParser p,DeserializationContext ctx,int depth,int[] count)throws IOException {
            if(depth>5||++count[0]>55||p.currentToken()==null)return invalid(ctx);
            var nodes=JsonNodeFactory.instance;
            return switch(p.currentToken()) {
                case START_OBJECT -> {
                    var obj=nodes.objectNode();
                    while(p.nextToken()==JsonToken.FIELD_NAME){
                        var name=p.currentName();
                        if(obj.size()>=3||name.length()>24||obj.has(name))yield invalid(ctx);
                        p.nextToken();obj.set(name,value(p,ctx,depth+1,count));
                    }
                    if(p.currentToken()!=JsonToken.END_OBJECT)yield invalid(ctx);
                    yield obj;
                }
                case START_ARRAY -> {
                    var arr=nodes.arrayNode();
                    while(p.nextToken()!=JsonToken.END_ARRAY) {
                        if(arr.size()>=6)yield invalid(ctx);
                        arr.add(value(p,ctx,depth+1,count));
                    }
                    yield arr;
                }
                case VALUE_STRING -> p.getTextLength()<=600?nodes.textNode(p.getText()):invalid(ctx);
                case VALUE_NUMBER_INT -> p.getTextLength()<=17?nodes.numberNode(p.getBigIntegerValue()):invalid(ctx);
                default -> invalid(ctx);
            };
        }
        private static <T> T invalid(DeserializationContext ctx)throws IOException {
            return ctx.reportInputMismatch(HomepageInput.class,"Expected bounded, exact public homepage fields");
        }
    }
}

@Service
class SchoolHomepageService {
    private static final String MODULE="website", DRAFT="website.homepage.draft", PUBLISH="website.homepage.publish";
    private final JdbcClient db;
    private final SchoolService schools;
    private final ObjectMapper json;
    SchoolHomepageService(JdbcClient db,SchoolService schools,ObjectMapper json){this.db=db;this.schools=schools;this.json=json;}

    @Transactional(readOnly=true)
    PublicHomepageSnapshot publicHomepage(String slug){
        UUID school=db.sql("select id from school where slug=:slug and public_enabled and active").param("slug",slug)
            .query(UUID.class).optional().orElseThrow(SchoolHomepageService::notFound);
        schools.scope(school);
        // Recheck exact active/public branding in the actual projection statement.
        // RLS is scoped to the resolved school; no draft joins or generic resources.
        var stored=db.sql("""
            select coalesce((select c.blocks::text from school_homepage_pointer p join school_homepage_snapshot c
                    on c.school_id=p.school_id and c.id=p.published_id
                join school_module_catalog module on module.module_key='website'
                left join school_module_setting setting on setting.school_id=p.school_id and setting.module_key=module.module_key
                where p.school_id=s.id and coalesce(setting.enabled,module.default_enabled)),'[]')
            from school s where s.id=:school and s.slug=:slug and s.active and s.public_enabled
            """).param("school",school).param("slug",slug).query(String.class).optional().orElseThrow(SchoolHomepageService::notFound);
        return new PublicHomepageSnapshot(slug,decode(stored));
    }
    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    HomepageCapability capability(String actor,UUID school){
        scope(school);
        readBasis(actor,school);
        return new HomepageCapability(true);
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    HomepageWorkspace workspace(String actor,UUID school){
        scope(school);
        readBasis(actor,school);
        var state=db.sql("""
            select p.revision,p.draft_id,p.published_id,d.author_subject,d.blocks::text draft_blocks,c.blocks::text public_blocks
            from school_homepage_pointer p join school_homepage_snapshot d on d.school_id=p.school_id and d.id=p.draft_id
            left join school_homepage_snapshot c on c.school_id=p.school_id and c.id=p.published_id
            where p.school_id=:school
            """).param("school",school).query(HomepageWorkspaceRow.class).optional().orElse(null);
        // The pointer/snapshot relation read may wait. Reobserve exact effective grants
        // together with active school and branding before returning any private fields.
        var basis=readBasis(actor,school);
        if(state==null)return new HomepageWorkspace(0,null,null,basis.draft(),false,false);
        var working=new HomepageSnapshot(state.draftId(),decode(state.draftBlocks()));
        var published=state.publishedId()==null?null:new HomepageSnapshot(state.publishedId(),decode(state.publicBlocks()));
        return new HomepageWorkspace(state.revision(),working,published,basis.draft(),
            basis.publish()&&basis.publicBrand()&&!working.blocks().isEmpty()&&!actor.equals(state.authorSubject())&&!state.draftId().equals(state.publishedId()),
            basis.publish()&&published!=null);
    }
    private HomepageReadBasis readBasis(String actor,UUID school){
        var basis=db.sql("""
            select s.public_enabled public_brand,
                coalesce(bool_or(rp.permission='website.homepage.draft'),false) draft,
                coalesce(bool_or(rp.permission='website.homepage.publish'),false) publish
            from school s
            join school_membership m on m.school_id=s.id and m.subject=:actor and m.active
            join membership_role mr on mr.school_id=m.school_id and mr.subject=m.subject
            join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                and rp.permission in ('website.homepage.draft','website.homepage.publish')
            join school_module_catalog module on module.module_key='website'
            left join school_module_setting setting on setting.school_id=s.id and setting.module_key=module.module_key
            where s.id=:school and s.active and coalesce(setting.enabled,module.default_enabled)
            group by s.public_enabled
            """).param("school",school).param("actor",actor).query(HomepageReadBasis.class)
            .optional().orElseThrow(SchoolHomepageService::forbidden);
        if(!basis.draft()&&!basis.publish())throw forbidden();
        return basis;
    }
    @Transactional
    HomepageReceipt save(String actor,UUID school,List<HomepageBlock> blocks,long expected){
        scope(school);schools.require(actor,school,DRAFT);
        // This stable school row serializes the first creation and subsequent
        // pointer CAS with public branding changes; other writers never acquire
        // it after holding a homepage pointer.
        brand(school,true);
        var current=pointer(school);
        schools.require(actor,school,DRAFT);
        if((current==null?0:current.revision())!=expected)throw conflict();
        UUID draft=UUID.randomUUID();
        db.sql("""
            insert into school_homepage_snapshot(school_id,id,author_subject,blocks)
            values(:school,:id,:actor,cast(:blocks as jsonb))
            """).param("school",school).param("id",draft).param("actor",actor).param("blocks",encode(blocks)).update();
        var command=current==null?db.sql("""
            insert into school_homepage_pointer(school_id,draft_id,revision) values(:school,:draft,1)
            """):db.sql("update school_homepage_pointer set draft_id=:draft,revision=revision+1 where school_id=:school");
        command.param("school",school).param("draft",draft).update();
        schools.require(actor,school,DRAFT);
        audit(actor,school,draft,"website.homepage.drafted");
        return new HomepageReceipt(expected+1,draft);
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    HomepageReceipt change(String actor,UUID school,UUID snapshot,long expected,boolean publish){
        scope(school);schools.require(actor,school,PUBLISH);
        boolean publicBrand=brand(school,true);
        var current=pointer(school);
        schools.require(actor,school,PUBLISH);
        if(current==null||current.revision()!=expected)throw conflict();
        if(publish) {
            if(!publicBrand||!snapshot.equals(current.draftId())||snapshot.equals(current.publishedId()))throw conflict();
            var draft=db.sql("select author_subject,jsonb_array_length(blocks) block_count from school_homepage_snapshot where school_id=:school and id=:id")
                .param("school",school).param("id",snapshot).query(HomepageReady.class).single();
            if(draft.authorSubject().equals(actor)||draft.blockCount()==0)throw conflict();
        } else if(!snapshot.equals(current.publishedId()))throw conflict();
        db.sql("update school_homepage_pointer set published_id=:published,revision=revision+1 where school_id=:school")
            .param("school",school).param("published",publish?snapshot:null,java.sql.Types.OTHER).update();
        schools.require(actor,school,PUBLISH);
        audit(actor,school,snapshot,publish?"website.homepage.published":"website.homepage.withdrawn");
        if(publish){
            // The audit insert may wait. Retain the exact immutable draft
            // and saved pointer; independently reprove current publisher
            // authority, enabled website and public branding before commit.
            var saved=pointer(school);
            if(!new HomepagePointer(expected+1,snapshot,snapshot).equals(saved))throw conflict();
            var basis=readBasis(actor,school);
            if(!basis.publish())throw forbidden();
            if(!basis.publicBrand())throw conflict();
            schools.require(actor,school,PUBLISH);
        }
        return new HomepageReceipt(expected+1,publish?snapshot:null);
    }
    private HomepagePointer pointer(UUID school){
        return db.sql("select revision,draft_id,published_id from school_homepage_pointer where school_id=:school for update")
            .param("school",school).query(HomepagePointer.class).optional().orElse(null);
    }
    private boolean brand(UUID school,boolean lock){
        return db.sql("select public_enabled from school where id=:school and active"+(lock?" for update":""))
            .param("school",school).query(Boolean.class).optional().orElseThrow(SchoolHomepageService::notFound);
    }
    private void scope(UUID school){schools.scope(school);SchoolModuleService.lock(db,school,MODULE,true);}
    private List<HomepageBlock> decode(String value){
        try{return json.readValue(value,new TypeReference<List<HomepageBlock>>(){});}
        catch(IOException e){throw new IllegalStateException("Invalid stored homepage snapshot",e);}
    }
    private String encode(List<HomepageBlock> value){
        try{return json.writeValueAsString(value);}
        catch(IOException e){throw new IllegalStateException("Cannot serialize homepage blocks",e);}
    }
    private void audit(String actor,UUID school,UUID resource,String action){
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,occurred_at)
            values(:id,:school,:actor,:action,:resource,clock_timestamp())
            """).param("id",UUID.randomUUID()).param("school",school).param("actor",actor).param("resource",resource)
            .param("action",action).update();
    }
    static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST);}
    private static ResponseStatusException forbidden(){return new ResponseStatusException(HttpStatus.FORBIDDEN);}
    private static ResponseStatusException notFound(){return new ResponseStatusException(HttpStatus.NOT_FOUND);}
    private static ResponseStatusException conflict(){return new ResponseStatusException(HttpStatus.CONFLICT);}
}
