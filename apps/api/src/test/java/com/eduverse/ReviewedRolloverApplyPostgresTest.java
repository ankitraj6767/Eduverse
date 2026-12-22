package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.AfterAll;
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
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(ReviewedRolloverApplyPostgresTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class ReviewedRolloverApplyPostgresTest {
    private static final String APPLY="academic_rollover.apply",ACTOR="synthetic-reviewed-rollover-actor",
        OTHER="synthetic-reviewed-rollover-other",PREVIEW="synthetic-reviewed-rollover-preview-only";
    private static final UUID SOURCE=id(101),TARGET=id(102),SOURCE_CLASS=id(103),OTHER_SOURCE=id(104),TARGET_CLASS=id(105),
        ALT=id(106),STUDENT=id(107),ROLE=id(108),OTHER_ROLE=id(109),PREVIEW_ROLE=id(110),EARLIER=id(111),EARLIER_CLASS=id(112),
        TERM=id(113),SUBJECT=id(114),EXAM=id(115),PLAN=id(116),INVOICE=id(117);
    private final List<UUID> fixtureSchools=new ArrayList<>();
    private boolean testCatalogGrant;
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic test claims only");};}
    }

    @BeforeAll void catalogFixture()throws Exception{
        // Dedicated synthetic database only. The production grant is a
        // separately gated catalog migration; do not silently backfill owners.
        try(var c=db();var p=c.prepareStatement("""
            insert into permission_catalog(permission,group_name,label,delegable)
            values (?,'Academic rollover','Apply exact reviewed learner rollover',true) on conflict do nothing
            """)){
            p.setString(1,APPLY);testCatalogGrant=p.executeUpdate()==1;
        }
    }
    @AfterAll void removeFixtureGrant()throws Exception{
        try(var c=db()){
            for(var school:fixtureSchools)execute(c,"delete from role_permission where school_id=? and permission=?",school,APPLY);
            if(testCatalogGrant)execute(c,"delete from permission_catalog where permission=?",APPLY);
        }
    }

    @Test void exactReviewedActionCreatesOnePromotionAndPreservesExistingHistory()throws Exception{
        for(int n:List.of(1,2)){
            var school=id(n);seed(school,"Asia/Kolkata",true,n==2);
            var before=history(school);
            String proof=proof(school,ACTOR);
            String body=body(proof);
            apply(school,SOURCE_CLASS,ACTOR,body)
                .andExpect(status().isCreated()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.schoolId").value(school.toString()))
                .andExpect(jsonPath("$.studentId").value(STUDENT.toString()))
                .andExpect(jsonPath("$.sourceYearId").value(SOURCE.toString()))
                .andExpect(jsonPath("$.sourceClassId").value(SOURCE_CLASS.toString()))
                .andExpect(jsonPath("$.targetYearId").value(TARGET.toString()))
                .andExpect(jsonPath("$.targetClassId").value(TARGET_CLASS.toString()))
                .andExpect(jsonPath("$.promotedAt").isString());
            assertThat(history(school)).isEqualTo(before);
            assertThat(scalar(school,"select count(*)::text from student_placement where school_id=?")).isEqualTo("2");
            assertThat(scalar(school,"select count(*)::text from student_promotion where school_id=?")).isEqualTo("1");
            assertThat(scalar(school,"select count(*)::text from audit_event where school_id=? and action='academic.student.promoted'")).isEqualTo("1");
            assertThat(scalar(school,"select count(*)::text from audit_event where school_id=? and action='academic.student.placed'")).isEqualTo(n==1?"1":"0");
            var after=snapshot(school);
            apply(school,SOURCE_CLASS,ACTOR,body).andExpect(status().isConflict())
                .andExpect(jsonPath("$.promotedAt").doesNotExist());
            assertThat(snapshot(school)).isEqualTo(after);
        }
    }

    @Test void exactScopeActorGrantAndConfirmationAreNotInferred()throws Exception{
        var school=id(3);seed(school,"Asia/Kolkata",true,false);
        var peer=id(4);seed(peer,"Asia/Kolkata",true,false);
        var disabled=id(5);seed(disabled,"Asia/Kolkata",false,false);
        String proof=proof(school,ACTOR);
        var before=snapshot(school);
        var peerBefore=snapshot(peer);
        review(school,PREVIEW).andExpect(status().isOk()).andExpect(jsonPath("$.applyAvailable").value(false));
        apply(school,SOURCE_CLASS,PREVIEW,body(proof)).andExpect(status().isForbidden())
            .andExpect(result->{
                var cache=result.getResponse().getHeader("Cache-Control");
                assertThat(cache).isNotNull();
                assertThat(cache.split("\\s*,\\s*")).contains("no-store").doesNotContain("public");
            });
        apply(disabled,SOURCE_CLASS,ACTOR,body(proof)).andExpect(status().isForbidden());
        apply(school,SOURCE_CLASS,OTHER,body(proof)).andExpect(status().isConflict())
            .andExpect(result->{
                var cache=result.getResponse().getHeader("Cache-Control");
                assertThat(cache).isNotNull();
                assertThat(cache.split("\\s*,\\s*")).contains("no-store").doesNotContain("public");
            });
        apply(peer,SOURCE_CLASS,ACTOR,body(proof)).andExpect(status().isConflict());
        apply(school,OTHER_SOURCE,ACTOR,body(proof)).andExpect(status().isNotFound());
        apply(school,SOURCE_CLASS,ACTOR,body(proof).replace("\"confirmed\":true","\"confirmed\":false")).andExpect(status().isBadRequest());
        apply(school,SOURCE_CLASS,ACTOR,body(proof).replace("\"confirmed\":true","\"confirmed\":true,\"actor\":\"forged\"")).andExpect(status().isBadRequest());
        apply(school,SOURCE_CLASS,ACTOR,body(proof).replace("\"confirmed\":true","\"confirmed\":true,\"confirmed\":true")).andExpect(status().isBadRequest());
        apply(school,SOURCE_CLASS,ACTOR,body("bad")).andExpect(status().isBadRequest());
        assertThat(snapshot(school)).isEqualTo(before);
        assertThat(snapshot(peer)).isEqualTo(peerBefore);
    }

    @Test void priorLegacyPromotionAndChangedExactTargetPlacementRequireFreshReview()throws Exception{
        var prior=id(6);seed(prior,"Asia/Kolkata",true,false);
        String old=proof(prior,ACTOR);
        mvc.perform(put(root(prior)+"/academic-years/"+SOURCE+"/students/"+STUDENT+"/promotion")
            .with(jwt().jwt(j->j.subject(ACTOR))).contentType(MediaType.APPLICATION_JSON)
            .content("{\"targetYearId\":\""+TARGET+"\",\"targetClassId\":\""+TARGET_CLASS+"\"}"))
            .andExpect(status().isOk());
        var priorState=snapshot(prior);
        apply(prior,SOURCE_CLASS,ACTOR,body(old)).andExpect(status().isConflict());
        assertThat(snapshot(prior)).isEqualTo(priorState);

        var compatible=id(7);seed(compatible,"Asia/Kolkata",true,false);
        String oldTarget=proof(compatible,ACTOR);
        mvc.perform(put(root(compatible)+"/academic-years/"+TARGET+"/students/"+STUDENT+"/placement")
            .with(jwt().jwt(j->j.subject(ACTOR))).contentType(MediaType.APPLICATION_JSON)
            .content("{\"classId\":\""+TARGET_CLASS+"\"}")).andExpect(status().isOk());
        var targetState=snapshot(compatible);
        apply(compatible,SOURCE_CLASS,ACTOR,body(oldTarget)).andExpect(status().isConflict());
        assertThat(snapshot(compatible)).isEqualTo(targetState);
        String revised=proof(compatible,ACTOR);
        assertThat(revised).isNotEqualTo(oldTarget);
        apply(compatible,SOURCE_CLASS,ACTOR,body(revised)).andExpect(status().isCreated());
        assertThat(scalar(compatible,"select count(*)::text from audit_event where school_id=? and action='academic.student.placed'")).isEqualTo("1");
        assertThat(scalar(compatible,"select count(*)::text from audit_event where school_id=? and action='academic.student.promoted'")).isEqualTo("1");
    }

    @Test void earlierYearCommittedWhileWaitingOnCatalogueInvalidatesReviewedProof()throws Exception{
        var school=id(8);seed(school,"Asia/Kolkata",true,false);
        String proof=proof(school,ACTOR);
        var before=snapshot(school);
        try(var worker=Executors.newSingleThreadExecutor();var blocker=db()){
            blocker.setAutoCommit(false);
            lock(blocker,"eduverse:academic-catalogue:"+school);
            var future=worker.submit(()->apply(school,SOURCE_CLASS,ACTOR,body(proof)).andReturn().getResponse().getStatus());
            try{
                awaitBlocked(blocker,"academic_catalogue_lock");
                execute(blocker,"""
                    insert into academic_year(school_id,id,label,starts_on,ends_on)
                    select school_id,?,'Synthetic earlier year',ends_on+1,ends_on+20 from academic_year where school_id=? and id=?
                    """,EARLIER,school,SOURCE);
                clazz(blocker,school,EARLIER,EARLIER_CLASS,"Earlier class");
                blocker.commit();
                assertThat(future.get(15,TimeUnit.SECONDS)).isEqualTo(409);
            }finally{blocker.rollback();}
        }
        // Snapshot excludes catalogue rows: the earlier-year writer wins,
        // neither placement, promotion nor audit is added by reviewed apply.
        assertThat(snapshot(school)).isEqualTo(before);
    }

    @Test void roleRevocationCommittedAheadOfReviewedApplyDenies()throws Exception{
        var school=id(9);seed(school,"Asia/Kolkata",true,false);
        String proof=proof(school,ACTOR);
        var before=snapshot(school);
        try(var worker=Executors.newSingleThreadExecutor();var blocker=db()){
            blocker.setAutoCommit(false);lock(blocker,"roles:"+school);
            var future=worker.submit(()->apply(school,SOURCE_CLASS,ACTOR,body(proof)).andReturn().getResponse().getStatus());
            try{
                awaitBlocked(blocker,"rollover_role_lock");
                execute(blocker,"delete from role_permission where school_id=? and role_id=? and permission=?",school,ROLE,APPLY);
                blocker.commit();
                assertThat(future.get(15,TimeUnit.SECONDS)).isEqualTo(403);
            }finally{blocker.rollback();}
        }
        assertThat(snapshot(school)).isEqualTo(before);
    }

    @Test void moduleChangeDuringWaitDeniesAndLeavesHistory()throws Exception{
        var school=id(10);seed(school,"Asia/Kolkata",true,false);
        String proof=proof(school,ACTOR);
        var before=snapshot(school);
        try(var worker=Executors.newSingleThreadExecutor();var blocker=db()){
            blocker.setAutoCommit(false);lock(blocker,"eduverse:school-module:"+school+":academic_rollover");
            var future=worker.submit(()->apply(school,SOURCE_CLASS,ACTOR,body(proof)).andReturn().getResponse().getStatus());
            try{
                awaitBlocked(blocker,"module_lock");
                execute(blocker,"update school_module_setting set enabled=false,revision=revision+1 where school_id=? and module_key='academic_rollover'",school);
                blocker.commit();
                assertThat(future.get(15,TimeUnit.SECONDS)).isEqualTo(403);
            }finally{blocker.rollback();}
        }
        assertThat(snapshot(school)).isEqualTo(before);
    }

    @Test void incompatiblePlacementCommittedWhileWaitingOnLearnerDeniesReviewedWrite()throws Exception{
        var school=id(11);seed(school,"Asia/Kolkata",true,false);
        String proof=proof(school,ACTOR);
        try(var worker=Executors.newSingleThreadExecutor();var blocker=db()){
            blocker.setAutoCommit(false);lock(blocker,"eduverse:placement-writer:"+school+":"+STUDENT);
            var future=worker.submit(()->apply(school,SOURCE_CLASS,ACTOR,body(proof)).andReturn().getResponse().getStatus());
            try{
                awaitBlocked(blocker,"placement_writer_lock");
                place(blocker,school,TARGET,ALT);
                blocker.commit();
                var winner=snapshot(school);
                assertThat(future.get(15,TimeUnit.SECONDS)).isEqualTo(409);
                assertThat(snapshot(school)).isEqualTo(winner);
                assertThat(scalar(school,"select count(*)::text from student_promotion where school_id=?")).isEqualTo("0");
            }finally{blocker.rollback();}
        }
    }

    @Test void changedClockCommittedWhileWaitingOnSchoolRowInvalidatesProof()throws Exception{
        var school=id(12);seed(school,"Pacific/Kiritimati",true,false);
        String proof=proof(school,ACTOR);
        var before=snapshot(school);
        try(var worker=Executors.newSingleThreadExecutor();var blocker=db()){
            blocker.setAutoCommit(false);
            execute(blocker,"select 1 from school where id=? for update",school);
            var future=worker.submit(()->apply(school,SOURCE_CLASS,ACTOR,body(proof)).andReturn().getResponse().getStatus());
            try{
                awaitBlocked(blocker,"select id from school");
                execute(blocker,"update school set timezone='Etc/GMT+12',brand_revision=brand_revision+1 where id=?",school);
                blocker.commit();
                assertThat(future.get(15,TimeUnit.SECONDS)).isEqualTo(409);
            }finally{blocker.rollback();}
        }
        assertThat(snapshot(school)).isEqualTo(before);
    }

    @Test void twoWaitingExactConfirmationsProduceOnePromotionAndOneConflict()throws Exception{
        var school=id(13);seed(school,"Asia/Kolkata",true,false);
        String proof=proof(school,ACTOR);
        var historical=history(school);
        try(var workers=Executors.newFixedThreadPool(2);var blocker=db()){
            blocker.setAutoCommit(false);lock(blocker,"eduverse:placement-writer:"+school+":"+STUDENT);
            var first=workers.submit(()->apply(school,SOURCE_CLASS,ACTOR,body(proof)).andReturn().getResponse().getStatus());
            var second=workers.submit(()->apply(school,SOURCE_CLASS,ACTOR,body(proof)).andReturn().getResponse().getStatus());
            try{
                awaitBlocked(blocker,"placement_writer_lock",2);
                blocker.commit();
                assertThat(List.of(first.get(15,TimeUnit.SECONDS),second.get(15,TimeUnit.SECONDS)))
                    .containsExactlyInAnyOrder(201,409);
            }finally{blocker.rollback();}
        }
        assertThat(history(school)).isEqualTo(historical);
        assertThat(scalar(school,"select count(*)::text from student_placement where school_id=?")).isEqualTo("2");
        assertThat(scalar(school,"select count(*)::text from student_promotion where school_id=?")).isEqualTo("1");
        assertThat(scalar(school,"select count(*)::text from audit_event where school_id=? and action='academic.student.promoted'")).isEqualTo("1");
        assertThat(scalar(school,"select count(*)::text from audit_event where school_id=? and action='academic.student.placed'")).isEqualTo("1");
    }

    @Test void membershipSuspendedDuringActualPlacementForeignKeyWaitRollsBackEntireConfirmation()throws Exception{
        var school=id(14);seed(school,"Asia/Kolkata",true,false);
        String proof=proof(school,ACTOR);
        var before=snapshot(school);
        try(var worker=Executors.newSingleThreadExecutor();var blocker=db()){
            blocker.setAutoCommit(false);
            // FK KEY SHARE on the exact learner conflicts with this row lock.
            // Read-only proof and learner advisory lock do not conflict; only
            // the actual placement insert reaches this wait, after proof.
            execute(blocker,"select 1 from student where school_id=? and id=? for update",school,STUDENT);
            var future=worker.submit(()->apply(school,SOURCE_CLASS,ACTOR,body(proof)).andReturn().getResponse().getStatus());
            try{
                awaitBlocked(blocker,"insert into student_placement");
                // Simulate an independent trusted membership administrator.
                // The fixture uses only the synthetic migration connection.
                try(var admin=db()){
                    execute(admin,"update school_membership set active=false where school_id=? and subject=?",school,ACTOR);
                }
                blocker.commit();
                assertThat(future.get(15,TimeUnit.SECONDS)).isEqualTo(403);
            }finally{blocker.rollback();}
        }
        assertThat(snapshot(school)).isEqualTo(before);
    }

    private ResultActions review(UUID school,String actor)throws Exception{
        return mvc.perform(get(exact(school,SOURCE_CLASS)).with(jwt().jwt(j->j.subject(actor)))
            .param("targetYearId",TARGET.toString()).param("targetClassId",TARGET_CLASS.toString()));
    }
    private String proof(UUID school,String actor)throws Exception{
        var body=review(school,actor).andExpect(status().isOk()).andExpect(jsonPath("$.applyAvailable").value(true))
            .andReturn().getResponse().getContentAsString();
        return json.readTree(body).get("fingerprint").asText();
    }
    private ResultActions apply(UUID school,UUID sourceClass,String actor,String body)throws Exception{
        return mvc.perform(post(exact(school,sourceClass)+"/apply").with(jwt().jwt(j->j.subject(actor)))
            .contentType(MediaType.APPLICATION_JSON).content(body));
    }
    private static String root(UUID school){return "/api/v1/schools/"+school;}
    private static String exact(UUID school,UUID sourceClass){
        return root(school)+"/academic-years/"+SOURCE+"/classes/"+sourceClass+"/rollover-review/students/"+STUDENT;
    }
    private static String body(String proof){return "{\"targetYearId\":\""+TARGET+"\",\"targetClassId\":\""+TARGET_CLASS+
        "\",\"fingerprint\":\""+proof+"\",\"confirmed\":true}";}

    private void seed(UUID school,String zone,boolean enabled,boolean targetPlaced)throws Exception{
        fixtureSchools.add(school);
        LocalDate today=LocalDate.now(ZoneId.of(zone));
        try(var c=db()){
            execute(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic school','#123456',?,'en-IN',false)",
                school,"synthetic-reviewed-apply-"+school.toString().substring(34),zone);
            year(c,school,SOURCE,"Source year",today.minusDays(60),today.minusDays(2));
            year(c,school,TARGET,"Target year",today.plusDays(10),today.plusDays(150));
            clazz(c,school,SOURCE,SOURCE_CLASS,"Source class");clazz(c,school,SOURCE,OTHER_SOURCE,"Other source");
            clazz(c,school,TARGET,TARGET_CLASS,"Target class");clazz(c,school,TARGET,ALT,"Alternative target");
            execute(c,"insert into student(school_id,id,student_number,display_name) values (?,?,'SYNTH','Synthetic learner')",school,STUDENT);
            place(c,school,SOURCE,SOURCE_CLASS);
            if(targetPlaced)place(c,school,TARGET,TARGET_CLASS);
            execute(c,"insert into class_attendance(school_id,year_id,class_id,session_date,student_id,status,revision) values (?,?,?,?,?,'PRESENT',1)",
                school,SOURCE,SOURCE_CLASS,today.minusDays(4),STUDENT);
            execute(c,"insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values (?,?,?,'Synthetic term',?,?)",
                school,SOURCE,TERM,today.minusDays(50),today.minusDays(3));
            execute(c,"insert into academic_subject(school_id,year_id,id,code,label) values (?,?,?,'SYNTH','Synthetic subject')",school,SOURCE,SUBJECT);
            execute(c,"insert into exam_session(school_id,year_id,term_id,class_id,subject_id,id,title,exam_on,starts_minute,ends_minute) values (?,?,?,?,?,?,'Synthetic exam',?,540,600)",
                school,SOURCE,TERM,SOURCE_CLASS,SUBJECT,EXAM,today.minusDays(4));
            execute(c,"insert into exam_mark_policy(school_id,exam_id,maximum_points) values (?,?,100)",school,EXAM);
            execute(c,"insert into exam_mark(school_id,exam_id,year_id,class_id,student_id) values (?,?,?,?,?)",school,EXAM,SOURCE,SOURCE_CLASS,STUDENT);
            execute(c,"insert into exam_mark_version(school_id,exam_id,student_id,version,mark_status,points) values (?,?,?,1,'SCORED',72)",school,EXAM,STUDENT);
            execute(c,"update exam_mark set revision=1,current_version=1 where school_id=? and exam_id=? and student_id=?",school,EXAM,STUDENT);
            execute(c,"insert into fee_plan(school_id,id,year_id,class_id,label,currency) values (?,?,?,?,'Synthetic fees','INR')",school,PLAN,SOURCE,SOURCE_CLASS);
            execute(c,"insert into fee_invoice(school_id,id,plan_id,student_id,reference,currency) values (?,?,?,?,'SYNTH-001','INR')",school,INVOICE,PLAN,STUDENT);
            execute(c,"insert into fee_invoice_line(school_id,invoice_id,position,label,amount_minor,due_on) values (?,?,1,'Synthetic fee',1000,?)",school,INVOICE,today.minusDays(20));
            grant(c,school,ACTOR,ROLE,true);grant(c,school,OTHER,OTHER_ROLE,true);grant(c,school,PREVIEW,PREVIEW_ROLE,false);
            execute(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'academic_rollover',?,1)",school,enabled);
        }
    }
    private static void year(Connection c,UUID school,UUID year,String label,LocalDate from,LocalDate to)throws Exception{
        execute(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,?,?,?)",school,year,label,from,to);
    }
    private static void clazz(Connection c,UUID school,UUID year,UUID cls,String label)throws Exception{
        execute(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,?,'A')",school,year,cls,label);
    }
    private static void place(Connection c,UUID school,UUID year,UUID cls)throws Exception{
        execute(c,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,year,STUDENT,cls);
    }
    private static void grant(Connection c,UUID school,String actor,UUID role,boolean apply)throws Exception{
        execute(c,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
        execute(c,"insert into school_role(school_id,id,label) values (?,?,?)",school,role,actor);
        execute(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,actor,role);
        for(String grant:List.of("academic_rollover.preview","academics.manage","students.read"))
            execute(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,grant);
        if(apply)execute(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,APPLY);
    }
    private static List<String> snapshot(UUID school)throws Exception{
        var result=new ArrayList<String>();
        for(String table:List.of("student_placement","student_promotion","audit_event"))
            result.add(fingerprint(school,table,""));
        result.addAll(history(school));
        return List.copyOf(result);
    }
    private static List<String> history(UUID school)throws Exception{
        var result=new ArrayList<String>();
        result.add(fingerprint(school,"student_placement"," and year_id='"+SOURCE+"'"));
        for(String table:List.of("class_attendance","exam_mark","exam_mark_version","fee_invoice","fee_invoice_line"))
            result.add(fingerprint(school,table,""));
        return List.copyOf(result);
    }
    private static String fingerprint(UUID school,String table,String extra)throws Exception{
        return scalar(school,"select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?"+extra);
    }
    private static String scalar(UUID school,String sql)throws Exception{
        try(var c=db();var p=c.prepareStatement(sql)){
            p.setObject(1,school);
            try(var rows=p.executeQuery()){if(!rows.next())throw new AssertionError("Missing snapshot");return rows.getString(1);}
        }
    }
    private static void lock(Connection c,String key)throws Exception{
        execute(c,"select pg_advisory_xact_lock(hashtextextended(?,0))",key);
    }
    private static void awaitBlocked(Connection blocker,String queryPart)throws Exception{
        awaitBlocked(blocker,queryPart,1);
    }
    private static void awaitBlocked(Connection blocker,String queryPart,int expected)throws Exception{
        try(var own=blocker.createStatement();var current=own.executeQuery("select pg_backend_pid()");var observer=db()){
            current.next();
            int pid=current.getInt(1);
            long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
            try(var p=observer.prepareStatement("select count(*) from pg_stat_activity where ?=any(pg_blocking_pids(pid)) and wait_event_type='Lock' and lower(query) like ?")){
                p.setInt(1,pid);p.setString(2,"%"+queryPart+"%");
                do{
                    try(var rows=p.executeQuery()){rows.next();if(rows.getInt(1)==expected)return;}
                    Thread.sleep(35);
                }while(System.nanoTime()<deadline);
            }
        }
        throw new AssertionError("Expected reviewed rollover lock wait not observed");
    }
    private static Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static void execute(Connection c,String sql,Object... args)throws Exception{
        try(var p=c.prepareStatement(sql)){
            for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);
            p.execute();
        }
    }
    private static UUID id(int value){return new UUID(0xa131000000004000L,0x8000000000000000L+value);}
}
