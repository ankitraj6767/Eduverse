package com.eduverse;

import static org.junit.jupiter.api.Assertions.assertAll;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.header;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.lang.reflect.Proxy;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.security.oauth2.server.resource.authentication.JwtAuthenticationToken;
import org.springframework.security.web.method.annotation.AuthenticationPrincipalArgumentResolver;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;

final class LibraryIsbnSearchContractTest {
    private static final UUID SCHOOL=new UUID(0,10),BOOK=new UUID(0,20);
    private static final String ACTOR="synthetic-library-reader",ISBN="9780306406157",TITLE="Field Study",AUTHOR="An Author";
    private static final String BASE="/api/v1/schools/"+SCHOOL;
    private static final ObjectMapper JSON=new ObjectMapper();

    @Test void exactValidIsbn10AndFormatted13ResolveTheStoredBookOnExistingRoutes() {
        assertAll(
            () -> alias(false,"0306406152"),
            () -> alias(true,"0-306-40615-2"),
            () -> alias(false,"978-0-306-40615-7"),
            () -> alias(true,"978 0 306 40615 7"));
    }

    @Test void ordinarySearchAndInvalidNumericTextKeepTheirOriginalLiteralSemantics() throws Exception {
        for(String ordinary:List.of("Field","An Au","97803",ISBN,"0306406153")) {
            var fixture=new Fixture(false);
            assertEquals(ordinary.equals("0306406153")?0:1,fixture.size(ordinary,null));
            assertFalse(fixture.catalogSql.contains("canonicalIsbn"));
            assertEquals(Map.of("school",SCHOOL,"limit",1,"search",ordinary),fixture.bindings);
        }
        var all=new Fixture(false);
        assertEquals(1,all.size(null,null));
        assertEquals(Map.of("school",SCHOOL,"limit",1),all.bindings);
    }

    @Test void existingCursorAndVisibilityAndAuthorityStillApply() throws Exception {
        var page=new Fixture(false);
        assertEquals(0,page.size(ISBN,BOOK));
        assertEquals(Map.of("school",SCHOOL,"limit",1,"search",ISBN,"after",BOOK),page.bindings);
        var hidden=new Fixture(false);
        hidden.published=false;
        assertEquals(0,hidden.size(ISBN,null));
        assertTrue(hidden.catalogSql.contains("b.state='PUBLISHED'"));
        var staff=new Fixture(true);
        staff.published=false;
        assertEquals(1,staff.size(ISBN,null));
        assertEquals(List.of("scope","titleAuthority","lock","titleAuthority","books","titleAuthority"),staff.calls);
        var memberDenied=new Fixture(false);
        memberDenied.allowed=false;
        memberDenied.request("0306406152",null).andExpect(status().isForbidden());
        assertEquals(List.of("scope","lock","membership"),memberDenied.calls);
        var staffDenied=new Fixture(true);
        staffDenied.allowed=false;
        staffDenied.request("0306406152",null).andExpect(status().isForbidden());
        assertEquals(List.of("scope","titleAuthority"),staffDenied.calls);
    }

    private static void alias(boolean staff,String raw) throws Exception {
        var fixture=new Fixture(staff);
        assertEquals(1,fixture.size(raw,null));
        assertEquals(Map.of("school",SCHOOL,"limit",1,"search",raw,"canonicalIsbn",ISBN),fixture.bindings);
        assertTrue(fixture.catalogSql.contains("starts_with(b.isbn,:search) or b.isbn=:canonicalIsbn)"));
        var cursor=new Fixture(staff);
        assertEquals(0,cursor.size(raw,BOOK));
        assertEquals(BOOK,cursor.bindings.get("after"));
    }

    private static final class Fixture {
        final List<String> calls=new ArrayList<>();
        final boolean staff;
        boolean allowed=true,published=true;
        final MockMvc mvc;
        Map<String,Object> bindings;
        String catalogSql;

        Fixture(boolean staff) {
            this.staff=staff;
            JdbcClient db=this::statement;
            var schools=new SchoolService(db) {
                @Override void scope(UUID school) { assertEquals(SCHOOL,school); calls.add("scope"); }
                @Override boolean hasPermission(String actor,UUID school,String permission) {
                    assertEquals(List.of(ACTOR,SCHOOL),List.of(actor,school));
                    calls.add(permission);
                    return allowed&&permission.equals("library.read");
                }
            };
            mvc=MockMvcBuilders.standaloneSetup(new SchoolLibrary(new SchoolLibraryService(db,schools)))
                .setCustomArgumentResolvers(new AuthenticationPrincipalArgumentResolver()).build();
        }

