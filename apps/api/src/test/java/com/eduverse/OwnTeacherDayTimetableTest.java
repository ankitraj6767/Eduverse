package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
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
class OwnTeacherDayTimetableTest {
    private static final String TEACHER="teacher-day-teacher", PEER="teacher-day-peer",
        EMPTY="teacher-day-empty", BROAD="teacher-day-broad";
    private static final UUID YEAR=id(1), OTHER_YEAR=id(2), CLASS=id(3), OTHER_CLASS=id(4),
        TERM=id(5), NEXT_TERM=id(6), OTHER_TERM=id(7), SUBJECT=id(8), PEER_SUBJECT=id(9), OTHER_SUBJECT=id(10);
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;

    private static final String MONDAY="2027-01-04",THURSDAY="2027-01-07",TUESDAY="2027-01-05";
    @Test
    void exactCurrentAssignedTeacherAndTermOnlyOnSelectedWeekday()throws Exception{
        var owned=UUID.randomUUID();var foreign=UUID.randomUUID();
        seed(owned,"OWN",true);seed(foreign,"FOREIGN",false);
        long before=audits(owned)+audits(foreign),periods=periodCount(owned)+periodCount(foreign);
        var r=selected(owned,YEAR,CLASS,TERM,MONDAY,TEACHER)
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(content().contentTypeCompatibleWith("application/json"))
            .andExpect(jsonPath("$.schoolId").value(owned.toString()))
            .andExpect(jsonPath("$.yearId").value(YEAR.toString())).andExpect(jsonPath("$.classId").value(CLASS.toString()))
            .andExpect(jsonPath("$.termId").value(TERM.toString())).andExpect(jsonPath("$.on").value(MONDAY))
            .andExpect(jsonPath("$.termStartsOn").value("2027-01-01")).andExpect(jsonPath("$.termEndsOn").value("2027-06-30"))
            .andExpect(jsonPath("$.regularPeriods.length()").value(1))
            .andExpect(jsonPath("$.regularPeriods[0].id").value(id(21).toString()))
            .andExpect(jsonPath("$.regularPeriods[0].weekday").value(1))
            .andExpect(jsonPath("$.regularPeriods[0].startsAt").value("09:00")).andExpect(jsonPath("$.regularPeriods[0].endsAt").value("09:45"))
            .andReturn().getResponse();
        var top=new HashSet<String>();var periodKeys=new HashSet<String>();
        var parsed=json.readTree(r.getContentAsString());
        parsed.fieldNames().forEachRemaining(top::add);parsed.get("regularPeriods").get(0).fieldNames().forEachRemaining(periodKeys::add);
        assertThat(top).containsExactlyInAnyOrder("schoolId","yearId","classId","termId","on","termStartsOn","termEndsOn","regularPeriods");
        assertThat(periodKeys).containsExactlyInAnyOrder("id","subjectCode","subjectLabel","weekday","startsAt","endsAt");
        assertThat(r.getContentAsString()).doesNotContain("PEER","PRIVATE ROOM","FOREIGN",TEACHER,PEER,BROAD,id(22).toString(),id(23).toString(),id(24).toString(),id(25).toString());
        selected(owned,YEAR,CLASS,TERM,THURSDAY,TEACHER).andExpect(status().isOk())
            .andExpect(jsonPath("$.regularPeriods[0].id").value(id(20).toString()));
        selected(owned,YEAR,CLASS,TERM,TUESDAY,TEACHER).andExpect(status().isOk()).andExpect(jsonPath("$.regularPeriods").isEmpty());
        selected(owned,YEAR,CLASS,TERM,TUESDAY,PEER).andExpect(status().isOk()).andExpect(jsonPath("$.regularPeriods[0].id").value(id(22).toString()));
        selected(owned,YEAR,CLASS,TERM,MONDAY,EMPTY).andExpect(status().isOk()).andExpect(jsonPath("$.regularPeriods").isEmpty());
        selected(owned,YEAR,CLASS,NEXT_TERM,"2027-07-05",TEACHER).andExpect(status().isOk())
            .andExpect(jsonPath("$.regularPeriods[0].id").value(id(24).toString()));
        denied(owned,YEAR,CLASS,TERM,MONDAY,BROAD);
        denied(foreign,YEAR,CLASS,TERM,MONDAY,TEACHER);
        denied(owned,OTHER_YEAR,OTHER_CLASS,OTHER_TERM,"2028-01-03",TEACHER);
        denied(owned,YEAR,CLASS,OTHER_TERM,MONDAY,TEACHER);
        denied(owned,YEAR,CLASS,TERM,"2027-07-01",TEACHER);
        denied(owned,YEAR,CLASS,TERM,"2026-12-31",TEACHER);
        mvc.perform(get(path(owned,YEAR,CLASS,TERM)).queryParam("on",MONDAY)).andExpect(status().isUnauthorized());
        for(String bad:new String[]{"2027-02-29","1899-12-31","2027-1-04","2027-01-04T00:00","2027-01-04+00:00"," 2027-01-04"})
            selected(owned,YEAR,CLASS,TERM,bad,TEACHER).andExpect(status().isBadRequest()).andExpect(content().string(""))
                .andExpect(header().string("Cache-Control","no-store"));
        mvc.perform(get(path(owned,YEAR,CLASS,TERM)).queryParam("on",MONDAY,TUESDAY).with(jwt().jwt(j->j.subject(TEACHER))))
            .andExpect(status().isBadRequest());
        mvc.perform(get(path(owned,YEAR,CLASS,TERM)).queryParam("on",MONDAY).queryParam("actor",PEER).with(jwt().jwt(j->j.subject(TEACHER))))
            .andExpect(status().isBadRequest());
        assertThat(audits(owned)+audits(foreign)).isEqualTo(before);
        assertThat(periodCount(owned)+periodCount(foreign)).isEqualTo(periods);
    }

