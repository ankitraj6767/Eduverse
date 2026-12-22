package com.eduverse;

import static org.junit.jupiter.api.Assertions.assertAll;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.lang.reflect.Proxy;
import java.nio.charset.StandardCharsets;
import java.time.OffsetDateTime;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.postgresql.core.Encoding;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.security.oauth2.server.resource.authentication.JwtAuthenticationToken;
import org.springframework.security.web.method.annotation.AuthenticationPrincipalArgumentResolver;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;
import org.springframework.web.server.ResponseStatusException;

final class SchoolDisplayNameContractTest {
    private static final UUID SCHOOL=new UUID(0,1);
    private static final String ACTOR="synthetic-school-configurer",VALID_NAME="शिक्षा 🏫";
    private static final String BRAND="/api/v1/schools/"+SCHOOL+"/branding", CREATE="/api/v1/platform/schools";

    @Test void invalidPublicBrandNamesCannotPublishOrChangeRevision() {
        assertAll(
            () -> rejected(true,"School\\u0000name",List.of("require")),
            () -> rejected(true,"School\\uD83C name",List.of("require")),
            () -> rejected(true,"School\\uDFEB name",List.of("require")));
    }

    @Test void invalidProvisionedNamesNeverInsertOrIssueOwnerInvite() {
        assertAll(
            () -> rejected(false,"School\\u0000name",List.of()),
            () -> rejected(false,"School\\uD83C name",List.of()),
            () -> rejected(false,"School\\uDFEB name",List.of()));
    }

    @Test void validLocalNameRetainsItsFullSurrogatePairAndExactBrandingControls() throws Exception {
        var edit=new Fixture();
        edit.request(true,"  शिक्षा \\uD83C\\uDFEB  ").andExpect(status().isOk());
        assertEquals(List.of("require","scope","brand","require","audit","require"),edit.calls);
        assertEquals(VALID_NAME,edit.savedName);
        assertEquals(true,edit.savedBrand.get("published"));
        assertEquals("hi-IN",edit.savedBrand.get("locale"));
        assertEquals("Asia/Kolkata",edit.savedBrand.get("zone"));
        assertEquals(4L,edit.savedBrand.get("revision"));
        var create=new Fixture();
        create.request(false,"  "+VALID_NAME+"  ").andExpect(status().isCreated());
        assertEquals(List.of("scope","settings","settings","create","role","grant","invite","audit"),create.calls);
        assertEquals(VALID_NAME,create.savedName);
    }

    @Test void existingAuthoritiesStillRejectBeforeInvalidNameCanTriggerAnyWrites() throws Exception {
        var brand=new Fixture();
        brand.authorized=false;
        brand.request(true,"School\\uD83C name").andExpect(status().isForbidden());
        assertEquals(List.of("require"),brand.calls);
        var create=new Fixture();
        create.authorized=false;
        create.request(false,"School\\uD83C name").andExpect(status().isForbidden());
        assertEquals(List.of(),create.calls);
    }

    @Test void pinnedDriverChangesMalformedSurrogatesButPreservesHindiAndSupplementaryScalars() throws Exception {
        var encoding=Encoding.getDatabaseEncoding("UTF8");
        var unpaired="School\uD83C name";
        assertNotEquals(unpaired,encoding.decode(encoding.encode(unpaired)));
        assertEquals("School? name",encoding.decode(encoding.encode(unpaired)));
        assertEquals(VALID_NAME,encoding.decode(encoding.encode(VALID_NAME)));
    }

    private static void rejected(boolean branding,String raw,List<String> calls) throws Exception {
        var fixture=new Fixture();
        fixture.request(branding,raw).andExpect(status().isBadRequest());
        assertEquals(calls,fixture.calls);
    }

    private static final class Fixture {
        final List<String> calls=new ArrayList<>();
        final MockMvc mvc;
        boolean authorized=true;
        String savedName;
        Map<String,Object> savedBrand;

