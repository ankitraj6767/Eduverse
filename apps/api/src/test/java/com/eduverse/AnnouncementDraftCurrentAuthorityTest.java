package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.util.List;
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
@AutoConfigureMockMvc(print=MockMvcPrint.NONE,printOnlyOnFailure=false)
@Import(AnnouncementDraftCurrentAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class AnnouncementDraftCurrentAuthorityTest {
    private static final String ACTOR="synthetic-announcement-draft-author",READER="synthetic-announcement-draft-reader";
    private static final UUID YEAR=id(1),CLASS=id(2),NOTICE=id(3);
    enum Scope {GLOBAL,ASSIGNED,BROAD}
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture only");};}}
    record Fixture(UUID school,UUID role,Scope scope){
        String path(){return "/api/v1/schools/"+school+"/announcements";}
        String query(){return scope==Scope.GLOBAL?"":"?year="+YEAR+"&schoolClass="+CLASS;}
        String exact(UUID id){return path()+"/"+id+query();}
    }

    @Test void stillAuthorizedGlobalAssignedAndBroadDraftCreationAndCorrectionKeepPrivateExactReceipts()throws Exception{
        for(var scope:Scope.values()){
            var f=fixture(scope);var peer=fixture(scope);var peerBefore=stored(peer);
            var created=privateEnvelope(create(f,ACTOR).andExpect(status().isCreated()).andReturn().getResponse());
            UUID createdId=UUID.fromString(created.path("id").asText());
            assertThat(createdId.version()).isEqualTo(4);assertThat(createdId).isNotEqualTo(NOTICE);
            assertDraft(f,created,createdId,0,"Synthetic new draft","Synthetic new body");
            assertThat(privateEnvelope(read(f,createdId,ACTOR).andExpect(status().isOk()).andReturn().getResponse())).isEqualTo(created);
            var edited=privateEnvelope(edit(f,createdId,ACTOR,0).andExpect(status().isOk()).andReturn().getResponse());
            assertDraft(f,edited,createdId,1,"Synthetic edited draft","Synthetic edited body");
            assertThat(privateEnvelope(read(f,createdId,ACTOR).andExpect(status().isOk()).andReturn().getResponse())).isEqualTo(edited);
            var before=stored(f);
            edit(f,createdId,ACTOR,0).andExpect(status().isConflict());
            create(f,READER).andExpect(status().isForbidden());
            edit(f,createdId,READER,1).andExpect(status().isForbidden());
            assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
            try(var c=owner()){
                assertThat(count(c,"select count(*) from school_announcement where school_id=?",f.school())).isEqualTo(2);
                assertThat(count(c,"select count(*) from school_announcement where school_id=? and id=? and state='DRAFT' and revision=0 and published_at is null and title='Synthetic original draft' and body='Synthetic original body'",f.school(),NOTICE)).isOne();
                assertThat(count(c,"select count(*) from school_announcement where school_id=? and id=? and state='DRAFT' and revision=1 and published_at is null and title='Synthetic edited draft' and body='Synthetic edited body'",f.school(),createdId)).isOne();
                assertThat(count(c,"select count(*) from audit_event where school_id=?",f.school())).isEqualTo(2);
                for(var action:List.of("announcements.draft.created","announcements.draft.updated")){
                    assertThat(count(c,"select count(*) from audit_event where school_id=? and resource_id=? and actor_subject=? and action=? and target_resource_id is not distinct from cast(? as uuid)",f.school(),createdId,ACTOR,action,scope==Scope.GLOBAL?null:CLASS)).isOne();
                }
            }
        }
    }

    @Test void actualAuditWaitCurrentScopeLossRollsBackCreateAndEditWithoutPrivateReceipt()throws Exception{
        for(var scope:Scope.values()){
            for(boolean edit:List.of(false,true)){
                var f=fixture(scope);var peer=fixture(scope);var before=stored(f);var peerBefore=stored(peer);
                try(var blocker=owner();var observer=owner();var pool=Executors.newSingleThreadExecutor()){
                    blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                    exec(blocker,"lock table audit_event in access exclusive mode");
                    var pending=pool.submit(()->(edit?edit(f,NOTICE,ACTOR,0):create(f,ACTOR)).andReturn().getResponse());
                    try{
                        await(observer,pid,"%insert into audit_event%",pending);
                        revoke(f,switch(scope){case GLOBAL->"schools.modules.manage";case ASSIGNED->"announcements.manage";case BROAD->"academics.manage";});
                    }finally{blocker.rollback();}
                    denied(pending.get(20,TimeUnit.SECONDS));
                }
                assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
            }
        }
    }

    @Test void actualAuditWaitMemberAssignmentOrModuleLossRollsBackBothDraftWriters()throws Exception{
        for(String loss:List.of("member","assignment","module")){
            for(boolean edit:List.of(false,true)){
                var f=fixture(Scope.ASSIGNED);var peer=fixture(Scope.ASSIGNED);
                var before=stored(f);var peerBefore=stored(peer);
                try(var blocker=owner();var observer=owner();var pool=Executors.newSingleThreadExecutor()){
                    blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                    exec(blocker,"lock table audit_event in access exclusive mode");
                    var pending=pool.submit(()->(edit?edit(f,NOTICE,ACTOR,0):create(f,ACTOR)).andReturn().getResponse());
                    try{
                        await(observer,pid,"%insert into audit_event%",pending);
                        // Synthetic owner writes only: model revocation independent
                        // of the held application advisory locks, without changing
                        // the production lock or public mutation path.
                        try(var c=owner()){
                            switch(loss){
                                case "member"->exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),ACTOR);
                                case "assignment"->exec(c,"delete from class_staff where school_id=? and year_id=? and class_id=? and subject=?",f.school(),YEAR,CLASS,ACTOR);
                                case "module"->exec(c,"update school_module_setting set enabled=false,revision=revision+1 where school_id=? and module_key='announcements'",f.school());
                                default->throw new IllegalArgumentException("Unknown synthetic loss");
                            }
                        }
                    }finally{blocker.rollback();}
                    denied(pending.get(20,TimeUnit.SECONDS));
                }
                assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
            }
        }
    }

    @Test void actualNoticeRowWaitLostBroadGrantCannotAcquireNewAssignmentScopeOrEdit()throws Exception{
        var f=fixture(Scope.BROAD);var before=stored(f);
        try(var blocker=owner();var observer=owner();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
            assertThat(count(blocker,"select count(*) from (select 1 from school_announcement where school_id=? and id=? for update) locked",f.school(),NOTICE)).isOne();
            var pending=pool.submit(()->edit(f,NOTICE,ACTOR,0).andReturn().getResponse());
            try{await(observer,pid,"%from school_announcement%for update%",pending);revoke(f,"academics.manage");}
            finally{blocker.rollback();}
            denied(pending.get(20,TimeUnit.SECONDS));
        }
        assertThat(stored(f)).isEqualTo(before);
    }

    @Test void actualDraftInsertWaitLostManageRollsBackNoCreationOrAudit()throws Exception{
        var f=fixture(Scope.GLOBAL);var before=stored(f);
        try(var blocker=owner();var observer=owner();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
            exec(blocker,"lock table school_announcement in access exclusive mode");
            var pending=pool.submit(()->create(f,ACTOR).andReturn().getResponse());
            try{await(observer,pid,"%insert into school_announcement%",pending);revoke(f,"announcements.manage");}
            finally{blocker.rollback();}
            denied(pending.get(20,TimeUnit.SECONDS));
        }
        assertThat(stored(f)).isEqualTo(before);
    }

    private ResultActions create(Fixture f,String actor)throws Exception{
        var body=new java.util.LinkedHashMap<String,Object>();
        if(f.scope()!=Scope.GLOBAL){body.put("yearId",YEAR);body.put("classId",CLASS);}
        body.put("title"," Synthetic new draft ");body.put("body"," Synthetic new body ");
        return mvc.perform(post(f.path()).with(jwt().jwt(j->j.subject(actor))).contentType(MediaType.APPLICATION_JSON)
            .content(json.writeValueAsString(body)));
    }
    private ResultActions edit(Fixture f,UUID notice,String actor,long revision)throws Exception{
        return mvc.perform(put(f.path()+"/"+notice+"/draft"+f.query()).with(jwt().jwt(j->j.subject(actor)))
            .contentType(MediaType.APPLICATION_JSON).content(json.writeValueAsString(java.util.Map.of(
                "title"," Synthetic edited draft ","body"," Synthetic edited body ","expectedRevision",revision))));
    }
    private ResultActions read(Fixture f,UUID notice,String actor)throws Exception{
        return mvc.perform(get(f.exact(notice)).with(jwt().jwt(j->j.subject(actor))));
    }
    private void denied(org.springframework.mock.web.MockHttpServletResponse response)throws Exception{
        assertThat(response.getStatus()).isEqualTo(403);
        assertThat(response.getContentAsString()).doesNotContain("Synthetic original draft","Synthetic original body",
            "Synthetic new draft","Synthetic new body","Synthetic edited draft","Synthetic edited body");
    }
    private static void assertDraft(Fixture f,JsonNode value,UUID notice,long revision,String title,String body){
        assertThat(value.isObject()).isTrue();
        var names=new java.util.HashSet<String>();value.fieldNames().forEachRemaining(names::add);
        assertThat(names).containsExactlyInAnyOrder("id","yearId","classId","title","body","state","revision","publishedAt");
        assertThat(value.path("id").asText()).isEqualTo(notice.toString());
        if(f.scope()==Scope.GLOBAL){assertThat(value.path("yearId").isNull()).isTrue();assertThat(value.path("classId").isNull()).isTrue();}
        else{assertThat(value.path("yearId").asText()).isEqualTo(YEAR.toString());assertThat(value.path("classId").asText()).isEqualTo(CLASS.toString());}
        assertThat(value.path("title").asText()).isEqualTo(title);assertThat(value.path("body").asText()).isEqualTo(body);
        assertThat(value.path("state").asText()).isEqualTo("DRAFT");assertThat(value.path("revision").isIntegralNumber()).isTrue();
        assertThat(value.path("revision").longValue()).isEqualTo(revision);assertThat(value.path("publishedAt").isNull()).isTrue();
    }
    private JsonNode privateEnvelope(org.springframework.mock.web.MockHttpServletResponse response)throws Exception{
        var media=response.getHeaders("Content-Type");assertThat(media).hasSize(1);
        assertThat(media.getFirst().trim()).matches("(?i)application/json(?:[ \\t]*;[ \\t]*charset[ \\t]*=[ \\t]*(?:utf-8|\\\"utf-8\\\"))?");
        var directives=response.getHeaders("Cache-Control").stream().flatMap(v->java.util.Arrays.stream(v.split(",",-1)))
            .map(v->v.trim().toLowerCase(java.util.Locale.ROOT)).toList();
        assertThat(directives).contains("no-store").doesNotHaveDuplicates().allMatch(java.util.Set.of("no-store","private","no-cache","max-age=0","must-revalidate")::contains);
        assertThat(response.getHeaders("Age")).isEmpty();assertThat(response.getHeaders("Content-Range")).isEmpty();assertThat(response.getHeaders("Content-Encoding")).isEmpty();
        byte[] bytes=response.getContentAsByteArray();assertThat(bytes.length).isBetween(1,64*1024);
        var lengths=response.getHeaders("Content-Length");assertThat(lengths.size()).isLessThanOrEqualTo(1);
        if(!lengths.isEmpty())assertThat(lengths.getFirst().trim()).isEqualTo(Integer.toString(bytes.length));
        return json.reader().with(com.fasterxml.jackson.core.JsonParser.Feature.STRICT_DUPLICATE_DETECTION)
            .with(com.fasterxml.jackson.databind.DeserializationFeature.FAIL_ON_TRAILING_TOKENS).readTree(bytes);
    }

    private static Fixture fixture(Scope scope)throws Exception{
        UUID school=UUID.randomUUID();
        try(var c=owner()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic announcement draft school','#164E63','UTC','en-IN',false)",school,"synth-ann-draft-"+school);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'announcements',true,1)",school);
            UUID role=grant(c,school,ACTOR,"announcements.manage");
            grant(c,school,READER,"announcements.read","academics.read");
            if(scope==Scope.GLOBAL)exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'schools.modules.manage')",school,role);
            else{
                exec(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',date '2032-01-01',date '2032-12-31')",school,YEAR);
                exec(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A')",school,YEAR,CLASS);
                if(scope==Scope.ASSIGNED)exec(c,"insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values (?,?,?,?,false)",school,YEAR,CLASS,ACTOR);
                else exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'academics.manage')",school,role);
            }
            exec(c,"insert into school_announcement(school_id,id,year_id,class_id,title,body,state,revision) values (?,?,?,?,'Synthetic original draft','Synthetic original body','DRAFT',0)",school,NOTICE,scope==Scope.GLOBAL?null:YEAR,scope==Scope.GLOBAL?null:CLASS);
            c.commit();return new Fixture(school,role,scope);
        }
    }
    private static UUID grant(Connection c,UUID school,String actor,String... permissions)throws Exception{
        UUID role=UUID.randomUUID();
        exec(c,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
        exec(c,"insert into school_role(school_id,id,label) values (?,?,?)",school,role,actor);
        exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,actor,role);
        for(String permission:permissions)exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,permission);
        return role;
    }
    private static void revoke(Fixture f,String permission)throws Exception{
        try(var c=owner()){exec(c,"delete from role_permission where school_id=? and role_id=? and permission=?",f.school(),f.role(),permission);}
    }
    private static List<String> stored(Fixture f)throws Exception{
        try(var c=owner()){
            var values=new java.util.ArrayList<String>();
            for(String table:List.of("school_announcement","audit_event")){
                try(var p=c.prepareStatement("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                    p.setObject(1,f.school());try(var r=p.executeQuery()){r.next();values.add(r.getString(1));}
                }
            }
            return List.copyOf(values);
        }
    }
    private static void await(Connection observer,long pid,String marker,Future<?> pending)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(observer,"select count(*) from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and query ilike ?",pid,marker)==0){
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected private announcement wait");
            Thread.sleep(25);exec(observer,"select pg_stat_clear_snapshot()");
        }
    }
    private static Connection owner()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static long count(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var r=p.executeQuery()){r.next();return r.getLong(1);}}
    }
    private static void exec(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static UUID id(int n){return UUID.fromString("a1820000-0000-4000-8000-%012d".formatted(n));}
}
