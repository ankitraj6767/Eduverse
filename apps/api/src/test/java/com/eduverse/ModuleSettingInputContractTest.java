package com.eduverse;

import static org.junit.jupiter.api.Assertions.assertAll;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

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

final class ModuleSettingInputContractTest {
    private static final String ACTOR="synthetic-module-configurer",MODULE="learning";
    private static final UUID SCHOOL=new UUID(0,1);
    private static final String ROUTE="/api/v1/schools/"+SCHOOL+"/modules/";
    private static final List<String> SCOPED=List.of("require","catalog","lock","require","scope");

    @Test void revisionIsAnExactIntegerNotATruncatedOrCoercedValue() {
        assertAll(
            () -> bad("{\"enabled\":true,\"expectedRevision\":0.9}"),
            () -> bad("{\"enabled\":false,\"expectedRevision\":3.9}"),
            () -> bad("{\"enabled\":false,\"expectedRevision\":\"3\"}"),
            () -> bad("{\"enabled\":false,\"expectedRevision\":3e0}"));
    }

    @Test void featureStateIsAnExactBooleanRatherThanStringOrNumber() {
        assertAll(
            () -> bad("{\"enabled\":\"true\",\"expectedRevision\":0}"),
            () -> bad("{\"enabled\":0,\"expectedRevision\":3}"));
    }

    @Test void missingNullAndOutOfRangeStillReachNoSettingsWork() {
        assertAll(
            () -> bad("{\"expectedRevision\":0}"),
            () -> bad("{\"enabled\":null,\"expectedRevision\":0}"),
            () -> bad("{\"enabled\":true}"),
            () -> bad("{\"enabled\":true,\"expectedRevision\":null}"),
            () -> bad("{\"enabled\":true,\"expectedRevision\":-1}"),
            () -> bad("{\"enabled\":true,\"expectedRevision\":9007199254740991}"),
            () -> bad("{\"enabled\":true,\"expectedRevision\":9223372036854775808}"));
    }

    @Test void exactValuesPreserveInsertUpdateAndStaleSemantics() throws Exception {
        var first=new Fixture();
        first.request("{\"enabled\":true,\"expectedRevision\":0,\"ignoredInfo\":\"v1\"}").andExpect(status().isOk());
        assertEquals(List.of("require","catalog","lock","require","scope","insert","audit"),first.calls);
        assertEquals(Map.of("school",SCHOOL,"module",MODULE,"enabled",true),first.writeParameters);
        var edit=new Fixture();
        edit.request("{\"enabled\":false,\"expectedRevision\":3}").andExpect(status().isOk());
        assertEquals(List.of("require","catalog","lock","require","scope","update","audit"),edit.calls);
        assertEquals(Map.of("school",SCHOOL,"module",MODULE,"enabled",false,"expected",3L),edit.writeParameters);
        var stale=new Fixture();
        stale.stale=true;
        stale.request("{\"enabled\":true,\"expectedRevision\":7}").andExpect(status().isConflict());
        var expected=new ArrayList<>(SCOPED);
        expected.add("update");
        assertEquals(expected,stale.calls);
    }

    @Test void reservedDaycareCannotEnableViaGenericSettingsEvenIfCatalogued() throws Exception {
        var notRegistered=new Fixture("daycare");
        notRegistered.catalogued=false;
        notRegistered.request("{\"enabled\":true,\"expectedRevision\":0}").andExpect(status().isNotFound());
        assertEquals(List.of("require","catalog"),notRegistered.calls);

        for (long revision : new long[]{0,3}) {
            var listed=new Fixture("daycare");
            listed.request("{\"enabled\":true,\"expectedRevision\":"+revision+"}").andExpect(status().isForbidden());
            assertEquals(List.of("require","catalog"),listed.calls);
        }
        for (String malformed : List.of("null","\"true\"","0")) {
            var invalid=new Fixture("daycare");
            invalid.request("{\"enabled\":"+malformed+",\"expectedRevision\":0}").andExpect(status().isBadRequest());
            assertEquals(List.of(),invalid.calls);
        }

        var disable=new Fixture("daycare");
        disable.request("{\"enabled\":false,\"expectedRevision\":3}").andExpect(status().isOk());
        assertEquals(List.of("require","catalog","lock","require","scope","update","audit"),disable.calls);
        assertEquals(Map.of("school",SCHOOL,"module","daycare","enabled",false,"expected",3L),disable.writeParameters);
    }