    @Test
    void anOverflowNeverBecomesAPartialOrEmptySchedule()throws Exception{
        var school=UUID.randomUUID();seed(school,"OWN",true);long before=audits(school);
        update("""
            insert into class_timetable_period(school_id,year_id,class_id,term_id,id,subject_id,teacher_subject,weekday,starts_minute,ends_minute)
            select ?,?,?,?,gen_random_uuid(),?,?,1,n,n+1 from generate_series(1,500) n
            """,school,YEAR,CLASS,TERM,SUBJECT,TEACHER);
        denied(school,YEAR,CLASS,TERM,MONDAY,TEACHER);
        selected(school,YEAR,CLASS,TERM,THURSDAY,TEACHER).andExpect(status().isOk())
            .andExpect(jsonPath("$.regularPeriods[0].id").value(id(20).toString()));
        assertThat(audits(school)).isEqualTo(before);
    }

    @Test
    void revokedMembershipWhileOwnPeriodReadWaitsReturnsNoData()throws Exception{
        var school=UUID.randomUUID();seed(school,"OWN",true);
        long before=audits(school),stored=periodCount(school);
        var pool=Executors.newSingleThreadExecutor();
        try(var holder=db();var observer=db()){
            holder.setAutoCommit(false);
            int blocker;
            try(var statement=holder.createStatement();var ids=statement.executeQuery("select pg_backend_pid()")){
                assertThat(ids.next()).isTrue();blocker=ids.getInt(1);
            }
            try(var statement=holder.createStatement()){statement.execute("lock table class_timetable_period in access exclusive mode");}
            var pending=pool.submit(()->selected(school,YEAR,CLASS,TERM,MONDAY,TEACHER).andReturn().getResponse());
            try{
                waitForPeriods(observer,blocker,pending);
                try(var q=holder.prepareStatement("update school_membership set active=false where school_id=? and subject=?")){
                    q.setObject(1,school);q.setString(2,TEACHER);assertThat(q.executeUpdate()).isOne();
                }
                holder.commit();
            }finally{holder.rollback();}
            var reply=pending.get(10,TimeUnit.SECONDS);
            assertThat(reply.getStatus()).isEqualTo(404);assertThat(reply.getHeader("Cache-Control")).isEqualTo("no-store");
            assertThat(reply.getContentAsString()).isEmpty();
        }finally{pool.shutdownNow();}
        denied(school,YEAR,CLASS,TERM,MONDAY,TEACHER);
        selected(school,YEAR,CLASS,TERM,TUESDAY,PEER).andExpect(status().isOk()).andExpect(jsonPath("$.regularPeriods[0].id").value(id(22).toString()));
        assertThat(audits(school)).isEqualTo(before);assertThat(periodCount(school)).isEqualTo(stored);
    }
    @Test
    void removedAssignmentWhileWaitingForItsExactLockReturnsNoData()throws Exception{
        var school=UUID.randomUUID();seed(school,"OWN",true);long before=audits(school),stored=periodCount(school);
        var pool=Executors.newSingleThreadExecutor();
        try(var holder=db();var observer=db()){
            holder.setAutoCommit(false);
            int blocker;
            try(var q=holder.prepareStatement("select pg_backend_pid(),pg_advisory_xact_lock(hashtextextended(?,0))")){
                q.setString(1,"eduverse:class-staff:"+school+":"+YEAR+":"+CLASS+":"+TEACHER);
                try(var r=q.executeQuery()){assertThat(r.next()).isTrue();blocker=r.getInt(1);}
            }
            var pending=pool.submit(()->selected(school,YEAR,CLASS,TERM,MONDAY,TEACHER).andReturn().getResponse());
            try{
                try(var q=observer.prepareStatement("""
                    select exists(select 1 from pg_stat_activity where datname=current_database() and usename='edu_app'
                        and wait_event_type='Lock' and wait_event='advisory' and query like '%as classroom_lock%'
                        and ?=any(pg_blocking_pids(pid)))
                    """)){
                    q.setInt(1,blocker);long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(7);boolean waited=false;
                    while(!pending.isDone()&&System.nanoTime()<deadline){
                        try(var rows=q.executeQuery()){if(rows.next()&&rows.getBoolean(1)){waited=true;break;}}
                        Thread.sleep(10);
                    }
                    assertThat(waited).isTrue();
                }
                try(var q=holder.prepareStatement("delete from class_staff where school_id=? and year_id=? and class_id=? and subject=?")){
                    q.setObject(1,school);q.setObject(2,YEAR);q.setObject(3,CLASS);q.setString(4,TEACHER);assertThat(q.executeUpdate()).isOne();
                }
                holder.commit();
            }finally{holder.rollback();}
            var reply=pending.get(10,TimeUnit.SECONDS);assertThat(reply.getStatus()).isEqualTo(404);
            assertThat(reply.getHeader("Cache-Control")).isEqualTo("no-store");assertThat(reply.getContentAsString()).isEmpty();
        }finally{pool.shutdownNow();}
        denied(school,YEAR,CLASS,TERM,MONDAY,TEACHER);
        assertThat(audits(school)).isEqualTo(before);assertThat(periodCount(school)).isEqualTo(stored);
    }

