package com.eduverse;

import static org.junit.jupiter.api.Assertions.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.lang.reflect.Proxy;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.security.oauth2.server.resource.authentication.JwtAuthenticationToken;
import org.springframework.security.web.method.annotation.AuthenticationPrincipalArgumentResolver;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;

final class LibraryAccessionInventoryContractTest {
    private static final UUID SCHOOL=new UUID(0,10),OTHER_SCHOOL=new UUID(0,11),BOOK=new UUID(0,20),OTHER_BOOK=new UUID(0,21);
    private static final String ACTOR="synthetic-library-reader",CODE="ABC-1";
    private static final ObjectMapper JSON=new ObjectMapper();

    @Test void exactActiveAndRetiredRecordsHaveNoBorrowerReceiptOrAvailabilityFields() throws Exception {
        for(String grant:List.of("library.read","library.manage")){
            var f=new Fixture(grant);
            var body=f.request(SCHOOL,BOOK,CODE).andExpect(status().isOk())
                .andExpect(header().string("Cache-Control","no-store")).andReturn().getResponse().getContentAsString();
            assertEquals(JSON.readTree("""
                {"bookId":"00000000-0000-0000-0000-000000000014","accessionCode":"ABC-1","status":"RETIRED","revision":3}
                """),JSON.readTree(body));
            f.request(OTHER_SCHOOL,BOOK,CODE).andExpect(status().isOk())
                .andExpect(jsonPath("$.status").value("ACTIVE")).andExpect(jsonPath("$.revision").value(0));
            assertEquals(2,f.lookups);
        }
    }

    @Test void exactEqualityIsNotPrefixOrSiblingBookAndNoScopedAccessIsInferred() throws Exception {
        var f=new Fixture("library.read");
        f.request(SCHOOL,BOOK,"ABC").andExpect(status().isNotFound());
        f.request(SCHOOL,OTHER_BOOK,CODE).andExpect(status().isNotFound());
        f.request(SCHOOL,BOOK,"ABC*").andExpect(status().isBadRequest());
        assertEquals(2,f.lookups);
        var denied=new Fixture("library.loans.issue");
        denied.request(SCHOOL,BOOK,CODE).andExpect(status().isForbidden());
        assertEquals(0,denied.lookups);
        var moduleOff=new Fixture("library.read");
        moduleOff.moduleEnabled=false;
        moduleOff.request(SCHOOL,BOOK,CODE).andExpect(status().isForbidden());
        assertEquals(0,moduleOff.lookups);
        var revoked=new Fixture("library.read");
        revoked.revokeAfterRead=true;
        revoked.request(SCHOOL,BOOK,CODE).andExpect(status().isForbidden());
        assertEquals(1,revoked.lookups);
        assertEquals(List.of("scope","lock","library.manage","library.read","lookup","library.manage","library.read"),revoked.calls);
    }

    private static final class Fixture {
        final List<String> calls=new ArrayList<>();
        final String grant;
        UUID current;
        boolean moduleEnabled=true,revokeAfterRead=false;
        int lookups;
        final MockMvc mvc;

        Fixture(String grant) {
            this.grant=grant;
            JdbcClient db=this::statement;
            var schools=new SchoolService(db) {
                @Override void scope(UUID school) {current=school;calls.add("scope");}
                @Override boolean hasPermission(String actor,UUID school,String permission) {
                    assertEquals(ACTOR,actor);assertEquals(current,school);calls.add(permission);
                    return moduleEnabled&&grant.equals(permission)&&!(revokeAfterRead&&lookups>0);
                }
            };
            mvc=MockMvcBuilders.standaloneSetup(new SchoolLibrary(new SchoolLibraryService(db,schools)))
                .setCustomArgumentResolvers(new AuthenticationPrincipalArgumentResolver()).build();
        }

        ResultActions request(UUID school,UUID book,String accession) throws Exception {
            var jwt=Jwt.withTokenValue("synthetic-fixture-value").header("alg","none").subject(ACTOR).build();
            SecurityContextHolder.getContext().setAuthentication(new JwtAuthenticationToken(jwt));
            try {
                return mvc.perform(post("/api/v1/schools/"+school+"/library/books/"+book+"/copies/lookup")
                    .contentType(MediaType.APPLICATION_JSON).content(JSON.writeValueAsString(Map.of("accessionCode",accession))));
            } finally {SecurityContextHolder.clearContext();}
        }

        JdbcClient.StatementSpec statement(String sql) {
            var bindings=new HashMap<String,Object>();
            boolean lock=sql.contains("pg_advisory_xact_lock_shared(");
            if(!lock) {
                assertEquals("select book_id,accession_code,status,revision from library_copy where school_id=:school and book_id=:book and accession_code=:code",
                    sql.strip().replaceAll("\\s+"," "));
            }
            return JdbcClient.StatementSpec.class.cast(Proxy.newProxyInstance(getClass().getClassLoader(),
                new Class<?>[]{JdbcClient.StatementSpec.class},(p,m,args)->switch(m.getName()){
                    case "param" -> {bindings.put((String)args[0],args[1]);yield p;}
                    case "query" -> {
                        assertEquals(lock?Integer.class:LibraryAccessionRecord.class,args[0]);
                        yield mapped(lock,bindings);
                    }
                    default -> throw new AssertionError("Unexpected or non-read operation: "+m.getName());
                }));
        }

        Object mapped(boolean lock,Map<String,Object> bindings) {
            return Proxy.newProxyInstance(getClass().getClassLoader(),new Class<?>[]{JdbcClient.MappedQuerySpec.class},(p,m,args)->{
                if(lock&&m.getName().equals("single")){
                    calls.add("lock");
                    assertEquals(Map.of("key","eduverse:school-module:"+current+":library"),bindings);
                    return 1;
                }
                assertFalse(lock);assertEquals("optional",m.getName());
                calls.add("lookup");lookups++;
                assertEquals(current,bindings.get("school"));
                assertEquals(java.util.Set.of("school","book","code"),bindings.keySet());
                if(!BOOK.equals(bindings.get("book"))||!CODE.equals(bindings.get("code"))) return Optional.empty();
                boolean primary=SCHOOL.equals(current);
                return Optional.of(new LibraryAccessionRecord(BOOK,CODE,primary?"RETIRED":"ACTIVE",primary?3:0));
            });
        }
    }
}
