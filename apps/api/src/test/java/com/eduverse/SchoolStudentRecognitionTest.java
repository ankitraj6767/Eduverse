package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.DriverManager;
import java.sql.SQLException;
import java.time.LocalDate;
import java.util.ArrayList;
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
@Import(SchoolStudentRecognitionTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class SchoolStudentRecognitionTest {
    private static final UUID CEDAR=id(1), WILLOW=id(2), YEAR=id(3), OLD_YEAR=id(4), CLASS=id(5), MOVED=id(6), OLD_CLASS=id(7),
        STUDENT=id(8), OTHER=id(9);
    private static final String ROOT="/api/v1/schools/"+CEDAR, STAFF=ROOT+"/students/"+STUDENT+"/recognition", MINE=ROOT+"/my-recognition";
    private static final String AUTHOR="recognition-synth-author", REVIEWER="recognition-synth-reviewer",
        PEER="recognition-synth-review-peer",PUBLISHER="recognition-synth-publisher",READER="recognition-synth-reader",DESK="recognition-synth-review-desk",
        LEARNER="recognition-synth-learner",OTHER_LEARNER="recognition-synth-other-learner",GUARD="recognition-synth-guardian",
        LATE="recognition-synth-late-guardian";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    private LocalDate today;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt { @Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic identities");};} }

    @BeforeAll
    void seed()throws Exception{
        try(var c=db();var s=c.createStatement()){
            try(var result=s.executeQuery("select (clock_timestamp() at time zone 'Pacific/Kiritimati')::date")){
                if(!result.next())throw new AssertionError("No school clock");today=result.getObject(1,LocalDate.class);
            }
            for(UUID school:List.of(CEDAR,WILLOW)){
                s.execute("insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values ('"+school+
                    "','synthetic-recognition-"+(school.equals(CEDAR)?"cedar":"willow")+"','Synthetic school','#123456','Pacific/Kiritimati','en-IN',false)");
                grant(s,school,AUTHOR,"recognition.draft","recognition.review","recognition.publish");
                grant(s,school,REVIEWER,"recognition.review","recognition.publish");grant(s,school,PEER,"recognition.review","recognition.publish");
                grant(s,school,PUBLISHER,"recognition.publish");grant(s,school,READER,"recognition.records.read");
                grant(s,school,DESK,"recognition.records.read","recognition.review","recognition.publish");
                for(String actor:List.of(LEARNER,OTHER_LEARNER,GUARD,LATE))
                    s.execute("insert into school_membership(school_id,subject) values ('"+school+"','"+actor+"')");
                s.execute("insert into academic_year(school_id,id,label,starts_on,ends_on) values ('"+school+"','"+YEAR+
                    "','Active synthetic year','"+today.minusDays(30)+"','"+today.plusDays(30)+"'),('"+school+"','"+OLD_YEAR+
                    "','Ended synthetic year','"+today.minusDays(90)+"','"+today.minusDays(31)+"')");
                s.execute("insert into academic_class(school_id,year_id,id,label,section) values ('"+school+"','"+YEAR+"','"+CLASS+
                    "','Synthetic class','A'),('"+school+"','"+YEAR+"','"+MOVED+"','Different class','B'),('"+school+"','"+OLD_YEAR+"','"+OLD_CLASS+"','Historic class','Old')");
            }
            learner(s,STUDENT,LEARNER,1);learner(s,OTHER,OTHER_LEARNER,2);
            s.execute("insert into student_placement(school_id,year_id,student_id,class_id) values ('"+CEDAR+"','"+OLD_YEAR+"','"+STUDENT+"','"+OLD_CLASS+"')");
            s.execute("insert into guardian_relationship(school_id,student_id,subject,verified_at) values ('"+CEDAR+"','"+STUDENT+"','"+GUARD+
                "',clock_timestamp()-interval '4 days')");
        }
    }

    @Test
    void approvedPrivateHonoursRequireDistinctActorsCurrentPlacementAndVerifiedRelease()throws Exception{
        mvc.perform(get(STAFF)).andExpect(status().isUnauthorized());
        act(get(ROOT+"/recognition/capabilities"),AUTHOR,null).andExpect(status().isForbidden());
        act(get(STAFF+"/draft-context"),AUTHOR,null).andExpect(status().isForbidden());
        act(get(MINE+"/capabilities"),GUARD,null).andExpect(status().isOk()).andExpect(jsonPath("$.canReadLinkedChildren").value(false));
        act(get(MINE),LEARNER,null).andExpect(status().isForbidden());
        for(UUID school:List.of(CEDAR,WILLOW))execute("insert into school_module_setting(school_id,module_key,enabled,revision) values ('"+school+
            "','recognition',true,1)");
        act(get(ROOT+"/recognition/capabilities"),PUBLISHER,null).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.canRead").value(false)).andExpect(jsonPath("$.canDraft").value(false))
            .andExpect(jsonPath("$.canReview").value(false)).andExpect(jsonPath("$.canPublish").value(true))
            .andExpect(jsonPath("$.schoolToday").value(today.toString())).andExpect(jsonPath("$.titleGuidance").value(SchoolStudentRecognitionService.GUIDANCE));
        act(get(MINE+"/capabilities"),LEARNER,null).andExpect(status().isOk()).andExpect(jsonPath("$.canReadSelf").value(true))
            .andExpect(jsonPath("$.canReadLinkedChildren").value(false));
        act(get(MINE+"/capabilities"),GUARD,null).andExpect(status().isOk()).andExpect(jsonPath("$.canReadSelf").value(false))
            .andExpect(jsonPath("$.canReadLinkedChildren").value(true));
        act(get(MINE+"/capabilities"),LATE,null).andExpect(status().isOk()).andExpect(jsonPath("$.canReadLinkedChildren").value(false));
        act(get(STAFF),AUTHOR,null).andExpect(status().isForbidden());
        var context=STAFF+"/draft-context";
        act(get(context),AUTHOR,null).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$.placements.length()").value(1))
            .andExpect(jsonPath("$.placements[0].length()").value(4)).andExpect(jsonPath("$.placements[0].academicYearId").value(YEAR.toString()))
            .andExpect(jsonPath("$.placements[0].academicYearLabel").value("Active synthetic year"))
            .andExpect(jsonPath("$.placements[0].classLabel").value("Synthetic class")).andExpect(jsonPath("$.placements[0].section").value("A"));
        act(get(context),READER,null).andExpect(status().isForbidden());
        act(get(context.replace(CEDAR.toString(),WILLOW.toString())),AUTHOR,null).andExpect(status().isNotFound());
        act(get(STAFF).param("limit","101"),READER,null).andExpect(status().isBadRequest());
        act(post(STAFF),AUTHOR,draft(OLD_YEAR,"ARTS","Too late")).andExpect(status().isNotFound());
        act(post(STAFF.replace(CEDAR.toString(),WILLOW.toString())),AUTHOR,draft(YEAR,"ARTS","No learner in this school")).andExpect(status().isNotFound());
        act(post(STAFF),READER,draft(YEAR,"ARTS","Not an author")).andExpect(status().isForbidden());
        for(String invalid:List.of(draft(YEAR,"DISCIPLINE","Blocked"),draft(YEAR,"SPORT","x".repeat(101)),
            draft(YEAR,"ACADEMIC","Blocked\\u2028newline"),draft(YEAR,"ARTS","Blocked\\u200bformat"),
            draft(YEAR,"ARTS","Allowed").replace("}",",\"score\":1}"),draft(YEAR,"ARTS","Allowed").replace("}",",\"title\":\"duplicate\"}"))){
            act(post(STAFF),AUTHOR,invalid).andExpect(status().isBadRequest());
        }
        String honour=idOf(act(post(STAFF),AUTHOR,draft(YEAR,"ACADEMIC"," Science showcase contribution ")).andExpect(status().isCreated())
            .andExpect(jsonPath("$.revision").value(0)).andExpect(jsonPath("$.length()").value(3)).andExpect(jsonPath("$.title").doesNotExist()));
        String exact=STAFF+"/"+honour,state=exact+"/state",actions=exact+"/actions",family=MINE+"/"+honour,child=MINE+"/children/"+STUDENT;
        act(get(actions),READER,null).andExpect(status().isForbidden());
        act(get(actions),REVIEWER,null).andExpect(status().isForbidden());
        act(get(actions),DESK,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(4))
            .andExpect(jsonPath("$.canApprove").value(true)).andExpect(jsonPath("$.canDecline").value(true))
            .andExpect(jsonPath("$.canRelease").value(false)).andExpect(jsonPath("$.canWithdraw").value(false));
        act(get(actions.replace(CEDAR.toString(),WILLOW.toString())),DESK,null).andExpect(status().isNotFound());
        execute("insert into role_permission(school_id,role_id,permission) select school_id,id,'recognition.records.read' from school_role "+
            "where school_id='"+CEDAR+"' and label='"+AUTHOR+"'");
        act(get(actions),AUTHOR,null).andExpect(status().isOk()).andExpect(jsonPath("$.canApprove").value(false))
            .andExpect(jsonPath("$.canDecline").value(false));
        act(get(family),LEARNER,null).andExpect(status().isNotFound());
        act(get(child),GUARD,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        act(get(exact),REVIEWER,null).andExpect(status().isForbidden());
        act(get(exact),READER,null).andExpect(status().isOk()).andExpect(jsonPath("$.classLabel").value("Synthetic class"))
            .andExpect(jsonPath("$.recordedOn").value(today.toString())).andExpect(jsonPath("$.authorSubject").doesNotExist());
        act(get(exact.replace(STUDENT.toString(),OTHER.toString())),READER,null).andExpect(status().isNotFound());
        act(put(state),AUTHOR,move("APPROVED",0)).andExpect(status().isConflict());
        act(put(state),PUBLISHER,move("RELEASED",0)).andExpect(status().isConflict());
        act(put(state),READER,move("APPROVED",0)).andExpect(status().isForbidden());
        changePlacement(MOVED);
        act(get(actions),DESK,null).andExpect(status().isOk()).andExpect(jsonPath("$.canApprove").value(false));
        act(get(context),AUTHOR,null).andExpect(jsonPath("$.placements[0].classLabel").value("Different class"));
        act(put(state),REVIEWER,move("APPROVED",0)).andExpect(status().isConflict());
        changePlacement(CLASS);
        assertThat(race(put(state),REVIEWER,move("APPROVED",0),put(state),PEER,move("APPROVED",0))).containsExactlyInAnyOrder(200,409);
        act(put(state),AUTHOR,move("RELEASED",1)).andExpect(status().isConflict());
        act(put(state),REVIEWER,move("RELEASED",0)).andExpect(status().isConflict()); // stale regardless of which review won
        String publisherSubject=firstReviewer(honour);
        act(get(actions),DESK,null).andExpect(status().isOk()).andExpect(jsonPath("$.canRelease").value(true));
        execute("insert into role_permission(school_id,role_id,permission) select school_id,id,'recognition.records.read' from school_role "+
            "where school_id='"+CEDAR+"' and label='"+publisherSubject+"'");
        act(get(actions),publisherSubject,null).andExpect(status().isOk()).andExpect(jsonPath("$.canRelease").value(false));
        act(put(state),publisherSubject,move("RELEASED",1)).andExpect(status().isConflict());
        act(get(family),LEARNER,null).andExpect(status().isNotFound());
        changePlacement(MOVED);
        act(get(actions),DESK,null).andExpect(jsonPath("$.canRelease").value(false));
        act(put(state),PUBLISHER,move("RELEASED",1)).andExpect(status().isConflict());
        changePlacement(CLASS);
        assertThatThrownBy(()->execute("update school_student_honour set state='RELEASED',title='Tampered',revision=2,publisher_subject='"+
            PUBLISHER+"',released_at=clock_timestamp(),released_on=current_date where school_id='"+CEDAR+"' and id='"+honour+"'"))
            .isInstanceOf(SQLException.class);
        act(put(state),PUBLISHER,move("RELEASED",1)).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(2))
            .andExpect(jsonPath("$.title").doesNotExist()).andExpect(jsonPath("$.length()").value(3));
        var visible=parse(act(get(family),LEARNER,null).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.title").value("Science showcase contribution")).andExpect(jsonPath("$.releasedOn").value(today.toString())));
        var fields=new ArrayList<String>();visible.fieldNames().forEachRemaining(fields::add);
        assertThat(fields).containsExactlyInAnyOrder("id","kind","title","recordedOn","releasedOn");
        assertThat(visible.toString()).doesNotContain(AUTHOR,PUBLISHER,STUDENT.toString(),CLASS.toString());
        act(get(child+"/"+honour),GUARD,null).andExpect(status().isOk());
        act(get(family),OTHER_LEARNER,null).andExpect(status().isNotFound());
        act(get(MINE+"/children/"+OTHER+"/"+honour),GUARD,null).andExpect(status().isNotFound());
        execute("insert into guardian_relationship(school_id,student_id,subject,verified_at) values ('"+CEDAR+"','"+STUDENT+"','"+LATE+"',clock_timestamp())");
        act(get(MINE+"/capabilities"),LATE,null).andExpect(jsonPath("$.canReadLinkedChildren").value(true));
        act(get(child),LATE,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        act(get(child+"/"+honour),LATE,null).andExpect(status().isNotFound());

        String rejected=idOf(act(post(STAFF),AUTHOR,draft(YEAR,"SERVICE","Community contribution")).andExpect(status().isCreated()));
        act(put(STAFF+"/"+rejected+"/state"),REVIEWER,move("DECLINED",0)).andExpect(status().isOk());
        act(put(STAFF+"/"+rejected+"/state"),PUBLISHER,move("RELEASED",1)).andExpect(status().isConflict());
        act(get(MINE+"/"+rejected),LEARNER,null).andExpect(status().isNotFound());
        changePlacement(MOVED); // history is still for that learner, not the class.
        act(get(actions),DESK,null).andExpect(jsonPath("$.canWithdraw").value(true));
        act(get(actions),PUBLISHER,null).andExpect(status().isForbidden());
        act(get(MINE),LEARNER,null).andExpect(status().isOk()).andExpect(jsonPath("$[0].id").value(honour));
        execute("update guardian_relationship set revoked_at=clock_timestamp() where school_id='"+CEDAR+"' and subject='"+GUARD+"'");
        act(get(MINE+"/capabilities"),GUARD,null).andExpect(jsonPath("$.canReadLinkedChildren").value(false));
        act(get(child+"/"+honour),GUARD,null).andExpect(status().isNotFound());
        act(put(state),PUBLISHER,move("WITHDRAWN",1)).andExpect(status().isConflict());
        var withdrawal=race(get(family),LEARNER,null,put(state),PUBLISHER,move("WITHDRAWN",2));
        assertThat(withdrawal.get(0)).isIn(200,404);
        assertThat(withdrawal.get(1)).isEqualTo(200);
        act(get(family),LEARNER,null).andExpect(status().isNotFound());
        act(get(actions),DESK,null).andExpect(jsonPath("$.canWithdraw").value(false));
        act(get(MINE),LEARNER,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        act(put(state),PUBLISHER,move("RELEASED",3)).andExpect(status().isConflict());
        assertThat(count("select count(*) from audit_event where school_id='"+CEDAR+"' and resource_id='"+honour+"'")).isEqualTo(4);
        assertThat(count("select count(*) from audit_event where school_id='"+CEDAR+"' and resource_id='"+honour+"' and target_resource_id is not null")).isZero();
        execute("update student_account set revoked_at=clock_timestamp() where school_id='"+CEDAR+"' and student_id='"+STUDENT+"'");
        act(get(MINE+"/capabilities"),LEARNER,null).andExpect(jsonPath("$.canReadSelf").value(false));
        act(get(MINE),LEARNER,null).andExpect(status().isNotFound());
    }

    @Test
    void separatelyApprovedSportIsReleasedOnceToItsCurrentPrivateAudience()throws Exception{
        UUID school=UUID.randomUUID(), foreign=UUID.randomUUID(), year=UUID.randomUUID(),
            course=UUID.randomUUID(), student=UUID.randomUUID();
        String author="sport-acceptance-author", reviewer="sport-acceptance-reviewer",
            publisher="sport-acceptance-publisher", revoked="sport-acceptance-revoked",
            reader="sport-acceptance-reader", learner="sport-acceptance-learner",
            guardian="sport-acceptance-early-guardian", later="sport-acceptance-late-guardian";
        String moduleOperator="sport-acceptance-module-operator";
        String schoolPath="/api/v1/schools/"+school, mine=schoolPath+"/my-recognition",
            staff=schoolPath+"/students/"+student+"/recognition", title="Relay teamwork recognition";
        LocalDate day=LocalDate.now(java.time.ZoneOffset.UTC);
        try(var c=db();var sql=c.createStatement()){
            for(UUID tenant:List.of(school,foreign)){
                sql.execute("insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values ('"+tenant+
                    "','recognition-sport-"+tenant+"','Synthetic sports school','#123456','UTC','en-IN',false)");
                sql.execute("insert into school_module_setting(school_id,module_key,enabled,revision) values ('"+tenant+"','recognition',true,1)");
                grant(sql,tenant,publisher,"students.read","recognition.records.read","recognition.publish");
                sql.execute("insert into school_membership(school_id,subject) values ('"+tenant+"','"+guardian+"')");
            }
            grant(sql,school,author,"recognition.draft");
            grant(sql,school,reviewer,"recognition.review","recognition.publish");
            grant(sql,school,revoked,"recognition.records.read","recognition.publish");
            grant(sql,school,reader,"recognition.records.read");
            grant(sql,school,moduleOperator,"schools.modules.manage");
            sql.execute("""
                insert into school_membership(school_id,subject) values ('%1$s','%5$s'),('%1$s','%7$s');
                insert into academic_year(school_id,id,label,starts_on,ends_on) values ('%1$s','%2$s','Synthetic sports year','%8$s','%9$s');
                insert into academic_class(school_id,year_id,id,label,section) values ('%1$s','%2$s','%3$s','Synthetic sports class','A');
                insert into student(school_id,id,student_number,display_name) values ('%1$s','%4$s','SPORT-001','Synthetic sport learner');
                insert into student_placement(school_id,year_id,student_id,class_id) values ('%1$s','%2$s','%4$s','%3$s');
                insert into student_account(school_id,student_id,subject,linked_at) values
                    ('%1$s','%4$s','%5$s',clock_timestamp()-interval '2 days');
                insert into guardian_relationship(school_id,student_id,subject,verified_at) values
                    ('%1$s','%4$s','%6$s',clock_timestamp()-interval '1 days');
                """.formatted(school,year,course,student,learner,guardian,later,day.minusDays(20),day.plusDays(20)));
        }
        act(get(schoolPath+"/students"),publisher,null).andExpect(status().isOk())
            .andExpect(jsonPath("$[0].id").value(student.toString()));
        String award=idOf(act(post(staff),author,draft(year,"SPORT",title)).andExpect(status().isCreated())
            .andExpect(jsonPath("$.state").value("DRAFT")).andExpect(jsonPath("$.revision").value(0)));
        String exact=staff+"/"+award, state=exact+"/state", actions=exact+"/actions",
            own=mine+"/"+award, child=mine+"/children/"+student+"/"+award;
        act(put(state),reviewer,move("APPROVED",0)).andExpect(status().isOk())
            .andExpect(jsonPath("$.state").value("APPROVED")).andExpect(jsonPath("$.revision").value(1));
        act(get(own),learner,null).andExpect(status().isNotFound());
        act(get(child),guardian,null).andExpect(status().isNotFound());
        act(get(exact),publisher,null).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.id").value(award)).andExpect(jsonPath("$.kind").value("SPORT"))
            .andExpect(jsonPath("$.title").value(title)).andExpect(jsonPath("$.state").value("APPROVED"))
            .andExpect(jsonPath("$.revision").value(1));
        act(get(actions),publisher,null).andExpect(status().isOk()).andExpect(jsonPath("$.canRelease").value(true));
        act(get(actions),revoked,null).andExpect(status().isOk()).andExpect(jsonPath("$.canRelease").value(true));
        String second=idOf(act(post(staff),author,draft(year,"SPORT","A second approved sport award")).andExpect(status().isCreated()));
        String arts=idOf(act(post(staff),author,draft(year,"ARTS","An approved non-sport award")).andExpect(status().isCreated()));
        act(post(staff),author,draft(year,"SPORT","A sports draft only")).andExpect(status().isCreated());
        act(put(staff+"/"+second+"/state"),reviewer,move("APPROVED",0)).andExpect(status().isOk());
        act(put(staff+"/"+arts+"/state"),reviewer,move("APPROVED",0)).andExpect(status().isOk());
        List<String> ordered=List.of(award,second).stream().sorted().toList();
        String allAudit="select count(*) from audit_event where school_id='"+school+"'";
        long beforeDiscovery=count(allAudit);
        act(get(staff),reader,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(4));
        act(sportDiscovery(staff).param("limit","1"),publisher,null).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.length()").value(1))
            .andExpect(jsonPath("$[0].id").value(ordered.get(0))).andExpect(jsonPath("$[0].kind").value("SPORT"))
            .andExpect(jsonPath("$[0].state").value("APPROVED")).andExpect(jsonPath("$[0].revision").value(1))
            .andExpect(jsonPath("$[0].authorSubject").doesNotExist());
        act(sportDiscovery(staff).param("limit","1").param("after",ordered.get(0)),publisher,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].id").value(ordered.get(1)));
        act(sportDiscovery(staff).param("after",ordered.get(1)),publisher,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.length()").value(0));
        act(sportDiscovery(staff),reader,null).andExpect(status().isForbidden());
        act(sportDiscovery(staff),reviewer,null).andExpect(status().isForbidden());
        act(sportDiscovery(staff.replace(school.toString(),foreign.toString())),publisher,null).andExpect(status().isNotFound());
        act(get(staff).param("view","approved-sports","approved-sports"),publisher,null).andExpect(status().isBadRequest());
        act(get(staff).param("view","SPORT"),publisher,null).andExpect(status().isBadRequest());
        assertThat(count(allAudit)).isEqualTo(beforeDiscovery);
        execute("delete from role_permission where school_id='"+school+"' and permission='recognition.publish' and role_id in "+
            "(select id from school_role where school_id='"+school+"' and label='"+revoked+"')");
        act(sportDiscovery(staff),revoked,null).andExpect(status().isForbidden());
        act(put(state),revoked,move("RELEASED",1)).andExpect(status().isForbidden());
        act(put(state),reader,move("RELEASED",1)).andExpect(status().isForbidden());
        act(put(state),reviewer,move("RELEASED",1)).andExpect(status().isConflict());
        act(put(state),publisher,move("RELEASED",0)).andExpect(status().isConflict());
        act(put(state.replace(school.toString(),foreign.toString())),publisher,move("RELEASED",1))
            .andExpect(status().isNotFound());
        String releaseAudit="select count(*) from audit_event where school_id='"+school+
            "' and resource_id='"+award+"' and action='recognition.record.released'";
        assertThat(count(releaseAudit)).isZero();
        act(put(state),publisher,move("RELEASED",1)).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.length()").value(3))
            .andExpect(jsonPath("$.id").value(award)).andExpect(jsonPath("$.state").value("RELEASED"))
            .andExpect(jsonPath("$.revision").value(2));
        act(put(state),publisher,move("RELEASED",1)).andExpect(status().isConflict());
        act(sportDiscovery(staff),publisher,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1))
            .andExpect(jsonPath("$[0].id").value(second));
        act(get(own),learner,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(5))
            .andExpect(jsonPath("$.id").value(award)).andExpect(jsonPath("$.kind").value("SPORT"))
            .andExpect(jsonPath("$.title").value(title));
        act(get(child),guardian,null).andExpect(status().isOk()).andExpect(jsonPath("$.id").value(award));
        act(get(child),later,null).andExpect(status().isNotFound()); // no guardian relationship yet
        act(get(child.replace(school.toString(),foreign.toString())),guardian,null).andExpect(status().isNotFound());
        execute("insert into guardian_relationship(school_id,student_id,subject,verified_at) "+
            "select school_id,student_id,'"+later+"',greatest(clock_timestamp(),released_at+interval '1 microsecond') "+
            "from school_student_honour where school_id='"+school+"' and student_id='"+student+"' and id='"+award+"'");
        act(get(mine+"/capabilities"),later,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.canReadLinkedChildren").value(true));
        act(get(child),later,null).andExpect(status().isNotFound()); // verified only after this release
        assertThat(count(releaseAudit)).isEqualTo(1);
        assertThat(count(releaseAudit+" and actor_subject='"+publisher+"'")).isEqualTo(1);

        // SPORT is an individual recognition kind, not a registered team module.
        // A separately authorized module operator still cannot turn on team access.
        String modules=schoolPath+"/modules";
        act(get(modules),moduleOperator,null).andExpect(status().isOk())
            .andExpect(jsonPath("$[?(@.key == 'recognition')].enabled")
                .value(org.hamcrest.Matchers.contains(true)))
            .andExpect(jsonPath("$[?(@.key == 'sports')]").isEmpty());
        act(get(modules),publisher,null).andExpect(status().isForbidden());
        act(get(modules.replace(school.toString(),foreign.toString())),moduleOperator,null)
            .andExpect(status().isForbidden());
        act(put(modules+"/sports"),moduleOperator,"""
            {"enabled":true,"expectedRevision":0}
            """).andExpect(status().isNotFound());
        assertThat(count("select count(*) from school_module_setting where school_id='"+school+
            "' and module_key='sports'")).isZero();
        assertThat(count("select count(*) from audit_event where school_id='"+school+
            "' and action='school.module.sports.enabled'")).isZero();
        act(get(child),moduleOperator,null).andExpect(status().isNotFound());
        act(get(child),guardian,null).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.length()").value(5))
            .andExpect(jsonPath("$.id").value(award)).andExpect(jsonPath("$.kind").value("SPORT"));
        assertThat(count(releaseAudit)).isEqualTo(1);
    }

    private static MockHttpServletRequestBuilder sportDiscovery(String path){
        return get(path).param("view","approved-sports");
    }

    private List<Integer> race(MockHttpServletRequestBuilder x,String a,String input,MockHttpServletRequestBuilder y,String b,String payload)throws Exception{
        var ready=new CountDownLatch(2);var go=new CountDownLatch(1);
        try(var pool=Executors.newFixedThreadPool(2)){
            var one=pool.submit(()->raced(x,a,input,ready,go));var two=pool.submit(()->raced(y,b,payload,ready,go));
            assertThat(ready.await(10,TimeUnit.SECONDS)).isTrue();go.countDown();
            return List.of(one.get(10,TimeUnit.SECONDS),two.get(10,TimeUnit.SECONDS));
        }
    }
    private int raced(MockHttpServletRequestBuilder req,String a,String b,CountDownLatch ready,CountDownLatch go)throws Exception{
        ready.countDown();if(!go.await(10,TimeUnit.SECONDS))throw new AssertionError("Start timeout");
        return act(req,a,b).andReturn().getResponse().getStatus();
    }
    private ResultActions act(MockHttpServletRequestBuilder req,String actor,String body)throws Exception{
        if(body!=null)req.contentType(MediaType.APPLICATION_JSON).content(body);
        return mvc.perform(req.with(jwt().jwt(j->j.subject(actor))));
    }
    private JsonNode parse(ResultActions result)throws Exception{return json.readTree(result.andReturn().getResponse().getContentAsString());}
    private String idOf(ResultActions result)throws Exception{return parse(result).get("id").asText();}
    private static UUID id(long n){return new UUID(0xa710000000004000L,0x8000000000000000L+n);}
    private static String move(String status,long rev){return "{\"state\":\""+status+"\",\"expectedRevision\":"+rev+"}";}
    private static String draft(UUID year,String kind,String title){
        return "{\"academicYearId\":\""+year+"\",\"kind\":\""+kind+"\",\"title\":\""+title+"\"}";
    }
    private static java.sql.Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static void execute(String sql)throws Exception{try(var c=db();var s=c.createStatement()){s.executeUpdate(sql);}}
    private static long count(String sql)throws Exception{
        try(var c=db();var s=c.createStatement();var r=s.executeQuery(sql)){if(!r.next())throw new AssertionError("No count");return r.getLong(1);}
    }
    private static String firstReviewer(String record)throws Exception{
        try(var c=db();var s=c.createStatement();var r=s.executeQuery("select reviewer_subject from school_student_honour where school_id='"+CEDAR+"' and id='"+record+"'")){
            if(!r.next())throw new AssertionError("No review");return r.getString(1);
        }
    }
    private static void changePlacement(UUID cls)throws Exception{
        execute("update student_placement set class_id='"+cls+"' where school_id='"+CEDAR+"' and year_id='"+YEAR+"' and student_id='"+STUDENT+"'");
    }
    private static void learner(java.sql.Statement s,UUID student,String actor,int n)throws Exception{
        s.execute("insert into student(school_id,id,student_number,display_name) values ('"+CEDAR+"','"+student+"','HONOUR-"+n+"','Synthetic learner')");
        s.execute("insert into student_placement(school_id,year_id,student_id,class_id) values ('"+CEDAR+"','"+YEAR+"','"+student+"','"+CLASS+"')");
        s.execute("insert into student_account(school_id,student_id,subject,linked_at) values ('"+CEDAR+"','"+student+"','"+actor+"',clock_timestamp()-interval '2 days')");
    }
    private static void grant(java.sql.Statement s,UUID school,String actor,String... permissions)throws Exception{
        UUID role=UUID.randomUUID();
        s.execute("insert into school_membership(school_id,subject) values ('"+school+"','"+actor+"')");
        s.execute("insert into school_role(school_id,id,label) values ('"+school+"','"+role+"','"+actor+"')");
        s.execute("insert into membership_role values ('"+school+"','"+actor+"','"+role+"')");
        for(String p:permissions)s.execute("insert into role_permission values ('"+school+"','"+role+"','"+p+"')");
    }
}
