package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.nio.charset.StandardCharsets;
import java.util.List;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.*;

class CustomPageInputTest {
    private static byte[] bytes(String text){return text.getBytes(StandardCharsets.UTF_8);}
    private static String draft(String title,String blocks){return "{\"schemaVersion\":1,\"expectedRevision\":0,\"title\":"+title+",\"blocks\":"+blocks+"}";}
    private static final String VALID_BLOCKS="""
        [{"kind":"HERO","heading":"Welcome","body":"A school for learning."},
         {"kind":"TEXT","heading":"Our vision","body":"Explore B.Tech and creative learning."},
         {"kind":"FAQ","heading":"Questions","questions":[{"question":"What is offered?","answer":"A structured programme."}]},
         {"kind":"SCHOOL_LINK","heading":"Admissions catalogue","target":"ADMISSIONS"},
         {"kind":"SCHOOL_LINK","heading":"School homepage","target":"HOME"}]
        """;
    private static final String TEXT="[{"+"\"kind\":\"TEXT\",\"heading\":\"About\",\"body\":\"Learning together.\"}]";
    @Test void immutableTypedOrderedPageRoundTripsWithoutAuthorOrPrivateFields()throws Exception{
        var saved=CustomPageInput.draft("our-vision",bytes(draft("\"  विद्यालय 📚  \"",VALID_BLOCKS)));
        assertEquals("our-vision",saved.pageKey());assertEquals(0,saved.expectedRevision());
        var doc=saved.document();
        assertEquals(1,doc.schemaVersion());assertEquals("विद्यालय 📚",doc.title());
        assertEquals(List.of(CustomPageBlockKind.HERO,CustomPageBlockKind.TEXT,CustomPageBlockKind.FAQ,
            CustomPageBlockKind.SCHOOL_LINK,CustomPageBlockKind.SCHOOL_LINK),doc.blocks().stream().map(CustomPageBlock::kind).toList());
        assertEquals("Explore B.Tech and creative learning.",doc.blocks().get(1).body());
        assertEquals("What is offered?",doc.blocks().get(2).questions().getFirst().question());
        assertEquals(CustomPageLinkTarget.ADMISSIONS,doc.blocks().get(3).target());
        assertThrows(UnsupportedOperationException.class,()->doc.blocks().clear());
        assertThrows(UnsupportedOperationException.class,()->doc.blocks().get(2).questions().clear());
        byte[] canonical=new ObjectMapper().writeValueAsBytes(doc);
        var tree=new ObjectMapper().readTree(canonical);
        assertEquals(3,tree.size());assertFalse(tree.has("authorSubject"));assertFalse(tree.has("schoolId"));
        assertFalse(tree.path("blocks").get(3).has("url"));assertFalse(tree.path("blocks").get(3).has("body"));
        assertEquals(doc,CustomPageInput.stored(canonical));
    }
    @Test void exactSameSchoolLinkEnumAndReservedPageNamespace(){
        assertEquals("/schools/cedar-1",CustomPageInput.linkPath("cedar-1",CustomPageLinkTarget.HOME));
        assertEquals("/schools/willow-2/admission-forms",CustomPageInput.linkPath("willow-2",CustomPageLinkTarget.ADMISSIONS));
        assertNotEquals(CustomPageInput.linkPath("cedar-1",CustomPageLinkTarget.ADMISSIONS),
            CustomPageInput.linkPath("willow-2",CustomPageLinkTarget.ADMISSIONS));
        for(String key:List.of("home","homepage","academic-programs","programs","admissions","admission-forms","apply","login","workspace","api",
            "../peer","other/school","about?draft=1","a--b","a-","About","a".repeat(41),"a%2fb"))
            assertThrows(CustomPageInput.Invalid.class,()->CustomPageInput.pageKey(key),key);
        for(String key:List.of("about","vision-and-mission","facilities","school-history"))assertEquals(key,CustomPageInput.pageKey(key));
        for(String slug:List.of("../peer","other/school","a?x","a%2fpeer","UPPER","a--b","a".repeat(64)))
            assertThrows(CustomPageInput.Invalid.class,()->CustomPageInput.linkPath(slug,CustomPageLinkTarget.HOME),slug);
    }
    @Test void exactVersionRevisionAndNoDuplicateOrUnknownFields(){
        String input=draft("\"About\"",TEXT);
        for(String bad:List.of(input.replace("\"schemaVersion\":1","\"schemaVersion\":2"),
            input.replace("\"schemaVersion\":1","\"schemaVersion\":1.0"),input.replace("\"expectedRevision\":0","\"expectedRevision\":\"0\""),
            input.replace("\"expectedRevision\":0","\"expectedRevision\":0.5"),input.replace("\"expectedRevision\":0","\"expectedRevision\":-1"),
            input.replace("\"expectedRevision\":0","\"expectedRevision\":9007199254740991"),
            input.replace("\"title\":\"About\"","\"title\":\"About\",\"title\":\"Other\""),
            input.replace("\"title\":\"About\"","\"title\":\"About\",\"\\u0074itle\":\"Other\""),
            input.replace("\"title\":\"About\"","\"title\":null"),input.replace("\"title\":\"About\"","\"title\":\"About\",\"authorSubject\":\"bad\""),
            input+" {}", "[]","null","")){
            assertThrows(CustomPageInput.Invalid.class,()->CustomPageInput.draft("about",bytes(bad)),bad);
        }
        assertEquals(CustomPageInput.MAX_REVISION-1,CustomPageInput.draft("about",bytes(input.replace("\"expectedRevision\":0",
            "\"expectedRevision\":9007199254740990"))).expectedRevision());
        assertThrows(CustomPageInput.Invalid.class,()->CustomPageInput.stored(bytes(input)));
        assertEquals(new CustomPagePublicationInput(0,1),CustomPageInput.publication(bytes("{\"expectedPublicationRevision\":0,\"expectedDraftRevision\":1}")));
        for(String bad:List.of("{\"expectedPublicationRevision\":0,\"expectedDraftRevision\":0}",
            "{\"expectedPublicationRevision\":9007199254740991,\"expectedDraftRevision\":1}",
            "{\"expectedPublicationRevision\":0,\"expectedDraftRevision\":1e0}",
            "{\"expectedPublicationRevision\":0,\"expectedDraftRevision\":1,\"publishImmediately\":true}"))
            assertThrows(CustomPageInput.Invalid.class,()->CustomPageInput.publication(bytes(bad)));
    }
    @Test void closedBlockAndLinkProjectionRejectUnsafeOrPrivateRecordShapes(){
        for(String blocks:List.of("[]","null","[{}]","[{\"kind\":\"HTML\",\"heading\":\"Wrong\",\"body\":\"text\"}]",
            "[{\"kind\":\"TEXT\",\"heading\":\"About\",\"body\":\"Text\",\"recordId\":\"private\"}]",
            "[{\"kind\":\"SCHOOL_LINK\",\"heading\":\"Go\",\"target\":\"https://outside.example\"}]",
            "[{\"kind\":\"SCHOOL_LINK\",\"heading\":\"Go\",\"target\":\"HOME\",\"url\":\"/schools/other\"}]",
            "[{\"kind\":\"SCHOOL_LINK\",\"heading\":\"Go\",\"target\":\"PRIVATE_STUDENT\"}]",
            "[{\"kind\":\"SCHOOL_LINK\",\"heading\":\"Go\",\"target\":\"HOME\"},{\"kind\":\"SCHOOL_LINK\",\"heading\":\"Again\",\"target\":\"HOME\"}]",
            "[{\"kind\":\"HERO\",\"heading\":\"Hero\",\"body\":\"Intro\"},{\"kind\":\"HERO\",\"heading\":\"Again\",\"body\":\"Text\"}]",
            "["+TEXT.substring(1,TEXT.length()-1)+",{\"kind\":\"HERO\",\"heading\":\"Late\",\"body\":\"Text\"}]",
            "[{\"kind\":\"FAQ\",\"heading\":\"FAQ\",\"questions\":[]}]",
            "[{\"kind\":\"FAQ\",\"heading\":\"FAQ\",\"questions\":[{\"question\":\"Where?\",\"answer\":\"Here\"},{\"question\":\"where?\",\"answer\":\"Here\"}]}]",
            "[{\"kind\":\"FAQ\",\"heading\":\"FAQ\",\"questions\":[{\"question\":\"Where?\",\"answer\":\"Here\",\"applicant\":\"private\"}]}]",
            "["+String.join(",",java.util.Collections.nCopies(9,TEXT.substring(1,TEXT.length()-1)))+"]"))
            assertThrows(CustomPageInput.Invalid.class,()->CustomPageInput.draft("about",bytes(draft("\"About\"",blocks))),blocks);
    }
    @Test void conservativePlainTextNoUrlsUnsafeHtmlControlCharsOrPrivateIds()throws Exception{
        var json=new ObjectMapper();
        for(String unsafe:List.of("<script>alert(1)</script>","javascript:alert(1)","https://outside.example/path","mailto:someone@example.org",
            "www.outside.example","outside。example","//outside.example","/schools/peer","&lt;img&gt;",
            "file:private","outside@example.org","B.Tech/path","learner a1350000-0000-4000-8000-000000000001",
            "A"+(char)0x202e+"B","A"+(char)0+"B","line\nbreak","  ","A".repeat(101))){
            String encoded=json.writeValueAsString(unsafe);
            assertThrows(CustomPageInput.Invalid.class,()->CustomPageInput.draft("about",bytes(draft(encoded,TEXT))),unsafe);
        }
        assertThrows(CustomPageInput.Invalid.class,()->CustomPageInput.draft("about",bytes(draft("\"bad\\ud800\"",TEXT))));
        assertEquals("Café",CustomPageInput.draft("about",bytes(draft("\"Cafe\\u0301\"",TEXT))).document().title());
        assertEquals("🌟".repeat(100),CustomPageInput.draft("about",bytes(draft(json.writeValueAsString("🌟".repeat(100)),TEXT))).document().title());
        assertThrows(CustomPageInput.Invalid.class,()->CustomPageInput.draft("about",bytes(draft(json.writeValueAsString("🌟".repeat(101)),TEXT))));
    }
    @Test void strictRawUtf8AndByteBound(){
        assertThrows(CustomPageInput.TooLarge.class,()->CustomPageInput.draft("about",new byte[CustomPageInput.MAX_BYTES+1]));
        assertThrows(CustomPageInput.Invalid.class,()->CustomPageInput.draft("about",new byte[]{'{','"',(byte)0xc0,(byte)0xaf,'"','}'}));
        assertThrows(CustomPageInput.Invalid.class,()->CustomPageInput.draft("about",new byte[0]));
    }
}
