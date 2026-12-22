package com.eduverse;

import com.fasterxml.jackson.annotation.JsonInclude;
import com.fasterxml.jackson.core.JsonFactory;
import com.fasterxml.jackson.core.StreamReadConstraints;
import com.fasterxml.jackson.core.StreamReadFeature;
import com.fasterxml.jackson.databind.DeserializationFeature;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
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
import java.util.regex.Pattern;

/**
 * Inert, bounded custom public page model. There is deliberately no controller,
 * service, persistence, authority or publication in this first source slice.
 */
enum CustomPageBlockKind { HERO, TEXT, FAQ, SCHOOL_LINK }
enum CustomPageLinkTarget { HOME, ADMISSIONS }
record CustomPageQuestion(String question,String answer){}
@JsonInclude(JsonInclude.Include.NON_NULL)
record CustomPageBlock(CustomPageBlockKind kind,String heading,String body,
                       List<CustomPageQuestion> questions,CustomPageLinkTarget target){
    CustomPageBlock{if(questions!=null)questions=List.copyOf(questions);}
}
record CustomPageDocument(int schemaVersion,String title,List<CustomPageBlock> blocks){
    CustomPageDocument{blocks=List.copyOf(blocks);}
}
record CustomPageDraftInput(String pageKey,long expectedRevision,CustomPageDocument document){}
record CustomPagePublicationInput(long expectedPublicationRevision,long expectedDraftRevision){}

/** Closed JSON shape plus exact bounded decoding. Parsing does not authorize an action. */
final class CustomPageInput {
    static final int MAX_BYTES=24*1024,SCHEMA_VERSION=1,MAX_BLOCKS=8,MAX_PAGES=20;
    static final long MAX_REVISION=9_007_199_254_740_991L;
    private static final Pattern KEY=Pattern.compile("[a-z][a-z0-9-]{0,39}");
    private static final Pattern SCHOOL_SLUG=Pattern.compile("[a-z0-9]+(?:-[a-z0-9]+)*");
    // Existing reserved surface stays independent; custom pages live below /pages.
    private static final Set<String> RESERVED=Set.of("home","homepage","academic-programs","programs",
        "admissions","admission-forms","apply","application","sign-in","login","workspace","admin","api",
        "sitemap","robots","assets","files","media");
    private static final JsonFactory INPUT=JsonFactory.builder().enable(StreamReadFeature.STRICT_DUPLICATE_DETECTION)
        .streamReadConstraints(StreamReadConstraints.builder().maxNestingDepth(6).maxStringLength(2_048)
            .maxNameLength(40).maxNumberLength(17).build()).build();
    private static final ObjectMapper JSON=new ObjectMapper(INPUT);
    private static final String DOT="[.\\x{3002}\\x{FF0E}\\x{FF61}]";
    private static final String DOMAIN_LABEL="[\\p{L}\\p{M}\\p{N}-]+";
    private static final Pattern EXPLICIT_LINK=Pattern.compile("(?i)(?:(?:javascript|data|mailto|tel|sms|http|https|ftp|file|blob|ws|wss)\\s*:|\\bwww"+DOT+")");
    private static final Pattern BARE_DOMAIN=Pattern.compile("(?iu)(?<![\\p{L}\\p{M}\\p{N}-])"+DOMAIN_LABEL
        +"(?:"+DOT+DOMAIN_LABEL+")*"+DOT+
        "(?:xn--[a-z0-9-]+|\\p{L}[\\p{L}\\p{M}]{1,23})(?![\\p{L}\\p{M}\\p{N}-])");
    // Preserve the already supported neutral education degree spellings as
    // plain text (never anchors) only when not attached to a URL-like token.
    private static final String DEGREE="(?:(?:B|M)\\.(?:Tech|Sc|Com|Ed)|Ph\\.D)";
    private static final Pattern STANDALONE_DEGREE=Pattern.compile(
        "(^|[\\p{Zs}(\\[\\x22\\x27\\u2018\\u201C])"+DEGREE+"\\.?(?=$|[\\p{Zs})\\]\\x22\\x27\\u2019\\u201D,;!])");
    private static final Pattern URL_LIKE_DEGREE=Pattern.compile(
        "(?i)(?<![\\p{L}\\p{N}])"+DEGREE+"(?![\\p{L}\\p{N}])");
    private static final Pattern RELATIVE_PATH=Pattern.compile("(?i)(?:^|[\\p{Zs}(\\[])\\/[a-z0-9]");
    private static final Pattern PRIVATE_ID=Pattern.compile("(?i)\\b[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}\\b");
    private static final Pattern ENCODED_HTML=Pattern.compile("(?i)&(?:lt|gt|#0*(?:60|62)|#x0*(?:3c|3e));");
    private CustomPageInput(){}
    static final class Invalid extends IllegalArgumentException{Invalid(){super("Invalid custom page input");}}
    static final class TooLarge extends IllegalArgumentException{TooLarge(){super("Custom page input too large");}}

