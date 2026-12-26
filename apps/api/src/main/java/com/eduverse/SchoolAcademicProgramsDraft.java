package com.eduverse;

import com.fasterxml.jackson.annotation.JsonInclude;
import com.fasterxml.jackson.core.JsonFactory;
import com.fasterxml.jackson.core.StreamReadConstraints;
import com.fasterxml.jackson.core.StreamReadFeature;
import com.fasterxml.jackson.databind.DeserializationFeature;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import jakarta.servlet.http.HttpServletRequest;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.charset.CodingErrorAction;
import java.nio.charset.StandardCharsets;
import java.text.Normalizer;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Locale;
import java.util.Set;
import java.util.UUID;
import java.util.regex.Pattern;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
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
@RequestMapping("/api/v1/schools/{school}/website/pages/academic-programs/draft")
class SchoolAcademicProgramsDraft {
    private final AcademicProgramsDraftService service;
    private final ObjectMapper json;
    SchoolAcademicProgramsDraft(AcademicProgramsDraftService service,ObjectMapper json){this.service=service;this.json=json;}

    @GetMapping
    ResponseEntity<AcademicProgramsWorkspace> read(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school){
        return noStore(service.read(SchoolDirectory.subject(jwt),school));
    }

    @PostMapping(path="/preview",consumes=MediaType.APPLICATION_JSON_VALUE)
    ResponseEntity<AcademicProgramsPreview> preview(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,HttpServletRequest request){
        if(request.getQueryString()!=null||!request.getParameterMap().isEmpty())throw AcademicProgramsInput.invalid();
        return noStore(service.preview(SchoolDirectory.subject(jwt),school,AcademicProgramsInput.read(request,json)));
    }

    @PutMapping(consumes=MediaType.APPLICATION_JSON_VALUE)
    ResponseEntity<AcademicProgramsReceipt> save(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,HttpServletRequest request){
        return noStore(service.save(SchoolDirectory.subject(jwt),school,AcademicProgramsInput.read(request,json)));
    }

    private static <T> ResponseEntity<T> noStore(T body){
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(body);
    }
}

record AcademicProgramText(String title,String summary) {}
@JsonInclude(JsonInclude.Include.NON_NULL)
record AcademicProgramsBlock(String kind,String heading,String body,List<AcademicProgramText> items) {}
record AcademicProgramsBody(String title,List<AcademicProgramsBlock> blocks) {}
@JsonInclude(JsonInclude.Include.ALWAYS)
record AcademicProgramsWorkspace(long revision,AcademicProgramsBody draft) {}
record AcademicProgramsReceipt(long revision) {}
record AcademicProgramsPreview(long expectedRevision,AcademicProgramsBody proposal) {}

record AcademicProgramsInput(long expectedRevision,AcademicProgramsBody content) {
    static final int MAX_BYTES=24*1024;
    private static final long MAX_EXPECTED=9_007_199_254_740_990L;
    private static final JsonFactory INPUT=JsonFactory.builder().enable(StreamReadFeature.STRICT_DUPLICATE_DETECTION)
        .streamReadConstraints(StreamReadConstraints.builder().maxNestingDepth(5).maxStringLength(1_024)
            .maxNameLength(24).maxNumberLength(17).build()).build();
    private static final String DOMAIN_DOT="[.\\x{3002}\\x{FF0E}\\x{FF61}]";
    private static final String DOMAIN_LABEL="[\\p{L}\\p{M}\\p{N}-]+";
    private static final Pattern EXPLICIT_LINK=Pattern.compile("(?i)(?:(?:javascript|data|mailto|tel|sms|http|https):|\\bwww"+DOMAIN_DOT+")");
    // Conservative domain-shaped pattern, not a URL parser or an exhaustive IDNA check.
    private static final Pattern BARE_DOMAIN=Pattern.compile("(?iu)(?<![\\p{L}\\p{M}\\p{N}-])"+DOMAIN_LABEL
        +"(?:"+DOMAIN_DOT+DOMAIN_LABEL+")*"+DOMAIN_DOT+
        "(?:xn--[a-z0-9-]+|\\p{L}[\\p{L}\\p{M}]{1,23})(?![\\p{L}\\p{M}\\p{N}-])");
    // Exact, case-sensitive neutral degree spellings can be displayed as text
    // (never as links). No exception next to a path, port, query, fragment,
    // domain label or email marker. A full stop is allowed only as punctuation.
    private static final String DEGREE="(?:(?:B|M)\\.(?:Tech|Sc|Com|Ed)|Ph\\.D)";
    private static final Pattern STANDALONE_DEGREE=Pattern.compile(
        "(^|[\\p{Zs}(\\[\\x22\\x27\\u2018\\u201C])"+DEGREE+"\\.?(?=$|[\\p{Zs})\\]\\x22\\x27\\u2019\\u201D,;!])");
    private static final Pattern URL_LIKE_DEGREE=Pattern.compile(
        "(?i)(?<![\\p{L}\\p{N}])"+DEGREE+"(?![\\p{L}\\p{N}])");

