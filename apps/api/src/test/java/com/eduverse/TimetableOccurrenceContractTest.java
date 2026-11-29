package com.eduverse;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.lang.reflect.Proxy;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.security.oauth2.server.resource.authentication.JwtAuthenticationToken;
import org.springframework.security.web.method.annotation.AuthenticationPrincipalArgumentResolver;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;
import org.springframework.web.server.ResponseStatusException;

final class TimetableOccurrenceContractTest {
    private static final UUID SCHOOL=new UUID(0,1),YEAR=new UUID(0,2),CLS=new UUID(0,3),
        TERM=new UUID(0,4),SUBJECT=new UUID(0,5);
    private static final String ACTOR="synthetic-scheduler";
    private static final String ROUTE="/api/v1/schools/"+SCHOOL+"/academic-years/"+YEAR+
        "/classes/"+CLS+"/terms/"+TERM+"/timetable";
    private static final LocalDate SUNDAY=LocalDate.of(2027,1,3),MONDAY=SUNDAY.plusDays(1);

    @Test void weeklyDayAbsentFromExactTermIsRejectedBeforeLocksOrWrites() throws Exception {
        var sunday=new Fixture(SUNDAY,SUNDAY);
        sunday.request(1).andExpect(status().isBadRequest());
        assertEquals(List.of("require","scope","term","subject"),sunday.calls);

        var crossing=new Fixture(SUNDAY,MONDAY);
        crossing.request(2).andExpect(status().isBadRequest());
        assertEquals(List.of("require","scope","term","subject"),crossing.calls);
    }

    @Test void exactInclusiveDatesAndFirstRecurrenceAcrossTheWeekBoundaryStillSchedule() throws Exception {
        var cases=List.of(new Bound(SUNDAY,SUNDAY,7),new Bound(MONDAY,MONDAY,1),
            new Bound(SUNDAY,MONDAY,7),new Bound(SUNDAY,MONDAY,1),new Bound(MONDAY,MONDAY.plusDays(6),7),
            new Bound(MONDAY,MONDAY.plusDays(35),6));
        for(var item:cases) {
            var fixture=new Fixture(item.from(),item.to());
            fixture.request(item.weekday()).andExpect(status().isCreated());
            assertEquals(List.of("require","scope","term","subject","lock","clash","period","audit"),fixture.calls);
        }
    }

    @Test void missingScopeAndDeniedRequestsKeepTheirPriorStatuses() throws Exception {
        var missing=new Fixture(SUNDAY,SUNDAY);
        missing.termExists=false;
        missing.request(1).andExpect(status().isNotFound());
        assertEquals(List.of("require","scope","term"),missing.calls);
        var missingSubject=new Fixture(SUNDAY,SUNDAY);
        missingSubject.subjectExists=false;
        missingSubject.request(1).andExpect(status().isNotFound());
        assertEquals(List.of("require","scope","term","subject"),missingSubject.calls);
        var denied=new Fixture(SUNDAY,SUNDAY);
        denied.canManage=false;
        denied.request(1).andExpect(status().isForbidden());
        assertEquals(List.of("require"),denied.calls);
    }

    @Test void overlappingTermsWithoutACommonMondayDoNotClash() throws Exception {
        var fixture=new Fixture(MONDAY.plusDays(1),MONDAY.plusDays(7));
        // Existing Monday in the preceding term and the next Monday in the new term are distinct.
        fixture.existingTerm=new Bound(SUNDAY,MONDAY.plusDays(2),1);
        fixture.request(1).andExpect(status().isCreated());
        assertEquals(List.of("require","scope","term","subject","lock","clash","period","audit"),fixture.calls);
    }

    @Test void exactMondayAtBothTermsInclusiveBoundaryStillClashesBeforeWrites() throws Exception {
        var fixture=new Fixture(MONDAY,MONDAY.plusDays(6));
        fixture.existingTerm=new Bound(SUNDAY,MONDAY,1);
        fixture.request(1).andExpect(status().isConflict());
        assertEquals(List.of("require","scope","term","subject","lock","clash"),fixture.calls);
    }

    private record Bound(LocalDate from,LocalDate to,int weekday) {}

    private static final class Fixture {
        final List<String> calls=new ArrayList<>();
        final MockMvc mvc;
        final AcademicTerm term;
        boolean canManage=true,termExists=true,subjectExists=true;
        Bound existingTerm;

        Fixture(LocalDate from,LocalDate to) {
            term=new AcademicTerm(TERM,"Synthetic short term",from,to);
            JdbcClient db=this::statement;
            var schools=new SchoolService(db) {
                @Override void require(String subject,UUID school,String permission) {
                    assertEquals(List.of(ACTOR,SCHOOL,"academics.manage"),List.of(subject,school,permission));
                    calls.add("require");
                    if(!canManage)throw new ResponseStatusException(HttpStatus.FORBIDDEN);
                }
                @Override void scope(UUID school) {
                    assertEquals(SCHOOL,school);
                    calls.add("scope");
                }
            };
            mvc=MockMvcBuilders.standaloneSetup(new Timetable(new TimetableService(db,schools,null)))
                .setCustomArgumentResolvers(new AuthenticationPrincipalArgumentResolver()).build();
        }

