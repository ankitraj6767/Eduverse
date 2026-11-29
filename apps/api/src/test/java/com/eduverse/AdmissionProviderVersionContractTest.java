package com.eduverse;

import static org.junit.jupiter.api.Assertions.assertAll;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.lang.reflect.Proxy;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.postgresql.core.Encoding;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.security.oauth2.server.resource.authentication.JwtAuthenticationToken;
import org.springframework.security.web.method.annotation.AuthenticationPrincipalArgumentResolver;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;

final class AdmissionProviderVersionContractTest {
    private static final UUID SCHOOL=new UUID(0,1),DOC=new UUID(0,2);
    private static final String KEY="staging/"+new UUID(0,3),DIGEST="a".repeat(64);
    private static final String INGEST="synthetic-ingest",SCANNER="synthetic-scanner",OTHER_SCANNER="synthetic-second-scanner";
    private static final String INGEST_ROLE="eduverse-document-ingest",SCANNER_ROLE="eduverse-document-scanner";
    private static final String PATH="/api/v1/internal/schools/"+SCHOOL+"/admission-documents/"+DOC;
    private static final String VALID="  Case:A+/=% विद्यालय🏫  ";
    private static final Encoding UTF8=Encoding.getDatabaseEncoding("UTF8");

    @Test void unroutableTextCannotBeBoundAsAnExactProviderVersion() {
        assertAll(forbiddenBind("A\\uD83C-B"),forbiddenBind("A\\uDFEB-B"),forbiddenBind("A\\u0000-B"));
    }

    private org.junit.jupiter.api.function.Executable forbiddenBind(String escaped) {
        return () -> {
            var fixture=new Fixture();
            var response=fixture.bind(escaped,INGEST_ROLE).andReturn().getResponse();
            assertEquals(400,response.getStatus(),"malformed version must fail, not persist a different identifier");
            assertEquals(List.of(),fixture.calls);
            assertEquals("PENDING",fixture.row.state());
        };
    }

    @Test void malformedScannerVersionsCannotUseTheLockedCallbackPath() {
        assertAll(forbiddenCallback("A\\uD83C-B"),forbiddenCallback("A\\uDFEB-B"),forbiddenCallback("A\\u0000-B"));
    }

    private org.junit.jupiter.api.function.Executable forbiddenCallback(String escaped) {
        return () -> {
            var fixture=new Fixture();
            fixture.row=new BoundDocument(KEY,"A?-B",DIGEST,12L,"SCANNING");
            fixture.callback(escaped,SCANNER_ROLE).andExpect(status().isBadRequest());
            assertEquals(List.of(),fixture.calls);
            assertEquals("SCANNING",fixture.row.state());
        };
    }

    @Test void opaqueRepresentableVersionKeepsCasePunctuationWhitespaceAndSupplementaryCharacters() throws Exception {
        var fixture=new Fixture();
        fixture.bind(VALID,INGEST_ROLE).andExpect(status().isNoContent());
        assertEquals(new BoundDocument(KEY,VALID,DIGEST,12L,"SCANNING"),fixture.row);
        int operations=fixture.mutations.size();
        fixture.bind(VALID,INGEST_ROLE).andExpect(status().isNoContent());
        assertEquals(operations,fixture.mutations.size());
        fixture.callback(VALID.replace("Case","case"),SCANNER_ROLE).andExpect(status().isConflict());
        assertEquals(operations,fixture.mutations.size());
        fixture.callback(VALID,SCANNER_ROLE).andExpect(status().isNoContent());
        assertEquals(new StoredVerdict(VALID,DIGEST,"CLEAN"),fixture.verdict);
        assertEquals(new BoundDocument(KEY,VALID,DIGEST,12L,"CLEAN"),fixture.row);
        assertEquals(List.of("bind","admissions.document.version-bound","verdict","state","admissions.document.clean"),fixture.mutations);
    }