    static AcademicProgramsInput read(HttpServletRequest request,ObjectMapper json){
        if(request.getContentLengthLong()>MAX_BYTES)throw tooLarge();
        try{
            byte[] bytes=request.getInputStream().readNBytes(MAX_BYTES+1);
            if(bytes.length>MAX_BYTES)throw tooLarge();
            // Invalid UTF-8, including overlong sequences, never reaches the JSON parser.
            String text=StandardCharsets.UTF_8.newDecoder().onMalformedInput(CodingErrorAction.REPORT)
                .onUnmappableCharacter(CodingErrorAction.REPORT).decode(ByteBuffer.wrap(bytes)).toString();
            try(var parser=INPUT.createParser(text)){
                JsonNode content=json.reader().with(DeserializationFeature.FAIL_ON_TRAILING_TOKENS).readTree(parser);
                exact(content,"expectedRevision","title","blocks");
                JsonNode revision=content.get("expectedRevision");
                if(!revision.isIntegralNumber()||!revision.canConvertToLong()||revision.longValue()<0||revision.longValue()>MAX_EXPECTED)
                    throw invalid();
                return new AcademicProgramsInput(revision.longValue(),body(content.get("title"),content.get("blocks")));
            }
        }catch(IOException malformed){throw invalid();}
    }

    static AcademicProgramsBody stored(String content,ObjectMapper json){
        try{
            JsonNode body=json.readTree(content);
            exact(body,"title","blocks");
            return body(body.get("title"),body.get("blocks"));
        }catch(IOException|ResponseStatusException malformed){throw new IllegalStateException("Invalid stored academic programs draft");}
    }

    private static AcademicProgramsBody body(JsonNode title,JsonNode blocks){
        if(!blocks.isArray()||blocks.isEmpty()||blocks.size()>3)throw invalid();
        var kinds=new HashSet<String>();
        var result=new ArrayList<AcademicProgramsBlock>();
        for(var block:blocks){
            if(!block.isObject()||!block.hasNonNull("kind")||!block.get("kind").isTextual())throw invalid();
            var kind=block.get("kind").textValue();
            if(!kinds.add(kind))throw invalid();
            switch(kind){
                case "OVERVIEW","LEARNING_APPROACH" -> {
                    exact(block,"kind","heading","body");
                    result.add(new AcademicProgramsBlock(kind,plain(block.get("heading"),100),plain(block.get("body"),480),null));
                }
                case "PROGRAMS" -> {
                    exact(block,"kind","heading","items");
                    var items=block.get("items");
                    if(!items.isArray()||items.isEmpty()||items.size()>6)throw invalid();
                    var seen=new HashSet<String>();var programs=new ArrayList<AcademicProgramText>();
                    for(var item:items){
                        exact(item,"title","summary");
                        var label=plain(item.get("title"),100);
                        if(!seen.add(label.toLowerCase(Locale.ROOT)))throw invalid();
                        programs.add(new AcademicProgramText(label,plain(item.get("summary"),250)));
                    }
                    result.add(new AcademicProgramsBlock(kind,plain(block.get("heading"),100),null,List.copyOf(programs)));
                }
                default -> throw invalid();
            }
        }
        if(!kinds.contains("PROGRAMS"))throw invalid();
        return new AcademicProgramsBody(plain(title,100),List.copyOf(result));
    }

    private static void exact(JsonNode node,String... fields){
        if(node==null||!node.isObject()||node.size()!=fields.length)throw invalid();
        for(String field:fields)if(!node.hasNonNull(field))throw invalid();
    }

    private static String plain(JsonNode input,int limit){
        if(input==null||!input.isTextual())throw invalid();
        String raw=input.textValue();
        if(raw.length()>limit*2||raw.codePoints().anyMatch(c->Character.isISOControl(c)||c=='<'||c=='>'||c=='@'||
            Character.getType(c)==Character.SURROGATE||Character.getType(c)==Character.FORMAT||
            Character.getType(c)==Character.LINE_SEPARATOR||Character.getType(c)==Character.PARAGRAPH_SEPARATOR))
            throw invalid();
        String text=Normalizer.normalize(raw.strip(),Normalizer.Form.NFC);
        if(text.isBlank()||text.codePointCount(0,text.length())>limit||hasLink(text))throw invalid();
        return text;
    }

    private static boolean hasLink(String text){
        if(text.contains("//")||EXPLICIT_LINK.matcher(text).find())return true;
        String nonDegrees=STANDALONE_DEGREE.matcher(text).replaceAll("$1 ");
        return BARE_DOMAIN.matcher(nonDegrees).find()||URL_LIKE_DEGREE.matcher(nonDegrees).find();
    }

    static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST);}
    private static ResponseStatusException tooLarge(){return new ResponseStatusException(HttpStatus.PAYLOAD_TOO_LARGE);}
}

