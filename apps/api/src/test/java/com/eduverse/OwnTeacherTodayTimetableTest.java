package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.time.LocalDate;
import java.util.List;
import java.util.HashSet;
import java.util.UUID;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.autoconfigure.web.servlet.MockMvcPrint;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.annotation.Import;
import org.springframework.test.web.servlet.MockMvc;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc(print=MockMvcPrint.NONE,printOnlyOnFailure=false)
@Import(StaffClassAgendaTest.SyntheticJwt.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class OwnTeacherTodayTimetableTest {
    private static final String TEACHER="teacher-today-teacher", PEER="teacher-today-peer",
        EMPTY="teacher-today-empty", BROAD="teacher-today-broad";
    private static final UUID YEAR=id(1), OTHER_YEAR=id(2), CLASS=id(3), OTHER_CLASS=id(4),
        TERM=id(5), NEXT_TERM=id(6), OTHER_TERM=id(7), SUBJECT=id(8), PEER_SUBJECT=id(9), OTHER_SUBJECT=id(10);
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;

    @Test void schoolClockSelectsExactKnownTermAndOriginalTeacherOnly()throws Exception{
        var school=UUID.randomUUID();var foreign=UUID.randomUUID();var zone=stableZone();
        var day=seed(school,"OWN",true,zone);seed(foreign,"FOREIGN",false,zone);
        var before=stored(school);var peerBefore=stored(foreign);
        var response=today(school,YEAR,CLASS,TERM,TEACHER).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.schoolId").value(school.toString()))
            .andExpect(jsonPath("$.yearId").value(YEAR.toString())).andExpect(jsonPath("$.classId").value(CLASS.toString()))
            .andExpect(jsonPath("$.termId").value(TERM.toString())).andExpect(jsonPath("$.on").value(day.toString()))
            .andExpect(jsonPath("$.termStartsOn").value(day.minusDays(15).toString()))
            .andExpect(jsonPath("$.termEndsOn").value(day.plusDays(15).toString()))
            .andExpect(jsonPath("$.regularPeriods.length()").value(1))
            .andExpect(jsonPath("$.regularPeriods[0].id").value(id(30+day.getDayOfWeek().getValue()).toString()))
            .andExpect(jsonPath("$.regularPeriods[0].weekday").value(day.getDayOfWeek().getValue()))
            .andExpect(jsonPath("$.regularPeriods[0].startsAt").value("09:00"))
            .andExpect(jsonPath("$.regularPeriods[0].endsAt").value("09:45")).andReturn().getResponse();
        var parsed=json.readTree(response.getContentAsString());
        var top=new HashSet<String>();parsed.fieldNames().forEachRemaining(top::add);
        var periodKeys=new HashSet<String>();parsed.get("regularPeriods").get(0).fieldNames().forEachRemaining(periodKeys::add);
        assertThat(top).containsExactlyInAnyOrder("schoolId","yearId","classId","termId","on","termStartsOn","termEndsOn","regularPeriods");
        assertThat(periodKeys).containsExactlyInAnyOrder("id","subjectCode","subjectLabel","weekday","startsAt","endsAt");
        assertThat(response.getContentAsString()).doesNotContain("PEER","FOREIGN","PRIVATE ROOM",TEACHER,PEER,BROAD,zone);
        today(school,YEAR,CLASS,TERM,PEER).andExpect(status().isOk()).andExpect(jsonPath("$.regularPeriods[0].subjectCode").value("PEER"));
        today(school,YEAR,CLASS,TERM,EMPTY).andExpect(status().isOk()).andExpect(jsonPath("$.regularPeriods").isEmpty());
        denied(school,YEAR,CLASS,TERM,BROAD);denied(foreign,YEAR,CLASS,TERM,TEACHER);
        denied(school,YEAR,CLASS,NEXT_TERM,TEACHER);denied(school,OTHER_YEAR,OTHER_CLASS,OTHER_TERM,TEACHER);
        denied(school,YEAR,CLASS,OTHER_TERM,TEACHER);
        mvc.perform(get(path(school,YEAR,CLASS,TERM)+"/today")).andExpect(status().isUnauthorized());
        mvc.perform(get(path(school,YEAR,CLASS,TERM)+"/today?on="+day).with(jwt().jwt(j->j.subject(TEACHER))))
            .andExpect(status().isBadRequest()).andExpect(header().string("Cache-Control","no-store")).andExpect(content().string(""));
        mvc.perform(get(path(school,YEAR,CLASS,TERM)+"/today").param("actor",PEER).with(jwt().jwt(j->j.subject(TEACHER))))
            .andExpect(status().isBadRequest()).andExpect(header().string("Cache-Control","no-store")).andExpect(content().string(""));
        mvc.perform(get(path(school,YEAR,CLASS,TERM)).queryParam("on",day.minusDays(1).toString()).with(jwt().jwt(j->j.subject(TEACHER))))
            .andExpect(status().isOk()).andExpect(jsonPath("$.on").value(day.minusDays(1).toString()))
            .andExpect(jsonPath("$.regularPeriods[0].id").value(id(30+day.minusDays(1).getDayOfWeek().getValue()).toString()));
        assertThat(stored(school)).isEqualTo(before);assertThat(stored(foreign)).isEqualTo(peerBefore);
    }

    @Test void capNeverReturnsPartialTodayProjection()throws Exception{
        var school=UUID.randomUUID();var day=seed(school,"OWN",true,stableZone());
        update("""
            insert into class_timetable_period(school_id,year_id,class_id,term_id,id,subject_id,teacher_subject,weekday,starts_minute,ends_minute)
            select ?,?,?,?,gen_random_uuid(),?,?,?,n,n+1 from generate_series(1,500) n
            """,school,YEAR,CLASS,TERM,SUBJECT,TEACHER,day.getDayOfWeek().getValue());
        var before=stored(school);
        denied(school,YEAR,CLASS,TERM,TEACHER);
        today(school,YEAR,CLASS,TERM,EMPTY).andExpect(status().isOk()).andExpect(jsonPath("$.regularPeriods").isEmpty());
        assertThat(stored(school)).isEqualTo(before);
    }

    @Test void classKeyAndPeriodWaitRejectCurrentAssignmentMemberZoneDateOrTermDrift()throws Exception{
        for(String change:List.of("keyAssignment","keyZone","periodMember","periodZone","periodDate","periodTerm")){
            var school=UUID.randomUUID();var zone=change.equals("periodDate")?"Etc/GMT+12":change.endsWith("Zone")?"UTC":stableZone();
            var day=seed(school,"OWN",true,zone);var before=stored(school);
            boolean key=change.startsWith("key");
            try(var holder=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                holder.setAutoCommit(false);int blocker;
                try(var q=holder.prepareStatement("select pg_backend_pid()");var rows=q.executeQuery()){rows.next();blocker=rows.getInt(1);}
                if(key){
                    try(var q=holder.prepareStatement("select pg_advisory_xact_lock(hashtextextended(?,0))")){
                        q.setString(1,"eduverse:class-staff:"+school+":"+YEAR+":"+CLASS+":"+TEACHER);q.execute();
                    }
                }else try(var q=holder.createStatement()){q.execute("lock table class_timetable_period in access exclusive mode");}
                var pending=pool.submit(()->today(school,YEAR,CLASS,TERM,TEACHER).andReturn().getResponse());
                try{
                    waitFor(observer,blocker,pending,key);
                    switch(change){
                        case "keyAssignment" -> update("delete from class_staff where school_id=? and year_id=? and class_id=? and subject=?",school,YEAR,CLASS,TEACHER);
                        case "keyZone","periodZone" -> {
                            // IANA aliases with identical offset and local date still
                            // change the reviewed zone identity.
                            update("update school set timezone='Etc/UTC' where id=?",school);
                        }
                        case "periodDate" -> {
                            // +14 vs -12 differ 26 hours, so date always changes.
                            update("update school set timezone='Pacific/Kiritimati' where id=?",school);
                            assertThat(schoolDay("Pacific/Kiritimati")).isAfter(day);
                        }
                        case "periodMember" -> update("update school_membership set active=false where school_id=? and subject=?",school,TEACHER);
                        case "periodTerm" -> update("update academic_term set ends_on=? where school_id=? and year_id=? and id=?",day.plusDays(14),school,YEAR,TERM);
                        default -> throw new AssertionError(change);
                    }
                }finally{holder.rollback();}
                var reply=pending.get(15,TimeUnit.SECONDS);
                assertThat(reply.getStatus()).isEqualTo(404);
                assertThat(reply.getHeader("Cache-Control")).isEqualTo("no-store");
                assertThat(reply.getContentAsString()).isEmpty();
            }
            assertThat(stored(school)).isEqualTo(before);
            today(school,YEAR,CLASS,TERM,EMPTY).andExpect(status().isOk()).andExpect(jsonPath("$.regularPeriods").isEmpty());
        }
    }

    private static void waitFor(Connection observer,int blocker,Future<?> pending,boolean key)throws Exception{
        String sql=key?"""
            select exists(select 1 from pg_stat_activity where datname=current_database() and usename='edu_app'
                and wait_event_type='Lock' and wait_event='advisory' and query like '%as classroom_lock%'
                and ?=any(pg_blocking_pids(pid)))
            """:"""
            select exists(select 1 from pg_stat_activity waiter
                join pg_locks waiting on waiting.pid=waiter.pid and waiting.database=waiter.datid
                where waiter.datname=current_database() and waiter.usename='edu_app'
                and waiter.wait_event_type='Lock' and waiter.wait_event='relation'
                and waiting.locktype='relation' and waiting.relation='class_timetable_period'::regclass
                and waiting.mode='AccessShareLock' and not waiting.granted
                and ?=any(pg_blocking_pids(waiter.pid)))
            """;
        try(var q=observer.prepareStatement(sql)){
            q.setInt(1,blocker);long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
            while(!pending.isDone()&&System.nanoTime()<deadline){
                try(var rows=q.executeQuery()){if(rows.next()&&rows.getBoolean(1))return;}
                Thread.sleep(25);try(var clear=observer.createStatement()){clear.execute("select pg_stat_clear_snapshot()");}
            }
            throw new AssertionError("Expected exact teacher Today "+(key?"class key":"period relation")+" wait");
        }
    }
    private org.springframework.test.web.servlet.ResultActions today(UUID school,UUID year,UUID cls,UUID term,String actor)throws Exception{
        return mvc.perform(get(path(school,year,cls,term)+"/today").with(jwt().jwt(j->j.subject(actor))));
    }
    private void denied(UUID school,UUID year,UUID cls,UUID term,String actor)throws Exception{
        today(school,year,cls,term,actor).andExpect(status().isNotFound()).andExpect(content().string(""))
            .andExpect(header().string("Cache-Control","no-store"));
    }
    private static String stableZone()throws Exception{
        try(var c=db();var q=c.prepareStatement("select case when extract(hour from clock_timestamp() at time zone 'UTC') between 4 and 19 then 'UTC' else 'Etc/GMT+12' end");var r=q.executeQuery()){
            r.next();return r.getString(1);
        }
    }
    private static LocalDate schoolDay(String zone)throws Exception{
        try(var c=db();var q=c.prepareStatement("select (clock_timestamp() at time zone ?)::date")){
            q.setString(1,zone);try(var r=q.executeQuery()){r.next();return r.getObject(1,LocalDate.class);}
        }
    }
    private static LocalDate seed(UUID school,String code,boolean ownMembership,String zone)throws Exception{
        LocalDate day=schoolDay(zone);
        update("insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values(?,?,'Synthetic timetable school','#164E63',?,'en-IN',false)",school,"teacher-today-"+school,zone);
        for(String member:new String[]{TEACHER,PEER,EMPTY,BROAD})
            update("insert into school_membership(school_id,subject) values(?,?)",school,member);
        var role=id(11);
        update("insert into school_role(school_id,id,label) values(?,?,'Synthetic broad reader')",school,role);
        update("insert into membership_role(school_id,subject,role_id) values(?,?,?)",school,BROAD,role);
        update("insert into role_permission(school_id,role_id,permission) values(?,?,'academics.read')",school,role);
        update("insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?, 'Synthetic year',?,?),(?,?,'Synthetic next year',?,?)",
            school,YEAR,day.minusDays(30),day.plusDays(30),school,OTHER_YEAR,day.plusDays(31),day.plusDays(90));
        update("insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A'),(?,?,?,'Synthetic other class','B')",
            school,YEAR,CLASS,school,OTHER_YEAR,OTHER_CLASS);
        update("insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values (?,?,?,'Synthetic first term',?,?),(?,?,?,'Synthetic next term',?,?),(?,?,?,'Synthetic other year term',?,?)",
            school,YEAR,TERM,day.minusDays(15),day.plusDays(15),school,YEAR,NEXT_TERM,day.plusDays(16),day.plusDays(30),
            school,OTHER_YEAR,OTHER_TERM,day.plusDays(31),day.plusDays(90));
        update("insert into academic_subject(school_id,year_id,id,code,label) values (?,?,?,?,'Synthetic own subject'),(?,?,?,'PEER','Synthetic peer subject'),(?,?,?,'OTHER','Synthetic other year subject')",
            school,YEAR,SUBJECT,code,school,YEAR,PEER_SUBJECT,school,OTHER_YEAR,OTHER_SUBJECT);
        if(ownMembership)assign(school,TEACHER);assign(school,PEER);assign(school,EMPTY);
        for(int weekday=1;weekday<=7;weekday++){
            period(school,YEAR,CLASS,TERM,id(30+weekday),SUBJECT,TEACHER,weekday,540,585);
            period(school,YEAR,CLASS,TERM,id(40+weekday),PEER_SUBJECT,PEER,weekday,600,645);
        }
        period(school,YEAR,CLASS,NEXT_TERM,id(50),SUBJECT,TEACHER,day.getDayOfWeek().getValue(),540,585);
        period(school,OTHER_YEAR,OTHER_CLASS,OTHER_TERM,id(51),OTHER_SUBJECT,TEACHER,day.getDayOfWeek().getValue(),540,585);
        return day;
    }
    private static List<String> stored(UUID school)throws Exception{
        try(var c=db()){
            var result=new java.util.ArrayList<String>();
            for(String table:List.of("class_timetable_period","audit_event")){
                try(var q=c.prepareStatement("select coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                    q.setObject(1,school);try(var r=q.executeQuery()){r.next();result.add(r.getString(1));}
                }
            }
            return List.copyOf(result);
        }
    }
    private static void assign(UUID school,String actor)throws Exception {
        update("insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values(?,?,?,?,false)",
            school,YEAR,CLASS,actor);
    }

    private static void period(UUID school,UUID year,UUID cls,UUID term,UUID period,UUID subject,
                               String teacher,int weekday,int starts,int ends)throws Exception {
        update("""
            insert into class_timetable_period(school_id,year_id,class_id,term_id,id,subject_id,teacher_subject,
                room,room_key,weekday,starts_minute,ends_minute) values(?,?,?,?,?,?,?,'PRIVATE ROOM','private room',?,?,?)
            """,school,year,cls,term,period,subject,teacher,weekday,starts,ends);
    }

    private static long audits(UUID school)throws Exception {
        try(var c=db();var q=c.prepareStatement("select count(*) from audit_event where school_id=?")){
            q.setObject(1,school);
            try(var r=q.executeQuery()){assertThat(r.next()).isTrue();return r.getLong(1);}
        }
    }

    private static void update(String sql,Object... args)throws Exception {
        try(var c=db();var q=c.prepareStatement(sql)){
            for(int i=0;i<args.length;i++)q.setObject(i+1,args[i]);
            assertThat(q.executeUpdate()).isPositive();
        }
    }

    private static Connection db()throws Exception {
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static UUID id(long i){return new UUID(0x2136397121784312L,0x8060000000000000L+i);}
    private static String path(UUID school,UUID year,UUID cls,UUID term){
        return "/api/v1/schools/"+school+"/academic-years/"+year+"/classes/"+cls+"/terms/"+term+"/my-regular-timetable/day";
    }
}