    private static void bad(String input)throws Exception {
        var fixture=new Fixture();
        fixture.request(input).andExpect(status().isBadRequest());
        assertEquals(List.of(),fixture.calls);
    }

    private static final class Fixture {
        final List<String> calls=new ArrayList<>();
        final MockMvc mvc;
        Map<String,Object> writeParameters;
        boolean stale;
        boolean catalogued=true;
        final String key;

        Fixture() { this(MODULE); }
        Fixture(String key) {
            this.key=key;
            JdbcClient db=this::statement;
            var schools=new SchoolService(db) {
                @Override void require(String subject,UUID school,String permission) {
                    assertEquals(List.of(ACTOR,SCHOOL,"schools.modules.manage"),List.of(subject,school,permission));
                    calls.add("require");
                }
                @Override void scope(UUID school) {
                    assertEquals(SCHOOL,school);
                    calls.add("scope");
                }
            };
            mvc=MockMvcBuilders.standaloneSetup(new SchoolModules(new SchoolModuleService(db,schools)))
                .setCustomArgumentResolvers(new AuthenticationPrincipalArgumentResolver()).build();
        }

        ResultActions request(String body) throws Exception {
            var jwt=Jwt.withTokenValue("synthetic-not-a-credential").header("alg","none").subject(ACTOR).build();
            SecurityContextHolder.getContext().setAuthentication(new JwtAuthenticationToken(jwt));
            try { return mvc.perform(put(ROUTE+key).contentType(MediaType.APPLICATION_JSON).content(body)); }
            finally { SecurityContextHolder.clearContext(); }
        }

        JdbcClient.StatementSpec statement(String sql) {
            var bound=new HashMap<String,Object>();
            var statement=sql.stripLeading();
            final String kind;
            if(statement.startsWith("select exists(select 1 from school_module_catalog"))kind="catalog";
            else if(statement.contains("pg_advisory_xact_lock("))kind="lock";
            else if(statement.startsWith("insert into school_module_setting"))kind="insert";
            else if(statement.startsWith("update school_module_setting"))kind="update";
            else if(statement.startsWith("insert into audit_event"))kind="audit";
            else throw new AssertionError("Unexpected SQL fixture path: "+sql);
            return JdbcClient.StatementSpec.class.cast(Proxy.newProxyInstance(getClass().getClassLoader(),
                new Class<?>[]{JdbcClient.StatementSpec.class}, (proxy,method,args)->switch(method.getName()) {
                    case "param" -> { bound.put((String)args[0],args[1]); yield proxy; }
                    case "query" -> { calls.add(kind); yield query(kind,bound); }
                    case "update" -> { calls.add(kind); assertEquals(SCHOOL,bound.get("school")); yield 1; }
                    default -> throw new AssertionError("Unexpected statement operation: "+method.getName());
                }));
        }

        Object query(String kind,Map<String,Object> parameters) {
            return Proxy.newProxyInstance(getClass().getClassLoader(),new Class<?>[]{JdbcClient.MappedQuerySpec.class},
                (proxy,method,args)->switch(kind+"/"+method.getName()) {
                    case "catalog/single" -> { assertEquals(key,parameters.get("key")); yield catalogued; }
                    case "lock/single" -> {
                        assertEquals("eduverse:school-module:"+SCHOOL+":"+key,parameters.get("key"));
                        yield 1;
                    }
                    case "insert/optional","update/optional" -> {
                        writeParameters=Map.copyOf(parameters);
                        if(stale)yield Optional.empty();
                        yield Optional.of(new SchoolModule(key,(Boolean)parameters.get("enabled"),
                            (Long)parameters.getOrDefault("expected",0L)+1));
                    }
                    default -> throw new AssertionError("Unexpected fixture query: "+kind+"/"+method.getName());
                });
        }
    }
}