    @Test void legacyMachineGatesRunBeforeThisCheckAndPinnedDriverDemonstratesLossOfExactText() throws Exception {
        var fixture=new Fixture();
        fixture.bind("A\\uD83C-B",SCANNER_ROLE).andExpect(status().isForbidden());
        fixture.callback("A\\uD83C-B",INGEST_ROLE).andExpect(status().isForbidden());
        assertEquals(List.of(),fixture.calls);
        assertEquals("A?-B",roundTrip("A\uD83C-B"));
        assertEquals("A?-B",roundTrip("A\uDFEB-B"));
        assertEquals(VALID,roundTrip(VALID));
    }

    @Test void freshExactVerdictAttributesTheAuthenticatedScannerOnlyOnce() throws Exception {
        var fixture=new Fixture();
        fixture.bind(VALID,INGEST_ROLE).andExpect(status().isNoContent());
        fixture.callback(VALID,SCANNER_ROLE,SCANNER).andExpect(status().isNoContent());
        assertEquals(SCANNER,fixture.scannerSubject);
        var firstWrites=List.copyOf(fixture.mutations);

        var retry=fixture.callback(VALID,SCANNER_ROLE,OTHER_SCANNER).andReturn().getResponse();
        assertEquals(204,retry.getStatus());
        assertEquals("",retry.getContentAsString());
        assertEquals(firstWrites,fixture.mutations);
        assertEquals(SCANNER,fixture.scannerSubject);
    }

    @Test void legacyExactRetryCanRecomputeWithoutInventingScannerAttribution() throws Exception {
        var fixture=new Fixture();
        fixture.row=new BoundDocument(KEY,VALID,DIGEST,12L,"SCANNING");
        fixture.verdict=new StoredVerdict(VALID,DIGEST,"CLEAN");
        fixture.callback(VALID,SCANNER_ROLE,OTHER_SCANNER).andExpect(status().isNoContent());
        assertEquals("CLEAN",fixture.row.state());
        assertEquals(List.of("state","admissions.document.clean"),fixture.mutations);
        assertNull(fixture.scannerSubject);
    }

    @Test void bothExistingMachineChecksStillPrecedeAnyVerdictOperation() throws Exception {
        var fixture=new Fixture();
        fixture.row=new BoundDocument(KEY,VALID,DIGEST,12L,"SCANNING");
        fixture.callback(VALID,SCANNER_ROLE,"synthetic-not-allowlisted").andExpect(status().isForbidden());
        fixture.callback(VALID,INGEST_ROLE,OTHER_SCANNER).andExpect(status().isForbidden());
        assertEquals(List.of(),fixture.calls);
        assertEquals(List.of(),fixture.mutations);
        assertNull(fixture.scannerSubject);
    }

    private static String roundTrip(String data) throws java.io.IOException { return UTF8.decode(UTF8.encode(data)); }

    private static final class Fixture {
        final MockMvc mvc;
        final List<String> calls=new ArrayList<>(),mutations=new ArrayList<>();
        BoundDocument row=new BoundDocument(KEY,null,null,null,"PENDING");
        StoredVerdict verdict;
        String scannerSubject;

        Fixture() {
            JdbcClient db=this::statement;
            mvc=MockMvcBuilders.standaloneSetup(new AdmissionDocuments(new AdmissionDocumentService(db,new SchoolService(db),INGEST,SCANNER+","+OTHER_SCANNER)))
                .setCustomArgumentResolvers(new AuthenticationPrincipalArgumentResolver()).build();
        }

        ResultActions bind(String content,String role) throws Exception { return request(false,content,role,INGEST); }
        ResultActions callback(String content,String role) throws Exception { return callback(content,role,SCANNER); }
        ResultActions callback(String content,String role,String subject) throws Exception { return request(true,content,role,subject); }

        ResultActions request(boolean callback,String jsonVersion,String role,String subject) throws Exception {
            var jwt=Jwt.withTokenValue("synthetic-not-a-credential").header("alg","none").subject(subject)
                .claim("realm_access",Map.of("roles",List.of(role))).build();
            SecurityContextHolder.getContext().setAuthentication(new JwtAuthenticationToken(jwt));
            try {
                var request=callback?post(PATH+"/scan-results"):put(PATH+"/object");
                var extras=callback?",\"eventId\":\"synthetic-event\",\"verdict\":\"CLEAN\"":",\"sizeBytes\":12";
                var body="""
                    {"objectKey":"%s","objectVersion":"%s","sha256":"%s"%s}
                    """.formatted(KEY,jsonVersion,DIGEST,extras);
                return mvc.perform(request.contentType(MediaType.APPLICATION_JSON).characterEncoding(StandardCharsets.UTF_8).content(body));
            } finally { SecurityContextHolder.clearContext(); }
        }

