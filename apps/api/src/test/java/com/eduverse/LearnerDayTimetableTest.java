package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.time.LocalDate;
import java.util.UUID;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.annotation.Import;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(OwnCourseExamScheduleTest.SyntheticJwt.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class LearnerDayTimetableTest {
    private static final String OWN="learner-day-own",PEER="learner-day-peer",GUARDIAN="learner-day-guardian",
        BROAD="learner-day-broad",FOREIGN="learner-day-foreign",UNPLACED="learner-day-unplaced";
    private static final UUID YEAR=id(1), CLASS=id(2), PEER_CLASS=id(3), TERM=id(4), NEXT_TERM=id(5), SUBJECT=id(6),
        OWN_STUDENT=id(7), PEER_STUDENT=id(8), UNPLACED_STUDENT=id(9), MON=id(10), TUE=id(11), NEXT=id(12),
        PEER_PERIOD=id(13), OVERLAP_YEAR=id(14), OVERLAP_CLASS=id(15), OVERLAP_TERM=id(16), SHADOW_TERM=id(17), ROLE=id(18);
    private static final String MONDAY="2028-02-28", LEAP="2028-02-29", NEXT_MONDAY="2028-03-06";

    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;

    @Test
    void onlyExactOwnPlacementTermAndWeekdayWithCanonicalDateAndNeutralGaps() throws Exception {
        var school=seed(OWN,"OWN");
        var foreign=seed(FOREIGN,"FOREIGN");
        long before=audits(school)+audits(foreign);
        mvc.perform(get(path(school)).queryParam("on",MONDAY)).andExpect(status().isUnauthorized());
        projected(school,MONDAY,MON,"OWN",TERM);
        projected(school,LEAP,TUE,"OWN",TERM);
        projected(school,NEXT_MONDAY,MON,"OWN",TERM);
        projected(school,"2028-04-03",NEXT,"OWN",NEXT_TERM);
        selected(school,"2028-03-01",OWN).andExpect(status().isOk())
            .andExpect(jsonPath("$.regularPeriods").isEmpty());
        selected(school,MONDAY,PEER).andExpect(status().isOk())
            .andExpect(jsonPath("$.classId").value(PEER_CLASS.toString()))
            .andExpect(jsonPath("$.regularPeriods[0].id").value(PEER_PERIOD.toString()));
        unavailable(school,MONDAY,GUARDIAN);
        unavailable(school,MONDAY,BROAD);
        unavailable(school,MONDAY,UNPLACED);
        unavailable(foreign,MONDAY,OWN);
        unavailable(school,"2028-01-01",OWN); // Inside the year but in a term gap.
        unavailable(school,"2027-12-31",OWN);
        for(String bad:new String[]{"2027-02-29","1899-12-31","2028-2-29","2028-02-28+00:00"," 2028-02-28","2028-02-28T00:00"}) {
            selected(school,bad,OWN).andExpect(status().isBadRequest())
                .andExpect(header().string("Cache-Control","no-store"));
        }
        mvc.perform(get(path(school)).queryParam("on",MONDAY,LEAP).with(jwt().jwt(j->j.subject(OWN))))
            .andExpect(status().isBadRequest());
        mvc.perform(get(path(school)).queryParam("on",MONDAY).queryParam("classId",PEER_CLASS.toString())
                .with(jwt().jwt(j->j.subject(OWN)))).andExpect(status().isBadRequest());
        mvc.perform(get(path(school)).with(jwt().jwt(j->j.subject(OWN)))).andExpect(status().isBadRequest());
        assertThat(audits(school)+audits(foreign)).isEqualTo(before);
    }

    @Test
    void ambiguityAndOverflowNeverReturnPartialOrAFalseEmptySchedule() throws Exception {
        var school=seed(OWN,"OWN");
        var capacity=seed(OWN,"CAPACITY");
        long before=audits(school)+audits(capacity);
        try(var c=db()) {
            year(c,school,OVERLAP_YEAR,"Overlap","2028-02-01","2028-02-29");
            group(c,school,OVERLAP_YEAR,OVERLAP_CLASS,"A");
            term(c,school,OVERLAP_YEAR,OVERLAP_TERM,"Overlap","2028-02-01","2028-02-29");
        }
        projected(school,MONDAY,MON,"OWN",TERM); // An unrelated overlapping year is harmless.
        try(var c=db()) {
            term(c,school,YEAR,SHADOW_TERM,"Shadow","2028-02-29","2028-03-01");
        }
        unavailable(school,LEAP,OWN); // Shadow term has zero periods; do not pick the one with rows.
        projected(school,MONDAY,MON,"OWN",TERM);
        try(var c=db()) {
            insert(c,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",
                school,OVERLAP_YEAR,OWN_STUDENT,OVERLAP_CLASS);
            insert(c,"""
                insert into class_timetable_period(school_id,year_id,class_id,term_id,id,subject_id,weekday,starts_minute,ends_minute)
                select ?,?,?,?,gen_random_uuid(),?,1,n,n+1 from generate_series(1,500) n
                """,capacity,YEAR,CLASS,TERM,SUBJECT);
        }
        unavailable(school,MONDAY,OWN); // Another own placement is ambiguous even without any period.
        projected(school,NEXT_MONDAY,MON,"OWN",TERM);
        unavailable(capacity,MONDAY,OWN); // One original plus 500, no partial response.
        assertThat(audits(school)+audits(capacity)).isEqualTo(before);
    }

    @Test
    void reproofRejectsAnOwnLinkRevokedWhileThePeriodQueryWaits() throws Exception {
        var school=seed(OWN,"OWN");
        long before=audits(school);
        var worker=Executors.newSingleThreadExecutor();
        try(var holder=db();var observer=db()) {
            holder.setAutoCommit(false);
            int blocker;
            try(var statement=holder.createStatement();var ids=statement.executeQuery("select pg_backend_pid()")) {
                assertThat(ids.next()).isTrue();
                blocker=ids.getInt(1);
            }
            try(var statement=holder.createStatement()) {
                statement.execute("lock table class_timetable_period in access exclusive mode");
            }
            var pending=worker.submit(()->selected(school,MONDAY,OWN).andReturn().getResponse());
            try {
                waitForPeriods(observer,blocker,pending);
                insert(holder,"update student_account set revoked_at=clock_timestamp() where school_id=? and subject=?",school,OWN);
                holder.commit();
            } finally {
                holder.rollback();
            }
            var reply=pending.get(10,TimeUnit.SECONDS);
            assertThat(reply.getStatus()).isEqualTo(404);
            assertThat(reply.getHeader("Cache-Control")).isEqualTo("no-store");
            assertThat(reply.getContentAsString()).isEmpty();
        } finally {
            worker.shutdownNow();
        }
        unavailable(school,MONDAY,OWN);
        selected(school,MONDAY,PEER).andExpect(status().isOk());
        assertThat(audits(school)).isEqualTo(before);
    }


    @Test
    void serverTodayUsesEachExactOwnSchoolClockWithoutDefaultOrFamilyAccess()throws Exception{
        var east=seedToday(OWN,"Pacific/Kiritimati",false,false);
        var west=seedToday(OWN,"Etc/GMT+12",false,false);
        var foreign=seedToday(FOREIGN,"Pacific/Kiritimati",false,false);
        var empty=seedToday(OWN,"UTC",true,false);
        var gap=seedToday(OWN,"UTC",false,true);
        long before=audits(east)+audits(west)+audits(foreign)+audits(empty)+audits(gap);
        mvc.perform(get(todayPath(east))).andExpect(status().isUnauthorized());
        var eastDay=verifiedToday(east);
        var westDay=verifiedToday(west);
        assertThat(eastDay).isAfter(westDay);
        for(UUID school:java.util.List.of(east,west)){
            today(school,PEER).andExpect(status().isOk())
                .andExpect(jsonPath("$.classId").value(PEER_CLASS.toString()))
                .andExpect(jsonPath("$.regularPeriods[0].subjectCode").value("TODAY"));
            for(String actor:new String[]{GUARDIAN,BROAD,UNPLACED,FOREIGN})unavailableToday(school,actor);
            mvc.perform(get(todayPath(school)).queryParam("on",MONDAY).with(jwt().jwt(j->j.subject(OWN))))
                .andExpect(status().isBadRequest()).andExpect(header().string("Cache-Control","no-store"));
            mvc.perform(get(todayPath(school)).queryParam("classId",PEER_CLASS.toString()).with(jwt().jwt(j->j.subject(OWN))))
                .andExpect(status().isBadRequest()).andExpect(header().string("Cache-Control","no-store"));
            mvc.perform(get(path(school)).with(jwt().jwt(j->j.subject(OWN)))).andExpect(status().isBadRequest());
        }
        unavailableToday(foreign,OWN);
        unavailableToday(gap,OWN);
        today(empty,OWN).andExpect(status().isOk()).andExpect(jsonPath("$.regularPeriods").isEmpty());
        // A second overlapping term is not a valid empty or arbitrary Today.
        try(var c=db()){
            term(c,east,YEAR,SHADOW_TERM,"Shadow",eastDay.minusDays(1).toString(),eastDay.plusDays(1).toString());
        }
        unavailableToday(east,OWN);
        assertThat(audits(east)+audits(west)+audits(foreign)+audits(empty)+audits(gap)).isEqualTo(before);
    }

    @Test
    void serverTodayRejectsChangedZoneDayOrOwnLinkAfterActualPeriodWait()throws Exception{
        for(String change:java.util.List.of("zone","link","member")){
            var school=seedToday(OWN,"Pacific/Kiritimati",false,false);
            var beforeDay=schoolToday(school);
            long before=audits(school);
            var worker=Executors.newSingleThreadExecutor();
            try(var holder=db();var observer=db()){
                holder.setAutoCommit(false);
                int blocker;
                try(var statement=holder.createStatement();var ids=statement.executeQuery("select pg_backend_pid()")){
                    assertThat(ids.next()).isTrue();blocker=ids.getInt(1);
                }
                try(var statement=holder.createStatement()){
                    statement.execute("lock table class_timetable_period in access exclusive mode");
                }
                var pending=worker.submit(()->today(school,OWN).andReturn().getResponse());
                try{
                    waitForPeriods(observer,blocker,pending);
                    if(change.equals("zone"))insert(holder,"update school set timezone='Etc/GMT+12' where id=?",school);
                    else if(change.equals("link"))insert(holder,
                        "update student_account set revoked_at=clock_timestamp() where school_id=? and subject=?",school,OWN);
                    else insert(holder,"update school_membership set active=false where school_id=? and subject=?",school,OWN);
                    holder.commit();
                }finally{holder.rollback();}
                var response=pending.get(10,TimeUnit.SECONDS);
                assertThat(response.getStatus()).isEqualTo(404);
                assertThat(response.getHeader("Cache-Control")).isEqualTo("no-store");
                assertThat(response.getContentAsString()).isEmpty();
                if(change.equals("zone")){
                    assertThat(schoolToday(school)).isBefore(beforeDay);
                    verifiedToday(school); // A fresh deliberate check resolves the new school day.
                }else unavailableToday(school,OWN);
                today(school,PEER).andExpect(status().isOk());
                assertThat(audits(school)).isEqualTo(before);
            }finally{worker.shutdownNow();}
        }
    }

    private LocalDate verifiedToday(UUID school)throws Exception{
        LocalDate before=schoolToday(school);
        var response=today(school,OWN).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.schoolId").value(school.toString()))
            .andExpect(jsonPath("$.yearId").value(YEAR.toString())).andExpect(jsonPath("$.classId").value(CLASS.toString()))
            .andExpect(jsonPath("$.termId").value(TERM.toString())).andExpect(jsonPath("$.regularPeriods.length()").value(1))
            .andExpect(jsonPath("$.regularPeriods[0].room").doesNotExist())
            .andExpect(jsonPath("$.regularPeriods[0].teacherSubject").doesNotExist())
            .andExpect(jsonPath("$.studentId").doesNotExist()).andReturn().getResponse();
        var body=json.readTree(response.getContentAsString());
        var day=LocalDate.parse(body.path("on").asText());
        assertThat(day).isBetween(before,schoolToday(school));
        assertThat(body.path("regularPeriods").get(0).path("id").asText()).isEqualTo(id(100+day.getDayOfWeek().getValue()).toString());
        var explicit=selected(school,day.toString(),OWN).andExpect(status().isOk()).andReturn().getResponse();
        assertThat(json.readTree(explicit.getContentAsString())).isEqualTo(body);
        assertThat(response.getContentAsString()).doesNotContain("Private room",PEER,GUARDIAN);
        return day;
    }

    private ResultActions today(UUID school,String actor)throws Exception{
        return mvc.perform(get(todayPath(school)).with(jwt().jwt(j->j.subject(actor))));
    }
    private void unavailableToday(UUID school,String actor)throws Exception{
        today(school,actor).andExpect(status().isNotFound())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(content().string(""));
    }
    private static String todayPath(UUID school){return path(school)+"/today";}
    private static LocalDate schoolToday(UUID school)throws Exception{
        try(var c=db()){return schoolToday(c,school);}
    }
    private static LocalDate schoolToday(Connection c,UUID school)throws Exception{
        try(var p=c.prepareStatement("select (clock_timestamp() at time zone timezone)::date from school where id=?")){
            p.setObject(1,school);
            try(var rows=p.executeQuery()){assertThat(rows.next()).isTrue();return rows.getObject(1,LocalDate.class);}
        }
    }

    private static UUID seedToday(String actor,String zone,boolean empty,boolean termGap)throws Exception{
        var school=UUID.randomUUID();
        try(var c=db()){
            insert(c,"""
                insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                values(?,?,'Synthetic server today','#164E63',?,'en-IN',false)
                """,school,"learner-today-"+school,zone);
            var day=schoolToday(c,school);
            year(c,school,YEAR,"Main",day.minusDays(40).toString(),day.plusDays(40).toString());
            group(c,school,YEAR,CLASS,"A");group(c,school,YEAR,PEER_CLASS,"B");
            term(c,school,YEAR,TERM,"Current",(termGap?day.plusDays(3):day.minusDays(20)).toString(),day.plusDays(20).toString());
            insert(c,"insert into academic_subject(school_id,year_id,id,code,label) values(?,?,?,'TODAY','Synthetic subject')",
                school,YEAR,SUBJECT);
            for(String name:new String[]{actor,PEER,GUARDIAN,BROAD,UNPLACED})
                insert(c,"insert into school_membership(school_id,subject) values (?,?)",school,name);
            for(var learner:new UUID[]{OWN_STUDENT,PEER_STUDENT,UNPLACED_STUDENT})
                insert(c,"insert into student(school_id,id,student_number,display_name) values (?,?,?,'Synthetic learner')",
                    school,learner,learner.toString());
            link(c,school,OWN_STUDENT,actor);link(c,school,PEER_STUDENT,PEER);link(c,school,UNPLACED_STUDENT,UNPLACED);
            insert(c,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?),(?,?,?,?)",
                school,YEAR,OWN_STUDENT,CLASS,school,YEAR,PEER_STUDENT,PEER_CLASS);
            insert(c,"insert into guardian_relationship(school_id,student_id,subject) values (?,?,?),(?,?,?)",
                school,OWN_STUDENT,GUARDIAN,school,PEER_STUDENT,actor);
            insert(c,"insert into school_role(school_id,id,label) values(?,?,'Synthetic academics reader')",school,ROLE);
            insert(c,"insert into membership_role(school_id,subject,role_id) values(?,?,?)",school,BROAD,ROLE);
            insert(c,"insert into role_permission(school_id,role_id,permission) values(?,?,'academics.read')",school,ROLE);
            for(int weekday=1;weekday<=7;weekday++){
                if(!empty)period(c,school,CLASS,TERM,id(100+weekday),weekday);
                period(c,school,PEER_CLASS,TERM,id(200+weekday),weekday);
            }
        }
        return school;
    }

    private static void waitForPeriods(Connection observer,int blocker,Future<?> request) throws Exception {
        try(var query=observer.prepareStatement("""
            select exists(select 1 from pg_stat_activity waiter
                join pg_locks waiting on waiting.pid=waiter.pid and waiting.database=waiter.datid
                where waiter.datname=current_database() and waiter.usename='edu_app'
                  and waiter.wait_event_type='Lock' and waiter.wait_event='relation'
                  and waiting.locktype='relation' and waiting.relation='class_timetable_period'::regclass
                  and waiting.mode='AccessShareLock' and not waiting.granted
                  and ?=any(pg_blocking_pids(waiter.pid)))
            """)) {
            query.setInt(1,blocker);
            long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(7);
            while(!request.isDone()&&System.nanoTime()<deadline) {
                try(var rows=query.executeQuery()) {
                    if(rows.next()&&rows.getBoolean(1))return;
                }
                Thread.sleep(10);
            }
            throw new AssertionError("Expected own learner period query to wait on the synthetic relation lock");
        }
    }

    private void projected(UUID school,String day,UUID period,String subject,UUID term) throws Exception {
        var result=selected(school,day,OWN)
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.schoolId").value(school.toString())).andExpect(jsonPath("$.on").value(day))
            .andExpect(jsonPath("$.yearId").value(YEAR.toString())).andExpect(jsonPath("$.classId").value(CLASS.toString()))
            .andExpect(jsonPath("$.termId").value(term.toString()))
            .andExpect(jsonPath("$.regularPeriods.length()").value(1))
            .andExpect(jsonPath("$.regularPeriods[0].id").value(period.toString()))
            .andExpect(jsonPath("$.regularPeriods[0].subjectCode").value(subject))
            .andExpect(jsonPath("$.regularPeriods[0].startsAt").value("09:00"))
            .andExpect(jsonPath("$.regularPeriods[0].endsAt").value("09:45"))
            .andExpect(jsonPath("$.regularPeriods[0].room").doesNotExist())
            .andExpect(jsonPath("$.regularPeriods[0].teacherSubject").doesNotExist())
            .andExpect(jsonPath("$.studentId").doesNotExist())
            .andReturn().getResponse();
        assertThat(result.getContentAsString()).doesNotContain("Private room",PEER,GUARDIAN,PEER_PERIOD.toString());
    }

    private void unavailable(UUID school,String on,String actor) throws Exception {
        selected(school,on,actor).andExpect(status().isNotFound())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(content().string(""));
    }

    private ResultActions selected(UUID school,String on,String actor) throws Exception {
        return mvc.perform(get(path(school)).queryParam("on",on).with(jwt().jwt(j->j.subject(actor))));
    }

    private static UUID seed(String actor,String code) throws Exception {
        var school=UUID.randomUUID();
        try(var c=db()) {
            insert(c,"""
                insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                values(?,?,'Synthetic daily timetable','#164E63','Pacific/Apia','en-IN',false)
                """,school,"learner-day-"+school);
            year(c,school,YEAR,"Main","2028-01-01","2028-06-30");
            group(c,school,YEAR,CLASS,"A");
            group(c,school,YEAR,PEER_CLASS,"B");
            term(c,school,YEAR,TERM,"First","2028-01-03","2028-03-31");
            term(c,school,YEAR,NEXT_TERM,"Second","2028-04-01","2028-06-30");
            insert(c,"insert into academic_subject(school_id,year_id,id,code,label) values(?,?,?,?,'Synthetic subject')",
                school,YEAR,SUBJECT,code);
            for(var name:new String[]{actor,PEER,GUARDIAN,BROAD,UNPLACED})
                insert(c,"insert into school_membership(school_id,subject) values (?,?)",school,name);
            for(var learner:new UUID[]{OWN_STUDENT,PEER_STUDENT,UNPLACED_STUDENT})
                insert(c,"insert into student(school_id,id,student_number,display_name) values (?,?,?,'Synthetic learner')",
                    school,learner,learner.toString());
            link(c,school,OWN_STUDENT,actor);
            link(c,school,PEER_STUDENT,PEER);
            link(c,school,UNPLACED_STUDENT,UNPLACED);
            insert(c,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?),(?,?,?,?)",
                school,YEAR,OWN_STUDENT,CLASS,school,YEAR,PEER_STUDENT,PEER_CLASS);
            insert(c,"insert into guardian_relationship(school_id,student_id,subject) values (?,?,?),(?,?,?)",
                school,OWN_STUDENT,GUARDIAN,school,PEER_STUDENT,actor);
            insert(c,"insert into school_role(school_id,id,label) values(?,?,'Synthetic academics reader')",school,ROLE);
            insert(c,"insert into membership_role(school_id,subject,role_id) values(?,?,?)",school,BROAD,ROLE);
            insert(c,"insert into role_permission(school_id,role_id,permission) values(?,?,'academics.read')",school,ROLE);
            period(c,school,CLASS,TERM,MON,1);
            period(c,school,CLASS,TERM,TUE,2);
            period(c,school,CLASS,NEXT_TERM,NEXT,1);
            period(c,school,PEER_CLASS,TERM,PEER_PERIOD,1);
        }
        return school;
    }

    private static void link(Connection c,UUID school,UUID student,String actor) throws Exception {
        insert(c,"insert into student_account(school_id,student_id,subject) values (?,?,?)",school,student,actor);
    }

    private static void year(Connection c,UUID school,UUID year,String label,String from,String to) throws Exception {
        insert(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,?,?,?)",
            school,year,label,LocalDate.parse(from),LocalDate.parse(to));
    }

    private static void group(Connection c,UUID school,UUID year,UUID group,String section) throws Exception {
        insert(c,"insert into academic_class(school_id,year_id,id,label,section) values(?,?,?,'Synthetic class',?)",
            school,year,group,section);
    }

    private static void term(Connection c,UUID school,UUID year,UUID term,String label,String from,String to) throws Exception {
        insert(c,"insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values(?,?,?,?,?,?)",
            school,year,term,label,LocalDate.parse(from),LocalDate.parse(to));
    }

    private static void period(Connection c,UUID school,UUID group,UUID term,UUID id,int weekday) throws Exception {
        insert(c,"""
            insert into class_timetable_period(school_id,year_id,class_id,term_id,id,subject_id,teacher_subject,
                weekday,starts_minute,ends_minute,room,room_key)
            values(?,?,?,?,?,?,?, ?,540,585,'Private room','private room')
            """,school,YEAR,group,term,id,SUBJECT,BROAD,weekday);
    }

    private static long audits(UUID school) throws Exception {
        try(var c=db();var p=c.prepareStatement("select count(*) from audit_event where school_id=?")) {
            p.setObject(1,school);
            try(var rows=p.executeQuery()) {
                assertThat(rows.next()).isTrue();
                return rows.getLong(1);
            }
        }
    }

    private static void insert(Connection c,String sql,Object... values) throws Exception {
        try(var p=c.prepareStatement(sql)) {
            for(int i=0;i<values.length;i++)p.setObject(i+1,values[i]);
            assertThat(p.executeUpdate()).isPositive();
        }
    }

    private static Connection db() throws Exception {
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),
            System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }

    private static String path(UUID school) { return "/api/v1/schools/"+school+"/my-timetable/day"; }
    private static UUID id(int suffix) { return new UUID(0x51ea000000004000L,0x8000000000000000L+suffix); }
}
