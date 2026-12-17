package com.eduverse;

import java.sql.DriverManager;
import java.time.LocalDate;
import java.util.UUID;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.TestInstance;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(TransportHistoryAccessTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class TransportHistoryAccessTest {
    private static final String SCHOOL="a5200000-0000-4000-8000-000000000001";
    private static final String ROUTE="a5200000-0000-4000-8000-000000000002";
    private static final String STOP="a5200000-0000-4000-8000-000000000003";
    private static final String STUDENT="a5200000-0000-4000-8000-000000000004";
    private static final String ASSIGNED="a5200000-0000-4000-8000-000000000005";
    private static final String OLD="a5200000-0000-4000-8000-000000000006";
    private static final String READY="a5200000-0000-4000-8000-000000000007";
    private static final String EARLY_GRANT="a5200000-0000-4000-8000-000000000008";
    private static final String YEAR="a5200000-0000-4000-8000-000000000009";
    private static final String CLASS="a5200000-0000-4000-8000-00000000000a";
    private static final String DRAFT="a5200000-0000-4000-8000-00000000000b";
    private static final String ROOT="/api/v1/schools/"+SCHOOL;
    private static final String TRIPS=ROOT+"/transport/routes/"+ROUTE+"/trips";
    private static final String GRANTS=ROOT+"/transport/routes/"+ROUTE+"/supervisors";
    private static final String FAMILY=ROOT+"/my-transport/children/"+STUDENT+"/trips";
    private static final String MANAGER="transport-test-manager", EARLY="transport-test-early", LATE="transport-test-late";
    private static final String FIRST_FAMILY="transport-test-family-first", LATE_FAMILY="transport-test-family-late";
    private static final String LEARNER="transport-test-student";
    private LocalDate today;
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder injectedPrincipalOnly() {
            return token->{throw new JwtException("Only injected synthetic principals are accepted");};
        }
    }

    @BeforeAll
    void seed() throws Exception {
        try(var c=fixtureConnection();var s=c.createStatement()) {
            try(var rows=s.executeQuery("select (clock_timestamp() at time zone 'UTC')::date")) {
                assertThat(rows.next()).isTrue();
                today=rows.getObject(1,LocalDate.class);
            }
            s.execute("""
                insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                values ('%s','synthetic-transport-time','Synthetic transport school','#164E63','UTC','en-IN',false);
                insert into school_module_setting(school_id,module_key,enabled,revision) values ('%s','transport',true,1);
                insert into transport_route(school_id,id,code,label,state) values
                ('%s','%s','R-1','Published route','PUBLISHED'),('%s','%s','R-2','Draft route','DRAFT');
                insert into transport_stop(school_id,route_id,id,position,label,pickup,drop_off)
                values ('%s','%s','%s',1,'Synthetic stop','08:00','15:00');
                insert into student(school_id,id,student_number,display_name) values ('%s','%s','T-1','Synthetic rider');
                insert into academic_year(school_id,id,label,starts_on,ends_on) values ('%s','%s','Synthetic year','%s','%s');
                insert into academic_class(school_id,year_id,id,label,section) values ('%s','%s','%s','Synthetic class','A');
                insert into student_placement(school_id,year_id,student_id,class_id) values ('%s','%s','%s','%s');
                insert into transport_assignment(school_id,id,student_id,route_id,stop_id,assigned_on)
                values ('%s','%s','%s','%s','%s','%s');
                """.formatted(SCHOOL,SCHOOL,SCHOOL,ROUTE,SCHOOL,DRAFT,SCHOOL,ROUTE,STOP,SCHOOL,STUDENT,
                    SCHOOL,YEAR,today.minusDays(1),today.plusDays(1),SCHOOL,YEAR,CLASS,SCHOOL,YEAR,STUDENT,CLASS,
                    SCHOOL,ASSIGNED,STUDENT,ROUTE,STOP,today.minusDays(1)));
            for(String subject:new String[]{MANAGER,EARLY,LATE,FIRST_FAMILY,LATE_FAMILY,LEARNER})
                s.execute("insert into school_membership(school_id,subject) values ('"+SCHOOL+"','"+subject+"')");
            for(String subject:new String[]{MANAGER,EARLY,LATE}) {
                String role=UUID.randomUUID().toString();
                s.execute("insert into school_role(school_id,id,label) values ('"+SCHOOL+"','"+role+"','"+subject+"')");
                for(String permission:subject.equals(MANAGER)
                        ?new String[]{"transport.trips.manage","transport.supervisors.manage"}
                        :new String[]{"transport.routes.assigned","transport.trips.assigned"})
                    s.execute("insert into role_permission values ('"+SCHOOL+"','"+role+"','"+permission+"')");
                s.execute("insert into membership_role values ('"+SCHOOL+"','"+subject+"','"+role+"')");
            }
            s.execute("""
                insert into transport_supervisor_grant(school_id,route_id,subject,id,created_at)
                values ('%s','%s','%s','%s',clock_timestamp()-interval '10 minutes');
                insert into transport_trip(school_id,route_id,id,service_on,direction,state,started_at,closed_at)
                values ('%s','%s','%s','%s','PICKUP','ENDED',clock_timestamp()-interval '5 minutes',clock_timestamp()-interval '4 minutes');
                insert into transport_trip(school_id,route_id,id,service_on,direction) values ('%s','%s','%s','%s','DROP_OFF');
                insert into transport_trip_rider(school_id,route_id,trip_id,student_id,stop_id,assignment_id,mark)
                values ('%s','%s','%s','%s','%s','%s','BOARDED');
                insert into guardian_relationship(school_id,student_id,subject,verified_at) values
                ('%s','%s','%s',clock_timestamp()-interval '10 minutes'),('%s','%s','%s',clock_timestamp());
                insert into student_account(school_id,student_id,subject,linked_at) values ('%s','%s','%s',clock_timestamp());
                """.formatted(SCHOOL,ROUTE,EARLY,EARLY_GRANT,SCHOOL,ROUTE,OLD,today,SCHOOL,ROUTE,READY,today,
                    SCHOOL,ROUTE,OLD,STUDENT,STOP,ASSIGNED,SCHOOL,STUDENT,FIRST_FAMILY,SCHOOL,STUDENT,LATE_FAMILY,
                    SCHOOL,STUDENT,LEARNER));
        }
    }

    @Test
    void archivedRouteSelectorIsManagerOnlyMinimalAndAdvancesPastExactArchive() throws Exception {
        String other="a5200000-0000-4000-8000-000000000090";
        String first="a5200000-0000-4000-8000-000000000091";
        String noHistory="a5200000-0000-4000-8000-000000000092";
        String second="a5200000-0000-4000-8000-000000000093";
        String foreign="a5200000-0000-4000-8000-000000000094";
        String role="a5200000-0000-4000-8000-000000000095";
        String actor="transport-test-archive-manager";
        try(var c=fixtureConnection();var sql=c.createStatement()) {
            sql.execute("""
                insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                    values ('%2$s','synthetic-transport-foreign','Synthetic other school','#164E63','UTC','en-IN',false);
                insert into school_module_setting(school_id,module_key,enabled,revision)
                    values ('%2$s','transport',true,1);
                insert into transport_route(school_id,id,code,label,state) values
                    ('%1$s','%3$s','ARCH-A','Synthetic first archive','ARCHIVED'),
                    ('%1$s','%4$s','ARCH-EMPTY','Synthetic archive without trips','ARCHIVED'),
                    ('%1$s','%5$s','ARCH-B','Synthetic second archive','ARCHIVED'),
                    ('%2$s','%6$s','ARCH-OTHER','Synthetic other archive','ARCHIVED');
                insert into transport_trip(school_id,route_id,id,service_on,direction,state,started_at,closed_at)
                    select r.school_id,r.id,gen_random_uuid(),'%7$s','PICKUP','ENDED',
                        clock_timestamp()-interval '5 minutes',clock_timestamp()-interval '4 minutes'
                    from transport_route r where (r.school_id='%1$s' and r.id in ('%3$s','%5$s'))
                        or (r.school_id='%2$s' and r.id='%6$s');
                insert into school_membership(school_id,subject) values ('%1$s','%8$s');
                insert into school_role(school_id,id,label) values ('%1$s','%9$s','Synthetic archive selector manager');
                insert into role_permission(school_id,role_id,permission) values ('%1$s','%9$s','transport.trips.manage');
                insert into membership_role(school_id,role_id,subject) values ('%1$s','%9$s','%8$s');
                """.formatted(SCHOOL,other,first,noHistory,second,foreign,today.minusDays(1),actor,role));
        }
        String path=ROOT+"/transport/archived-trip-routes";
        mvc.perform(get(path)).andExpect(status().isUnauthorized());
        request(get(path),EARLY,null).andExpect(status().isForbidden());
        request(get(path.replace(SCHOOL,other)),actor,null).andExpect(status().isForbidden());
        request(get(path).param("limit","21"),actor,null).andExpect(status().isBadRequest());
        request(get(path).param("after","not-a-route-uuid"),actor,null).andExpect(status().isBadRequest());

        request(get(path),actor,null).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(content().json("""
                [{"id":"%s","label":"Synthetic first archive"},{"id":"%s","label":"Synthetic second archive"}]
                """.formatted(first,second),org.springframework.test.json.JsonCompareMode.STRICT));
        request(get(path).param("limit","1"),actor,null).andExpect(status().isOk())
            .andExpect(content().json("[{\"id\":\""+first+"\",\"label\":\"Synthetic first archive\"}]",
                org.springframework.test.json.JsonCompareMode.STRICT));
        request(get(path).param("limit","1").param("after",first),actor,null).andExpect(status().isOk())
            .andExpect(content().json("[{\"id\":\""+second+"\",\"label\":\"Synthetic second archive\"}]",
                org.springframework.test.json.JsonCompareMode.STRICT));
        request(get(path).param("limit","1").param("after",second),actor,null).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(content().json("[]",org.springframework.test.json.JsonCompareMode.STRICT));

        try(var c=fixtureConnection();var sql=c.createStatement()) {
            sql.execute("delete from role_permission where school_id='"+SCHOOL+"' and role_id='"+role+
                "' and permission='transport.trips.manage'");
        }
        request(get(path).param("after",first),actor,null).andExpect(status().isForbidden());
        try(var c=fixtureConnection();var sql=c.createStatement()) {
            sql.execute("insert into role_permission(school_id,role_id,permission) values ('"+SCHOOL+"','"+role+
                "','transport.trips.manage')");
            sql.execute("update school_membership set active=false where school_id='"+SCHOOL+"' and subject='"+actor+"'");
        }
        request(get(path),actor,null).andExpect(status().isForbidden());

        String otherPath=path.replace(SCHOOL,other);
        try(var c=fixtureConnection();var sql=c.createStatement()) {
            sql.execute("""
                insert into school_membership(school_id,subject) values ('%1$s','%2$s');
                insert into school_role(school_id,id,label) values ('%1$s','%3$s','Synthetic other archive manager');
                insert into role_permission(school_id,role_id,permission) values ('%1$s','%3$s','transport.trips.manage');
                insert into membership_role(school_id,role_id,subject) values ('%1$s','%3$s','%2$s');
                """.formatted(other,actor,role));
        }
        request(get(otherPath),actor,null).andExpect(status().isOk())
            .andExpect(content().json("[{\"id\":\""+foreign+"\",\"label\":\"Synthetic other archive\"}]",
                org.springframework.test.json.JsonCompareMode.STRICT));
        try(var c=fixtureConnection();var sql=c.createStatement()) {
            sql.execute("update school_module_setting set enabled=false,revision=revision+1 where school_id='"+other+
                "' and module_key='transport'");
        }
        request(get(otherPath),actor,null).andExpect(status().isForbidden());
    }

    @Test
    void exactCurrentDelegationAndVerifiedLinksBoundHistoricalRiders() throws Exception {
        request(get(TRIPS+"/"+OLD+"/riders"),EARLY,null).andExpect(status().isOk())
            .andExpect(jsonPath("$[0].studentId").value(STUDENT));
        request(get(TRIPS+"/"+OLD+"/riders"),MANAGER,null).andExpect(status().isOk());
        request(get(ROOT+"/transport/routes/"+DRAFT+"/trips").param("from",today.toString()).param("to",today.toString()),
            MANAGER,null).andExpect(status().isNotFound());

        String lateGrant=grantLate();
        request(get(TRIPS).param("from",today.toString()).param("to",today.toString()),LATE,null)
            .andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].id").value(READY));
        request(get(TRIPS+"/"+OLD),LATE,null).andExpect(status().isNotFound());
        request(get(TRIPS+"/"+OLD+"/riders"),LATE,null).andExpect(status().isNotFound());
        request(get(FAMILY).param("day",today.toString()),FIRST_FAMILY,null)
            .andExpect(status().isOk()).andExpect(jsonPath("$[0].attendance").value("BOARDED"));
        request(get(FAMILY).param("day",today.toString()),LATE_FAMILY,null)
            .andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        request(get(ROOT+"/my-transport/trips").param("day",today.toString()),LEARNER,null)
            .andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));

        request(put(TRIPS+"/"+READY+"/state"),LATE,"{\"state\":\"STARTED\",\"expectedRevision\":0}")
            .andExpect(status().isOk()).andExpect(jsonPath("$.state").value("STARTED"));
        request(get(TRIPS+"/"+READY+"/riders"),LATE,null).andExpect(status().isOk())
            .andExpect(jsonPath("$[0].studentId").value(STUDENT));
        request(put(TRIPS+"/"+READY+"/riders/"+STUDENT+"/mark"),LATE,"{\"mark\":\"DROPPED_OFF\",\"expectedRevision\":0}")
            .andExpect(status().isOk()).andExpect(jsonPath("$.mark").value("DROPPED_OFF"));
        request(get(FAMILY).param("day",today.toString()),LATE_FAMILY,null)
            .andExpect(status().isOk()).andExpect(jsonPath("$[0].attendance").value("DROPPED_OFF"));
        request(get(ROOT+"/my-transport/trips").param("day",today.toString()),LEARNER,null)
            .andExpect(status().isOk()).andExpect(jsonPath("$[0].attendance").value("DROPPED_OFF"));

        request(put(GRANTS+"/"+lateGrant+"/revoke"),MANAGER,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.active").value(false));
        grantLate();
        request(get(TRIPS+"/"+READY+"/riders"),LATE,null).andExpect(status().isNotFound());
        request(get(TRIPS+"/"+READY+"/riders"),EARLY,null).andExpect(status().isOk());
        request(get(TRIPS+"/"+READY+"/riders"),MANAGER,null).andExpect(status().isOk());
        try(var c=fixtureConnection();var s=c.createStatement();var rows=s.executeQuery("""
            select t.started_at=a.occurred_at and g.created_at<=t.started_at
            from transport_trip t join audit_event a on a.school_id=t.school_id and a.resource_id=t.id
            join transport_supervisor_grant g on g.school_id=t.school_id and g.route_id=t.route_id
            where t.school_id='%s' and t.id='%s' and a.action='transport.trip.started' and g.id='%s'
            """.formatted(SCHOOL,READY,lateGrant))) {
            assertThat(rows.next()).isTrue();
            assertThat(rows.getBoolean(1)).isTrue();
        }
    }

    @Test
    void assignedOnlyCloseUsesExactCurrentGrantAndLeavesUnmarkedDropOffRiderUntouched() throws Exception {
        String supervisor="transport-test-assigned-close", dual="transport-test-assigned-dual";
        String route="a5200000-0000-4000-8000-000000000010", otherRoute="a5200000-0000-4000-8000-000000000011";
        String stop="a5200000-0000-4000-8000-000000000012", pupil="a5200000-0000-4000-8000-000000000013";
        String assignment="a5200000-0000-4000-8000-000000000014", running="a5200000-0000-4000-8000-000000000015";
        String prior="a5200000-0000-4000-8000-000000000016", yesterday="a5200000-0000-4000-8000-000000000017";
        String grant="a5200000-0000-4000-8000-000000000018", dualGrant="a5200000-0000-4000-8000-000000000019";
        String foreignSchool="a5200000-0000-4000-8000-00000000001a";
        try(var c=fixtureConnection();var statement=c.createStatement()) {
            statement.execute("""
                insert into transport_route(school_id,id,code,label,state) values
                  ('%s','%s','R-10','Assigned closure route','PUBLISHED'),
                  ('%s','%s','R-11','Unassigned closure route','PUBLISHED');
                insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                  values ('%s','synthetic-transport-close-foreign','Synthetic foreign school','#164E63','UTC','en-IN',false);
                insert into school_module_setting(school_id,module_key,enabled,revision) values ('%s','transport',true,1);
                insert into transport_stop(school_id,route_id,id,position,label,pickup,drop_off)
                  values ('%s','%s','%s',1,'Private synthetic stop','08:00','15:00');
                insert into student(school_id,id,student_number,display_name) values ('%s','%s','T-10','Private synthetic rider');
                insert into student_placement(school_id,year_id,student_id,class_id) values ('%s','%s','%s','%s');
                insert into transport_assignment(school_id,id,student_id,route_id,stop_id,assigned_on)
                  values ('%s','%s','%s','%s','%s','%s');
                insert into transport_trip(school_id,route_id,id,service_on,direction,state,started_at,closed_at) values
                  ('%s','%s','%s','%s','PICKUP','ENDED',clock_timestamp()-interval '15 minutes',clock_timestamp()-interval '14 minutes'),
                  ('%s','%s','%s','%s','PICKUP','READY',null,null),
                  ('%s','%s','%s','%s','DROP_OFF','READY',null,null),
                  ('%s','%s','%s','%s','DROP_OFF','READY',null,null);
                """.formatted(SCHOOL,route,SCHOOL,otherRoute,foreignSchool,foreignSchool,SCHOOL,route,stop,
                    SCHOOL,pupil,SCHOOL,YEAR,pupil,CLASS,SCHOOL,assignment,pupil,route,stop,today.minusDays(1),
                    SCHOOL,route,prior,today,SCHOOL,route,yesterday,today.minusDays(1),
                    SCHOOL,route,running,today,SCHOOL,otherRoute,running,today));
            for(String subject:new String[]{supervisor,dual}) {
                String role=UUID.randomUUID().toString();
                statement.execute("""
                    insert into school_membership(school_id,subject) values ('%s','%s');
                    insert into school_role(school_id,id,label) values ('%s','%s','%s');
                    insert into role_permission values ('%s','%s','transport.trips.assigned');
                    insert into membership_role values ('%s','%s','%s');
                    """.formatted(SCHOOL,subject,SCHOOL,role,subject,SCHOOL,role,SCHOOL,subject,role));
                if(subject.equals(dual))
                    statement.execute("insert into role_permission values ('"+SCHOOL+"','"+role+"','transport.trips.manage')");
            }
            statement.execute("""
                insert into transport_supervisor_grant(school_id,route_id,subject,id,created_at) values
                   ('%s','%s','%s','%s',clock_timestamp()-interval '5 minutes'),
                   ('%s','%s','%s','%s',clock_timestamp()-interval '5 minutes')
                """.formatted(SCHOOL,route,supervisor,grant,SCHOOL,route,dual,dualGrant));
        }

        String transport=ROOT+"/transport";
        String caps=transport+"/assigned-trip-capabilities", routes=transport+"/assigned-trip-routes";
        String trips=transport+"/assigned-routes/"+route+"/trips", exact=trips+"/"+running, end=exact+"/end";
        String other=transport+"/assigned-routes/"+otherRoute+"/trips/"+running;
        request(get(caps),supervisor,null).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.canRead").value(true)).andExpect(jsonPath("$.canPlan").value(false))
            .andExpect(jsonPath("$.schoolToday").value(today.toString())).andExpect(jsonPath("$.timezone").value("UTC"));
        request(get(routes),supervisor,null).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].id").value(route))
            .andExpect(jsonPath("$[0].state").value("PUBLISHED"));
        request(get(routes).param("after",route),supervisor,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.length()").value(0));
        request(get(trips).param("from",today.toString()).param("to",today.toString()).param("limit","3"),supervisor,null)
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].id").value(running));
        request(get(trips).param("from",today.minusDays(1).toString()).param("to",today.toString()),supervisor,null)
            .andExpect(status().isBadRequest());

        request(get(other),supervisor,null).andExpect(status().isNotFound());
        request(put(other+"/end"),supervisor,"{\"expectedRevision\":0}").andExpect(status().isNotFound());
        request(get(trips+"/"+prior),supervisor,null).andExpect(status().isNotFound());
        request(put(trips+"/"+prior+"/end"),supervisor,"{\"expectedRevision\":0}").andExpect(status().isNotFound());
        request(get(trips+"/"+yesterday),supervisor,null).andExpect(status().isNotFound());
        request(get("/api/v1/schools/"+foreignSchool+"/transport/assigned-routes/"+route+"/trips/"+running),supervisor,null)
            .andExpect(status().isForbidden());
        request(get(caps),MANAGER,null).andExpect(status().isForbidden());
        request(get(caps),dual,null).andExpect(status().isForbidden());
        request(get(routes),dual,null).andExpect(status().isForbidden());
        request(get(exact),dual,null).andExpect(status().isForbidden());
        request(put(end),dual,"{\"expectedRevision\":0}").andExpect(status().isForbidden());
        request(get(transport+"/trip-capabilities"),dual,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.canPlan").value(true));
        request(get(exact+"/riders"),supervisor,null).andExpect(status().isNotFound());
        request(put(end),supervisor,"{\"expectedRevision\":0}").andExpect(status().isConflict());

        request(put(transport+"/routes/"+route+"/trips/"+running+"/state"),supervisor,
            "{\"state\":\"STARTED\",\"expectedRevision\":0}").andExpect(status().isOk())
            .andExpect(jsonPath("$.state").value("STARTED"));
        request(get(exact),supervisor,null).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.state").value("STARTED")).andExpect(jsonPath("$.revision").value(1));
        rejectBroadGrantAcquiredWhileWaitingForExactTrip(supervisor,route,running,end);
        request(get(exact),supervisor,null).andExpect(status().isOk()).andExpect(jsonPath("$.state").value("STARTED"))
            .andExpect(jsonPath("$.revision").value(1));
        for(String bad:new String[]{"null", "[]", "{}", "{\"expectedRevision\":\"1\"}", "{\"expectedRevision\":1.0}",
            "{\"expectedRevision\":null}", "{\"expectedRevision\":-1}", "{\"expectedRevision\":9007199254740991}",
            "{\"expectedRevision\":1,\"expectedRevision\":1}", "{\"state\":\"STARTED\",\"expectedRevision\":1}",
            "{\"expectedRevision\":1} {}"}) {
            request(put(end),supervisor,bad).andExpect(status().isBadRequest());
        }
        request(put(end),supervisor,"{\"expectedRevision\":0}").andExpect(status().isConflict());
        var response=request(put(end),supervisor,"{\"expectedRevision\":1}")
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_JSON))
            .andExpect(jsonPath("$.id").value(running)).andExpect(jsonPath("$.serviceOn").value(today.toString()))
            .andExpect(jsonPath("$.direction").value("DROP_OFF")).andExpect(jsonPath("$.state").value("ENDED"))
            .andExpect(jsonPath("$.revision").value(2)).andReturn().getResponse().getContentAsString();
        assertThat(json.readTree(response).size()).isEqualTo(5);
        request(put(end),supervisor,"{\"expectedRevision\":1}").andExpect(status().isConflict());
        request(put(end),supervisor,"{\"expectedRevision\":2}").andExpect(status().isConflict());
        request(get(exact),supervisor,null).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(2));
        request(put(transport+"/routes/"+route+"/trips/"+running+"/riders/"+pupil+"/mark"),supervisor,
            "{\"mark\":\"DROPPED_OFF\",\"expectedRevision\":0}").andExpect(status().isConflict());
        request(put(transport+"/routes/"+route+"/supervisors/"+grant+"/revoke"),MANAGER,null)
            .andExpect(status().isOk()).andExpect(jsonPath("$.active").value(false));
        request(get(caps),supervisor,null).andExpect(status().isForbidden());
        request(get(routes).param("after",route),supervisor,null).andExpect(status().isForbidden());
        request(get(exact),supervisor,null).andExpect(status().isNotFound());
        request(put(end),supervisor,"{\"expectedRevision\":2}").andExpect(status().isNotFound());
        try(var c=fixtureConnection();var statement=c.createStatement()) {
            try(var rows=statement.executeQuery("""
                select
                  (select count(*) from transport_trip_rider where school_id='%s' and route_id='%s' and trip_id='%s'),
                  (select count(*) from transport_trip_rider where school_id='%s' and route_id='%s' and trip_id='%s'
                     and student_id='%s' and mark='UNMARKED' and revision=0),
                  (select count(*) from audit_event where school_id='%s' and target_resource_id='%s' and resource_id='%s'
                     and actor_subject='%s' and action='transport.trip.ended'),
                  (select count(*) from audit_event where school_id='%s' and resource_id='%s'
                     and action='transport.trip.rider_marked')
                """.formatted(SCHOOL,route,running,SCHOOL,route,running,pupil,SCHOOL,route,running,supervisor,SCHOOL,pupil))) {
                assertThat(rows.next()).isTrue();
                assertThat(rows.getLong(1)).isEqualTo(1);
                assertThat(rows.getLong(2)).isEqualTo(1);
                assertThat(rows.getLong(3)).isEqualTo(1);
                assertThat(rows.getLong(4)).isZero();
            }
        }
    }

    @Test
    void reassignmentChangesOnlyLaterTripRostersAndKeepsRecordedPickup() throws Exception {
        String actor="transport-test-reassignment-manager";
        String originalRoute=UUID.randomUUID().toString(), newRoute=UUID.randomUUID().toString();
        String originalStop=UUID.randomUUID().toString(), newStop=UUID.randomUUID().toString();
        String pupil=UUID.randomUUID().toString(), role=UUID.randomUUID().toString();
        try(var c=fixtureConnection();var sql=c.createStatement()) {
            sql.execute("""
                insert into transport_route(school_id,id,code,label,state) values
                    ('%1$s','%2$s','R-REASSIGN-A','Synthetic original route','PUBLISHED'),
                    ('%1$s','%3$s','R-REASSIGN-B','Synthetic replacement route','PUBLISHED');
                insert into transport_stop(school_id,route_id,id,position,label,pickup,drop_off) values
                    ('%1$s','%2$s','%4$s',1,'Synthetic original stop','08:00','15:00'),
                    ('%1$s','%3$s','%5$s',1,'Synthetic replacement stop','08:15','15:15');
                insert into student(school_id,id,student_number,display_name)
                    values ('%1$s','%6$s','T-REASSIGN','Synthetic reassigned rider');
                insert into student_placement(school_id,year_id,student_id,class_id)
                    values ('%1$s','%7$s','%6$s','%8$s');
                insert into school_membership(school_id,subject) values ('%1$s','%9$s');
                insert into school_role(school_id,id,label) values ('%1$s','%10$s','Synthetic assignment manager');
                insert into role_permission values ('%1$s','%10$s','transport.assignments.manage'),
                    ('%1$s','%10$s','students.read');
                insert into membership_role values ('%1$s','%9$s','%10$s');
                """.formatted(SCHOOL,originalRoute,newRoute,originalStop,newStop,pupil,YEAR,CLASS,actor,role));
        }
        String assignment=ROOT+"/transport/students/"+pupil+"/assignment";
        String originalAssignment=addTransferAssignment(assignment,actor,originalRoute,originalStop);
        String pickup=beginTransferTrip(originalRoute,"PICKUP");
        request(put(pickup+"/riders/"+pupil+"/mark"),MANAGER,"{\"mark\":\"BOARDED\",\"expectedRevision\":0}")
            .andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1));
        request(put(pickup+"/state"),MANAGER,"{\"state\":\"ENDED\",\"expectedRevision\":1}")
            .andExpect(status().isOk()).andExpect(jsonPath("$.state").value("ENDED"));
        var retained=transferRoster(pickup);
        assertThat(retained.size()).isOne();
        assertThat(retained.get(0).path("stopLabel").asText()).isEqualTo("Synthetic original stop");
        assertThat(retained.get(0).path("mark").asText()).isEqualTo("BOARDED");

        request(put(assignment+"/"+originalAssignment+"/revoke"),actor,null)
            .andExpect(status().isOk()).andExpect(jsonPath("$.id").value(originalAssignment))
            .andExpect(jsonPath("$.active").value(false));
        String newAssignment=addTransferAssignment(assignment,actor,newRoute,newStop);
        assertThat(newAssignment).isNotEqualTo(originalAssignment);
        assertThat(transferRoster(beginTransferTrip(originalRoute,"DROP_OFF")).isEmpty()).isTrue();
        var next=transferRoster(beginTransferTrip(newRoute,"DROP_OFF"));
        assertThat(next.size()).isOne();
        assertThat(next.get(0)).isEqualTo(json.createObjectNode().put("studentId",pupil)
            .put("studentName","Synthetic reassigned rider").put("stopLabel","Synthetic replacement stop")
            .put("mark","UNMARKED").put("revision",0));
        assertThat(transferRoster(pickup)).isEqualTo(retained);
    }

    private String addTransferAssignment(String path,String actor,String route,String stop)throws Exception {
        var result=request(post(path),actor,"{\"routeId\":\""+route+"\",\"stopId\":\""+stop+"\"}")
            .andExpect(status().isCreated()).andExpect(jsonPath("$.active").value(true));
        return UUID.fromString(json.readTree(result.andReturn().getResponse().getContentAsString()).path("id").asText()).toString();
    }

    private String beginTransferTrip(String route,String direction)throws Exception {
        String path=ROOT+"/transport/routes/"+route+"/trips";
        var result=request(post(path),MANAGER,"{\"serviceOn\":\""+today+"\",\"direction\":\""+direction+"\"}")
            .andExpect(status().isCreated()).andExpect(jsonPath("$.state").value("READY"));
        String trip=path+"/"+UUID.fromString(json.readTree(result.andReturn().getResponse().getContentAsString()).path("id").asText());
        request(put(trip+"/state"),MANAGER,"{\"state\":\"STARTED\",\"expectedRevision\":0}")
            .andExpect(status().isOk()).andExpect(jsonPath("$.state").value("STARTED"));
        return trip;
    }

    private JsonNode transferRoster(String trip)throws Exception {
        return json.readTree(request(get(trip+"/riders"),MANAGER,null).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andReturn().getResponse().getContentAsString());
    }

    private void rejectBroadGrantAcquiredWhileWaitingForExactTrip(String subject,String route,String trip,String end) throws Exception {
        try(var pool=Executors.newSingleThreadExecutor();var blocker=fixtureConnection();
            var lock=blocker.prepareStatement("""
                select id from transport_trip where school_id=?::uuid and route_id=?::uuid and id=?::uuid for update
                """)) {
            blocker.setAutoCommit(false);
            int pid;
            try(var s=blocker.createStatement();var rows=s.executeQuery("select pg_backend_pid()")) {
                assertThat(rows.next()).isTrue();
                pid=rows.getInt(1);
            }
            lock.setString(1,SCHOOL);
            lock.setString(2,route);
            lock.setString(3,trip);
            try(var rows=lock.executeQuery()){assertThat(rows.next()).isTrue();}
            var pending=pool.submit(()->request(put(end),subject,"{\"expectedRevision\":1}").andReturn().getResponse());
            boolean grantAdded=false;
            try {
                awaitExactTripWait(pid);
                try(var c=fixtureConnection();var p=c.prepareStatement("""
                    insert into role_permission(school_id,role_id,permission)
                    select school_id,role_id,'transport.trips.manage' from membership_role
                    where school_id=?::uuid and subject=?
                    """)) {
                    p.setString(1,SCHOOL);
                    p.setString(2,subject);
                    assertThat(p.executeUpdate()).isEqualTo(1);
                    grantAdded=true;
                }
                blocker.rollback();
                var response=pending.get(10,TimeUnit.SECONDS);
                assertThat(response.getStatus()).isEqualTo(403);
                assertThat(response.getContentAsString()).doesNotContain("serviceOn","Private synthetic rider","Private synthetic stop");
            } finally {
                blocker.rollback();
                if(grantAdded) {
                    try(var c=fixtureConnection();var p=c.prepareStatement("""
                        delete from role_permission rp using membership_role mr
                        where mr.school_id=?::uuid and mr.subject=? and rp.school_id=mr.school_id and rp.role_id=mr.role_id
                          and rp.permission='transport.trips.manage'
                        """)) {
                        p.setString(1,SCHOOL);
                        p.setString(2,subject);
                        assertThat(p.executeUpdate()).isEqualTo(1);
                    }
                }
            }
        }
    }

    private static void awaitExactTripWait(int blockerPid) throws Exception {
        long until=System.nanoTime()+TimeUnit.SECONDS.toNanos(7);
        try(var c=fixtureConnection();var p=c.prepareStatement("""
            select exists(select 1 from pg_stat_activity
                where datname=current_database() and wait_event_type='Lock'
                  and query ilike '%from transport_trip%' and query ilike '%for update%'
                  and ?=any(pg_blocking_pids(pid)))
            """)) {
            p.setInt(1,blockerPid);
            while(System.nanoTime()<until) {
                try(var rows=p.executeQuery()){if(rows.next()&&rows.getBoolean(1)) return;}
                Thread.sleep(15);
            }
        }
        throw new AssertionError("Expected assigned trip ending to wait on the exact synthetic trip lock");
    }

    private String grantLate() throws Exception {
        var response=request(post(GRANTS),MANAGER,"{\"subject\":\""+LATE+"\"}").andExpect(status().isCreated())
            .andReturn().getResponse().getContentAsString();
        return json.readTree(response).get("id").asText();
    }
    private ResultActions request(MockHttpServletRequestBuilder builder,String subject,String content) throws Exception {
        if(content!=null) builder.contentType(MediaType.APPLICATION_JSON).content(content);
        return mvc.perform(builder.with(jwt().jwt(j->j.subject(subject))));
    }
    private static java.sql.Connection fixtureConnection() throws Exception {
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
}
