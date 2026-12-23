package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.DriverManager;
import java.time.LocalDate;
import java.util.List;
import java.util.Map;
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
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(SchoolOperationsTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class SchoolOperationsTest {
    private static final UUID SCHOOL=id(1), OTHER=id(2), CLASS=id(3), YEAR=id(4), LEARNER=id(5), UNPLACED=id(6);
    private static final String ROOT="/api/v1/schools/"+SCHOOL+"/operations";
    private static final String TIMEZONE="Pacific/Kiritimati";
    private static final List<String> CARDS=List.of("learners","attendance","admissions","libraryInventory","circulation","transport","hostel");
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    private LocalDate today;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder injectedPrincipalOnly() {
            return token->{throw new JwtException("Use injected synthetic security principals");};
        }
    }

    @BeforeAll
    void seed() throws Exception {
        try(var c=db();var s=c.createStatement()) {
            try(var row=s.executeQuery("select (clock_timestamp() at time zone '"+TIMEZONE+"')::date")) {
                assertThat(row.next()).isTrue();
                today=row.getObject(1,LocalDate.class);
            }
            for(UUID school:List.of(SCHOOL,OTHER)) {
                var cedar=school.equals(SCHOOL);
                s.execute("""
                    insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                    values ('%1$s','%2$s','Synthetic operations school','#164E63','%3$s','en-IN',false);
                    insert into academic_year(school_id,id,label,starts_on,ends_on)
                    values ('%1$s','%4$s','Synthetic year','%5$s','%6$s');
                    insert into academic_class(school_id,year_id,id,label,section)
                    values ('%1$s','%4$s','%7$s','Synthetic class','A');
                    insert into student(school_id,id,student_number,display_name)
                    values ('%1$s','%8$s','OPS-1','Synthetic learner');
                    insert into student_placement(school_id,year_id,student_id,class_id)
                    values ('%1$s','%4$s','%8$s','%7$s');
                    insert into class_attendance(school_id,year_id,class_id,student_id,session_date,status,revision)
                    values ('%1$s','%4$s','%7$s','%8$s','%9$s','%10$s',1);
                    """.formatted(school,cedar?"operations-cedar":"operations-willow",TIMEZONE,YEAR,today.minusDays(40),
                        today.plusDays(40),CLASS,LEARNER,today,cedar?"PRESENT":"ABSENT"));
            }
            s.execute("""
                insert into student(school_id,id,student_number,display_name)
                  values ('%1$s','%2$s','OPS-2','Synthetic unplaced');
                insert into class_attendance(school_id,year_id,class_id,student_id,session_date,status,revision)
                  values ('%1$s','%3$s','%4$s','%5$s','%6$s','LATE',1);
                insert into school_module_setting(school_id,module_key,enabled,revision)
                  values ('%1$s','transport',true,1),('%1$s','hostel',true,1);
                """.formatted(SCHOOL,UNPLACED,YEAR,CLASS,LEARNER,today.minusDays(30)));
            for(var entry:Map.of(
                "full",List.of("students.read","academics.read","attendance.read","admissions.read","library.read","library.loans.manage",
                    "transport.routes.read","hostel.inventory.read"),
                "roster-only",List.of("students.read"),
                "mark-only",List.of("academics.read","attendance.manage"),
                "scoped",List.of("attendance.read","transport.routes.assigned","hostel.inventory.manage"),
                "inventory",List.of("library.read"),
                "loans",List.of("library.loans.read"),
                "zero",List.of("academics.manage","attendance.read")
            ).entrySet()) actor(s,SCHOOL,entry.getKey(),entry.getValue());
            actor(s,SCHOOL,"analytics-only",List.of());
            actor(s,OTHER,"full",List.of("students.read","academics.read","attendance.read"));
            s.execute("insert into school_membership(school_id,subject) values ('"+SCHOOL+"','ops-test-outside')");
            s.execute("insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values ('"
                +SCHOOL+"','"+YEAR+"','"+CLASS+"','ops-test-scoped',true)");
            s.execute("""
                insert into admission_pipeline(school_id,id,label) values ('%1$s','%2$s','Synthetic pipeline');
                insert into admission_stage(school_id,pipeline_id,stage_key,label,entry_point,outcome,sort_order)
                  values ('%1$s','%2$s','entry','Synthetic stage',true,'OPEN',0);
                insert into admission_case(school_id,id,pipeline_id,reference,applicant_name,stage_key)
                  values ('%1$s','%3$s','%2$s','SYN-1','Synthetic applicant','entry');
                insert into library_book(school_id,id,title,state) values
                  ('%1$s','%4$s','Synthetic published book','PUBLISHED'),('%1$s','%5$s','Synthetic draft book','DRAFT');
                insert into library_copy(school_id,book_id,id,accession_code,status) values
                  ('%1$s','%4$s','%6$s','COPY-1','ACTIVE'),('%1$s','%4$s','%7$s','COPY-2','ACTIVE'),
                  ('%1$s','%4$s','%8$s','COPY-3','RETIRED'),('%1$s','%5$s','%9$s','COPY-4','ACTIVE');
                insert into library_loan(school_id,id,book_id,copy_id,student_id,operation_id,issued_on,due_on)
                  values ('%1$s','%10$s','%4$s','%6$s','%11$s','%12$s','%13$s','%14$s'),
                         ('%1$s','%15$s','%4$s','%7$s','%11$s','%16$s','%13$s','%17$s');
                """.formatted(SCHOOL,id(10),id(11),id(12),id(13),id(14),id(15),id(16),id(17),id(18),LEARNER,id(19),
                    today.minusDays(3),today.minusDays(1),id(20),id(21),today));
            s.execute("""
                insert into transport_route(school_id,id,code,label,state) values
                  ('%1$s','%2$s','BUS-1','Synthetic published route','PUBLISHED'),
                  ('%1$s','%3$s','BUS-2','Synthetic archived route','ARCHIVED');
                insert into transport_supervisor_grant(school_id,route_id,subject,id)
                  values ('%1$s','%2$s','ops-test-scoped','%4$s');
                insert into hostel_building(school_id,id,code,label,active) values
                  ('%1$s','%5$s','HOSTEL-1','Synthetic active',true),('%1$s','%6$s','HOSTEL-2','Synthetic inactive',false);
                insert into hostel_room(school_id,building_id,id,code,label,floor_label,capacity) values
                  ('%1$s','%5$s','%7$s','R-1','Synthetic room','Floor',2),('%1$s','%6$s','%10$s','R-1','Synthetic room','Floor',2);
                insert into hostel_bed(school_id,building_id,room_id,id,code,active) values
                  ('%1$s','%5$s','%7$s','%8$s','B-1',true),('%1$s','%5$s','%7$s','%9$s','B-2',false),('%1$s','%6$s','%10$s','%11$s','B-1',true);
                """.formatted(SCHOOL,id(22),id(23),id(24),id(25),id(26),id(27),id(28),id(29),id(30),id(31)));
        }
    }

    @Test
    void exactPermissionsHiddenNullsAndSchoolLocalHistory() throws Exception {
        mvc.perform(get(ROOT+"/capabilities")).andExpect(status().isUnauthorized());
        request(get(ROOT+"/capabilities"),"full").andExpect(status().isForbidden());
        enable(SCHOOL);
        request(get(ROOT+"/overview"),"outside").andExpect(status().isForbidden());
        request(get(ROOT.replace(SCHOOL.toString(),OTHER.toString())+"/overview"),"full").andExpect(status().isForbidden());
        JsonNode capabilities=parse(request(get(ROOT+"/capabilities"),"analytics-only").andExpect(status().isOk())
                .andExpect(header().string("Cache-Control","no-store")));
        assertThat(capabilities.size()).isEqualTo(4);
        assertThat(capabilities.get("enabled").booleanValue()).isTrue();
        assertThat(capabilities.get("schoolToday").textValue()).isEqualTo(today.toString());
        assertThat(capabilities.get("earliestAttendanceDay").textValue()).isEqualTo(today.minusDays(30).toString());
        assertThat(capabilities.get("timezone").textValue()).isEqualTo(TIMEZONE);
        var empty=parse(request(get(ROOT+"/overview"),"analytics-only").andExpect(status().isOk()));
        for(String card:CARDS) assertThat(empty.path(card).isNull()).as(card).isTrue();
        for(String deny:List.of("roster-only","mark-only","scoped")) {
            var denied=parse(request(get(ROOT+"/overview"),deny).andExpect(status().isOk()));
            for(String card:CARDS) assertThat(denied.path(card).isNull()).as(deny+":"+card).isTrue();
        }

        var visible=parse(request(get(ROOT+"/overview"),"full").andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.attendanceDay").value(today.toString()))
            .andExpect(jsonPath("$.learners.rostered").value(2)).andExpect(jsonPath("$.learners.placedToday").value(1))
            .andExpect(jsonPath("$.attendance.marked").value(1)).andExpect(jsonPath("$.attendance.present").value(1))
            .andExpect(jsonPath("$.attendance.absent").value(0)).andExpect(jsonPath("$.admissions.cases").value(1))
            .andExpect(jsonPath("$.libraryInventory.publishedTitles").value(1)).andExpect(jsonPath("$.libraryInventory.physicalCopies").value(2))
            .andExpect(jsonPath("$.circulation.openLoans").value(2)).andExpect(jsonPath("$.circulation.overdueToday").value(1))
            .andExpect(jsonPath("$.transport.publishedRoutes").value(1)).andExpect(jsonPath("$.hostel.activeBeds").value(1)));
        assertThat(visible.toString()).doesNotContain(SCHOOL.toString(),LEARNER.toString(),"Synthetic","COPY-1","OPS-1");
        request(get(ROOT+"/overview").param("day",today.minusDays(30).toString()),"full")
            .andExpect(status().isOk()).andExpect(jsonPath("$.attendance.late").value(1))
            .andExpect(jsonPath("$.circulation.overdueToday").value(1));
        request(get(ROOT+"/overview").param("day",today.minusDays(1).toString()),"zero")
            .andExpect(status().isOk()).andExpect(jsonPath("$.attendance.marked").value(0));
        for(String date:List.of(today.minusDays(31).toString(),today.plusDays(1).toString(),"not-a-date"))
            request(get(ROOT+"/overview").param("day",date),"full").andExpect(status().isBadRequest());

        String csv=ROOT+"/overview.csv";
        var prior=today.minusDays(1);
        var export=request(get(csv).param("day",prior.toString()),"full").andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(header().string("X-Content-Type-Options","nosniff"))
            .andReturn().getResponse().getContentAsString();
        assertThat(export).startsWith("date_basis,school_local_date,section,indicator,count\r\n")
            .contains("current_school_day,"+today+",learners,rostered,","attendance_day,"+prior+",attendance,marked,")
            .doesNotContain(SCHOOL.toString(),OTHER.toString());
        var withheld=request(get(csv),"analytics-only").andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        assertThat(withheld).isEqualTo("date_basis,school_local_date,section,indicator,count\r\n");
        request(get(csv).param("day",today.plusDays(1).toString()),"full").andExpect(status().isBadRequest());
        request(get(csv.replace(SCHOOL.toString(),OTHER.toString())),"full").andExpect(status().isForbidden());
        var inventory=parse(request(get(ROOT+"/overview"),"inventory").andExpect(status().isOk()));
        assertThat(inventory.get("libraryInventory").isObject()).isTrue();
        assertThat(inventory.get("circulation").isNull()).isTrue();
        var loans=parse(request(get(ROOT+"/overview"),"loans").andExpect(status().isOk()));
        assertThat(loans.get("libraryInventory").isNull()).isTrue();
        assertThat(loans.get("circulation").isObject()).isTrue();

        try(var c=db();var s=c.createStatement()) {
            s.execute("insert into school_module_setting(school_id,module_key,enabled,revision) values ('"+SCHOOL+"','attendance',false,1)");
        }
        assertThat(parse(request(get(ROOT+"/overview"),"full").andExpect(status().isOk())).get("attendance").isNull()).isTrue();
        enable(OTHER);
        request(get(ROOT.replace(SCHOOL.toString(),OTHER.toString())+"/overview"),"full")
            .andExpect(status().isOk()).andExpect(jsonPath("$.learners.rostered").value(1))
            .andExpect(jsonPath("$.attendance.marked").value(1)).andExpect(jsonPath("$.attendance.absent").value(1));
    }

    @Test
    void laterCardTableWaitRechecksEarlierAssembledGrantBeforeDisclosure() throws Exception {
        // Independent synthetic school/actor avoids ordering or mutation of
        // the long-standing overview fixture.
        UUID school=UUID.randomUUID();
        String root="/api/v1/schools/"+school+"/operations";
        try(var c=db();var s=c.createStatement()){
            s.execute("insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values ('"
                +school+"','operations-race-"+school.toString().substring(0,8)+"','Synthetic operations race','#164E63','UTC','en-IN',false)");
            s.execute("insert into school_module_setting(school_id,module_key,enabled,revision) values ('"
                +school+"','analytics',true,1),('"+school+"','hostel',true,1)");
            actor(s,school,"race",List.of("library.read","hostel.inventory.read"));
            s.execute("insert into library_book(school_id,id,title,state) values ('"
                +school+"','"+UUID.randomUUID()+"','Synthetic private book','PUBLISHED')");
        }
        request(get(root+"/overview"),"race").andExpect(status().isOk())
            .andExpect(jsonPath("$.libraryInventory.publishedTitles").value(1))
            .andExpect(jsonPath("$.hostel.activeBeds").value(0));
        try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            long pid;
            try(var q=blocker.createStatement();var r=q.executeQuery("select pg_backend_pid()")){
                assertThat(r.next()).isTrue();pid=r.getLong(1);
            }
            try(var q=blocker.createStatement()){
                q.execute("lock table hostel_bed in access exclusive mode");
            }
            var pending=pool.submit(()->request(get(root+"/overview"),"race").andReturn().getResponse());
            try{
                long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(12);
                while(true){
                    try(var q=blocker.prepareStatement("""
                        select count(*) from pg_stat_activity a join pg_locks l on l.pid=a.pid and l.database=a.datid
                        where l.locktype='relation' and l.relation='hostel_bed'::regclass and l.mode='AccessShareLock'
                          and not l.granted and a.usename='edu_app' and a.wait_event_type='Lock'
                          and ?=any(pg_blocking_pids(a.pid))
                        """)){
                        q.setLong(1,pid);
                        try(var r=q.executeQuery()){
                            assertThat(r.next()).isTrue();if(r.getLong(1)>0)break;
                        }
                    }
                    if(System.nanoTime()>=deadline)throw new AssertionError("Expected later hostel card wait after library aggregate");
                    Thread.sleep(20);
                    try(var q=blocker.createStatement()){q.execute("select pg_stat_clear_snapshot()");}
                }
                // Base analytics and later hostel grant remain; only the
                // already assembled earlier library card loses authority.
                try(var owner=db();var q=owner.prepareStatement("""
                    delete from role_permission rp using membership_role mr
                    where rp.school_id=mr.school_id and rp.role_id=mr.role_id
                      and mr.school_id=? and mr.subject='ops-test-race' and rp.permission='library.read'
                    """)){
                    q.setObject(1,school);assertThat(q.executeUpdate()).isEqualTo(1);
                }
            }finally{blocker.rollback();}
            var response=pending.get(30,TimeUnit.SECONDS);
            assertThat(response.getStatus()).isEqualTo(403);
            assertThat(response.getHeader("Cache-Control")).isEqualTo("no-store");
            assertThat(response.getContentAsString()).doesNotContain("libraryInventory","publishedTitles","activeBeds","Synthetic");
        }
        var fresh=parse(request(get(root+"/overview"),"race").andExpect(status().isOk()));
        assertThat(fresh.get("libraryInventory").isNull()).isTrue();
        assertThat(fresh.path("hostel").path("activeBeds").longValue()).isZero();
    }

    private ResultActions request(MockHttpServletRequestBuilder method,String actor) throws Exception {
        return mvc.perform(method.with(jwt().jwt(j->j.subject("ops-test-"+actor))));
    }
    private JsonNode parse(ResultActions result) throws Exception { return json.readTree(result.andReturn().getResponse().getContentAsString()); }
    private static UUID id(long suffix) { return new UUID(0xa570000000004000L,0x8000000000000000L+suffix); }
    private static java.sql.Connection db() throws Exception {
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static void actor(java.sql.Statement s,UUID school,String actor,List<String> permissions) throws Exception {
        String subject="ops-test-"+actor;
        UUID role=UUID.randomUUID();
        s.execute("insert into school_membership(school_id,subject) values ('"+school+"','"+subject+"')");
        s.execute("insert into school_role(school_id,id,label) values ('"+school+"','"+role+"','"+subject+"')");
        s.execute("insert into membership_role values ('"+school+"','"+subject+"','"+role+"')");
        for(String permission:java.util.stream.Stream.concat(java.util.stream.Stream.of("analytics.overview.read"),permissions.stream()).toList())
            s.execute("insert into role_permission values ('"+school+"','"+role+"','"+permission+"')");
    }
    private static void enable(UUID school) throws Exception {
        try(var c=db();var s=c.createStatement()) {
            s.execute("insert into school_module_setting(school_id,module_key,enabled,revision) values ('"+school+"','analytics',true,1)");
        }
    }
}
