package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.DriverManager;
import java.time.LocalDate;
import java.util.List;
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
import static org.assertj.core.api.Assertions.*;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(SchoolAcademicRolloverPreviewTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class SchoolAcademicRolloverPreviewTest {
    private static final UUID CEDAR=id(1),WILLOW=id(2),SOURCE=id(3),NEXT=id(4),TIED=id(5),LATER=id(6),NEW_EARLIEST=id(7),
        SOURCE_CLASS=id(8),OTHER_SOURCE=id(9),TARGET=id(10),OTHER_TARGET=id(11),TIED_CLASS=id(12),LATER_CLASS=id(13),EARLIEST_CLASS=id(14),
        EMPTY=id(15),LARGE=id(16),TERM=id(17),SUBJECT=id(18),EXAM=id(19),FEE_PLAN=id(20),INVOICE=id(21),BOUNDARY=id(22),BOUNDARY_CLASS=id(23),
        A=id(31),B=id(32),C=id(33),D=id(34),E=id(35),OUTSIDE=id(36);
    private static final String ROOT="/api/v1/schools/"+CEDAR,CAP=ROOT+"/academic-rollover/capabilities";
    private static final String PLANNER="rollover-synthetic-planner", MANUAL="rollover-synthetic-manual",
        PREVIEW_ONLY="rollover-synthetic-preview", NO_STUDENTS="rollover-synthetic-no-student-read";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    private LocalDate today;
    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt { @Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic identities");};} }

    @BeforeAll
    void seed()throws Exception {
        try(var c=db();var s=c.createStatement()){
            try(var day=s.executeQuery("select (clock_timestamp() at time zone 'Asia/Kolkata')::date")){
                if(!day.next())throw new AssertionError("Clock missing");today=day.getObject(1,LocalDate.class);
            }
            for(UUID school:List.of(CEDAR,WILLOW)){
                s.execute("insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values ('"+school+
                    "','synthetic-rollover-"+(school.equals(CEDAR)?"cedar":"willow")+"','Synthetic school','#123456','Asia/Kolkata','en-IN',false)");
                grant(s,school,PLANNER,"academic_rollover.preview","academics.manage","students.read");
                grant(s,school,"rollover-synthetic-second-planner","academic_rollover.preview","academics.manage","students.read");
                grant(s,school,MANUAL,"academics.manage","students.read");
                grant(s,school,PREVIEW_ONLY,"academic_rollover.preview");
                grant(s,school,NO_STUDENTS,"academic_rollover.preview","academics.manage");
            }
            offering(s,CEDAR,SOURCE,"Previous year",today.minusDays(60),today.minusDays(2),SOURCE_CLASS,"Source class");
            addClass(s,CEDAR,SOURCE,OTHER_SOURCE,"Other source class");addClass(s,CEDAR,SOURCE,EMPTY,"Empty source");
            addClass(s,CEDAR,SOURCE,LARGE,"Large source");
            offering(s,CEDAR,BOUNDARY,"Starts on source end",today.minusDays(2),today.plusDays(100),
                BOUNDARY_CLASS,"Boundary class");
            offering(s,CEDAR,NEXT,"Early next year",today.plusDays(10),today.plusDays(150),TARGET,"Target class");
            addClass(s,CEDAR,NEXT,OTHER_TARGET,"Target alternate");
            offering(s,CEDAR,TIED,"Tied next year",today.plusDays(10),today.plusDays(91),TIED_CLASS,"Tied class");
            offering(s,CEDAR,LATER,"Later year",today.plusDays(30),today.plusDays(90),LATER_CLASS,"Later class");
            offering(s,WILLOW,NEXT,"Foreign year",today.plusDays(10),today.plusDays(110),OTHER_TARGET,"Foreign exact class");
            for(UUID learner:List.of(A,B,C,D,E,OUTSIDE)){
                s.execute("insert into student(school_id,id,student_number,display_name) values ('"+CEDAR+"','"+learner+
                    "','SYNTH-"+learner.toString().substring(30)+"','Synthetic named learner')");
                place(s,learner,SOURCE,learner.equals(OUTSIDE)?OTHER_SOURCE:SOURCE_CLASS);
            }
            place(s,B,NEXT,TARGET);place(s,C,NEXT,OTHER_TARGET);
            s.execute("insert into class_attendance(school_id,year_id,class_id,student_id,session_date,status,revision) values ('"+
                CEDAR+"','"+SOURCE+"','"+SOURCE_CLASS+"','"+A+"','"+today.minusDays(4)+"','PRESENT',1)");
            s.execute("insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values ('"+CEDAR+"','"+SOURCE+"','"+TERM+
                "','Synthetic term','"+today.minusDays(55)+"','"+today.minusDays(3)+"')");
            s.execute("insert into academic_subject(school_id,year_id,id,code,label) values ('"+CEDAR+"','"+SOURCE+"','"+SUBJECT+"','SYNTH','Synthetic subject')");
            s.execute("insert into exam_session(school_id,year_id,term_id,class_id,subject_id,id,title,exam_on,starts_minute,ends_minute) values ('"+
                CEDAR+"','"+SOURCE+"','"+TERM+"','"+SOURCE_CLASS+"','"+SUBJECT+"','"+EXAM+"','Synthetic results','"+today.minusDays(4)+"',540,600)");
            s.execute("insert into exam_mark_policy(school_id,exam_id,maximum_points) values ('"+CEDAR+"','"+EXAM+"',100)");
            s.execute("insert into exam_mark(school_id,exam_id,year_id,class_id,student_id) values ('"+CEDAR+"','"+EXAM+"','"+SOURCE+"','"+SOURCE_CLASS+"','"+A+"')");
            s.execute("insert into exam_mark_version(school_id,exam_id,student_id,version,mark_status,points) values ('"+CEDAR+"','"+EXAM+"','"+A+"',1,'SCORED',76)");
            s.execute("update exam_mark set revision=1,current_version=1 where school_id='"+CEDAR+"' and exam_id='"+EXAM+"' and student_id='"+A+"'");
            s.execute("insert into fee_plan(school_id,id,year_id,class_id,label,currency) values ('"+CEDAR+"','"+FEE_PLAN+"','"+SOURCE+"','"+SOURCE_CLASS+"','Synthetic fees','INR')");
            s.execute("insert into fee_invoice(school_id,id,plan_id,student_id,reference,currency) values ('"+CEDAR+"','"+INVOICE+"','"+FEE_PLAN+"','"+A+"','SYNTH-001','INR')");
            s.execute("insert into fee_invoice_line(school_id,invoice_id,position,label,amount_minor,due_on) values ('"+CEDAR+"','"+INVOICE+"',1,'Synthetic fee',1000,'"+today.minusDays(20)+"')");
            s.execute("""
                insert into student(school_id,id,student_number,display_name)
                select '%s',md5('synthetic rollover '||n)::uuid,'LOAD-'||n,'Synthetic bounded row' from generate_series(1,1001) n;
                insert into student_placement(school_id,year_id,student_id,class_id)
                select '%s','%s',md5('synthetic rollover '||n)::uuid,'%s' from generate_series(1,1001) n;
                """.formatted(CEDAR,CEDAR,SOURCE,LARGE));
        }
    }

    @Test
    void privateConsistentPreviewMatchesManualPromotionWithoutWritingHistory()throws Exception {
        String base=preview(SOURCE_CLASS);
        mvc.perform(target(get(base),NEXT,TARGET)).andExpect(status().isUnauthorized());
        mvc.perform(get(CAP)).andExpect(status().isUnauthorized());
        act(get(CAP),PLANNER,null).andExpect(status().isForbidden());
        act(target(get(base),NEXT,TARGET),PLANNER,null).andExpect(status().isForbidden());
        act(put(manual(D)),MANUAL,promotion(NEXT,TARGET)).andExpect(status().isOk());
        act(put(manual(E)),MANUAL,promotion(TIED,TIED_CLASS)).andExpect(status().isOk());
        execute("insert into school_module_setting(school_id,module_key,enabled,revision) values ('"+CEDAR+
            "','academic_rollover',true,1),('"+WILLOW+"','academic_rollover',true,1)");
        for(String role:List.of(MANUAL,PREVIEW_ONLY,NO_STUDENTS)){
            act(get(CAP),role,null).andExpect(status().isForbidden());
            act(target(get(base),NEXT,TARGET),role,null).andExpect(status().isForbidden());
        }
        act(get(CAP),PLANNER,null).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.enabled").value(true)).andExpect(jsonPath("$.length()").value(1));
        act(get(CAP.replace(CEDAR.toString(),id(99).toString())),PLANNER,null).andExpect(status().isForbidden());
        act(target(get(base.replace(CEDAR.toString(),WILLOW.toString())),NEXT,TARGET),PLANNER,null).andExpect(status().isNotFound());
        act(get(base).param("targetYearId", NEXT.toString()), PLANNER, null)
            .andExpect(status().isBadRequest()).andExpect(jsonPath("$.detail").value("Check the request fields."));
        act(get(base).param("targetYearId", NEXT.toString()).param("targetClassId", "synthetic-private-invalid-input"), PLANNER, null)
            .andExpect(status().isBadRequest()).andExpect(jsonPath("$.detail").value("Check the request fields."))
            .andExpect(result -> assertThat(result.getResponse().getContentAsString()).doesNotContain("synthetic-private-invalid-input"));
        act(target(get(base),SOURCE,TARGET),PLANNER,null).andExpect(status().isNotFound());
        act(target(get(base+"/students/"+OUTSIDE),NEXT,TARGET),PLANNER,null).andExpect(status().isNotFound());
        act(target(get(preview(LARGE)),NEXT,TARGET),PLANNER,null).andExpect(status().isUnprocessableEntity());
        act(target(get(preview(LARGE)+"/students/"+UUID.fromString("15802175-60b5-4cac-8d2a-a4013c849734")),NEXT,TARGET),PLANNER,null)
            .andExpect(status().isUnprocessableEntity());
        act(target(get(preview(EMPTY)),NEXT,TARGET),PLANNER,null).andExpect(status().isOk()).andExpect(jsonPath("$.counts.total").value(0));
        var before=history();
        act(target(get(base),BOUNDARY,BOUNDARY_CLASS),PLANNER,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.targetIsNextYear").value(false));
        exact(base,A,BOUNDARY,BOUNDARY_CLASS,null,"TARGET_NOT_NEXT_YEAR",false);
        act(put(manual(A)),MANUAL,promotion(BOUNDARY,BOUNDARY_CLASS)).andExpect(status().isUnprocessableEntity());
        assertThat(history()).isEqualTo(before);
        var result=parse(act(target(get(base),NEXT,TARGET),PLANNER,null).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.source.classId").value(SOURCE_CLASS.toString())).andExpect(jsonPath("$.target.classId").value(TARGET.toString()))
            .andExpect(jsonPath("$.schoolToday").value(today.toString())).andExpect(jsonPath("$.targetIsNextYear").value(true))
            .andExpect(jsonPath("$.policy").value("manual-next-year-v1")).andExpect(jsonPath("$.counts.total").value(5))
            .andExpect(jsonPath("$.counts.readyNewPlacement").value(1)).andExpect(jsonPath("$.counts.readyExistingTargetPlacement").value(1))
            .andExpect(jsonPath("$.counts.alreadyPromoted").value(1)).andExpect(jsonPath("$.counts.otherPromotion").value(1))
            .andExpect(jsonPath("$.counts.targetClassConflict").value(1)).andExpect(jsonPath("$.counts.targetNotNextYear").value(0)));
        String snapshot=result.get("snapshot").asText();
        assertThat(snapshot).matches("[0-9a-f]{64}");
        assertThat(result.toString()).doesNotContain(A.toString(),B.toString(),C.toString(),D.toString(),E.toString(),"displayName","studentId","Synthetic named learner");
        String displayedDay=result.get("schoolToday").asText();
        var exactToday=target(get(base+"/students/"+C).param("expectedSnapshot",snapshot)
            .param("expectedSchoolDay",displayedDay),NEXT,TARGET);
        act(exactToday,PLANNER,null).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.reason").value("TARGET_CLASS_CONFLICT")).andExpect(jsonPath("$.length()").value(3));
        act(target(get(base+"/students/"+C).param("expectedSnapshot",snapshot)
            .param("expectedSchoolDay",LocalDate.parse(displayedDay).minusDays(1).toString()),NEXT,TARGET),PLANNER,null)
            .andExpect(status().isConflict())
            .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_PROBLEM_JSON))
            .andExpect(jsonPath("$.length()").value(4))
            .andExpect(jsonPath("$.type").isString())
            .andExpect(jsonPath("$.title").isString())
            .andExpect(jsonPath("$.status").value(409))
            .andExpect(jsonPath("$.instance").value(base+"/students/"+C))
            .andExpect(jsonPath("$.reason").doesNotExist())
            .andExpect(jsonPath("$.studentId").doesNotExist());
        act(target(get(base+"/students/"+C).param("expectedSnapshot",snapshot)
            .param("expectedSchoolDay",displayedDay,displayedDay),NEXT,TARGET),PLANNER,null).andExpect(status().isBadRequest());
        act(target(get(base+"/students/"+C).param("expectedSnapshot",snapshot,snapshot)
            .param("expectedSchoolDay",displayedDay),NEXT,TARGET),PLANNER,null).andExpect(status().isBadRequest());
        act(target(get(base+"/students/"+C).param("expectedSchoolDay",displayedDay),NEXT,TARGET),PLANNER,null)
            .andExpect(status().isBadRequest());
        act(target(get(base+"/students/"+OUTSIDE).param("expectedSnapshot",snapshot)
            .param("expectedSchoolDay",displayedDay),NEXT,TARGET),PLANNER,null).andExpect(status().isNotFound());
        act(target(get(base+"/students/"+C).param("expectedSnapshot",snapshot)
            .param("expectedSchoolDay",displayedDay),NEXT,TARGET),MANUAL,null).andExpect(status().isForbidden());
        assertThat(history()).isEqualTo(before);
        exact(base,A,NEXT,TARGET,snapshot,"READY_NEW_PLACEMENT",true);
        exact(base,B,NEXT,TARGET,snapshot,"READY_EXISTING_TARGET_PLACEMENT",true);
        exact(base,C,NEXT,TARGET,snapshot,"TARGET_CLASS_CONFLICT",false);
        exact(base,D,NEXT,TARGET,snapshot,"ALREADY_PROMOTED",true);
        exact(base,E,NEXT,TARGET,snapshot,"OTHER_PROMOTION",false);
        exact(base,E,TIED,TIED_CLASS,null,"ALREADY_PROMOTED",true);
        exact(base,A,TIED,TIED_CLASS,null,"READY_NEW_PLACEMENT",true);
        exact(base,D,LATER,LATER_CLASS,null,"OTHER_PROMOTION",false);
        exact(base,A,LATER,LATER_CLASS,null,"TARGET_NOT_NEXT_YEAR",false);
        act(target(get(base+"/students/"+A).param("expectedSnapshot","not-hex"),NEXT,TARGET),PLANNER,null).andExpect(status().isBadRequest());
        act(get(CAP),PLANNER,null).andExpect(status().isOk());
        assertThat(history()).isEqualTo(before);
        assertThat(parse(act(target(get(base),NEXT,TARGET),PLANNER,null).andExpect(status().isOk())).get("snapshot").asText()).isEqualTo(snapshot);

        String reviewPath=base.replace("/rollover-preview","/rollover-review")+"/students/";
        mvc.perform(target(get(reviewPath+A),NEXT,TARGET)).andExpect(status().isUnauthorized())
            .andExpect(response->assertThat(response.getResponse().getHeader("Cache-Control")).contains("no-store"));
        act(target(get(reviewPath+A),NEXT,TARGET),PLANNER+new String(new char[]{(char)0xd800}),null)
            .andExpect(status().isUnauthorized());
        for(String role:List.of(MANUAL,PREVIEW_ONLY,NO_STUDENTS))
            act(target(get(reviewPath+A),NEXT,TARGET),role,null).andExpect(status().isForbidden())
                .andExpect(response->assertThat(response.getResponse().getHeader("Cache-Control")).contains("no-store"));
        act(target(get(reviewPath+A).param("actor","forged"),NEXT,TARGET),PLANNER,null).andExpect(status().isBadRequest());
        act(target(get(reviewPath+A).param("targetYearId",NEXT.toString()),NEXT,TARGET),PLANNER,null).andExpect(status().isBadRequest());
        act(target(get(reviewPath+OUTSIDE),NEXT,TARGET),PLANNER,null).andExpect(status().isNotFound())
            .andExpect(response->assertThat(response.getResponse().getHeader("Cache-Control")).contains("no-store"));
        act(target(get((reviewPath+A).replace(CEDAR.toString(),WILLOW.toString())),NEXT,TARGET),PLANNER,null).andExpect(status().isNotFound());
        for(UUID blocked:List.of(C,D,E))
            act(target(get(reviewPath+blocked),NEXT,TARGET),PLANNER,null).andExpect(status().isConflict())
                .andExpect(jsonPath("$.fingerprint").doesNotExist())
                .andExpect(response->assertThat(response.getResponse().getHeader("Cache-Control")).contains("no-store"));
        act(target(get(reviewPath+A),LATER,LATER_CLASS),PLANNER,null).andExpect(status().isConflict());
        var exactA=parse(act(target(get(reviewPath+A),NEXT,TARGET),PLANNER,null).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.reason").value("READY_NEW_PLACEMENT"))
            .andExpect(jsonPath("$.applyAvailable").value(false))
            .andExpect(jsonPath("$.schoolTimezone").value("Asia/Kolkata"))
            .andExpect(jsonPath("$.schoolDay").value(today.toString()))
            .andExpect(jsonPath("$.length()").value(5)));
        var exactB=parse(act(target(get(reviewPath+B),NEXT,TARGET),PLANNER,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.reason").value("READY_EXISTING_TARGET_PLACEMENT"))
            .andExpect(jsonPath("$.applyAvailable").value(false)));
        assertThat(exactA.get("fingerprint").asText()).matches("[0-9a-f]{64}");
        assertThat(exactA.get("fingerprint").asText()).isNotEqualTo(snapshot).isNotEqualTo(exactB.get("fingerprint").asText());
        assertThat(exactA.toString()).doesNotContain(A.toString(),B.toString(),"studentId","displayName","Synthetic named learner");
        assertThat(parse(act(target(get(reviewPath+A),NEXT,TARGET),PLANNER,null).andExpect(status().isOk()))).isEqualTo(exactA);
        var secondActor=parse(act(target(get(reviewPath+A),NEXT,TARGET),"rollover-synthetic-second-planner",null)
            .andExpect(status().isOk()));
        assertThat(secondActor.get("fingerprint").asText()).isNotEqualTo(exactA.get("fingerprint").asText());
        execute("update school set timezone='Asia/Colombo',brand_revision=brand_revision+1 where id='"+CEDAR+"'");
        var changedZone=parse(act(target(get(reviewPath+A),NEXT,TARGET),PLANNER,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.schoolTimezone").value("Asia/Colombo")));
        assertThat(changedZone.get("fingerprint").asText()).isNotEqualTo(exactA.get("fingerprint").asText());
        execute("update school set timezone='Asia/Kolkata',brand_revision=brand_revision+1 where id='"+CEDAR+"'");
        assertThat(parse(act(target(get(reviewPath+A),NEXT,TARGET),PLANNER,null).andExpect(status().isOk()))
            .get("fingerprint").asText()).isNotEqualTo(exactA.get("fingerprint").asText());
        assertThat(history()).isEqualTo(before);

        act(put(manual(C)),MANUAL,promotion(NEXT,TARGET)).andExpect(status().isConflict());
        act(put(manual(A)),MANUAL,promotion(NEXT,TARGET)).andExpect(status().isOk());
        act(put(manual(B)),MANUAL,promotion(NEXT,TARGET)).andExpect(status().isOk());
        act(target(get(base+"/students/"+A).param("expectedSnapshot",snapshot),NEXT,TARGET),PLANNER,null).andExpect(status().isConflict());
        exact(base,A,NEXT,TARGET,null,"ALREADY_PROMOTED",true);
        exact(base,B,NEXT,TARGET,null,"ALREADY_PROMOTED",true);
        act(target(get(reviewPath+A),NEXT,TARGET),PLANNER,null).andExpect(status().isConflict());
        act(target(get(reviewPath+B),NEXT,TARGET),PLANNER,null).andExpect(status().isConflict());
        try(var c=db();var s=c.createStatement()){
            offering(s,CEDAR,NEW_EARLIEST,"New most immediate year",today.plusDays(1),today.plusDays(190),EARLIEST_CLASS,"Earlier target");
        }
        act(target(get(base),NEXT,TARGET),PLANNER,null).andExpect(status().isOk()).andExpect(jsonPath("$.targetIsNextYear").value(false));
        exact(base,D,NEXT,TARGET,null,"ALREADY_PROMOTED",true); // replay takes priority over changed next-year context
        exact(base,E,NEXT,TARGET,null,"OTHER_PROMOTION",false);
        exact(base,C,NEXT,TARGET,null,"TARGET_NOT_NEXT_YEAR",false);
        act(put(manual(D)),MANUAL,promotion(NEXT,TARGET)).andExpect(status().isOk());
        act(put(manual(C)),MANUAL,promotion(NEXT,TARGET)).andExpect(status().isUnprocessableEntity());
        execute("update school_membership set active=false where school_id='"+CEDAR+"' and subject='"+PLANNER+"'");
        act(target(get(base),NEXT,TARGET),PLANNER,null).andExpect(status().isForbidden());
        act(get(CAP),PLANNER,null).andExpect(status().isForbidden());
        act(target(get(reviewPath+A),NEXT,TARGET),PLANNER,null).andExpect(status().isForbidden());
    }

    private void exact(String path,UUID student,UUID targetYear,UUID clazz,String expected,String reason,boolean eligible)throws Exception {
        var q=target(get(path+"/students/"+student),targetYear,clazz);
        if(expected!=null)q.param("expectedSnapshot",expected);
        var result=act(q,PLANNER,null).andExpect(status().isOk()).andExpect(jsonPath("$.reason").value(reason))
            .andExpect(jsonPath("$.canUseManualPromotion").value(eligible)).andExpect(jsonPath("$.length()").value(3));
        assertThat(parse(result).toString()).doesNotContain(student.toString(),"displayName","studentId");
    }
    private static MockHttpServletRequestBuilder target(MockHttpServletRequestBuilder q,UUID year,UUID clazz){
        return q.param("targetYearId",year.toString()).param("targetClassId",clazz.toString());
    }
    private static String preview(UUID cls){return ROOT+"/academic-years/"+SOURCE+"/classes/"+cls+"/rollover-preview";}
    private static String manual(UUID learner){return ROOT+"/academic-years/"+SOURCE+"/students/"+learner+"/promotion";}
    private static String promotion(UUID year,UUID cls){return "{\"targetYearId\":\""+year+"\",\"targetClassId\":\""+cls+"\"}";}
    private ResultActions act(MockHttpServletRequestBuilder q,String actor,String body)throws Exception{
        if(body!=null)q.contentType(MediaType.APPLICATION_JSON).content(body);
        return mvc.perform(q.with(jwt().jwt(j->j.subject(actor))));
    }
    private JsonNode parse(ResultActions result)throws Exception{return json.readTree(result.andReturn().getResponse().getContentAsString());}
    private static UUID id(long n){return new UUID(0xa740000000004000L,0x8000000000000000L+n);}
    private static java.sql.Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static void execute(String sql)throws Exception{try(var c=db();var s=c.createStatement()){s.executeUpdate(sql);}}
    private static List<String> history()throws Exception {
        var snapshots=new java.util.ArrayList<String>();
        try(var c=db();var s=c.createStatement()){
            for(String name:List.of("student_placement","student_promotion","class_attendance","exam_mark","exam_mark_version","fee_invoice","fee_invoice_line","audit_event")) {
                try(var r=s.executeQuery("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+name+
                    " x where school_id='"+CEDAR+"'")){
                    if(!r.next())throw new AssertionError("Missing state fingerprint");snapshots.add(r.getString(1));
                }
            }
        }
        return List.copyOf(snapshots);
    }
    private static void place(java.sql.Statement s,UUID learner,UUID year,UUID cls)throws Exception{
        s.execute("insert into student_placement(school_id,year_id,student_id,class_id) values ('"+CEDAR+"','"+year+"','"+learner+"','"+cls+"')");
    }
    private static void offering(java.sql.Statement s,UUID school,UUID year,String label,LocalDate from,LocalDate to,UUID cls,String className)throws Exception{
        s.execute("insert into academic_year(school_id,id,label,starts_on,ends_on) values ('"+school+"','"+year+"','"+label+"','"+from+"','"+to+"')");
        addClass(s,school,year,cls,className);
    }
    private static void addClass(java.sql.Statement s,UUID school,UUID year,UUID cls,String label)throws Exception{
        s.execute("insert into academic_class(school_id,year_id,id,label,section) values ('"+school+"','"+year+"','"+cls+"','"+label+"','A')");
    }
    private static void grant(java.sql.Statement s,UUID school,String actor,String... permissions)throws Exception{
        UUID role=UUID.randomUUID();
        s.execute("insert into school_membership(school_id,subject) values ('"+school+"','"+actor+"')");
        s.execute("insert into school_role(school_id,id,label) values ('"+school+"','"+role+"','"+actor+"')");
        s.execute("insert into membership_role values ('"+school+"','"+actor+"','"+role+"')");
        for(String p:permissions)s.execute("insert into role_permission values ('"+school+"','"+role+"','"+p+"')");
    }
}