        Fixture() {
            JdbcClient db=this::statement;
            var schools=new SchoolService(db) {
                @Override void require(String actor,UUID school,String permission) {
                    assertEquals(List.of(ACTOR,SCHOOL,"schools.brand.configure"),List.of(actor,school,permission));
                    calls.add("require");
                    if(!authorized)throw new ResponseStatusException(HttpStatus.FORBIDDEN);
                }
                @Override void scope(UUID school) { calls.add("scope"); }
            };
            var invites=new SchoolInvitationService(db,schools) {
                @Override IssuedInvite issueInitialOwner(String actor,UUID school,UUID role,String email) {
                    assertEquals(ACTOR,actor);
                    calls.add("invite");
                    return new IssuedInvite(new UUID(0,2),OffsetDateTime.parse("2027-01-01T09:30:00Z"),"synthetic-invite");
                }
            };
            mvc=MockMvcBuilders.standaloneSetup(new SchoolDirectory(schools),
                new PlatformSchools(new PlatformProvisioningService(db,schools,invites,ACTOR)))
                .setCustomArgumentResolvers(new AuthenticationPrincipalArgumentResolver()).build();
        }

        ResultActions request(boolean branding,String displayNameJsonContent) throws Exception {
            var jwt=Jwt.withTokenValue("synthetic-not-a-credential").header("alg","none").subject(ACTOR)
                .claim("realm_access",Map.of("roles",authorized?List.of("eduverse-platform-admin"):List.of())).build();
            SecurityContextHolder.getContext().setAuthentication(new JwtAuthenticationToken(jwt));
            try {
                MockHttpServletRequestBuilder route=branding?put(BRAND):post(CREATE);
                String extras=branding?",\"publicEnabled\":true,\"expectedRevision\":4":",\"slug\":\"synthetic\",\"ownerEmail\":\"example@example.com\"";
                String body="""
                    {"displayName":"%s","locale":"hi-in","timezone":"Asia/Kolkata","brandColor":"#123ABC"%s}
                    """.formatted(displayNameJsonContent,extras);
                return mvc.perform(route.characterEncoding(StandardCharsets.UTF_8).contentType(MediaType.APPLICATION_JSON).content(body));
            } finally { SecurityContextHolder.clearContext(); }
        }

        JdbcClient.StatementSpec statement(String sql) {
            var bound=new HashMap<String,Object>();
            var statement=sql.stripLeading();
            final String kind;
            if(statement.startsWith("update school set display_name"))kind="brand";
            else if(statement.startsWith("select set_config("))kind="settings";
            else if(statement.startsWith("insert into school("))kind="create";
            else if(statement.startsWith("insert into school_role"))kind="role";
            else if(statement.startsWith("insert into role_permission"))kind="grant";
            else if(statement.startsWith("insert into audit_event"))kind="audit";
            else throw new AssertionError("Unexpected SQL fixture path: "+sql);
            return JdbcClient.StatementSpec.class.cast(Proxy.newProxyInstance(getClass().getClassLoader(),
                new Class<?>[]{JdbcClient.StatementSpec.class}, (proxy,method,args)->switch(method.getName()) {
                    case "param" -> { bound.put((String)args[0],args[1]); yield proxy; }
                    case "query" -> { calls.add(kind); yield query(kind,bound); }
                    case "update" -> { calls.add(kind); if(kind.equals("create"))savedName=(String)bound.get("name"); yield 1; }
                    default -> throw new AssertionError("Unexpected statement operation: "+method.getName());
                }));
        }

        Object query(String kind,Map<String,Object> bound) {
            return Proxy.newProxyInstance(getClass().getClassLoader(),new Class<?>[]{JdbcClient.MappedQuerySpec.class},
                (proxy,method,args)->switch(kind+"/"+method.getName()) {
                    case "settings/single" -> "synthetic-scope";
                    case "brand/optional" -> {
                        assertEquals(SCHOOL,bound.get("school"));
                        savedBrand=Map.copyOf(bound);savedName=(String)bound.get("name");
                        yield Optional.of(new BrandConfiguration("synthetic",savedName,"#123ABC","Asia/Kolkata","hi-IN",true,5L));
                    }
                    default -> throw new AssertionError("Unexpected fixture query: "+kind+"/"+method.getName());
                });
        }
    }
}
