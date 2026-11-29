package com.eduverse;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertInstanceOf;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.lang.reflect.Proxy;
import java.time.LocalDate;
import java.util.ArrayDeque;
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

/** Prescribed original-placement facts; not a signer, promotion or database fixture. */
final class AttendanceOriginalPlacementContractTest {
    private static UUID id(int value) { return new UUID(0,value); }
    private static final UUID SCHOOL=id(1),YEAR=id(2),CLASS=id(3),STUDENT=id(4);
    private static final String ACTOR="synthetic-attendance-teacher";
    private static final LocalDate DAY=LocalDate.of(2025,1,20);
    private static final String PATH="/api/v1/schools/"+SCHOOL+"/academic-years/"+YEAR+"/classes/"+CLASS+
        "/attendance/"+DAY+"/"+STUDENT;
    private static final Map<String,Object> SCHOOL_CLASS=Map.of("school",SCHOOL,"year",YEAR,"class",CLASS);

    @Test void originalPlacementCanMarkItsExactOriginalYearClassDay() throws Exception {
        var fixture=new Fixture();
        fixture.windowAndCalendar(false);
        fixture.originalPlacement(true);
        fixture.expect("values(:school,:year,:class,:date,:student,:status,1) on conflict do nothing",
            Map.of("school",SCHOOL,"year",YEAR,"class",CLASS,"date",DAY,"student",STUDENT,"status","PRESENT"),
            AttendanceMark.class,"optional",Optional.of(new AttendanceMark(STUDENT,AttendanceStatus.PRESENT,1)));
        fixture.expect("attendance_session_date,attendance_status,attendance_revision",
            Map.of("school",SCHOOL,"actor",ACTOR,"student",STUDENT,"class",CLASS,"date",DAY,"status","PRESENT","revision",1L),
            null,"audit",1);
        fixture.run().andExpect(status().isOk())
            .andExpect(jsonPath("$.studentId").value(STUDENT.toString()))
            .andExpect(jsonPath("$.status").value("PRESENT")).andExpect(jsonPath("$.revision").value(1));
        fixture.done();
    }

    @Test void anotherPlacementDoesNotReplaceTheOriginalPlacementRequirement() throws Exception {
        var fixture=new Fixture();
        fixture.windowAndCalendar(false);
        fixture.originalPlacement(false); // no exact row, regardless of any successor-placement facts
        fixture.run().andExpect(status().isNotFound());
        fixture.done();
    }

    @Test void publishedClosureOnTheExactOriginalDayPrecedesRosterOrAttendanceWrites() throws Exception {
        var fixture=new Fixture();
        fixture.windowAndCalendar(true);
        fixture.run().andExpect(status().isLocked());
        fixture.done();
    }

    private record Step(String pin,Map<String,Object> binds,Class<?> projection,String mode,Object result) {}
    private static final class Fixture {
        final ArrayDeque<Step> steps=new ArrayDeque<>();
        final JdbcClient db=this::statement;
        final MockMvc mvc;
        int activeGrants;

        Fixture() {
            var schools=new SchoolService(db) {
                @Override void scope(UUID school) { assertEquals(SCHOOL,school); }
                @Override boolean hasPermission(String actor,UUID school,String permission) {
                    assertEquals(List.of(ACTOR,SCHOOL,"attendance.manage"),List.of(actor,school,permission));
                    activeGrants++;
                    return true;
                }
            };
            mvc=MockMvcBuilders.standaloneSetup(new Attendance(new AttendanceService(db,schools,null)))
                .setCustomArgumentResolvers(new AuthenticationPrincipalArgumentResolver()).build();
        }

        ResultActions run() throws Exception {
            var jwt=Jwt.withTokenValue("synthetic-not-a-credential").header("alg","none").subject(ACTOR).build();
            SecurityContextHolder.getContext().setAuthentication(new JwtAuthenticationToken(jwt));
            try {
                return mvc.perform(put(PATH).contentType(MediaType.APPLICATION_JSON)
                    .content("{\"status\":\"PRESENT\",\"expectedRevision\":0}"));
            } finally { SecurityContextHolder.clearContext(); }
        }

        void windowAndCalendar(boolean closed) {
            expect("as module_lock",Map.of("key","eduverse:school-module:"+SCHOOL+":attendance"),Integer.class,"single",1);
            expect("as classroom_lock",Map.of("key","eduverse:class-staff:"+SCHOOL+":"+YEAR+":"+CLASS+":"+ACTOR),
                Integer.class,"single",1);
            expect("where c.school_id=:school and c.year_id=:year and c.id=:class",SCHOOL_CLASS,
                AttendanceWindow.class,"optional",Optional.of(new AttendanceWindow(DAY,DAY.plusMonths(2),"Asia/Kolkata")));
            expect("as module_lock",Map.of("key","eduverse:school-module:"+SCHOOL+":calendar"),Integer.class,"single",1);
            expect("where catalog.module_key='calendar'",Map.of("school",SCHOOL),Boolean.class,"single",true);
            expect("as calendar_lock",Map.of("key","eduverse:calendar-policy:"+SCHOOL+":"+YEAR),Integer.class,"single",1);
            expect("where school_id=:school and year_id=:year and state='PUBLISHED' and event_kind='CLOSURE' "
                +"and starts_on<=:day and ends_on>=:day and (class_id is null or class_id=:class)",
                Map.of("school",SCHOOL,"year",YEAR,"class",CLASS,"day",DAY),Boolean.class,"single",closed);
        }

        void originalPlacement(boolean exists) {
            expect("select exists(select 1 from student_placement where school_id=:school and year_id=:year "
                +"and class_id=:class and student_id=:student)",
                Map.of("school",SCHOOL,"year",YEAR,"class",CLASS,"student",STUDENT),Boolean.class,"single",exists);
        }

        void expect(String pin,Map<String,Object> binds,Class<?> projection,String mode,Object result) {
            steps.add(new Step(pin,binds,projection,mode,result));
        }

        void done() {
            assertTrue(steps.isEmpty(),"expected exact source operations not observed");
            assertEquals(2,activeGrants);
        }

        JdbcClient.StatementSpec statement(String sql) {
            var step=steps.pollFirst();
            assertNotNull(step,"unexpected attendance write, audit or SQL");
            assertTrue(sql.strip().replaceAll("\\s+"," ").contains(step.pin()),step.pin());
            var actual=new HashMap<String,Object>();
            var type=JdbcClient.StatementSpec.class;
            return type.cast(Proxy.newProxyInstance(type.getClassLoader(),new Class<?>[]{type},(self,method,args) ->
                switch(method.getName()) {
                    case "param" -> {
                        assertEquals(2,args.length);
                        assertFalse(actual.containsKey(args[0]));
                        actual.put((String)args[0],args[1]);
                        yield self;
                    }
                    case "query" -> {
                        assertEquals(step.binds(),actual);
                        assertEquals(step.projection(),args[0]);
                        var query=JdbcClient.MappedQuerySpec.class;
                        yield Proxy.newProxyInstance(query.getClassLoader(),new Class<?>[]{query},(r,terminal,unused) -> {
                            assertEquals(step.mode(),terminal.getName());
                            return step.result();
                        });
                    }
                    case "update" -> {
                        assertEquals("audit",step.mode());
                        assertInstanceOf(UUID.class,actual.remove("id"));
                        assertEquals(step.binds(),actual);
                        yield step.result();
                    }
                    default -> throw new AssertionError("Unexpected JDBC interaction");
                }));
        }
    }
}