    private static void waitForPeriods(Connection observer,int blocker,Future<?> pending)throws Exception{
        try(var q=observer.prepareStatement("""
            select exists(select 1 from pg_stat_activity waiter
                join pg_locks waiting on waiting.pid=waiter.pid and waiting.database=waiter.datid
                where waiter.datname=current_database() and waiter.usename='edu_app'
                and waiter.wait_event_type='Lock' and waiter.wait_event='relation'
                and waiting.locktype='relation' and waiting.relation='class_timetable_period'::regclass
                and waiting.mode='AccessShareLock' and not waiting.granted
                and ?=any(pg_blocking_pids(waiter.pid)))
            """)){
            q.setInt(1,blocker);long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(7);
            while(!pending.isDone()&&System.nanoTime()<deadline){
                try(var rows=q.executeQuery()){if(rows.next()&&rows.getBoolean(1))return;}
                Thread.sleep(10);
            }
            throw new AssertionError("Expected exact teacher period query to wait on synthetic relation lock");
        }
    }
    private org.springframework.test.web.servlet.ResultActions selected(UUID school,UUID year,UUID cls,UUID term,String day,String actor)throws Exception{
        return mvc.perform(get(path(school,year,cls,term)).queryParam("on",day).with(jwt().jwt(j->j.subject(actor))));
    }
    private void denied(UUID school,UUID year,UUID cls,UUID term,String day,String actor)throws Exception{
        selected(school,year,cls,term,day,actor).andExpect(status().isNotFound()).andExpect(content().string(""))
            .andExpect(header().string("Cache-Control","no-store"));
    }
    private static long periodCount(UUID school)throws Exception{
        try(var c=db();var q=c.prepareStatement("select count(*) from class_timetable_period where school_id=?")){
            q.setObject(1,school);try(var r=q.executeQuery()){assertThat(r.next()).isTrue();return r.getLong(1);}
        }
    }