        int size(String search,UUID after) throws Exception {
            return JSON.readTree(request(search,after).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andReturn().getResponse().getContentAsString()).size();
        }

        ResultActions request(String search,UUID after) throws Exception {
            var jwt=Jwt.withTokenValue("synthetic-not-a-credential").header("alg","none").subject(ACTOR).build();
            SecurityContextHolder.getContext().setAuthentication(new JwtAuthenticationToken(jwt));
            try {
                var request=get(BASE+(staff?"/library/books":"/my-library")).param("limit","1");
                if(search!=null)request.param("search",search);
                if(after!=null)request.param("after",after.toString());
                return mvc.perform(request);
            } finally { SecurityContextHolder.clearContext(); }
        }

        JdbcClient.StatementSpec statement(String sql) {
            var bound=new HashMap<String,Object>();
            var kind=sql.contains("pg_advisory_xact_lock_shared(")?"lock":
                sql.contains("rp.permission='library.manage'")?"titleAuthority":
                sql.stripLeading().startsWith("select exists(select 1 from school_membership")?"membership":
                sql.contains("from library_book b")?"books":null;
            if(kind==null) throw new AssertionError("Unexpected SQL: "+sql);
            return JdbcClient.StatementSpec.class.cast(Proxy.newProxyInstance(getClass().getClassLoader(),
                new Class<?>[]{JdbcClient.StatementSpec.class},(proxy,method,args)->switch(method.getName()) {
                    case "param" -> { bound.put((String)args[0],args[1]); yield proxy; }
                    case "query" -> { calls.add(kind); yield query(kind,sql,bound); }
                    default -> throw new AssertionError("Read must not perform "+method.getName());
                }));
        }

        Object query(String kind,String sql,Map<String,Object> bound) {
            return Proxy.newProxyInstance(getClass().getClassLoader(),new Class<?>[]{JdbcClient.MappedQuerySpec.class},
                (proxy,method,args)->switch(kind+"/"+method.getName()) {
                    case "lock/single" -> { assertEquals("eduverse:school-module:"+SCHOOL+":library",bound.get("key")); yield 1; }
                    case "membership/single" -> { assertEquals(Map.of("school",SCHOOL,"actor",ACTOR),bound); yield allowed; }
                    case "titleAuthority/single" -> { assertEquals(Map.of("school",SCHOOL,"actor",ACTOR,"write",false),bound); yield allowed; }
                    case "books/list" -> records(sql,bound);
                    default -> throw new AssertionError("Unexpected query: "+kind+"/"+method.getName());
                });
        }

        List<?> records(String sql,Map<String,Object> bound) {
            catalogSql=sql;bindings=Map.copyOf(bound);
            assertTrue(sql.contains("where b.school_id=:school"));
            assertEquals(SCHOOL,bound.get("school"));
            assertEquals(!staff,sql.contains("b.state='PUBLISHED'"));
            assertEquals(1,bound.get("limit"));
            assertTrue(sql.endsWith("order by b.id limit :limit"));
            if(!staff&&!published)return List.of();
            if(bound.get("after") instanceof UUID after&&(after.equals(BOOK)||after.compareTo(BOOK)>0)) {
                assertTrue(sql.contains(" and b.id>:after"));
                return List.of();
            }
            // Apply the existing SQL's documented prefix predicates and exact ISBN equality
            // to one synthetic canonical row; no database parser or connection is used.
            if(bound.get("search") instanceof String search) {
                assertTrue(sql.contains("starts_with(lower(b.title),lower(:search))"));
                assertTrue(sql.contains("starts_with(lower(b.author),lower(:search))"));
                assertTrue(sql.contains("starts_with(b.isbn,:search)"));
                var lower=search.toLowerCase(Locale.ROOT);
                if(!TITLE.toLowerCase(Locale.ROOT).startsWith(lower)&&!AUTHOR.toLowerCase(Locale.ROOT).startsWith(lower)
                    &&!ISBN.startsWith(search)&&!(sql.contains("b.isbn=:canonicalIsbn")&&ISBN.equals(bound.get("canonicalIsbn"))))return List.of();
            }
            return staff?List.of(new StaffLibraryBook(BOOK,TITLE,AUTHOR,ISBN,published?"PUBLISHED":"DRAFT",1,2,2)):
                List.of(new MemberLibraryBook(BOOK,TITLE,AUTHOR,ISBN,2,2));
        }
    }
}