    static String pageKey(String raw){
        if(raw==null||raw.length()>40||!KEY.matcher(raw).matches()||raw.endsWith("-")||raw.contains("--")||RESERVED.contains(raw))
            throw invalid();
        return raw;
    }
    static CustomPageDraftInput draft(String key,byte[] bytes){
        String page=pageKey(key);
        JsonNode root=parse(bytes);
        exact(root,"schemaVersion","expectedRevision","title","blocks");
        return new CustomPageDraftInput(page,revision(root.get("expectedRevision"),0,MAX_REVISION-1),body(root));
    }
    static CustomPageDocument stored(byte[] bytes){
        JsonNode root=parse(bytes);
        exact(root,"schemaVersion","title","blocks");
        return body(root);
    }
    static CustomPagePublicationInput publication(byte[] bytes){
        JsonNode root=parse(bytes);
        exact(root,"expectedPublicationRevision","expectedDraftRevision");
        return new CustomPagePublicationInput(revision(root.get("expectedPublicationRevision"),0,MAX_REVISION-1),
            revision(root.get("expectedDraftRevision"),1,MAX_REVISION));
    }
    /** A future renderer must supply the authoritative verified school slug, not a content field. */
    static String linkPath(String schoolSlug,CustomPageLinkTarget target){
        if(schoolSlug==null||schoolSlug.length()>63||!SCHOOL_SLUG.matcher(schoolSlug).matches()||target==null)throw invalid();
        String base="/schools/"+schoolSlug;
        return switch(target){case HOME->base;case ADMISSIONS->base+"/admission-forms";};
    }

