package com.eduverse;

import java.sql.Connection;
import java.sql.DriverManager;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.autoconfigure.web.servlet.MockMvcPrint;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Import;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc(print=MockMvcPrint.NONE,printOnlyOnFailure=false)
@Import(StaffSurveyTransitionAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class StaffSurveyTransitionAuthorityTest {
    private static final UUID SURVEY=UUID.fromString("a1780000-8f27-4018-8000-000000000001");
    private static final UUID UNKNOWN=UUID.fromString("a1780000-8f27-4018-8000-000000000002");
    private static final String MANAGER="synthetic-survey-transition-manager",PEER="synthetic-survey-transition-peer",
        READER="synthetic-survey-transition-reader",VOTER="synthetic-survey-transition-voter";
    private static final String TITLE="Synthetic team workflow";
    private static final String DEFINITION="""
        [{"prompt":"Choose a team process","choices":["Written","Meeting"]}]
        """;
    @Autowired MockMvc mvc;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic survey transition identities only");};}
    }
    record Fixture(UUID school,UUID role,String manager,boolean open){
        String path(UUID survey){return "/api/v1/schools/"+school+"/staff-surveys/"+survey+"/state";}
    }

    @Test void existingTransitionsReceiptAuditAndConfidentialBallotHistoryRemainExact()throws Exception{
        var f=fixture(MANAGER,false);var peer=fixture(PEER,true);var peerBefore=stored(peer);
        change(f,SURVEY,MANAGER,"OPEN",0).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.length()").value(3))
            .andExpect(jsonPath("$.id").value(SURVEY.toString())).andExpect(jsonPath("$.state").value("OPEN"))
            .andExpect(jsonPath("$.revision").value(1));
        ballot(f);
        var ballots=rows(f,"school_staff_survey_ballot");
        var before=stored(f);
        change(f,SURVEY,MANAGER,"OPEN",1).andExpect(status().isConflict());
        change(f,SURVEY,MANAGER,"CLOSED",0).andExpect(status().isConflict());
        change(f,UNKNOWN,MANAGER,"CLOSED",1).andExpect(status().isNotFound());
        change(f,SURVEY,READER,"CLOSED",1).andExpect(status().isForbidden());
        change(peer,SURVEY,MANAGER,"CLOSED",1).andExpect(status().isForbidden());
        assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        change(f,SURVEY,MANAGER,"CLOSED",1).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.length()").value(3))
            .andExpect(jsonPath("$.id").value(SURVEY.toString())).andExpect(jsonPath("$.state").value("CLOSED"))
            .andExpect(jsonPath("$.revision").value(2));
        try(var c=owner()){
            assertThat(count(c,"select count(*) from school_staff_survey where school_id=? and id=? and title=? and definition=cast(? as jsonb) and state='CLOSED' and revision=2",f.school(),SURVEY,TITLE,DEFINITION)).isEqualTo(1);
            for(String action:List.of("survey.published","survey.closed")){
                assertThat(count(c,"select count(*) from audit_event where school_id=? and resource_id=? and actor_subject=? and action=?",f.school(),SURVEY,MANAGER,action)).isEqualTo(1);
            }
            assertThat(count(c,"select count(*) from audit_event where school_id=? and actor_subject=?",f.school(),VOTER)).isZero();
        }
        assertThat(rows(f,"school_staff_survey_ballot")).isEqualTo(ballots);
        assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    @Test void exactRowWaitLateManageRevocationDeniesPublicationAndClosure()throws Exception{
        for(boolean open:List.of(false,true)){
            var f=fixture(MANAGER,open);var peer=fixture(PEER,open);var before=stored(f);var peerBefore=stored(peer);
            try(var blocker=owner();var observer=owner();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                execute(blocker,"select 1 from school_staff_survey where school_id=? and id=? for update",f.school(),SURVEY);
                var pending=pool.submit(()->change(f,SURVEY,MANAGER,open?"CLOSED":"OPEN",open?1:0)
                    .andReturn().getResponse().getStatus());
                try {
                    await(observer,pid,"%from school_staff_survey%for update%",pending);
                    revoke(f,"manage");
                }finally{blocker.rollback();}
                assertThat(pending.get(30,TimeUnit.SECONDS)).isEqualTo(403);
            }
            assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        }
    }

    @Test void actualAuditWaitAfterStateUpdateRollsBackPublicationAndClosureOnLateAuthorityLoss()throws Exception{
        for(String loss:List.of("manage","member","school")){
            for(boolean open:List.of(false,true)){
                var f=fixture(MANAGER,open);var peer=fixture(PEER,open);var before=stored(f);var peerBefore=stored(peer);
                try(var blocker=owner();var observer=owner();var pool=Executors.newSingleThreadExecutor()){
                    blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                    execute(blocker,"lock table audit_event in access exclusive mode");
                    var pending=pool.submit(()->change(f,SURVEY,MANAGER,open?"CLOSED":"OPEN",open?1:0)
                        .andReturn().getResponse().getStatus());
                    try {
                        await(observer,pid,"%insert into audit_event%",pending);
                        revoke(f,loss);
                    }finally{blocker.rollback();}
                    assertThat(pending.get(30,TimeUnit.SECONDS)).isEqualTo(403);
                }
                assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
            }
        }
    }

    @Test void missingExactSurveyWaitRejectsRevokedAuthorityAndDisabledModuleRemainsUnavailable()throws Exception{
        var f=fixture(MANAGER,false);var before=stored(f);
        try(var blocker=owner();var observer=owner();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
            execute(blocker,"lock table school_staff_survey in access exclusive mode");
            var pending=pool.submit(()->change(f,UNKNOWN,MANAGER,"OPEN",0).andReturn().getResponse().getStatus());
            try{
                await(observer,pid,"%from school_staff_survey%for update%",pending);
                revoke(f,"manage");
            }finally{blocker.rollback();}
            assertThat(pending.get(30,TimeUnit.SECONDS)).isEqualTo(403);
        }
        assertThat(stored(f)).isEqualTo(before);
        var disabled=fixture(MANAGER,false);
        try(var c=owner()){
            execute(c,"update school_module_setting set enabled=false,revision=revision+1 where school_id=? and module_key='surveys'",disabled.school());
        }
        var prior=stored(disabled);
        change(disabled,SURVEY,MANAGER,"OPEN",0).andExpect(status().isForbidden());
        assertThat(stored(disabled)).isEqualTo(prior);
    }

    @Test void deniedManagerDoesNotQueueBehindModuleWriterAndLateModuleWaitLossDeniesBothRoutes()throws Exception{
        var denied=fixture(MANAGER,false);var deniedBefore=stored(denied);
        try(var blocker=owner();var pool=Executors.newFixedThreadPool(2)){
            blocker.setAutoCommit(false);
            moduleExclusive(blocker,denied.school());
            var write=pool.submit(()->change(denied,SURVEY,READER,"OPEN",0).andReturn().getResponse().getStatus());
            var read=pool.submit(()->author(denied,SURVEY,READER).andReturn().getResponse().getStatus());
            try {
                assertThat(write.get(10,TimeUnit.SECONDS)).isEqualTo(403);
                assertThat(read.get(10,TimeUnit.SECONDS)).isEqualTo(403);
            }finally{blocker.rollback();}
        }
        assertThat(stored(denied)).isEqualTo(deniedBefore);
        for(boolean write:List.of(false,true)){
            for(String loss:List.of("manage","module")){
                var f=fixture(MANAGER,false);var before=stored(f);
                try(var blocker=owner();var observer=owner();var pool=Executors.newSingleThreadExecutor()){
                    blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                    moduleExclusive(blocker,f.school());
                    var pending=pool.submit(()->(write?change(f,SURVEY,MANAGER,"OPEN",0):author(f,SURVEY,MANAGER))
                        .andReturn().getResponse().getStatus());
                    try{
                        await(observer,pid,"%pg_advisory_xact_lock_shared%module_lock%",pending);
                        if(loss.equals("module")){
                            // Fixture changes the setting under the very same exclusive key.
                            execute(blocker,"update school_module_setting set enabled=false,revision=revision+1 where school_id=? and module_key='surveys'",f.school());
                            blocker.commit();
                        }else revoke(f,loss);
                    }finally{blocker.rollback();}
                    assertThat(pending.get(30,TimeUnit.SECONDS)).isEqualTo(403);
                }
                assertThat(stored(f)).isEqualTo(before);
            }
        }
    }

    @Test void exactAuthorReadAndMissingLookupWaitReproveCurrentManagerWithoutChangingRows()throws Exception{
        var current=fixture(MANAGER,false);var snapshot=stored(current);
        author(current,SURVEY,MANAGER).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.length()").value(5))
            .andExpect(jsonPath("$.id").value(SURVEY.toString())).andExpect(jsonPath("$.title").value(TITLE))
            .andExpect(jsonPath("$.state").value("DRAFT")).andExpect(jsonPath("$.revision").value(0))
            .andExpect(jsonPath("$.questions[0].prompt").value("Choose a team process"))
            .andExpect(jsonPath("$.questions[0].choices[0]").value("Written"));
        author(current,UNKNOWN,MANAGER).andExpect(status().isNotFound());
        assertThat(stored(current)).isEqualTo(snapshot);
        for(boolean missing:List.of(false,true)){
            var f=fixture(MANAGER,false);var peer=fixture(PEER,false);var before=stored(f);var peerBefore=stored(peer);
            try(var blocker=owner();var observer=owner();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                if(missing)execute(blocker,"lock table school_staff_survey in access exclusive mode");
                else execute(blocker,"select 1 from school_staff_survey where school_id=? and id=? for update",f.school(),SURVEY);
                var pending=pool.submit(()->author(f,missing?UNKNOWN:SURVEY,MANAGER).andReturn().getResponse().getStatus());
                try{
                    await(observer,pid,"%from school_staff_survey%for share%",pending);
                    revoke(f,missing?"member":"manage");
                }finally{blocker.rollback();}
                assertThat(pending.get(30,TimeUnit.SECONDS)).isEqualTo(403);
            }
            assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        }
    }

    @Test void managerListPreservesExactKeysetPageShapeAndSchoolScope()throws Exception{
        var f=fixture(MANAGER,false);var peer=fixture(PEER,true);
        try(var c=owner()){
            execute(c,"insert into school_staff_survey(school_id,id,title,definition) values (?,?,?,cast(? as jsonb))",
                f.school(),UNKNOWN,"Synthetic second draft",DEFINITION);
        }
        var before=stored(f);var peerBefore=stored(peer);
        list(f,MANAGER,1,null).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.length()").value(1))
            .andExpect(jsonPath("$[0].length()").value(4)).andExpect(jsonPath("$[0].id").value(SURVEY.toString()))
            .andExpect(jsonPath("$[0].title").value(TITLE)).andExpect(jsonPath("$[0].state").value("DRAFT"))
            .andExpect(jsonPath("$[0].revision").value(0));
        list(f,MANAGER,1,SURVEY).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.length()").value(1))
            .andExpect(jsonPath("$[0].length()").value(4)).andExpect(jsonPath("$[0].id").value(UNKNOWN.toString()))
            .andExpect(jsonPath("$[0].title").value("Synthetic second draft"));
        list(f,MANAGER,1,UNKNOWN).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        list(f,READER,1,null).andExpect(status().isForbidden());
        list(peer,MANAGER,1,null).andExpect(status().isForbidden());
        assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    @Test void managerListReprovesNonemptyAndEmptyPageAfterActualRelationWait()throws Exception{
        for(boolean empty:List.of(false,true)){
            var f=fixture(MANAGER,false);var peer=fixture(PEER,false);var before=stored(f);var peerBefore=stored(peer);
            try(var blocker=owner();var observer=owner();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                execute(blocker,"lock table school_staff_survey in access exclusive mode");
                var pending=pool.submit(()->list(f,MANAGER,1,empty?UNKNOWN:null).andReturn().getResponse().getStatus());
                try{
                    await(observer,pid,"%select id,title,state,revision%from school_staff_survey%",pending);
                    revoke(f,empty?"member":"manage");
                }finally{blocker.rollback();}
                assertThat(pending.get(30,TimeUnit.SECONDS)).isEqualTo(403);
            }
            assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        }
    }

    @Test void managerListChecksBeforeAndAfterExistingModuleKey()throws Exception{
        var denied=fixture(MANAGER,false);var deniedBefore=stored(denied);
        try(var blocker=owner();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);moduleExclusive(blocker,denied.school());
            var pending=pool.submit(()->list(denied,READER,1,null).andReturn().getResponse().getStatus());
            try{
                assertThat(pending.get(10,TimeUnit.SECONDS)).isEqualTo(403);
            }finally{blocker.rollback();}
        }
        assertThat(stored(denied)).isEqualTo(deniedBefore);
        for(String loss:List.of("manage","module")){
            var f=fixture(MANAGER,false);var before=stored(f);
            try(var blocker=owner();var observer=owner();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                moduleExclusive(blocker,f.school());
                var pending=pool.submit(()->list(f,MANAGER,1,null).andReturn().getResponse().getStatus());
                try{
                    await(observer,pid,"%pg_advisory_xact_lock_shared%module_lock%",pending);
                    if(loss.equals("module")){
                        execute(blocker,"update school_module_setting set enabled=false,revision=revision+1 where school_id=? and module_key='surveys'",f.school());
                        blocker.commit();
                    }else revoke(f,loss);
                }finally{blocker.rollback();}
                assertThat(pending.get(30,TimeUnit.SECONDS)).isEqualTo(403);
            }
            assertThat(stored(f)).isEqualTo(before);
        }
    }


    @Test void draftCreationExactReceiptAndOrderedDefinitionLeaveExistingBallotsAndPeerUntouched()throws Exception{
        var f=fixture(MANAGER,true);var peer=fixture(PEER,true);
        var before=stored(f);var peerBefore=stored(peer);var ballots=rows(f,"school_staff_survey_ballot");
        create(f,READER).andExpect(status().isForbidden());
        create(peer,MANAGER).andExpect(status().isForbidden());
        assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        var response=create(f,MANAGER).andExpect(status().isCreated())
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(content().contentTypeCompatibleWith("application/json"))
            .andExpect(jsonPath("$.length()").value(3))
            .andExpect(jsonPath("$.state").value("DRAFT")).andExpect(jsonPath("$.revision").value(0))
            .andReturn().getResponse();
        UUID created=UUID.fromString(new com.fasterxml.jackson.databind.ObjectMapper()
            .readTree(response.getContentAsString()).get("id").asText());
        assertThat(created).isNotEqualTo(SURVEY);
        author(f,created,MANAGER).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.title").value("Synthetic new team survey"))
            .andExpect(jsonPath("$.questions.length()").value(2))
            .andExpect(jsonPath("$.questions[0].prompt").value("Choose a process"))
            .andExpect(jsonPath("$.questions[0].choices[0]").value("Written"))
            .andExpect(jsonPath("$.questions[0].choices[1]").value("Meeting"))
            .andExpect(jsonPath("$.questions[1].prompt").value("Choose a time"))
            .andExpect(jsonPath("$.questions[1].choices[0]").value("Morning"))
            .andExpect(jsonPath("$.questions[1].choices[1]").value("Afternoon"));
        author(peer,created,PEER).andExpect(status().isNotFound());
        try(var c=owner()){
            assertThat(count(c,"select count(*) from school_staff_survey where school_id=? and id=? and title=? and definition=cast(? as jsonb) and state='OPEN' and revision=1",f.school(),SURVEY,TITLE,DEFINITION)).isEqualTo(1);
            assertThat(count(c,"select count(*) from school_staff_survey where school_id=? and id=? and state='DRAFT' and revision=0",f.school(),created)).isEqualTo(1);
            assertThat(count(c,"select count(*) from audit_event where school_id=? and resource_id=? and actor_subject=? and action='survey.draft.created'",f.school(),created,MANAGER)).isEqualTo(1);
        }
        assertThat(rows(f,"school_staff_survey_ballot")).isEqualTo(ballots);
        assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    @Test void actualDraftInsertAndAuditWaitsRollBackOnLateAuthorityLoss()throws Exception{
        for(String loss:List.of("manage","member","school")){
            for(boolean audit:List.of(false,true)){
                var f=fixture(MANAGER,true);var peer=fixture(PEER,true);
                var before=stored(f);var peerBefore=stored(peer);
                try(var blocker=owner();var observer=owner();var pool=Executors.newSingleThreadExecutor()){
                    blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                    execute(blocker,"lock table "+(audit?"audit_event":"school_staff_survey")+" in access exclusive mode");
                    var pending=pool.submit(()->create(f,MANAGER).andReturn().getResponse());
                    try{
                        await(observer,pid,audit?"%insert into audit_event%":"%insert into school_staff_survey%",pending);
                        revoke(f,loss);
                    }finally{blocker.rollback();}
                    var denied=pending.get(30,TimeUnit.SECONDS);
                    assertThat(denied.getStatus()).isEqualTo(403);
                    assertThat(denied.getHeader("Cache-Control")).isEqualTo("no-cache, no-store, max-age=0, must-revalidate");
                    assertThat(denied.getContentAsString()).doesNotContain("Synthetic new team survey","Choose a process");
                }
                assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
            }
        }
    }

    @Test void draftCreationChecksCurrentManagerBeforeAndAfterExistingModuleLock()throws Exception{
        var denied=fixture(MANAGER,true);var deniedBefore=stored(denied);
        try(var blocker=owner();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);moduleExclusive(blocker,denied.school());
            var pending=pool.submit(()->create(denied,READER).andReturn().getResponse().getStatus());
            try{assertThat(pending.get(10,TimeUnit.SECONDS)).isEqualTo(403);}finally{blocker.rollback();}
        }
        assertThat(stored(denied)).isEqualTo(deniedBefore);
        for(String loss:List.of("manage","module")){
            var f=fixture(MANAGER,true);var before=stored(f);
            try(var blocker=owner();var observer=owner();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                moduleExclusive(blocker,f.school());
                var pending=pool.submit(()->create(f,MANAGER).andReturn().getResponse().getStatus());
                try{
                    await(observer,pid,"%pg_advisory_xact_lock_shared%module_lock%",pending);
                    if(loss.equals("module")){
                        execute(blocker,"update school_module_setting set enabled=false,revision=revision+1 where school_id=? and module_key='surveys'",f.school());
                        blocker.commit();
                    }else revoke(f,loss);
                }finally{blocker.rollback();}
                assertThat(pending.get(30,TimeUnit.SECONDS)).isEqualTo(403);
            }
            assertThat(stored(f)).isEqualTo(before);
        }
    }

    private ResultActions create(Fixture f,String actor)throws Exception{
        return mvc.perform(post("/api/v1/schools/"+f.school()+"/staff-surveys").with(jwt().jwt(j->j.subject(actor)))
            .contentType("application/json").content("""
                {"title":" Synthetic new team survey ","questions":[
                  {"prompt":" Choose a process ","choices":[" Written ","Meeting"]},
                  {"prompt":"Choose a time","choices":["Morning","Afternoon"]}]}
                """));
    }

    private ResultActions list(Fixture f,String actor,int limit,UUID after)throws Exception{
        var request=get("/api/v1/schools/"+f.school()+"/staff-surveys")
            .with(jwt().jwt(j->j.subject(actor))).param("limit",Integer.toString(limit));
        if(after!=null)request.param("after",after.toString());
        return mvc.perform(request);
    }

    private ResultActions author(Fixture f,UUID survey,String actor)throws Exception{
        return mvc.perform(get("/api/v1/schools/"+f.school()+"/staff-surveys/"+survey)
            .with(jwt().jwt(j->j.subject(actor))));
    }
    private static void moduleExclusive(Connection c,UUID school)throws Exception{
        execute(c,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:school-module:"+school+":surveys");
    }
    private static void revoke(Fixture f,String loss)throws Exception{
        try(var c=owner()){
            switch(loss){
                case "manage" -> execute(c,"delete from role_permission where school_id=? and role_id=? and permission='surveys.manage'",f.school(),f.role());
                case "member" -> execute(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),f.manager());
                case "school" -> execute(c,"update school set active=false where id=?",f.school());
                default -> throw new AssertionError(loss);
            }
        }
    }
    private ResultActions change(Fixture f,UUID survey,String actor,String state,long revision)throws Exception{
        return mvc.perform(put(f.path(survey)).with(jwt().jwt(j->j.subject(actor))).contentType("application/json")
            .content("""
                {"state":"%s","expectedRevision":%d}
                """.formatted(state,revision)));
    }
    private static Fixture fixture(String actor,boolean open)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID(),readerRole=UUID.randomUUID();
        try(var c=owner()){
            c.setAutoCommit(false);
            execute(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic survey state','#164E63','UTC','en-IN',false)",school,"synth-survey-state-"+school);
            execute(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'surveys',true,1)",school);
            execute(c,"insert into school_membership(school_id,subject) values (?,?),(?,?),(?,?)",school,actor,school,READER,school,VOTER);
            execute(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic survey manager'),(?,?,'Synthetic result reader')",school,role,school,readerRole);
            execute(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'surveys.manage'),(?,?,'surveys.results.read')",school,role,school,readerRole);
            execute(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?),(?,?,?)",school,actor,role,school,READER,readerRole);
            execute(c,"insert into school_staff_survey(school_id,id,title,definition) values (?,?,?,cast(? as jsonb))",school,SURVEY,TITLE,DEFINITION);
            if(open){
                execute(c,"update school_staff_survey set state='OPEN',revision=1 where school_id=? and id=?",school,SURVEY);
                insertBallot(c,school);
            }
            c.commit();
        }
        return new Fixture(school,role,actor,open);
    }
    private static void ballot(Fixture f)throws Exception{
        try(var c=owner()){insertBallot(c,f.school());}
    }
    private static void insertBallot(Connection c,UUID school)throws Exception{
        // Only fixture-owned synthetic ballot; production participant access is unchanged.
        execute(c,"insert into school_staff_survey_ballot(school_id,survey_id,respondent_subject,operation_id,picks) values (?,?,?,?,cast('[0]' as jsonb))",
            school,SURVEY,VOTER,UUID.randomUUID());
    }
    private static List<String> stored(Fixture f)throws Exception{
        var result=new ArrayList<String>();
        for(String table:List.of("school_staff_survey","school_staff_survey_ballot","audit_event"))result.add(rows(f,table));
        return List.copyOf(result);
    }
    private static String rows(Fixture f,String table)throws Exception{
        try(var c=owner();var p=c.prepareStatement("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
            p.setObject(1,f.school());try(var r=p.executeQuery()){r.next();return r.getString(1);}
        }
    }
    private static void await(Connection observer,long blocker,String marker,java.util.concurrent.Future<?> pending)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(observer,"select count(*) from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and query ilike ?",blocker,marker)==0){
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected survey transition wait: "+marker);
            Thread.sleep(50);execute(observer,"select pg_stat_clear_snapshot()");
        }
    }
    private static Connection owner()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static void execute(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static long count(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var r=p.executeQuery()){r.next();return r.getLong(1);}}
    }
}
