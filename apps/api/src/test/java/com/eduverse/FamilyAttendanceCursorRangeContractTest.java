package com.eduverse;

import static org.junit.jupiter.api.Assertions.assertAll;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.header;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.lang.reflect.Proxy;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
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

final class FamilyAttendanceCursorRangeContractTest {
    private static final String ACTOR="synthetic-attendance-reader";
    private static final UUID SCHOOL=new UUID(0,1),STUDENT=new UUID(0,2),YEAR=new UUID(0,3);
    private static final LocalDate FROM=LocalDate.of(2028,2,28),TO=LocalDate.of(2028,3,1);
    private static final String PATH="/api/v1/schools/"+SCHOOL+"/my-attendance";
    private static final List<String> READ=List.of("scope","link","module-lock","available","entries");

    @Test void ownAndGuardianRoutesRejectPreviouslyAcceptedOutOfRangeCursor() {
        assertAll(
            () -> rejected(false,FROM.minusDays(1)),
            () -> rejected(false,TO.plusDays(1)),
            () -> rejected(true,FROM.minusDays(1)),
            () -> rejected(true,TO.plusDays(1)));
    }

    @Test void bothInclusiveDateBoundariesRetainTheExactOwnAndLinkedQueries() throws Exception {
        for(boolean guardian : List.of(false,true)) {
            for(var boundary : List.of(FROM,TO)) {
                var fixture=new Fixture(guardian);
                fixture.request(cursor(boundary)).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"));
                assertEquals(READ,fixture.calls);
                assertEquals(Map.of("school",SCHOOL,"actor",ACTOR,"student",STUDENT,"from",FROM,"to",TO,
                    "limit",50,"cursorDay",boundary,"cursorYear",YEAR),fixture.boundEntries);
            }
        }
    }

    @Test void absentMalformedUnlinkedAndDisabledRequestsKeepTheirPreviousBehaviors() throws Exception {
        var firstPage=new Fixture(false);
        firstPage.request(null).andExpect(status().isOk());
        assertEquals(READ,firstPage.calls);
        assertEquals(Map.of("school",SCHOOL,"actor",ACTOR,"student",STUDENT,"from",FROM,"to",TO,"limit",50),firstPage.boundEntries);
        var malformed=new Fixture(true);
        malformed.request("2028-02-30~"+YEAR).andExpect(status().isBadRequest());
        assertEquals(List.of(),malformed.calls);
        var unlinked=new Fixture(true);
        unlinked.linked=false;
        unlinked.request(cursor(TO.plusDays(1))).andExpect(status().isNotFound());
        assertEquals(List.of("scope","link"),unlinked.calls);
        var disabled=new Fixture(false);
        disabled.available=false;
        disabled.request(cursor(TO.plusDays(1))).andExpect(status().isForbidden());
        assertEquals(List.of("scope","link","module-lock","available"),disabled.calls);
    }

    private static void rejected(boolean guardian,LocalDate date) throws Exception {
        var fixture=new Fixture(guardian);
        fixture.request(cursor(date)).andExpect(status().isBadRequest());
        assertEquals(List.of("scope","link","module-lock","available"),fixture.calls);
    }

    private static String cursor(LocalDate date) { return date+"~"+YEAR; }

    private static final class Fixture {
        final List<String> calls=new ArrayList<>();
        final MockMvc mvc;
        final boolean guardian;
        boolean linked=true,available=true;
        Map<String,Object> boundEntries;

        Fixture(boolean guardian) {
            this.guardian=guardian;
            JdbcClient db=this::statement;
            var schools=new SchoolService(db) {
                @Override void scope(UUID school) { assertEquals(SCHOOL,school); calls.add("scope"); }
            };
            mvc=MockMvcBuilders.standaloneSetup(new FamilyAttendance(new FamilyAttendanceService(db,schools)))
                .setCustomArgumentResolvers(new AuthenticationPrincipalArgumentResolver()).build();
        }

        ResultActions request(String after) throws Exception {
            var jwt=Jwt.withTokenValue("synthetic-not-a-credential").header("alg","none").subject(ACTOR).build();
            SecurityContextHolder.getContext().setAuthentication(new JwtAuthenticationToken(jwt));
            try {
                var request=get(guardian?PATH+"/children/"+STUDENT:PATH).param("from",FROM.toString()).param("to",TO.toString());
                if(after!=null)request.param("after",after);
                return mvc.perform(request);
            } finally { SecurityContextHolder.clearContext(); }
        }

        JdbcClient.StatementSpec statement(String sql) {
            var bound=new HashMap<String,Object>();
            var statement=sql.stripLeading();
            final String kind;
            if(statement.startsWith("select scope.student_id"))kind="link";
            else if(statement.contains("pg_advisory_xact_lock_shared("))kind="module-lock";
            else if(statement.startsWith("select coalesce(setting.enabled,catalog.default_enabled)"))kind="available";
            else if(statement.startsWith("select concat(a.session_date"))kind="entries";
            else throw new AssertionError("Unexpected family read SQL: "+sql);
            return JdbcClient.StatementSpec.class.cast(Proxy.newProxyInstance(getClass().getClassLoader(),
                new Class<?>[]{JdbcClient.StatementSpec.class}, (proxy,method,args)->switch(method.getName()) {
                    case "param" -> { bound.put((String)args[0],args[1]); yield proxy; }
                    case "query" -> {
                        calls.add(kind);
                        if(kind.equals("link")) {
                            assertEquals(guardian?Map.of("school",SCHOOL,"actor",ACTOR,"child",STUDENT):Map.of("school",SCHOOL,"actor",ACTOR),bound);
                            assertEquals(guardian,sql.contains("guardian_relationship"));
                        }
                        if(kind.equals("module-lock"))assertEquals(Map.of("key","eduverse:school-module:"+SCHOOL+":attendance"),bound);
                        if(kind.equals("entries")) {
                            assertEquals(guardian,sql.contains("guardian_relationship"));
                            boundEntries=Map.copyOf(bound);
                        }
                        yield query(kind);
                    }
                    default -> throw new AssertionError("Family read must not perform "+method.getName());
                }));
        }

        Object query(String kind) {
            return Proxy.newProxyInstance(getClass().getClassLoader(),new Class<?>[]{JdbcClient.MappedQuerySpec.class},
                (proxy,method,args)->switch(kind+"/"+method.getName()) {
                    case "link/optional" -> linked?Optional.of(STUDENT):Optional.empty();
                    case "module-lock/single" -> 1;
                    case "available/single" -> available;
                    case "entries/list" -> List.of();
                    default -> throw new AssertionError("Unexpected family read query: "+kind+"/"+method.getName());
                });
        }
    }
}