        ResultActions request(int weekday) throws Exception {
            var jwt=Jwt.withTokenValue("synthetic-not-a-credential").header("alg","none").subject(ACTOR).build();
            SecurityContextHolder.getContext().setAuthentication(new JwtAuthenticationToken(jwt));
            try {
                return mvc.perform(post(ROUTE).contentType(MediaType.APPLICATION_JSON).content("""
                    {"subjectId":"%s","weekday":%d,"startsAt":"09:00","endsAt":"09:40"}
                    """.formatted(SUBJECT,weekday)));
            } finally { SecurityContextHolder.clearContext(); }
        }

        JdbcClient.StatementSpec statement(String sql) {
            var bound=new java.util.HashMap<String,Object>();
            final String kind;
            if(sql.contains("select t.id,t.label,t.starts_on"))kind="term";
            else if(sql.contains("select id,code,label from academic_subject"))kind="subject";
            else if(sql.contains("pg_advisory_xact_lock"))kind="lock";
            else if(sql.contains("select exists(select 1 from class_timetable_period"))kind="clash";
            else if(sql.stripLeading().startsWith("insert into class_timetable_period"))kind="period";
            else if(sql.stripLeading().startsWith("insert into audit_event"))kind="audit";
            else throw new AssertionError("Unexpected SQL fixture path: "+sql);
            return JdbcClient.StatementSpec.class.cast(Proxy.newProxyInstance(getClass().getClassLoader(),
                new Class<?>[]{JdbcClient.StatementSpec.class}, (proxy,method,args)->switch(method.getName()) {
                    case "param" -> { bound.put((String)args[0],args[1]); yield proxy; }
                    case "query" -> {
                        calls.add(kind);
                        if(kind.equals("term"))assertEquals(Map.of("school",SCHOOL,"year",YEAR,"class",CLS,"term",TERM),bound);
                        if(kind.equals("subject"))assertEquals(Map.of("school",SCHOOL,"year",YEAR,"subject",SUBJECT),bound);
                        yield query(kind,sql,bound);
                    }
                    case "update" -> { calls.add(kind); assertEquals(SCHOOL,bound.get("school")); yield 1; }
                    default -> throw new AssertionError("Unexpected statement operation: "+method.getName());
                }));
        }

        Object query(String kind,String sql,Map<String,Object> bound) {
            return Proxy.newProxyInstance(getClass().getClassLoader(),new Class<?>[]{JdbcClient.MappedQuerySpec.class},
                (proxy,method,args)->switch(kind+"/"+method.getName()) {
                    case "term/optional" -> termExists?Optional.of(term):Optional.empty();
                    case "subject/optional" -> subjectExists?Optional.of(new AcademicSubject(SUBJECT,"MATH","Mathematics")):Optional.empty();
                    case "lock/single" -> 1;
                    case "clash/single" -> referenceClash(sql,bound);
                    default -> throw new AssertionError("Unexpected fixture query: "+kind+"/"+method.getName());
                });
        }

        // The source already filters resource and time independently. This local oracle
        // models only date overlap in the single matching fixture; it does not execute SQL.
        boolean referenceClash(String sql,Map<String,Object> bindings) {
            if(existingTerm==null)return false;
            assertEquals(SCHOOL,bindings.get("school"));
            assertEquals(CLS,bindings.get("class"));
            assertEquals(1,bindings.get("weekday"));
            assertEquals(term.startsOn(),bindings.get("term_starts"));
            assertEquals(term.endsOn(),bindings.get("term_ends"));
            var shape=sql.strip().replaceAll("\\s+"," ");
            assertTrue(shape.contains("p.starts_minute<:ends and p.ends_minute>:starts"));
            assertTrue(shape.contains("(p.class_id=:class or p.teacher_subject=:teacher or p.room_key=:room)"));
            if(!shape.contains("t.starts_on<=:term_ends and t.ends_on>=:term_starts"))
                throw new AssertionError("Ordinary inclusive interval filter changed");
            LocalDate commonStart=term.startsOn().isAfter(existingTerm.from())?term.startsOn():existingTerm.from();
            LocalDate commonEnd=term.endsOn().isBefore(existingTerm.to())?term.endsOn():existingTerm.to();
            if(commonStart.isAfter(commonEnd))return false;
            // Distinguish the old interval-only fixture from the new bounded weekday predicate.
            String predicate="greatest(t.starts_on,cast(:term_starts as date)) + "
                + "((p.weekday+7-extract(isodow from greatest(t.starts_on,cast(:term_starts as date)))::integer)%7) "
                + "<=least(t.ends_on,cast(:term_ends as date))";
            return !shape.contains(predicate) || commonStart.datesUntil(commonEnd.plusDays(1))
                .anyMatch(day->day.getDayOfWeek().getValue()==existingTerm.weekday());
        }
    }
}
