package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.DriverManager;
import java.time.LocalDate;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.CountDownLatch;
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
import static org.assertj.core.api.Assertions.*;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(GraduationRecordsTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class GraduationRecordsTest {
    private static final UUID CEDAR=id(1),OFF=id(2),RACE=id(3),EARLY=id(4),REVOKE=id(5),CANCEL=id(6),EPOCH=id(14),
        YEAR=id(7),CLASS=id(8),OTHER_CLASS=id(9),NEXT=id(10),NEXT_CLASS=id(11),STUDENT=id(12),OTHER_STUDENT=id(13);
    private static final String AUTHOR="graduation-synthetic-author", RELEASE="graduation-synthetic-release",
        ALT="graduation-synthetic-alternate", READER="graduation-synthetic-reader", REGISTRAR="graduation-synthetic-registrar",
        NOT_STUDENT_READ="graduation-synthetic-no-students", NOT_ACADEMICS="graduation-synthetic-no-academics";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt { @Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic identities");};} }

    @BeforeAll
    void seed()throws Exception{
        for(var school:List.of(CEDAR,OFF,RACE,EARLY,REVOKE,CANCEL,EPOCH)){
            execute("insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values('%s','graduation-%s','Synthetic school','#123456','Asia/Kolkata','en-IN',false)"
                .formatted(school,school.toString().substring(32)));
            var today=today(school);
            execute("""
                insert into academic_year(school_id,id,label,starts_on,ends_on) values
                ('%s','%s','Synthetic current year','%s','%s'),('%s','%s','Synthetic future year','%s','%s')
                """.formatted(school,YEAR,today.minusDays(20),today.plusDays(5),school,NEXT,today.plusDays(6),today.plusDays(250)));
            execute("""
                insert into academic_class(school_id,year_id,id,label,section) values
                ('%s','%s','%s','Synthetic current class','A'),('%s','%s','%s','Synthetic other class','B'),
                ('%s','%s','%s','Synthetic future class','A')
                """.formatted(school,YEAR,CLASS,school,YEAR,OTHER_CLASS,school,NEXT,NEXT_CLASS));
            execute("""
                insert into student(school_id,id,student_number,display_name) values
                ('%s','%s','SYNTH-G1','Synthetic named learner'),('%s','%s','SYNTH-G2','Synthetic second learner')
                """.formatted(school,STUDENT,school,OTHER_STUDENT));
            execute("""
                insert into student_placement(school_id,year_id,student_id,class_id) values
                ('%s','%s','%s','%s'),('%s','%s','%s','%s')
                """.formatted(school,YEAR,STUDENT,CLASS,school,YEAR,OTHER_STUDENT,OTHER_CLASS));
            if(!school.equals(OFF))execute("insert into school_module_setting(school_id,module_key,enabled,revision) values('%s','graduation',true,1)"
                .formatted(school));
            grant(school,id(21),AUTHOR,"students.read","academics.read","graduation.read","graduation.draft","graduation.release");
            grant(school,id(22),RELEASE,"students.read","academics.read","graduation.read","graduation.release");
            grant(school,id(23),ALT,"students.read","academics.read","graduation.release");
            grant(school,id(24),READER,"students.read","graduation.read");
            grant(school,id(25),REGISTRAR,"students.read","academics.manage");
            grant(school,id(26),NOT_STUDENT_READ,"academics.read","graduation.read","graduation.draft","graduation.release");
            grant(school,id(27),NOT_ACADEMICS,"students.read","graduation.draft");
        }
    }

    @Test
    void optInExactContextAndDistinctReleaseDoNotExposeNamesOrChangePlacement()throws Exception{
        var cap="/graduation/capabilities";
        act(get(base(OFF)+cap),AUTHOR).andExpect(status().isForbidden());
        act(get(base(CEDAR)+cap),NOT_STUDENT_READ).andExpect(status().isForbidden());
        act(get(base(CEDAR)+cap),NOT_ACADEMICS).andExpect(status().isForbidden());
        act(get(base(CEDAR)+cap),READER).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.canRead").value(true)).andExpect(jsonPath("$.canDraft").value(false));
        String root=record(CEDAR,STUDENT);
        context(root,READER,YEAR,CLASS).andExpect(status().isForbidden());
        context(root,AUTHOR,YEAR,OTHER_CLASS).andExpect(status().isNotFound());
        context(root,AUTHOR,NEXT,NEXT_CLASS).andExpect(status().isNotFound());
        context(root,AUTHOR,YEAR,CLASS).andExpect(status().isOk()).andExpect(jsonPath("$.schoolToday").value(today(CEDAR).toString()))
            .andExpect(jsonPath("$.classLabel").value("Synthetic current class")).andExpect(jsonPath("$.timezone").value("Asia/Kolkata"))
            .andExpect(jsonPath("$.displayName").doesNotExist());
        act(post(root).contentType(MediaType.APPLICATION_JSON)
            .content("{\"academicYearId\":\""+YEAR+"\",\"classId\":\""+CLASS+"\","
                +review(today(CEDAR),"Asia/Kolkata")+",\"studentName\":\"Fictional text\"}"),AUTHOR)
            .andExpect(status().isBadRequest());
        var id=bodyId(draft(root,AUTHOR).andExpect(status().isCreated()).andExpect(jsonPath("$.academicYearId").doesNotExist()));
        act(get(root),READER).andExpect(status().isOk()).andExpect(jsonPath("$.releasedOn").value(org.hamcrest.Matchers.nullValue()))
            .andExpect(jsonPath("$.state").value("DRAFT")).andExpect(jsonPath("$.displayName").doesNotExist());
        act(get(record(RACE,STUDENT)+"/"+id),READER).andExpect(status().isNotFound());
        act(get(record(CEDAR,OTHER_STUDENT)+"/"+id),READER).andExpect(status().isNotFound());
        act(get(root+"/"+id+"/actions"),AUTHOR).andExpect(status().isOk()).andExpect(jsonPath("$.canRelease").value(false))
            .andExpect(jsonPath("$.canCancel").value(true))
            .andExpect(jsonPath("$.schoolToday").value(org.hamcrest.Matchers.nullValue()))
            .andExpect(jsonPath("$.timezone").value(org.hamcrest.Matchers.nullValue()));
        act(get(root+"/"+id+"/actions"),RELEASE).andExpect(status().isOk()).andExpect(jsonPath("$.canRelease").value(true))
            .andExpect(jsonPath("$.schoolToday").value(today(CEDAR).toString()))
            .andExpect(jsonPath("$.timezone").value("Asia/Kolkata"));
        act(get(root+"/"+id),ALT).andExpect(status().isForbidden());
        change(root,id,"release",AUTHOR,1).andExpect(status().isConflict());
        change(root,id,"release",RELEASE,2).andExpect(status().isConflict());
        change(root,id,"release",RELEASE,1).andExpect(status().isOk()).andExpect(jsonPath("$.state").value("RELEASED"));
        var released=act(get(root+"/"+id),READER).andExpect(status().isOk())
            .andExpect(jsonPath("$.releasedOn").value(today(CEDAR).toString()))
            .andExpect(jsonPath("$.authorSubject").doesNotExist()).andReturn().getResponse().getContentAsString();
        assertThat(placementCount(CEDAR)).isEqualTo(2);
        assertThat(audits(CEDAR)).isEqualTo(2);
        change(root,id,"cancel",RELEASE,2).andExpect(status().isConflict());
        draft(root,AUTHOR).andExpect(status().isConflict());
        // V24 remains independently authorized after the record, never edits the historical record.
        promote(CEDAR,STUDENT).andExpect(status().isOk());
        assertThat(placementCount(CEDAR)).isEqualTo(3);
        var after=act(get(root+"/"+id),READER).andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        assertThat(json.readTree(after)).isEqualTo(json.readTree(released));
        assertThat(audits(CEDAR)).isEqualTo(2);
        assertThatThrownBy(()->execute("update school_graduation_record set revision=revision+1 where school_id='"+CEDAR+"'"))
            .isInstanceOf(java.sql.SQLException.class);
    }

    @Test
    void outgoingPromotionCommittedBeforeReleaseDeniesExactSourceWithoutAlteringEitherRecord()throws Exception{
        String root=record(EARLY,STUDENT);
        var id=bodyId(draft(root,AUTHOR).andExpect(status().isCreated()));
        promote(EARLY,STUDENT).andExpect(status().isOk());
        context(root,AUTHOR,YEAR,CLASS).andExpect(status().isConflict());
        act(get(root+"/"+id+"/actions"),RELEASE).andExpect(status().isOk()).andExpect(jsonPath("$.canRelease").value(false))
            .andExpect(jsonPath("$.canCancel").value(true));
        change(root,id,"release",RELEASE,1).andExpect(status().isConflict());
        act(get(root+"/"+id),READER).andExpect(status().isOk()).andExpect(jsonPath("$.state").value("DRAFT"));
        assertThat(placementCount(EARLY)).isEqualTo(3);
        assertThat(audits(EARLY)).isOne();
    }

    @Test
    void oneActiveDraftAndOneFinalWinRacesWithOneAuditEach()throws Exception{
        String root=record(RACE,STUDENT);
        try(var workers=Executors.newFixedThreadPool(2)){
            var go=new CountDownLatch(1);
            java.util.concurrent.Callable<org.springframework.mock.web.MockHttpServletResponse> start=()->{
                gate(go);return draft(root,AUTHOR).andReturn().getResponse();
            };
            var one=workers.submit(start);var two=workers.submit(start);go.countDown();
            var a=one.get(10,TimeUnit.SECONDS);var b=two.get(10,TimeUnit.SECONDS);
            assertThat(List.of(a.getStatus(),b.getStatus())).containsExactlyInAnyOrder(201,409);
            String id=json.readTree((a.getStatus()==201?a:b).getContentAsString()).get("id").asText();
            var ready=new CountDownLatch(1);
            var x=workers.submit(()->{gate(ready);return change(root,id,"release",RELEASE,1).andReturn().getResponse().getStatus();});
            var y=workers.submit(()->{gate(ready);return change(root,id,"release",ALT,1).andReturn().getResponse().getStatus();});
            ready.countDown();
            assertThat(List.of(x.get(10,TimeUnit.SECONDS),y.get(10,TimeUnit.SECONDS))).containsExactlyInAnyOrder(200,409);
        }
        assertThat(scalar("select count(*) from school_graduation_record where school_id='"+RACE+"' and state='RELEASED'")).isOne();
        assertThat(audits(RACE)).isEqualTo(2);
    }

    @Test
    void reproofAfterExistingPromotionLockWaitDeniesRevokedRelease()throws Exception{
        String root=record(REVOKE,STUDENT);
        var id=bodyId(draft(root,AUTHOR).andExpect(status().isCreated()));
        try(var worker=Executors.newSingleThreadExecutor();var blocker=db()){
            blocker.setAutoCommit(false);
            try(var lock=blocker.prepareStatement("select pg_advisory_xact_lock(hashtextextended(?,0))")){
                lock.setString(1,"eduverse:promotion:"+REVOKE+":"+YEAR+":"+STUDENT);lock.executeQuery().close();
            }
            var pending=worker.submit(()->change(root,id,"release",RELEASE,1).andReturn().getResponse().getStatus());
            try{
                var deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(7);
                boolean waiting=false;
                while(System.nanoTime()<deadline&&!waiting){
                    waiting=scalar("""
                        select count(*) from pg_stat_activity where datname=current_database() and usename='edu_app'
                          and wait_event_type='Lock' and query ilike '%graduation_promotion_lock%'
                        """)>0;
                    if(!waiting)Thread.sleep(15);
                }
                assertThat(waiting).isTrue();
                execute("delete from membership_role where school_id='%s' and subject='%s'".formatted(REVOKE,RELEASE));
            }finally{blocker.commit();}
            assertThat(pending.get(10,TimeUnit.SECONDS)).isEqualTo(403);
        }
        assertThat(audits(REVOKE)).isOne();
        act(get(root+"/"+id),READER).andExpect(status().isOk()).andExpect(jsonPath("$.state").value("DRAFT"));
    }

    @Test
    void cancelIsExactBeforeReleaseAndAllowsReviewedReplacementWithoutErasingHistory()throws Exception{
        String root=record(CANCEL,STUDENT);
        var id=bodyId(draft(root,AUTHOR).andExpect(status().isCreated()));
        change(root,id,"cancel",READER,1).andExpect(status().isForbidden());
        change(root,id,"cancel",AUTHOR,1).andExpect(status().isOk()).andExpect(jsonPath("$.state").value("CANCELLED"));
        act(get(root),READER).andExpect(status().isNotFound());
        act(get(root+"/"+id),READER).andExpect(status().isOk()).andExpect(jsonPath("$.state").value("CANCELLED"));
        change(root,id,"release",RELEASE,2).andExpect(status().isConflict());
        var second=bodyId(draft(root,AUTHOR).andExpect(status().isCreated()));
        assertThat(second).isNotEqualTo(id);
        change(root,second,"release",RELEASE,1).andExpect(status().isOk());
        assertThat(audits(CANCEL)).isEqualTo(4);
        assertThat(placementCount(CANCEL)).isEqualTo(2);
    }

    @Test
    void draftAndReleaseMustEchoTheExactReviewedDayAndZoneEvenAcrossSameDateTimezoneChanges()throws Exception{
        String root=record(EPOCH,STUDENT);
        LocalDate today=today(EPOCH);
        var context=json.readTree(context(root,AUTHOR,YEAR,CLASS).andExpect(status().isOk()).andReturn().getResponse().getContentAsString());
        assertThat(context.get("schoolToday").asText()).isEqualTo(today.toString());
        assertThat(context.get("timezone").asText()).isEqualTo("Asia/Kolkata");
        act(post(root).contentType(MediaType.APPLICATION_JSON)
            .content("{\"academicYearId\":\""+YEAR+"\",\"classId\":\""+CLASS+"\"}"),AUTHOR).andExpect(status().isBadRequest());
        act(post(root).contentType(MediaType.APPLICATION_JSON)
            .content("{\"academicYearId\":\""+YEAR+"\",\"classId\":\""+CLASS+"\",\"expectedSchoolDay\":[2030,1,1],\"expectedTimezone\":\"Asia/Kolkata\"}"),AUTHOR)
            .andExpect(status().isBadRequest());
        reviewedDraft(root,AUTHOR,today,"not-a-timezone").andExpect(status().isBadRequest());
        reviewedDraft(root,AUTHOR,today.minusDays(1),"Asia/Kolkata").andExpect(status().isConflict());
        reviewedDraft(root,AUTHOR,today,"Asia/Calcutta").andExpect(status().isConflict());
        assertThat(audits(EPOCH)).isZero();
        assertThat(scalar("select count(*) from school_graduation_record where school_id='"+EPOCH+"'")).isZero();
        var id=bodyId(reviewedDraft(root,AUTHOR,today,context.get("timezone").asText()).andExpect(status().isCreated()));
        var original=json.readTree(act(get(root+"/"+id+"/actions"),RELEASE).andExpect(status().isOk()).andReturn().getResponse().getContentAsString());
        assertThat(original.get("timezone").asText()).isEqualTo("Asia/Kolkata");
        execute("update school set timezone='Asia/Calcutta' where id='%s'".formatted(EPOCH));
        assertThat(today(EPOCH)).isEqualTo(today);
        reviewedRelease(root,id,RELEASE,1,today,"Asia/Kolkata").andExpect(status().isConflict());
        reviewedRelease(root,id,RELEASE,1,today.minusDays(1),"Asia/Calcutta").andExpect(status().isConflict());
        reviewedRelease(root,id,RELEASE,1,today,"BLAH").andExpect(status().isBadRequest());
        act(post(root+"/"+id+"/release").contentType(MediaType.APPLICATION_JSON)
            .content("{\"expectedRevision\":1}"),RELEASE).andExpect(status().isBadRequest());
        assertThat(audits(EPOCH)).isOne();
        act(get(root+"/"+id),READER).andExpect(status().isOk()).andExpect(jsonPath("$.state").value("DRAFT"));
        var fresh=json.readTree(act(get(root+"/"+id+"/actions"),RELEASE).andExpect(status().isOk()).andReturn().getResponse().getContentAsString());
        assertThat(fresh.get("timezone").asText()).isEqualTo("Asia/Calcutta");
        reviewedRelease(root,id,RELEASE,1,LocalDate.parse(fresh.get("schoolToday").asText()),fresh.get("timezone").asText())
            .andExpect(status().isOk());
        assertThat(audits(EPOCH)).isEqualTo(2);
    }

    private ResultActions promote(UUID school,UUID student)throws Exception{
        return act(put(base(school)+"/academic-years/"+YEAR+"/students/"+student+"/promotion").contentType(MediaType.APPLICATION_JSON)
            .content("{\"targetYearId\":\""+NEXT+"\",\"targetClassId\":\""+NEXT_CLASS+"\"}"),REGISTRAR);
    }
    private ResultActions context(String root,String actor,UUID year,UUID cls)throws Exception{
        return act(get(root+"/context").param("academicYearId",year.toString()).param("classId",cls.toString()),actor);
    }
    private ResultActions draft(String root,String actor)throws Exception{
        return reviewedDraft(root,actor,today(scopeFrom(root)),"Asia/Kolkata");
    }
    private ResultActions reviewedDraft(String root,String actor,LocalDate day,String timezone)throws Exception{
        return act(post(root).contentType(MediaType.APPLICATION_JSON)
            .content("{\"academicYearId\":\""+YEAR+"\",\"classId\":\""+CLASS+"\","+review(day,timezone)+"}"),actor);
    }
    private ResultActions change(String root,String id,String action,String actor,int revision)throws Exception{
        if(action.equals("release"))return reviewedRelease(root,id,actor,revision,today(scopeFrom(root)),"Asia/Kolkata");
        return act(post(root+"/"+id+"/"+action).contentType(MediaType.APPLICATION_JSON).content("{\"expectedRevision\":"+revision+"}"),actor);
    }
    private ResultActions reviewedRelease(String root,String id,String actor,int revision,LocalDate day,String timezone)throws Exception{
        return act(post(root+"/"+id+"/release").contentType(MediaType.APPLICATION_JSON)
            .content("{\"expectedRevision\":"+revision+","+review(day,timezone)+"}"),actor);
    }
    private static String review(LocalDate day,String timezone){
        return "\"expectedSchoolDay\":\""+day+"\",\"expectedTimezone\":\""+timezone+"\"";
    }
    private static UUID scopeFrom(String root){return UUID.fromString(root.split("/")[4]);}
    private ResultActions act(MockHttpServletRequestBuilder request,String actor)throws Exception{
        return mvc.perform(request.with(jwt().jwt(j->j.subject(actor))));
    }
    private String bodyId(ResultActions op)throws Exception{return json.readTree(op.andReturn().getResponse().getContentAsString()).get("id").asText();}
    private static void gate(CountDownLatch gate)throws Exception{
        if(!gate.await(5,TimeUnit.SECONDS))throw new AssertionError("Synthetic gate not released");
    }
    private static String base(UUID school){return "/api/v1/schools/"+school;}
    private static String record(UUID school,UUID student){return base(school)+"/students/"+student+"/graduation";}
    private static UUID id(int tail){return UUID.fromString("a8100000-0000-0000-0000-%012x".formatted(tail));}
    private static LocalDate today(UUID school)throws Exception{
        try(var c=db();var s=c.createStatement();var r=s.executeQuery("select (clock_timestamp() at time zone timezone)::date from school where id='"+school+"'")){
            if(!r.next())throw new AssertionError("Missing synthetic school");return r.getObject(1,LocalDate.class);
        }
    }
    private static long placementCount(UUID school)throws Exception{return scalar("select count(*) from student_placement where school_id='"+school+"'");}
    private static long audits(UUID school)throws Exception{
        return scalar("select count(*) from audit_event where school_id='%s' and action like 'graduation.record.%%'".formatted(school));
    }
    private static long scalar(String sql)throws Exception{
        try(var c=db();var s=c.createStatement();var r=s.executeQuery(sql)){r.next();return r.getLong(1);}
    }
    private static void execute(String sql)throws Exception{try(var c=db();var s=c.createStatement()){s.execute(sql);}}
    private static java.sql.Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static void grant(UUID school,UUID role,String actor,String... permissions)throws Exception{
        execute("insert into school_membership(school_id,subject) values('%s','%s')".formatted(school,actor));
        execute("insert into school_role(school_id,id,label) values('%s','%s','Synthetic graduation %s')".formatted(school,role,actor));
        execute("insert into membership_role values('%s','%s','%s')".formatted(school,actor,role));
        for(String permission:permissions)execute("insert into role_permission values('%s','%s','%s')".formatted(school,role,permission));
    }
}