@Service
class AcademicProgramsDraftService {
    private static final String MODULE="website", DRAFT="website.pages.draft";
    // Current exact authority also guards the data statement, rather than relying
    // on a pre-lock membership snapshot. The website catalog row must exist.
    private static final String AUTHORIZED="""
        select s.id from school s
        join school_membership m on m.school_id=s.id and m.subject=:actor and m.active
        join school_module_catalog cat on cat.module_key='website'
        left join school_module_setting setting on setting.school_id=s.id and setting.module_key=cat.module_key
        where s.id=:school and s.active and coalesce(setting.enabled,cat.default_enabled)
          and exists(select 1 from membership_role mr join role_permission rp
                on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                where mr.school_id=m.school_id and mr.subject=m.subject and rp.permission='website.pages.draft')
        """;
    private final JdbcClient db;
    private final SchoolService schools;
    private final ObjectMapper json;
    AcademicProgramsDraftService(JdbcClient db,SchoolService schools,ObjectMapper json){this.db=db;this.schools=schools;this.json=json;}

    @Transactional(readOnly=true)
    AcademicProgramsWorkspace read(String actor,UUID school){
        open(actor,school);
        var row=readStatement("""
            select coalesce(last.revision,0) revision,last.document::text document
            from authorized a left join lateral (
                select revision,document from school_academic_programs_draft
                where school_id=a.id order by revision desc limit 1
            ) last on true
            """,actor,school).query((rs,n)->new DraftRow(rs.getLong("revision"),rs.getString("document"))).optional();
        schools.require(actor,school,DRAFT);
        var draft=row.orElseThrow(AcademicProgramsDraftService::forbidden);
        return new AcademicProgramsWorkspace(draft.revision(),draft.document()==null?null:AcademicProgramsInput.stored(draft.document(),json));
    }

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    AcademicProgramsPreview preview(String actor,UUID school,AcademicProgramsInput input){
        open(actor,school);
        // Retain relation locks acquired by the first potentially waiting
        // observation, then use only a fresh joint authority/revision result.
        previewRevision(actor,school);
        long revision=previewRevision(actor,school).orElseThrow(AcademicProgramsDraftService::forbidden);
        if(revision!=input.expectedRevision())throw new ResponseStatusException(HttpStatus.CONFLICT);
        // Only the caller's canonical proposal, never a stored draft or a
        // reservation. A later deliberate PUT still has its existing CAS.
        return new AcademicProgramsPreview(revision,input.content());
    }

    private java.util.Optional<Long> previewRevision(String actor,UUID school){
        return readStatement("""
            select coalesce(last.revision,0) revision
            from authorized a left join lateral (
                select revision from school_academic_programs_draft
                where school_id=a.id order by revision desc limit 1
            ) last on true
            """,actor,school).query(Long.class).optional();
    }

    @Transactional
    AcademicProgramsReceipt save(String actor,UUID school,AcademicProgramsInput input){
        open(actor,school);
        // Domain-local serialization for revision 0 and all subsequent appends.
        // No other domain depends on this lock. Reprove authority after every wait.
        lock(db,school);
        schools.require(actor,school,DRAFT);
        UUID id=UUID.randomUUID();
        var inserted=readStatement("""
            insert into school_academic_programs_draft(school_id,revision,id,author_subject,document)
            select a.id,:next,:id,:actor,cast(:body as jsonb) from authorized a
            where coalesce((select max(revision) from school_academic_programs_draft where school_id=a.id),0)=:expected
            on conflict do nothing returning revision
            """,actor,school).param("next",input.expectedRevision()+1).param("expected",input.expectedRevision())
            .param("id",id).param("body",encode(input.content())).query(Long.class).optional();
        schools.require(actor,school,DRAFT);
        long revision=inserted.orElseThrow(()->new ResponseStatusException(HttpStatus.CONFLICT));
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id)
            values(:audit,:school,:actor,'website.academic-programs.drafted',:resource)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor).param("resource",id).update();
        schools.require(actor,school,DRAFT);
        return new AcademicProgramsReceipt(revision);
    }

    static void lock(JdbcClient db,UUID school){
        db.sql("select 1 from (select pg_advisory_xact_lock(hashtextextended(:key,0))) as programs_draft_lock")
            .param("key","eduverse:website-programs-draft:"+school).query(Integer.class).single();
    }

    private void open(String actor,UUID school){
        schools.scope(school);
        schools.require(actor,school,DRAFT);
        SchoolModuleService.lock(db,school,MODULE,true);
        schools.require(actor,school,DRAFT);
    }

    private JdbcClient.StatementSpec readStatement(String sql,String actor,UUID school){
        return db.sql("with authorized as materialized ("+AUTHORIZED+") "+sql).param("actor",actor).param("school",school);
    }

    private String encode(AcademicProgramsBody body){
        try{return json.writeValueAsString(body);}
        catch(IOException e){throw new IllegalStateException("Cannot serialize validated academic programs draft");}
    }

    private static ResponseStatusException forbidden(){return new ResponseStatusException(HttpStatus.FORBIDDEN);}
    private record DraftRow(long revision,String document) {}
}