    private static void seed(UUID school,String code,boolean ownMembership)throws Exception {
        update("""
            insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                values(?,?,'Synthetic timetable school','#164E63','UTC','en-IN',false)
            """,school,"teacher-day-"+school);
        for(String member:new String[]{TEACHER,PEER,EMPTY,BROAD})
            update("insert into school_membership(school_id,subject) values(?,?)",school,member);
        var role=id(11);
        update("insert into school_role(school_id,id,label) values(?,?,'Synthetic broad reader')",school,role);
        update("insert into membership_role(school_id,subject,role_id) values(?,?,?)",school,BROAD,role);
        update("insert into role_permission(school_id,role_id,permission) values(?,?,'academics.read')",school,role);

        update("""
            insert into academic_year(school_id,id,label,starts_on,ends_on) values
            (?,?,'Synthetic year','2027-01-01','2027-12-31'),(?,?,'Synthetic next year','2028-01-01','2028-12-31')
            """,school,YEAR,school,OTHER_YEAR);
        update("""
            insert into academic_class(school_id,year_id,id,label,section) values
            (?,?,?,'Synthetic class','A'),(?,?,?,'Synthetic other class','B')
            """,school,YEAR,CLASS,school,OTHER_YEAR,OTHER_CLASS);
        update("""
            insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values
            (?,?,?,'Synthetic first term','2027-01-01','2027-06-30'),
            (?,?,?,'Synthetic next term','2027-07-01','2027-12-31'),
            (?,?,?,'Synthetic other year term','2028-01-01','2028-12-31')
            """,school,YEAR,TERM,school,YEAR,NEXT_TERM,school,OTHER_YEAR,OTHER_TERM);
        update("""
            insert into academic_subject(school_id,year_id,id,code,label) values
            (?,?,?,?,'Synthetic own subject'),(?,?,?,'PEER','Synthetic peer subject'),
            (?,?,?,'OTHER','Synthetic other year subject')
            """,school,YEAR,SUBJECT,code,school,YEAR,PEER_SUBJECT,school,OTHER_YEAR,OTHER_SUBJECT);
        if(ownMembership)assign(school,TEACHER);
        assign(school,PEER);
        assign(school,EMPTY);
        period(school,YEAR,CLASS,TERM,id(20),SUBJECT,TEACHER,4,610,655);
        period(school,YEAR,CLASS,TERM,id(21),SUBJECT,TEACHER,1,540,585);
        period(school,YEAR,CLASS,TERM,id(22),PEER_SUBJECT,PEER,2,540,585);
        period(school,YEAR,CLASS,TERM,id(23),PEER_SUBJECT,null,3,540,585);
        period(school,YEAR,CLASS,NEXT_TERM,id(24),SUBJECT,TEACHER,1,540,585);
        period(school,OTHER_YEAR,OTHER_CLASS,OTHER_TERM,id(25),OTHER_SUBJECT,TEACHER,1,540,585);
        period(school,YEAR,CLASS,TERM,id(26),PEER_SUBJECT,BROAD,6,540,585);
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
    private static UUID id(long i){return new UUID(0x2136397121784311L,0x8060000000000000L+i);}
    private static String path(UUID school,UUID year,UUID cls,UUID term){
        return "/api/v1/schools/"+school+"/academic-years/"+year+"/classes/"+cls+"/terms/"+term+"/my-regular-timetable/day";
    }
}
