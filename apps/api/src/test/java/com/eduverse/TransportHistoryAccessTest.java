package com.eduverse;

import java.sql.DriverManager;
import java.time.LocalDate;
import java.util.UUID;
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
