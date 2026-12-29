package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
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
@Import(RecognitionReviewCurrentAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class RecognitionReviewCurrentAuthorityTest {
    private static final UUID YEAR=id(1),CLASS=id(2),OTHER_CLASS=id(3),STUDENT=id(4);
    private static final String AUTHOR="synth-recognition-review-author",REVIEWER="synth-recognition-review-reviewer";
    private static final String TITLE="Synthetic private positive recognition";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;

    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic identities only");};}
    }

    record Fixture(UUID school,UUID reviewerRole,UUID record){
        String root(){return "/api/v1/schools/"+school+"/students/"+STUDENT+"/recognition";}
        String exact(){return root()+"/"+record;}
    }

    @Test void independentReviewerReceiptAndActorSeparationRemainExact()throws Exception{
        for(String target:List.of("APPROVED","DECLINED")){
            var f=fixture(true);var foreign=fixture(true);var beforeForeign=snapshot(foreign);
            actions(f,REVIEWER).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.length()").value(4)).andExpect(jsonPath("$.canApprove").value(true))
                .andExpect(jsonPath("$.canDecline").value(true)).andExpect(jsonPath("$.canRelease").value(false))
                .andExpect(jsonPath("$.canWithdraw").value(false));
            change(f,AUTHOR,target).andExpect(status().isConflict());
            mvc.perform(get(f.exact().replace(f.school().toString(),foreign.school().toString())+"/actions")
                .with(jwt().jwt(j->j.subject(REVIEWER)))).andExpect(status().isNotFound());
            change(f,REVIEWER,target).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.length()").value(3)).andExpect(jsonPath("$.id").value(f.record().toString()))
                .andExpect(jsonPath("$.state").value(target)).andExpect(jsonPath("$.revision").value(1));
            change(f,REVIEWER,target).andExpect(status().isConflict());
            try(var c=db()){
                assertThat(count(c,"select count(*) from school_student_honour where school_id=? and id=? and state=? and revision=1 and reviewer_subject=?",
                    f.school(),f.record(),target,REVIEWER)).isOne();
                assertThat(count(c,"select count(*) from audit_event where school_id=? and resource_id=? and actor_subject=? and action=?",
                    f.school(),f.record(),REVIEWER,"recognition.record."+target.toLowerCase(java.util.Locale.ROOT))).isOne();
            }
            assertThat(snapshot(foreign)).isEqualTo(beforeForeign);
        }
    }

    @Test void realActionPlacementWaitRechecksReviewReadAndCurrentPlacement()throws Exception{
        for(String mode:List.of("review","read","both","placement","module","membership")){
            var f=fixture(true);var foreign=fixture(true);var before=snapshot(f);var peerBefore=snapshot(foreign);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                exec(blocker,"lock table student_placement in access exclusive mode");
                var pending=pool.submit(()->actions(f,REVIEWER).andReturn().getResponse());
                try{
                    await(observer,pid,pending,"from student_placement p");
                    switch(mode){
                        case "review"->remove(blocker,f,"recognition.review");
                        case "read"->remove(blocker,f,"recognition.records.read");
                        case "both"->{remove(blocker,f,"recognition.records.read");remove(blocker,f,"recognition.review");}
                        case "placement"->move(blocker,f);
                        case "module"->exec(blocker,"update school_module_setting set enabled=false where school_id=? and module_key='recognition'",f.school());
                        case "membership"->exec(blocker,"update school_membership set active=false where school_id=? and subject=?",f.school(),REVIEWER);
                        default->throw new AssertionError();
                    }
                    blocker.commit();
                }finally{blocker.rollback();}
                var reply=pending.get(30,TimeUnit.SECONDS);
                if(mode.equals("review")||mode.equals("placement")){
                    assertThat(reply.getStatus()).as(mode).isEqualTo(200);
                    var body=json.readTree(reply.getContentAsByteArray());
                    assertThat(body.size()).isEqualTo(4);
                    for(String key:List.of("canApprove","canDecline","canRelease","canWithdraw"))assertThat(body.get(key).asBoolean()).as(key).isFalse();
                }else{
                    assertThat(reply.getStatus()).as(mode).isEqualTo(403);
                    assertThat(reply.getContentAsString()).doesNotContain("canApprove","canDecline",TITLE);
                }
                assertThat(reply.getHeader("Cache-Control")).contains("no-store");
            }
            assertThat(snapshot(f)).isEqualTo(before);assertThat(snapshot(foreign)).isEqualTo(peerBefore);
        }
    }

    @Test void lateReviewGrantDoesNotUpgradePublisherActionRead()throws Exception{
        var f=fixture(false);var before=snapshot(f);
        try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
            exec(blocker,"lock table school_student_honour in access exclusive mode");
            var pending=pool.submit(()->actions(f,REVIEWER).andReturn().getResponse());
            try{
                await(observer,pid,pending,"from school_student_honour");
                exec(blocker,"insert into role_permission(school_id,role_id,permission) values (?,?,'recognition.review')",f.school(),f.reviewerRole());
                blocker.commit();
            }finally{blocker.rollback();}
            var reply=pending.get(30,TimeUnit.SECONDS);assertThat(reply.getStatus()).isEqualTo(200);
            var body=json.readTree(reply.getContentAsByteArray());assertThat(body.size()).isEqualTo(4);
            assertThat(body.get("canApprove").asBoolean()).isFalse();assertThat(body.get("canDecline").asBoolean()).isFalse();
        }
        actions(f,REVIEWER).andExpect(status().isOk()).andExpect(jsonPath("$.canApprove").value(true));
        assertThat(snapshot(f)).isEqualTo(before);
    }

    @Test void reviewAuditWaitRollsBackRoleMembershipModuleOrPlacementLoss()throws Exception{
        for(String mode:List.of("review","membership","module","placement")){
            var f=fixture(true);var foreign=fixture(true);var before=snapshot(f);var peerBefore=snapshot(foreign);
            String target=mode.equals("placement")?"DECLINED":"APPROVED";
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                exec(blocker,"lock table audit_event in access exclusive mode");
                var pending=pool.submit(()->change(f,REVIEWER,target).andReturn().getResponse());
                try{
                    await(observer,pid,pending,"insert into audit_event");
                    // These owner-only changes bypass normal coordinating locks,
                    // then the review transaction must notice them and roll back.
                    switch(mode){
                        case "review"->remove(blocker,f,"recognition.review");
                        case "membership"->exec(blocker,"update school_membership set active=false where school_id=? and subject=?",f.school(),REVIEWER);
                        case "module"->exec(blocker,"update school_module_setting set enabled=false where school_id=? and module_key='recognition'",f.school());
                        case "placement"->move(blocker,f);
                        default->throw new AssertionError();
                    }
                    blocker.commit();
                }finally{blocker.rollback();}
                var result=pending.get(30,TimeUnit.SECONDS);
                assertThat(result.getStatus()).as(mode).isEqualTo(mode.equals("placement")?409:403);
                assertThat(result.getHeader("Cache-Control")).contains("no-store");
                assertThat(result.getContentAsString()).doesNotContain(TITLE,"\"state\":\""+target+"\"");
            }
            assertThat(snapshot(f)).isEqualTo(before);assertThat(snapshot(foreign)).isEqualTo(peerBefore);
            try(var c=db()){
                assertThat(count(c,"select count(*) from school_student_honour where school_id=? and id=? and revision=0 and state='DRAFT' and reviewer_subject is null",
                    f.school(),f.record())).isOne();
                assertThat(count(c,"select count(*) from audit_event where school_id=? and resource_id=? and action in ('recognition.record.approved','recognition.record.declined')",
                    f.school(),f.record())).isZero();
            }
        }
    }

    @Test void draftOnlyAuthorityKeepsExactReceiptAndIndependentReadGrant()throws Exception{
        var f=fixture(true);var foreign=fixture(true);var peerBefore=snapshot(foreign);
        try(var c=db()){
            exec(c,"delete from role_permission where school_id=? and role_id in (select role_id from membership_role where school_id=? and subject=?) and permission in ('recognition.records.read','recognition.review')",f.school(),f.school(),AUTHOR);
        }
        mvc.perform(get(f.root()+"/draft-context").with(jwt().jwt(j->j.subject(AUTHOR))))
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.placements.length()").value(1)).andExpect(jsonPath("$.placements[0].academicYearId").value(YEAR.toString()));
        var reply=draft(f).andExpect(status().isCreated()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.length()").value(3)).andExpect(jsonPath("$.state").value("DRAFT"))
            .andExpect(jsonPath("$.revision").value(0)).andReturn().getResponse();
        UUID record=UUID.fromString(json.readTree(reply.getContentAsByteArray()).get("id").asText());
        assertThat(record.version()).isEqualTo(4);
        mvc.perform(get(f.root()+"/"+record).with(jwt().jwt(j->j.subject(AUTHOR))))
            .andExpect(status().isForbidden());
        try(var c=db()){
            assertThat(count(c,"select count(*) from school_student_honour where school_id=? and student_id=? and id=? and author_subject=? and academic_year_id=? and class_id=? and state='DRAFT' and revision=0 and released_on is null",
                f.school(),STUDENT,record,AUTHOR,YEAR,CLASS)).isOne();
            assertThat(count(c,"select count(*) from audit_event where school_id=? and resource_id=? and actor_subject=? and action='recognition.record.drafted'",
                f.school(),record,AUTHOR)).isOne();
        }
        assertThat(snapshot(foreign)).isEqualTo(peerBefore);
    }

    @Test void draftAuditCompletionRetainsOnlyCurrentDraftAuthorityAndPlacement()throws Exception{
        for(String mode:List.of("draft","membership","module","placement")){
            var f=fixture(true);var foreign=fixture(true);var before=snapshot(f);var peerBefore=snapshot(foreign);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                exec(blocker,"lock table audit_event in access exclusive mode");
                var pending=pool.submit(()->draft(f).andReturn().getResponse());
                try{
                    await(observer,pid,pending,"insert into audit_event");
                    switch(mode){
                        case "draft"->exec(blocker,"delete from role_permission where school_id=? and role_id in (select role_id from membership_role where school_id=? and subject=?) and permission='recognition.draft'",f.school(),f.school(),AUTHOR);
                        case "membership"->exec(blocker,"update school_membership set active=false where school_id=? and subject=?",f.school(),AUTHOR);
                        case "module"->exec(blocker,"update school_module_setting set enabled=false where school_id=? and module_key='recognition'",f.school());
                        case "placement"->move(blocker,f);
                        default->throw new AssertionError();
                    }
                    blocker.commit();
                }finally{blocker.rollback();}
                var reply=pending.get(30,TimeUnit.SECONDS);
                assertThat(reply.getStatus()).as(mode).isEqualTo(mode.equals("placement")?409:403);
                assertThat(reply.getHeader("Cache-Control")).contains("no-store");
                assertThat(reply.getContentAsString()).doesNotContain(TITLE,"\"state\":\"DRAFT\"");
            }
            assertThat(snapshot(f)).as(mode).isEqualTo(before);
            assertThat(snapshot(foreign)).isEqualTo(peerBefore);
        }
    }

    private ResultActions draft(Fixture f)throws Exception{
        return mvc.perform(post(f.root()).with(jwt().jwt(j->j.subject(AUTHOR))).contentType(MediaType.APPLICATION_JSON)
            .content("{\"academicYearId\":\""+YEAR+"\",\"kind\":\"ACADEMIC\",\"title\":\""+TITLE+"\"}"));
    }

    @Test void reviewedDraftRetainsIndependentAuthorityAndExactOpaquePlacement()throws Exception{
        var f=fixture(true);var foreign=fixture(true);var before=snapshot(f);var peer=snapshot(foreign);
        try(var c=db()){
            exec(c,"delete from role_permission where school_id=? and role_id in (select role_id from membership_role where school_id=? and subject=?) and permission in ('recognition.records.read','recognition.review')",f.school(),f.school(),AUTHOR);
        }
        var input=json.createObjectNode().put("academicYearId",YEAR.toString()).put("kind","ARTS").put("title","Synthetic reviewed achievement");
        var review=reviewed(f,"review",input).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.length()").value(8)).andExpect(jsonPath("$.academicYearLabel").value("Synthetic year"))
            .andExpect(jsonPath("$.classLabel").value("Synthetic class")).andExpect(jsonPath("$.section").value("A"))
            .andExpect(jsonPath("$.classId").doesNotExist()).andExpect(jsonPath("$.studentId").doesNotExist())
            .andExpect(jsonPath("$.kind").value("ARTS")).andExpect(jsonPath("$.title").value("Synthetic reviewed achievement"))
            .andReturn().getResponse();
        assertThat(snapshot(f)).isEqualTo(before);
        var proof=json.readTree(review.getContentAsByteArray());var operation=proof.get("operationId").asText();
        assertThat(UUID.fromString(operation).version()).isEqualTo(4);
        input.put("operationId",operation).put("expectedFingerprint",proof.get("expectedFingerprint").asText());
        var response=reviewed(f,"confirm",input).andExpect(status().isCreated()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.length()").value(5)).andExpect(jsonPath("$.state").value("DRAFT"))
            .andExpect(jsonPath("$.revision").value(0)).andExpect(jsonPath("$.operationId").value(operation))
            .andExpect(jsonPath("$.intentFingerprint").value(proof.get("expectedFingerprint").asText())).andReturn().getResponse();
        UUID record=UUID.fromString(json.readTree(response.getContentAsByteArray()).get("id").asText());
        assertThat(record.version()).isEqualTo(8);
        try(var c=db()){
            assertThat(count(c,"select count(*) from school_student_honour where school_id=? and student_id=? and id=? and academic_year_id=? and class_id=? and author_subject=? and recorded_on=? and state='DRAFT' and revision=0 and kind='ARTS' and title='Synthetic reviewed achievement'",
                f.school(),STUDENT,record,YEAR,CLASS,AUTHOR,java.time.LocalDate.parse(proof.get("schoolDay").asText()))).isOne();
            assertThat(count(c,"select count(*) from audit_event where school_id=? and resource_id=? and actor_subject=? and action='recognition.record.drafted'",f.school(),record,AUTHOR)).isOne();
        }
        var saved=snapshot(f);
        reviewed(f,"confirm",input).andExpect(status().isConflict());
        reviewed(foreign,"confirm",input).andExpect(status().isConflict());
        mvc.perform(get(f.root()+"/"+record).with(jwt().jwt(j->j.subject(AUTHOR)))).andExpect(status().isForbidden());
        assertThat(snapshot(f)).isEqualTo(saved);assertThat(snapshot(foreign)).isEqualTo(peer);
    }

    @Test void reviewedDraftRefusesStaleContextAndUnconfirmedInputsWithoutWriting()throws Exception{
        var f=fixture(true);var before=snapshot(f);
        var input=json.createObjectNode().put("academicYearId",YEAR.toString()).put("kind","ARTS").put("title","Synthetic reviewed achievement");
        reviewed(f,"confirm",input).andExpect(status().isBadRequest());
        var reply=reviewed(f,"review",input).andExpect(status().isOk()).andReturn().getResponse();
        var proof=json.readTree(reply.getContentAsByteArray());
        input.put("operationId",proof.get("operationId").asText()).put("expectedFingerprint",proof.get("expectedFingerprint").asText());
        reviewed(f,"review",input).andExpect(status().isBadRequest());
        var changed=input.deepCopy().put("title","Changed synthetic title");
        reviewed(f,"confirm",changed).andExpect(status().isConflict());
        var extra=input.deepCopy().put("classId",CLASS.toString());
        reviewed(f,"confirm",extra).andExpect(status().isBadRequest());
        try(var c=db()){move(c,f);}
        reviewed(f,"confirm",input).andExpect(status().isConflict());
        assertThat(snapshot(f)).isEqualTo(before);
    }

    @Test void reviewedDraftCurrentDraftGrantRequiredAtReviewAndConfirm()throws Exception{
        var f=fixture(true);var before=snapshot(f);
        var input=json.createObjectNode().put("academicYearId",YEAR.toString()).put("kind","ARTS").put("title","Synthetic reviewed achievement");
        var reply=reviewed(f,"review",input).andExpect(status().isOk()).andReturn().getResponse();
        var proof=json.readTree(reply.getContentAsByteArray());
        try(var c=db()){
            exec(c,"delete from role_permission where school_id=? and role_id in (select role_id from membership_role where school_id=? and subject=?) and permission='recognition.draft'",f.school(),f.school(),AUTHOR);
        }
        reviewed(f,"review",input).andExpect(status().isForbidden());
        input.put("operationId",proof.get("operationId").asText()).put("expectedFingerprint",proof.get("expectedFingerprint").asText());
        reviewed(f,"confirm",input).andExpect(status().isForbidden());
        assertThat(snapshot(f)).isEqualTo(before);
    }

    private ResultActions reviewed(Fixture f,String action,com.fasterxml.jackson.databind.JsonNode input)throws Exception{
        return mvc.perform(post(f.root()+"/reviewed-draft/"+action).with(jwt().jwt(j->j.subject(AUTHOR)))
            .contentType(MediaType.APPLICATION_JSON).content(json.writeValueAsString(input)));
    }

    private Fixture fixture(boolean review)throws Exception{
        UUID school=UUID.randomUUID(),authorRole=UUID.randomUUID(),reviewerRole=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic school','#164E63','UTC','en-IN',false)",school,"synth-recognition-review-"+school);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'recognition',true,1)",school);
            exec(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',current_date-4,current_date+14)",school,YEAR);
            exec(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A'),(?,?,?,'Synthetic class','B')",school,YEAR,CLASS,school,YEAR,OTHER_CLASS);
            exec(c,"insert into student(school_id,id,student_number,display_name) values (?,?,'SYN-REC-REVIEW','Synthetic learner')",school,STUDENT);
            exec(c,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,YEAR,STUDENT,CLASS);
            exec(c,"insert into school_membership(school_id,subject) values (?,?),(?,?)",school,AUTHOR,school,REVIEWER);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic author'),(?,?,'Synthetic reviewer')",school,authorRole,school,reviewerRole);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?),(?,?,?)",school,AUTHOR,authorRole,school,REVIEWER,reviewerRole);
            for(String p:List.of("recognition.draft","recognition.review","recognition.records.read"))
                exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,authorRole,p);
            for(String p:List.of("recognition.records.read","recognition.publish"))
                exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,reviewerRole,p);
            if(review)exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'recognition.review')",school,reviewerRole);
            c.commit();
        }
        String path="/api/v1/schools/"+school+"/students/"+STUDENT+"/recognition";
        var response=mvc.perform(post(path).with(jwt().jwt(j->j.subject(AUTHOR))).contentType(MediaType.APPLICATION_JSON)
            .content("{\"academicYearId\":\""+YEAR+"\",\"kind\":\"ACADEMIC\",\"title\":\""+TITLE+"\"}"))
            .andExpect(status().isCreated()).andReturn().getResponse();
        return new Fixture(school,reviewerRole,UUID.fromString(json.readTree(response.getContentAsByteArray()).get("id").asText()));
    }
    private ResultActions actions(Fixture f,String actor)throws Exception{
        return mvc.perform(get(f.exact()+"/actions").with(jwt().jwt(j->j.subject(actor))));
    }
    private ResultActions change(Fixture f,String actor,String target)throws Exception{
        return mvc.perform(put(f.exact()+"/state").with(jwt().jwt(j->j.subject(actor)))
            .contentType(MediaType.APPLICATION_JSON).content("{\"state\":\""+target+"\",\"expectedRevision\":0}"));
    }
    private static void remove(Connection c,Fixture f,String permission)throws Exception{
        exec(c,"delete from role_permission where school_id=? and role_id=? and permission=?",f.school(),f.reviewerRole(),permission);
    }
    private static void move(Connection c,Fixture f)throws Exception{
        exec(c,"update student_placement set class_id=? where school_id=? and year_id=? and student_id=?",OTHER_CLASS,f.school(),YEAR,STUDENT);
    }
    private static List<String> snapshot(Fixture f)throws Exception{
        try(var c=db()){
            var result=new ArrayList<String>();
            for(String table:List.of("school_student_honour","audit_event")){
                try(var p=c.prepareStatement("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                    p.setObject(1,f.school());try(var r=p.executeQuery()){r.next();result.add(r.getString(1));}
                }
            }
            return List.copyOf(result);
        }
    }
    private static void await(Connection observer,long blocker,Future<?> pending,String query)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(observer,"select count(*) from pg_stat_activity where datname=current_database() and usename='edu_app' and wait_event_type='Lock' and cast(? as integer)=any(pg_blocking_pids(pid)) and query ilike ?",blocker,"%"+query+"%")==0){
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected recognition review wait");
            Thread.sleep(50);exec(observer,"select pg_stat_clear_snapshot()");
        }
    }
    private static Connection db()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static void exec(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static long count(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var r=p.executeQuery()){r.next();return r.getLong(1);}}
    }
    private static UUID id(int n){return UUID.fromString("a82f0000-0000-4000-8000-%012d".formatted(n));}
}
