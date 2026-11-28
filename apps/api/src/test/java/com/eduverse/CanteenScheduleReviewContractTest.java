package com.eduverse;

import static org.junit.jupiter.api.Assertions.assertAll;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.lang.reflect.Proxy;
import java.sql.ResultSet;
import java.sql.ResultSetMetaData;
import java.sql.SQLException;
import java.time.LocalDate;
import java.time.LocalTime;
import java.time.OffsetDateTime;
import java.time.ZoneOffset;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.SimplePropertyRowMapper;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.security.oauth2.server.resource.authentication.JwtAuthenticationToken;
import org.springframework.security.web.method.annotation.AuthenticationPrincipalArgumentResolver;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;
import org.springframework.web.server.ResponseStatusException;

final class CanteenScheduleReviewContractTest {
    private static final String ACTOR="synthetic-independent-publisher";
    private static final UUID SCHOOL=new UUID(0,1),CATEGORY=new UUID(0,2),MENU=new UUID(0,3);
    private static final String PATH="/api/v1/schools/"+SCHOOL+"/canteen/categories/"+CATEGORY+"/menus/"+MENU;

    @Test void staleInstantsUnderTheSameZoneHidePublishAndBlockExactStateWrite() {
        var staleBoth=new Fixture();
        staleBoth.storedStart=staleBoth.storedStart.minusMinutes(30);
        staleBoth.storedEnd=staleBoth.storedEnd.minusMinutes(30);
        var staleEnd=new Fixture();
        staleEnd.storedEnd=staleEnd.storedEnd.plusMinutes(1);
        assertAll(() -> unpublishable(staleBoth),() -> unpublishable(staleEnd));
    }

    @Test void storedWallTimeThatIsAmbiguousUnderCurrentRulesStaysEditableButNotPublishable() throws Exception {
        var fixture=new Fixture();
        fixture.currentZone=fixture.storedZone="America/New_York";
        fixture.day=LocalDate.of(2030,11,3);
        fixture.wallStart=LocalTime.of(1,30);
        fixture.wallEnd=LocalTime.of(2,30);
        fixture.now=OffsetDateTime.parse("2030-11-02T10:00:00Z");
        fixture.storedStart=OffsetDateTime.parse("2030-11-03T05:30:00Z");
        fixture.storedEnd=OffsetDateTime.parse("2030-11-03T07:30:00Z");
        unpublishable(fixture);
    }

