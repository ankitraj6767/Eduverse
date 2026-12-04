package com.eduverse;

import static org.junit.jupiter.api.Assertions.assertAll;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.header;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.SerializationFeature;
import java.lang.reflect.Proxy;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.springframework.http.converter.json.Jackson2ObjectMapperBuilder;
import org.springframework.http.converter.json.MappingJackson2HttpMessageConverter;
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

    @Test void authorizedEmptyAndUnavailableFinalExactLinkAreDistinct() throws Exception {
        for(boolean guardian:new boolean[]{false,true}) {
            var eligible=new Fixture(guardian);
            eligible.request(null).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.length()").value(0));
            assertEquals(List.of("scope","link","module-lock","available","entries"),eligible.calls);

            var unavailable=new Fixture(guardian);
            unavailable.finalLink=false;
            unavailable.request(null).andExpect(status().isNotFound());
            assertEquals(List.of("scope","link","module-lock","available","entries"),unavailable.calls);
        }
    }

    @Test void exactCompositeCursorKeepsBothSameDatePlacementsAcrossPages() throws Exception {
        var sameDate=FROM.plusDays(1); // leap day
        var moreRecentCursor=sameDate+"~"+YEAR;
        var earlierYear=new UUID(0,0x2);
        var secondCursor=sameDate+"~"+earlierYear;
        // Synthetic database return values, not a PostgreSQL execution or a new placement.
        var marked=List.of(new FamilyAttendanceEntry(moreRecentCursor,sameDate,"LATE","First class","A","2028"),
            new FamilyAttendanceEntry(secondCursor,sameDate,"PRESENT","Other class","B","2027–28"));
        for(boolean guardian : List.of(false,true)) {
            var fixture=new Fixture(guardian);
            fixture.fixturePages=marked;
            var first=fixture.request(null,1).andExpect(status().isOk())
                .andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$[0].date").value(sameDate.toString()))
                .andExpect(jsonPath("$[0].status").value("LATE"))
                .andReturn().getResponse().getContentAsString();
            var after=new ObjectMapper().readTree(first).get(0).get("cursor").asText();
            assertEquals(moreRecentCursor,after);
            assertEquals(Map.of("school",SCHOOL,"actor",ACTOR,"student",STUDENT,"from",FROM,"to",TO,"limit",1),
                fixture.boundEntries);

            var second=fixture.request(after,1).andExpect(status().isOk())
                .andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$[0].date").value(sameDate.toString()))
                .andExpect(jsonPath("$[0].status").value("PRESENT"))
                .andExpect(jsonPath("$[0].classLabel").value("Other class"))
                .andReturn().getResponse().getContentAsString();
            var next=new ObjectMapper().readTree(second).get(0).get("cursor").asText();
            assertEquals(secondCursor,next);
            assertEquals(sameDate,fixture.boundEntries.get("cursorDay"));
            assertEquals(YEAR,fixture.boundEntries.get("cursorYear"));
            fixture.request(next,1).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
            assertEquals(sameDate,fixture.boundEntries.get("cursorDay"));
            assertEquals(earlierYear,fixture.boundEntries.get("cursorYear"));
            assertEquals(java.util.Collections.nCopies(3,READ).stream().flatMap(List::stream).toList(),fixture.calls);
        }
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
        boolean linked=true,available=true,finalLink=true;
        Map<String,Object> boundEntries;
        List<FamilyAttendanceEntry> fixturePages=List.of();

        Fixture(boolean guardian) {
            this.guardian=guardian;
            JdbcClient db=this::statement;
            var schools=new SchoolService(db) {
                @Override void scope(UUID school) { assertEquals(SCHOOL,school); calls.add("scope"); }
            };
            mvc=MockMvcBuilders.standaloneSetup(new FamilyAttendance(new FamilyAttendanceService(db,schools)))
                .setCustomArgumentResolvers(new AuthenticationPrincipalArgumentResolver())
                .setMessageConverters(new MappingJackson2HttpMessageConverter(Jackson2ObjectMapperBuilder.json()
                    .featuresToDisable(SerializationFeature.WRITE_DATES_AS_TIMESTAMPS).build()))
                .build();
        }

        ResultActions request(String after) throws Exception { return request(after,50); }

        ResultActions request(String after,int limit) throws Exception {
            var jwt=Jwt.withTokenValue("synthetic-not-a-credential").header("alg","none").subject(ACTOR).build();
            SecurityContextHolder.getContext().setAuthentication(new JwtAuthenticationToken(jwt));
            try {
                var request=get(guardian?PATH+"/children/"+STUDENT:PATH)
                    .param("from",FROM.toString()).param("to",TO.toString()).param("limit",Integer.toString(limit));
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
            else if(statement.startsWith("with current_link as"))kind="entries";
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
                            assertTrue(sql.contains("final_link.school_id=:school and final_link.student_id=:student"));
                            assertTrue(sql.contains("final_link.subject=:actor and final_link.revoked_at is null"));
                            assertTrue(sql.contains("member.subject=:actor and member.active"));
                            assertTrue(sql.contains("left join lateral ("));
                            assertTrue(sql.contains("a.school_id=:school and a.student_id=current_link.student_id and a.session_date between :from and :to"));
                            assertTrue(sql.contains("order by a.session_date desc,a.year_id desc limit :limit"));
                            assertEquals(bound.containsKey("cursorDay"),sql.contains("(a.session_date,a.year_id)<(:cursorDay,:cursorYear)"));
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
                    case "entries/list" -> page();
                    default -> throw new AssertionError("Unexpected family read query: "+kind+"/"+method.getName());
                });
        }
        List<FamilyAttendanceEntry> page() {
            if(!finalLink)return List.of();
            var day=(LocalDate)boundEntries.get("cursorDay");
            var year=(UUID)boundEntries.get("cursorYear");
            var page=fixturePages.stream().filter(row -> {
                var exact=FamilyAttendanceCursor.parse(row.cursor());
                return day==null||row.date().isBefore(day)||(row.date().equals(day)&&exact.year().compareTo(year)<0);
            }).limit((int)boundEntries.get("limit")).toList();
            return page.isEmpty()?List.of(new FamilyAttendanceEntry(null,null,null,null,null,null)):page;
        }
    }
}