    private static JsonNode parse(byte[] bytes){
        if(bytes==null)throw invalid();
        if(bytes.length>MAX_BYTES)throw new TooLarge();
        try{
            String raw=StandardCharsets.UTF_8.newDecoder().onMalformedInput(CodingErrorAction.REPORT)
                .onUnmappableCharacter(CodingErrorAction.REPORT).decode(ByteBuffer.wrap(bytes)).toString();
            try(var parser=INPUT.createParser(raw)){
                JsonNode root=JSON.reader().with(DeserializationFeature.FAIL_ON_TRAILING_TOKENS).readTree(parser);
                if(root==null||!root.isObject())throw invalid();
                return root;
            }
        }catch(IOException malformed){throw invalid();}
    }
    private static CustomPageDocument body(JsonNode root){
        if(revision(root.get("schemaVersion"),SCHEMA_VERSION,SCHEMA_VERSION)!=SCHEMA_VERSION)throw invalid();
        String title=plain(root.get("title"),100);
        JsonNode blocks=root.get("blocks");
        if(blocks==null||!blocks.isArray()||blocks.isEmpty()||blocks.size()>MAX_BLOCKS)throw invalid();
        var result=new ArrayList<CustomPageBlock>();
        boolean hero=false,faq=false;
        var links=new HashSet<CustomPageLinkTarget>();
        for(var value:blocks){
            if(!value.isObject()||!value.hasNonNull("kind")||!value.get("kind").isTextual())throw invalid();
            CustomPageBlockKind kind;
            try{kind=CustomPageBlockKind.valueOf(value.get("kind").textValue());}catch(IllegalArgumentException e){throw invalid();}
            switch(kind){
                case HERO,TEXT->{
                    exact(value,"kind","heading","body");
                    if(kind==CustomPageBlockKind.HERO){
                        if(hero||!result.isEmpty())throw invalid();
                        hero=true;
                    }
                    result.add(new CustomPageBlock(kind,plain(value.get("heading"),100),plain(value.get("body"),600),null,null));
                }
                case FAQ->{
                    if(faq)throw invalid();faq=true;
                    exact(value,"kind","heading","questions");
                    var questions=value.get("questions");
                    if(!questions.isArray()||questions.isEmpty()||questions.size()>6)throw invalid();
                    var items=new ArrayList<CustomPageQuestion>();var seen=new HashSet<String>();
                    for(var q:questions){
                        exact(q,"question","answer");
                        String name=plain(q.get("question"),160);
                        if(!seen.add(name.toLowerCase(Locale.ROOT)))throw invalid();
                        items.add(new CustomPageQuestion(name,plain(q.get("answer"),480)));
                    }
                    result.add(new CustomPageBlock(kind,plain(value.get("heading"),100),null,items,null));
                }
                case SCHOOL_LINK->{
                    exact(value,"kind","heading","target");
                    var raw=value.get("target");
                    if(!raw.isTextual())throw invalid();
                    CustomPageLinkTarget target;
                    try{target=CustomPageLinkTarget.valueOf(raw.textValue());}catch(IllegalArgumentException bad){throw invalid();}
                    if(!links.add(target))throw invalid();
                    result.add(new CustomPageBlock(kind,plain(value.get("heading"),100),null,null,target));
                }
            }
        }
        if(result.stream().allMatch(block->block.kind()==CustomPageBlockKind.SCHOOL_LINK))throw invalid();
        return new CustomPageDocument(SCHEMA_VERSION,title,result);
    }
    private static void exact(JsonNode node,String... fields){
        if(node==null||!node.isObject()||node.size()!=fields.length)throw invalid();
        for(String field:fields)if(!node.hasNonNull(field))throw invalid();
    }
    private static long revision(JsonNode node,long min,long max){
        if(node==null||!node.isIntegralNumber()||!node.canConvertToLong()||node.longValue()<min||node.longValue()>max)throw invalid();
        return node.longValue();
    }
    private static String plain(JsonNode node,int limit){
        if(node==null||!node.isTextual())throw invalid();
        String raw=node.textValue();
        if(raw.length()>limit*2||raw.codePoints().anyMatch(c->Character.isISOControl(c)||c=='<'||c=='>'||c=='@'||c=='\\'||
            Character.getType(c)==Character.SURROGATE||Character.getType(c)==Character.FORMAT||
            Character.getType(c)==Character.LINE_SEPARATOR||Character.getType(c)==Character.PARAGRAPH_SEPARATOR))throw invalid();
        String text=Normalizer.normalize(raw.strip(),Normalizer.Form.NFC);
        if(text.isBlank()||text.codePointCount(0,text.length())>limit||text.contains("//")||EXPLICIT_LINK.matcher(text).find()||
           RELATIVE_PATH.matcher(text).find()||PRIVATE_ID.matcher(text).find()||ENCODED_HTML.matcher(text).find())throw invalid();
        String nonDegrees=STANDALONE_DEGREE.matcher(text).replaceAll("$1 ");
        if(BARE_DOMAIN.matcher(nonDegrees).find()||URL_LIKE_DEGREE.matcher(nonDegrees).find())throw invalid();
        return text;
    }
    private static Invalid invalid(){return new Invalid();}
}
