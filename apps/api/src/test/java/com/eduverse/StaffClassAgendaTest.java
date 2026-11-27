package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.DriverManager;
import java.time.LocalDate;
import java.util.List;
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
@Import(StaffClassAgendaTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class StaffClassAgendaTest {
    private static final UUID CEDAR=id(1),CAL_OFF=id(2),EXAM_OFF=id(3),LARGE=id(4),WAIT=id(5),OTHER_SCHOOL=id(6),
        YEAR=id(10),OTHER_YEAR=id(11),CLASS=id(12),ANOTHER=id(13),OTHER_CLASS=id(14),TERM=id(15),SUBJECT=id(16),OTHER_TERM=id(17),OTHER_SUBJECT=id(18);
    private static final String BOTH="class-agenda-synth-both", CALENDAR="class-agenda-synth-calendar", EXAMS="class-agenda-synth-exams",
        NO_SOURCE="class-agenda-synth-academics", NO_ACADEMICS="class-agenda-synth-source-only", CLASS_ONLY="class-agenda-synth-class-only",
        WAITER="class-agenda-synth-waiter";
    private static final LocalDate DAY=LocalDate.of(2027,1,10),YEAR_START=LocalDate.of(2026,7,1),YEAR_END=LocalDate.of(2027,6,30);
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt { @Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic identities");};} }

    @BeforeAll
    void seed()throws Exception{
        for(var school:List.of(CEDAR,CAL_OFF,EXAM_OFF,LARGE,WAIT,OTHER_SCHOOL)){
            execute("insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values('%s','agenda-%s','Synthetic school','#123456','Asia/Kolkata','en-IN',false)"
                .formatted(school,school.toString().substring(32)));
            execute("""
                insert into academic_year(school_id,id,label,starts_on,ends_on) values
                ('%s','%s','Synthetic year','%s','%s'),('%s','%s','Synthetic separate year','2027-07-01','2028-06-30')
                """.formatted(school,YEAR,YEAR_START,YEAR_END,school,OTHER_YEAR));
            if(!school.equals(OTHER_SCHOOL))execute("insert into academic_class(school_id,year_id,id,label,section) values('%s','%s','%s','Synthetic class','A')"
                .formatted(school,YEAR,CLASS));
            execute("""
                insert into academic_class(school_id,year_id,id,label,section) values
                ('%s','%s','%s','Synthetic another class','B'),('%s','%s','%s','Synthetic other year class','C')
                """.formatted(school,YEAR,ANOTHER,school,OTHER_YEAR,OTHER_CLASS));
            execute("""
                insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values
                ('%s','%s','%s','Synthetic term','%s','%s'),('%s','%s','%s','Synthetic separate term','2027-07-01','2028-06-30')
                """.formatted(school,YEAR,TERM,YEAR_START,YEAR_END,school,OTHER_YEAR,OTHER_TERM));
            execute("""
                insert into academic_subject(school_id,year_id,id,code,label) values
                ('%s','%s','%s','SYN','Synthetic subject'),('%s','%s','%s','OTH','Synthetic separate subject')
                """.formatted(school,YEAR,SUBJECT,school,OTHER_YEAR,OTHER_SUBJECT));
            fullGrant(school,BOTH,31,"academics.read","calendar.read","exams.read");
            fullGrant(school,CALENDAR,32,"academics.read","calendar.manage");
            fullGrant(school,EXAMS,33,"academics.read","exams.manage");
            fullGrant(school,NO_SOURCE,34,"academics.read");
            fullGrant(school,NO_ACADEMICS,35,"calendar.read","exams.read");
            fullGrant(school,CLASS_ONLY,36);
            if(!school.equals(OTHER_SCHOOL))execute("insert into class_staff values('%s','%s','%s','%s',false)"
                .formatted(school,YEAR,CLASS,CLASS_ONLY));
        }
        module(CAL_OFF,"calendar",false);module(EXAM_OFF,"exams",false);
        calendar(CEDAR,YEAR,CLASS,id(60),"Same published title","EVENT",DAY.minusDays(2),DAY,"PUBLISHED");
        exam(CEDAR,YEAR,CLASS,id(60),"Same published title",DAY,600,"PUBLISHED");
        calendar(CEDAR,YEAR,null,id(61),"Exact same-year school closure","CLOSURE",DAY.plusDays(1),DAY.plusDays(1),"PUBLISHED");
        exam(CEDAR,YEAR,CLASS,id(62),"Unmerged same closure day exam",DAY.plusDays(1),580,"PUBLISHED");
        calendar(CEDAR,YEAR,CLASS,id(63),"Draft event","EVENT",DAY,DAY,"DRAFT");
        calendar(CEDAR,YEAR,CLASS,id(64),"Cancelled event","EVENT",DAY,DAY,"CANCELLED");
        calendar(CEDAR,YEAR,ANOTHER,id(65),"Other class event","EVENT",DAY,DAY,"PUBLISHED");
        calendar(CEDAR,OTHER_YEAR,null,id(66),"Other year event","EVENT",LocalDate.of(2027,8,1),LocalDate.of(2027,8,2),"PUBLISHED");
        calendar(CEDAR,YEAR,CLASS,id(67),"Outside range event","EVENT",DAY.plusDays(12),DAY.plusDays(12),"PUBLISHED");
        exam(CEDAR,YEAR,CLASS,id(63),"Draft exam",DAY,650,"DRAFT");
        exam(CEDAR,YEAR,CLASS,id(64),"Cancelled exam",DAY,680,"CANCELLED");
        exam(CEDAR,YEAR,ANOTHER,id(65),"Other class exam",DAY,620,"PUBLISHED");
        exam(CEDAR,OTHER_YEAR,OTHER_CLASS,id(66),"Other year exam",LocalDate.of(2027,8,1),620,"PUBLISHED");
        exam(CEDAR,YEAR,CLASS,id(67),"Outside range exam",DAY.plusDays(12),620,"PUBLISHED");
        exam(CAL_OFF,YEAR,CLASS,id(60),"Visible exam only",DAY,600,"PUBLISHED");
        calendar(CAL_OFF,YEAR,CLASS,id(60),"Hidden by module","EVENT",DAY,DAY,"PUBLISHED");
        calendar(EXAM_OFF,YEAR,CLASS,id(60),"Visible calendar only","EVENT",DAY,DAY,"PUBLISHED");
        exam(EXAM_OFF,YEAR,CLASS,id(60),"Hidden by module",DAY,600,"PUBLISHED");
        calendar(OTHER_SCHOOL,YEAR,null,id(60),"Wrong tenant school-wide","EVENT",DAY,DAY,"PUBLISHED");

        member(WAIT,WAITER);addRole(WAIT,WAITER,41,"academics.read");addRole(WAIT,WAITER,42,"calendar.read");addRole(WAIT,WAITER,43,"exams.read");
        exam(WAIT,YEAR,CLASS,id(60),"Exam loaded before calendar wait",DAY,600,"PUBLISHED");
        calendar(WAIT,YEAR,CLASS,id(60),"Calendar remains permitted","EVENT",DAY,DAY,"PUBLISHED");

        for(int i=50;i>=0;i--){
            var day=DAY.plusDays(i/2);
            calendar(LARGE,YEAR,CLASS,id(200+i),"Bounded event "+i,"EVENT",day,day,"PUBLISHED");
            exam(LARGE,YEAR,CLASS,id(300+i),"Bounded exam "+i,day,i%2==0?500:600,"PUBLISHED");
        }
    }

    @Test
    void exactPublishedSameTitleAndSameUuidStaySeparateWithoutRoomsOrPersonalContext()throws Exception{
        var view=body(agenda(CEDAR,YEAR,CLASS,DAY,DAY.plusDays(2),BOTH).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")));
        assertThat(fields(view)).containsExactlyInAnyOrder("from","to","timezone","calendar","exams");
        assertThat(view.get("timezone").asText()).isEqualTo("Asia/Kolkata");
        var calendar=view.at("/calendar/items");
        var exams=view.at("/exams/items");
        assertThat(calendar.size()).isEqualTo(2);
        assertThat(exams.size()).isEqualTo(2);
        assertThat(calendar.get(0).get("id")).isEqualTo(exams.get(0).get("id"));
        assertThat(calendar.get(0).get("title")).isEqualTo(exams.get(0).get("title"));
        assertThat(calendar.get(0).get("startsOn").asText()).isEqualTo(DAY.minusDays(2).toString());
        assertThat(calendar.get(1).get("kind").asText()).isEqualTo("CLOSURE");
        assertThat(exams.get(1).get("examOn")).isEqualTo(calendar.get(1).get("startsOn"));
        assertThat(exams.get(0).get("startsAt").asText()).isEqualTo("10:00");
        assertThat(fields(calendar.get(0))).containsExactlyInAnyOrder("id","title","kind","startsOn","endsOn");
        assertThat(fields(exams.get(0))).containsExactlyInAnyOrder("id","title","examOn","startsAt","endsAt");
        assertThat(view.at("/calendar/truncated").asBoolean()).isFalse();
        assertThat(view.at("/exams/truncated").asBoolean()).isFalse();
        assertThat(audits(CEDAR)).isZero();
    }

    @Test
    void trueIndependentAuthorizationAndModulesDistinguishHiddenFromEmpty()throws Exception{
        var a=body(agenda(CEDAR,YEAR,CLASS,DAY,DAY,CALENDAR).andExpect(status().isOk()));
        assertThat(a.get("exams").isNull()).isTrue();
        assertThat(a.at("/calendar/items").size()).isOne();
        var b=body(agenda(CEDAR,YEAR,CLASS,DAY,DAY,EXAMS).andExpect(status().isOk()));
        assertThat(b.get("calendar").isNull()).isTrue();
        assertThat(b.at("/exams/items").size()).isOne();
        var offCal=body(agenda(CAL_OFF,YEAR,CLASS,DAY,DAY,BOTH).andExpect(status().isOk()));
        assertThat(offCal.get("calendar").isNull()).isTrue();
        assertThat(offCal.at("/exams/items").size()).isOne();
        var offExam=body(agenda(EXAM_OFF,YEAR,CLASS,DAY,DAY,BOTH).andExpect(status().isOk()));
        assertThat(offExam.get("exams").isNull()).isTrue();
        assertThat(offExam.at("/calendar/items").size()).isOne();
        var noSource=body(agenda(CEDAR,YEAR,CLASS,DAY,DAY,NO_SOURCE).andExpect(status().isOk()));
        assertThat(noSource.get("calendar").isNull()&&noSource.get("exams").isNull()).isTrue();
        var empty=body(agenda(CEDAR,YEAR,CLASS,DAY.minusDays(20),DAY.minusDays(20),BOTH).andExpect(status().isOk()));
        assertThat(empty.at("/calendar/items").isArray()&&empty.at("/calendar/items").isEmpty()).isTrue();
        assertThat(empty.at("/exams/items").isArray()&&empty.at("/exams/items").isEmpty()).isTrue();
        assertThat(empty.at("/calendar/truncated").asBoolean()||empty.at("/exams/truncated").asBoolean()).isFalse();
        agenda(CEDAR,YEAR,CLASS,DAY,DAY,CLASS_ONLY).andExpect(status().isForbidden());
        agenda(CEDAR,YEAR,CLASS,DAY,DAY,NO_ACADEMICS).andExpect(status().isForbidden());
        agenda(OTHER_SCHOOL,YEAR,CLASS,DAY,DAY,NO_SOURCE).andExpect(status().isNotFound());
        agenda(CEDAR,OTHER_YEAR,CLASS,DAY,DAY,NO_SOURCE).andExpect(status().isNotFound());
        assertThat(audits(CAL_OFF)+audits(EXAM_OFF)).isZero();
    }

    @Test
    void inclusiveBoundAndCappedDeterministicPerSourceResultsNeverExposeTotal()throws Exception{
        agenda(CEDAR,YEAR,CLASS,DAY,DAY.plusDays(31),BOTH).andExpect(status().isBadRequest());
        agenda(CEDAR,YEAR,CLASS,DAY.plusDays(1),DAY,BOTH).andExpect(status().isBadRequest());
        agenda(CEDAR,YEAR,CLASS,YEAR_START.minusDays(1),YEAR_START,BOTH).andExpect(status().isBadRequest());
        agenda(CEDAR,YEAR,CLASS,YEAR_END,YEAR_END.plusDays(1),BOTH).andExpect(status().isBadRequest());
        act(get(path(CEDAR,YEAR,CLASS)).param("from",DAY.toString()),BOTH).andExpect(status().isBadRequest());
        var view=body(agenda(LARGE,YEAR,CLASS,DAY,DAY.plusDays(30),BOTH).andExpect(status().isOk()));
        var cal=view.get("calendar");
        var ex=view.get("exams");
        for(var source:List.of(cal,ex)){
            assertThat(fields(source)).containsExactlyInAnyOrder("items","truncated");
            assertThat(source.get("items").size()).isEqualTo(50);
            assertThat(source.get("truncated").asBoolean()).isTrue();
        }
        assertThat(cal.at("/items/0/id").asText()).isEqualTo(id(200).toString());
        assertThat(cal.at("/items/49/id").asText()).isEqualTo(id(249).toString());
        assertThat(ex.at("/items/0/id").asText()).isEqualTo(id(300).toString());
        assertThat(ex.at("/items/49/id").asText()).isEqualTo(id(349).toString());
        assertThat(audits(LARGE)).isZero();
    }

    @Test
    void discardsAlreadyLoadedExamRowsWhenExamPermissionRevokedDuringCalendarLockWait()throws Exception{
        try(var worker=Executors.newSingleThreadExecutor();var blocker=db()){
            blocker.setAutoCommit(false);
            try(var lock=blocker.prepareStatement("select pg_advisory_xact_lock(hashtextextended(?,0))")){
                lock.setString(1,"eduverse:school-module:"+WAIT+":calendar");lock.executeQuery().close();
            }
            var response=worker.submit(()->agenda(WAIT,YEAR,CLASS,DAY,DAY,WAITER).andReturn().getResponse());
            try{
                var deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(7);
                boolean waiting=false;
                while(System.nanoTime()<deadline&&!waiting){
                    waiting=scalar("""
                        select count(*) from pg_stat_activity where datname=current_database() and usename='edu_app'
                         and wait_event_type='Lock' and query ilike '%module_lock%'
                        """)>0;
                    if(!waiting)Thread.sleep(15);
                }
                assertThat(waiting).isTrue();
                execute("delete from membership_role where school_id='%s' and subject='%s' and role_id='%s'".formatted(WAIT,WAITER,id(43)));
            }finally{blocker.commit();}
            var actual=response.get(10,TimeUnit.SECONDS);
            assertThat(actual.getStatus()).isEqualTo(200);
            var view=json.readTree(actual.getContentAsString());
            assertThat(view.get("exams").isNull()).isTrue();
            assertThat(view.at("/calendar/items/0/title").asText()).isEqualTo("Calendar remains permitted");
            assertThat(actual.getContentAsString()).doesNotContain("Exam loaded before calendar wait");
        }
        assertThat(audits(WAIT)).isZero();
    }

    @Test
    void legacyStaffSourceRoutesKeepTheirOwnGrantsAndShapes()throws Exception{
        var cal=body(act(get(base(CEDAR)+"/calendar-events").param("from",DAY.minusDays(3).toString())
            .param("to",DAY.plusDays(2).toString()),CALENDAR).andExpect(status().isOk()));
        assertThat(cal.toString()).contains("Draft event","Cancelled event","Other class event","classLabel","yearId","revision");
        var ex=body(act(get(base(CEDAR)+"/exam-sessions"),EXAMS).andExpect(status().isOk()));
        assertThat(ex.toString()).contains("Draft exam","Cancelled exam","Other class exam","room","yearId","revision");
        act(get(base(CEDAR)+"/exam-sessions"),CALENDAR).andExpect(status().isForbidden());
        act(get(base(CEDAR)+"/calendar-events").param("from",DAY.toString()).param("to",DAY.toString()),EXAMS)
            .andExpect(status().isForbidden());
    }

    private ResultActions agenda(UUID school,UUID year,UUID cls,LocalDate from,LocalDate to,String actor)throws Exception{
        return act(get(path(school,year,cls)).param("from",from.toString()).param("to",to.toString()),actor);
    }
    private ResultActions act(MockHttpServletRequestBuilder request,String actor)throws Exception{
        return mvc.perform(request.with(jwt().jwt(j->j.subject(actor))));
    }
    private JsonNode body(ResultActions actions)throws Exception{return json.readTree(actions.andReturn().getResponse().getContentAsString());}
    private static List<String> fields(JsonNode node){
        var labels=new java.util.ArrayList<String>();node.fieldNames().forEachRemaining(labels::add);return labels;
    }
    private static String base(UUID school){return "/api/v1/schools/"+school;}
    private static String path(UUID school,UUID year,UUID cls){return base(school)+"/academic-years/"+year+"/classes/"+cls+"/agenda";}
    private static UUID id(int tail){return UUID.fromString("aa840000-0000-0000-0000-%012x".formatted(tail));}
    private static long audits(UUID school)throws Exception{return scalar("select count(*) from audit_event where school_id='"+school+"'");}
    private static long scalar(String sql)throws Exception{
        try(var c=db();var s=c.createStatement();var r=s.executeQuery(sql)){r.next();return r.getLong(1);}
    }
    private static void execute(String sql)throws Exception{try(var c=db();var s=c.createStatement()){s.execute(sql);}}
    private static java.sql.Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static void module(UUID school,String module,boolean enable)throws Exception{
        execute("insert into school_module_setting(school_id,module_key,enabled,revision) values('%s','%s',%s,1)"
            .formatted(school,module,enable));
    }
    private static void member(UUID school,String actor)throws Exception{
        execute("insert into school_membership(school_id,subject) values('%s','%s')".formatted(school,actor));
    }
    private static void fullGrant(UUID school,String actor,int role,String... permissions)throws Exception{
        member(school,actor);addRole(school,actor,role,permissions);
    }
    private static void addRole(UUID school,String actor,int roleNo,String... permissions)throws Exception{
        UUID role=id(roleNo);
        execute("insert into school_role(school_id,id,label) values('%s','%s','Synthetic agenda %s')".formatted(school,role,roleNo));
        execute("insert into membership_role values('%s','%s','%s')".formatted(school,actor,role));
        for(String permission:permissions)execute("insert into role_permission values('%s','%s','%s')".formatted(school,role,permission));
    }
    private static void calendar(UUID school,UUID year,UUID cls,UUID key,String title,String kind,LocalDate from,LocalDate to,String state)throws Exception{
        execute("""
            insert into school_calendar_event(school_id,id,year_id,class_id,title,event_kind,starts_on,ends_on,state,revision)
            values('%s','%s','%s',%s,'%s','%s','%s','%s','%s',%s)
            """.formatted(school,key,year,cls==null?"null":"'"+cls+"'",title,kind,from,to,state,state.equals("DRAFT")?0:1));
    }
    private static void exam(UUID school,UUID year,UUID cls,UUID key,String title,LocalDate day,int start,String state)throws Exception{
        boolean current=year.equals(YEAR);
        execute("""
            insert into exam_session(school_id,year_id,term_id,class_id,subject_id,id,title,exam_on,
                starts_minute,ends_minute,room,room_key,state,revision)
            values('%s','%s','%s','%s','%s','%s','%s','%s',%s,%s,'Synthetic restricted room','synthetic restricted room','%s',%s)
            """.formatted(school,year,current?TERM:OTHER_TERM,cls,current?SUBJECT:OTHER_SUBJECT,key,title,day,start,start+30,state,state.equals("DRAFT")?0:1));
    }
}