    @Test void matchingExactInstantsInJdbcUtcRepresentationStillAllowReviewedPublication() throws Exception {
        var fixture=new Fixture();
        fixture.actions().andExpect(status().isOk()).andExpect(jsonPath("$.canPublish").value(true));
        fixture.write("PUBLISHED",3).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(4));
        assertEquals(List.of("PUBLISHED","audit"),fixture.mutations);
    }

    @Test void originalZoneReviewerRevisionAndWithdrawalBehaviorStaysIntact() throws Exception {
        var replacedZone=new Fixture();
        replacedZone.storedZone="Asia/Kathmandu";
        unpublishable(replacedZone);
        var ownDraft=new Fixture();
        ownDraft.author=ACTOR;
        unpublishable(ownDraft);
        var denied=new Fixture();
        denied.allowed=false;
        denied.write("PUBLISHED",3).andExpect(status().isForbidden());
        assertEquals(List.of(),denied.mutations);
        var staleRev=new Fixture();
        staleRev.write("PUBLISHED",2).andExpect(status().isConflict());
        assertEquals(List.of(),staleRev.mutations);
        var withdrawal=new Fixture();
        withdrawal.state="PUBLISHED";
        withdrawal.storedEnd=withdrawal.storedEnd.plusMinutes(1);
        withdrawal.write("WITHDRAWN",3).andExpect(status().isOk());
        assertEquals(List.of("WITHDRAWN","audit"),withdrawal.mutations);
    }

    private static void unpublishable(Fixture fixture) {
        assertAll(
            () -> fixture.actions().andExpect(status().isOk()).andExpect(jsonPath("$.canPublish").value(false))
                .andExpect(jsonPath("$.canEdit").value(true)),
            () -> fixture.write("PUBLISHED",3).andExpect(status().isConflict()),
            () -> assertEquals(List.of(),fixture.mutations));
    }

    private static final class Fixture {
        final MockMvc mvc;
        final List<String> mutations=new ArrayList<>();
        String currentZone="Asia/Kolkata",storedZone=currentZone,author="synthetic-author",state="DRAFT";
        LocalDate day=LocalDate.of(2030,1,16);
        LocalTime wallStart=LocalTime.of(9,0),wallEnd=LocalTime.of(9,30);
        OffsetDateTime now=OffsetDateTime.parse("2030-01-15T07:00:00Z");
        OffsetDateTime storedStart=OffsetDateTime.parse("2030-01-16T03:30:00Z");
        OffsetDateTime storedEnd=OffsetDateTime.parse("2030-01-16T04:00:00Z");
        boolean allowed=true;

        Fixture() {
            JdbcClient db=this::statement;
            var schools=new SchoolService(db) {
                @Override void scope(UUID school) { assertEquals(SCHOOL,school); }
                @Override void require(String actor,UUID school,String permission) {
                    if(!hasPermission(actor,school,permission))throw new ResponseStatusException(HttpStatus.FORBIDDEN);
                }
                @Override boolean hasPermission(String actor,UUID school,String permission) {
                    assertEquals(List.of(ACTOR,SCHOOL),List.of(actor,school));
                    return allowed;
                }
            };
            mvc=MockMvcBuilders.standaloneSetup(new SchoolCanteen(new SchoolCanteenService(db,schools,new ObjectMapper())))
                .setCustomArgumentResolvers(new AuthenticationPrincipalArgumentResolver()).build();
        }

        ResultActions actions() throws Exception { return request(null,0); }
        ResultActions write(String target,long expected) throws Exception { return request(target,expected); }

        ResultActions request(String target,long expected) throws Exception {
            var jwt=Jwt.withTokenValue("synthetic-not-a-credential").header("alg","none").subject(ACTOR).build();
            SecurityContextHolder.getContext().setAuthentication(new JwtAuthenticationToken(jwt));
            try {
                return target==null?mvc.perform(get(PATH+"/actions")):mvc.perform(put(PATH+"/state")
                    .contentType(MediaType.APPLICATION_JSON).content("""
                        {"state":"%s","expectedRevision":%d}
                        """.formatted(target,expected)));
            } finally { SecurityContextHolder.clearContext(); }
        }

        JdbcClient.StatementSpec statement(String sql) {
            var bound=new HashMap<String,Object>();
            var statement=sql.stripLeading();
            final String kind;
            if(statement.contains("pg_advisory_xact_lock_shared("))kind="lock";
            else if(statement.startsWith("select timezone"))kind="zone";
            else if(statement.startsWith("select id,code,label,enabled,revision"))kind="category";
            else if(statement.startsWith("select author_subject"))kind="draft";
            else if(statement.startsWith("select clock_timestamp()"))kind="time";
            else if(statement.startsWith("update school_canteen_menu set state"))kind="write";
            else if(statement.startsWith("insert into audit_event"))kind="audit";
            else throw new AssertionError("Unexpected canteen query "+sql);
            return JdbcClient.StatementSpec.class.cast(Proxy.newProxyInstance(getClass().getClassLoader(),
                new Class<?>[]{JdbcClient.StatementSpec.class},(proxy,method,args)->switch(method.getName()) {
                    case "param" -> { bound.put((String)args[0],args[1]); yield proxy; }
                    case "query" -> query(kind,sql,bound);
                    case "update" -> { assertEquals("audit",kind); mutations.add("audit"); yield 1; }
                    default -> throw new AssertionError("Unexpected JDBC operation "+method.getName());
                }));
        }

        Object query(String kind,String sql,Map<String,Object> bound) {
            return Proxy.newProxyInstance(getClass().getClassLoader(),new Class<?>[]{JdbcClient.MappedQuerySpec.class},
                (proxy,method,args)->switch(kind+"/"+method.getName()) {
                    case "lock/single" -> 1;
                    case "zone/optional" -> Optional.of(currentZone);
                    case "category/optional" -> Optional.of(new CanteenCategory(CATEGORY,"LUNCH","Lunch",true,1L));
                    case "draft/optional" -> {
                        assertEquals(Map.of("school",SCHOOL,"category",CATEGORY,"menu",MENU),bound);
                        yield Optional.of(stateRow(sql));
                    }
                    case "time/single" -> now;
                    case "write/single" -> {
                        assertEquals(List.of(SCHOOL,CATEGORY,MENU),List.of(bound.get("school"),bound.get("category"),bound.get("menu")));
                        String target=(String)bound.get("state");
                        mutations.add(target);
                        yield new CanteenMenuReceipt(MENU,target,4);
                    }
                    default -> throw new AssertionError("Unexpected canteen query: "+kind+"/"+method.getName());
                });
        }

        CanteenMenuState stateRow(String sql) throws SQLException {
            var values=Map.of("author_subject",author,"editor_subject","synthetic-editor","timezone",storedZone,
                "serving_on",day,"starts_at",wallStart,"ends_at",wallEnd,
                "starts_instant",storedStart.withOffsetSameInstant(ZoneOffset.UTC),
                "ends_instant",storedEnd.withOffsetSameInstant(ZoneOffset.UTC),"state",state,"revision",3L);
            var columns=List.of(sql.substring("select ".length(),sql.indexOf(" from ")).split(","));
            var metadata=ResultSetMetaData.class.cast(Proxy.newProxyInstance(getClass().getClassLoader(),
                new Class<?>[]{ResultSetMetaData.class},(proxy,method,args)->{
                    if(method.getName().equals("getColumnCount"))return columns.size();
                    throw new AssertionError("Unexpected column metadata "+method.getName());
                }));
            var row=ResultSet.class.cast(Proxy.newProxyInstance(getClass().getClassLoader(),
                new Class<?>[]{ResultSet.class},(proxy,method,args)->switch(method.getName()) {
                    case "findColumn" -> {
                        int index=columns.indexOf((String)args[0]);
                        if(index<0)throw new SQLException("Column not projected");
                        yield index+1;
                    }
                    case "getString","getLong","getObject" -> values.get(columns.get((Integer)args[0]-1));
                    case "wasNull" -> false;
                    case "getMetaData" -> metadata;
                    default -> throw new AssertionError("Unexpected typed row operation "+method.getName());
                }));
            return new SimplePropertyRowMapper<>(CanteenMenuState.class).mapRow(row,0);
        }
    }
}