        JdbcClient.StatementSpec statement(String sql) {
            var bound=new HashMap<String,Object>();
            var s=sql.stripLeading();
            final String kind;
            if(s.startsWith("select set_config("))kind="scope";
            else if(s.startsWith("select object_key,object_version,sha256,size_bytes,state"))kind="lock";
            else if(s.startsWith("update admission_document set object_version"))kind="bind";
            else if(s.startsWith("insert into admission_document_verdict")) {
                assertTrue(s.contains("sha256,verdict,scanner_subject)"));
                assertTrue(s.contains("values(:school,:doc,:event,:version,:digest,:verdict,:scanner) on conflict do nothing"));
                kind="verdict";
            }
            else if(s.startsWith("select object_version,sha256,verdict from admission_document_verdict")) {
                assertTrue(!s.contains("scanner_subject"));
                kind="prior-verdict";
            }
            else if(s.startsWith("select case when coalesce(bool_or"))kind="recompute";
            else if(s.startsWith("update admission_document set state"))kind="state";
            else if(s.startsWith("insert into audit_event"))kind="audit";
            else throw new AssertionError("Unexpected document SQL fixture path: "+sql);
            return JdbcClient.StatementSpec.class.cast(Proxy.newProxyInstance(getClass().getClassLoader(),
                new Class<?>[]{JdbcClient.StatementSpec.class},(proxy,method,args)->switch(method.getName()) {
                    case "param" -> { bound.put((String)args[0],args[1]); yield proxy; }
                    case "update" -> {
                        calls.add(kind);
                        assertEquals(List.of(SCHOOL,DOC),List.of(bound.get("school"),bound.get("doc")));
                        if(kind.equals("verdict")&&verdict!=null) yield 0;
                        mutations.add(kind.equals("audit")?(String)bound.get("action"):kind);
                        if(kind.equals("bind"))row=new BoundDocument(KEY,roundTrip((String)bound.get("version")),
                            (String)bound.get("digest"),(Long)bound.get("size"),"SCANNING");
                        if(kind.equals("verdict")) {
                            assertEquals("synthetic-event",bound.get("event"));
                            scannerSubject=(String)bound.get("scanner");
                            verdict=new StoredVerdict(roundTrip((String)bound.get("version")),(String)bound.get("digest"),
                                (String)bound.get("verdict"));
                        }
                        if(kind.equals("state"))row=new BoundDocument(KEY,row.objectVersion(),row.sha256(),row.sizeBytes(),(String)bound.get("state"));
                        yield 1;
                    }
                    case "query" -> query(kind,bound);
                    default -> throw new AssertionError("Unexpected document query operation: "+method.getName());
                }));
        }

        Object query(String kind,Map<String,Object> bound) {
            return Proxy.newProxyInstance(getClass().getClassLoader(),new Class<?>[]{JdbcClient.MappedQuerySpec.class},
                (proxy,method,args)->{
                    calls.add(kind);
                    return switch(kind+"/"+method.getName()) {
                        case "scope/single" -> { assertEquals(SCHOOL.toString(),bound.get("school")); yield SCHOOL.toString(); }
                        case "lock/optional" -> {
                            assertEquals(Map.of("school",SCHOOL,"doc",DOC),bound);
                            yield Optional.of(row);
                        }
                        case "prior-verdict/single" -> {
                            assertEquals(Map.of("school",SCHOOL,"doc",DOC,"event","synthetic-event"),bound);
                            yield verdict;
                        }
                        case "recompute/single" -> {
                            assertEquals(Map.of("school",SCHOOL,"doc",DOC,"version",row.objectVersion(),"digest",DIGEST),bound);
                            yield "CLEAN";
                        }
                        default -> throw new AssertionError("Unexpected document query: "+kind+"/"+method.getName());
                    };
                });
        }
    }
}
