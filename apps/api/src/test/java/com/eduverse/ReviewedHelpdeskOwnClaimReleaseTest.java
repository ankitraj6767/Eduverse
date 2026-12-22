package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.io.ByteArrayOutputStream;
import java.io.DataOutputStream;
import java.nio.ByteBuffer;
import java.security.MessageDigest;
import java.sql.Connection;
import java.sql.DriverManager;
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
import org.springframework.http.MediaType;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(ReviewedHelpdeskOwnClaimReleaseTest.ClaimsOnly.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class ReviewedHelpdeskOwnClaimReleaseTest{
    private static final UUID A=id(1),B=id(2),ABA=id(3),STALE=id(4),WAIT=id(5),LATE=id(6),RACE=id(7),COLLISION=id(8),
        PARTIAL=id(9),OFF=id(10),CAP=id(11),TICKET=id(12),CATEGORY=id(13),MANAGE_ROLE=id(14),READ_ROLE=id(15),LATER_ROLE=id(16);
    private static final String PRIOR="synthetic-own-claim-prior",LATER="synthetic-own-claim-later",OWNER="synthetic-own-claim-member",
        READER="synthetic-own-claim-reader",ACTION="helpdesk.ticket.own-claim-released";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture only");};}
    }
    @BeforeAll void seed()throws Exception{
        try(var db=owner()){
            db.setAutoCommit(false);
            for(UUID school:List.of(A,B,ABA,STALE,WAIT,LATE,RACE,COLLISION,PARTIAL,OFF,CAP)){
                execute(db,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic claim release','#164E63','UTC','en-IN',false)",school,"synthetic-own-claim-"+school.toString().substring(34));
                if(!school.equals(OFF))execute(db,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'helpdesk',true,1)",school);
                for(String actor:List.of(PRIOR,LATER,OWNER,READER))execute(db,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
                execute(db,"insert into school_role(school_id,id,label) values (?,?,'Synthetic manager'),(?,?,'Synthetic reader'),(?,?,'Synthetic other manager')",
                    school,MANAGE_ROLE,school,READ_ROLE,school,LATER_ROLE);
                execute(db,"insert into role_permission values (?,?,'helpdesk.queue.manage'),(?,?,'helpdesk.queue.read'),(?,?,'helpdesk.queue.manage'),(?,?,'helpdesk.queue.read')",
                    school,MANAGE_ROLE,school,READ_ROLE,school,LATER_ROLE,school,LATER_ROLE);
                execute(db,"insert into membership_role values (?,?,?),(?,?,?),(?,?,?),(?,?,?)",school,PRIOR,MANAGE_ROLE,school,PRIOR,READ_ROLE,school,LATER,LATER_ROLE,school,READER,READ_ROLE);
                execute(db,"insert into helpdesk_category(school_id,id,code,label) values (?,?,'DEVICE','Synthetic device')",school,CATEGORY);
                execute(db,"insert into helpdesk_ticket(school_id,id,creator_subject,category_id,category_label,title,body,state,assigned_subject,revision) values (?,?,?,?,'Synthetic device','Synthetic title','Private unchanged report','IN_PROGRESS',?,?)",
                    school,TICKET,OWNER,CATEGORY,school.equals(B)?LATER:PRIOR,school.equals(CAP)?9007199254740991L:1L);
            }
            db.commit();
        }
    }
    @Test void exactOwnReleasePreservesMessagesAndHistoricalReceiptDoesNotInferNewAssignment()throws Exception{
        req(get(path(A)),PRIOR,null).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.reviewedRevision").value(1)).andExpect(jsonPath("$.ticketId").value(TICKET.toString()))
            .andExpect(jsonPath("$.assignedSubject").doesNotExist()).andExpect(jsonPath("$.body").doesNotExist());
        req(get(path(A)),LATER,null).andExpect(status().isNotFound());
        req(get(path(A)),READER,null).andExpect(status().isForbidden());
        req(get(path(B)),PRIOR,null).andExpect(status().isNotFound());
        req(post(path(B)),PRIOR,rev(1)).andExpect(status().isNotFound());
        req(post(path(A)),LATER,rev(1)).andExpect(status().isNotFound());
        req(post(path(A)),PRIOR,rev(0)).andExpect(status().isConflict());
        req(post(path(A)),PRIOR,rev(2)).andExpect(status().isConflict());
        String memberNote=note(id(50),"Synthetic member follow-up"),staffNote=note(id(51),"Synthetic earlier staff follow-up");
        req(post(own(A)+"/messages"),OWNER,memberNote).andExpect(status().isCreated());
        req(post(staff(A)+"/messages"),PRIOR,staffNote).andExpect(status().isCreated());
        String messages=req(get(own(A)+"/messages"),OWNER,null).andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        // Release authority is only the existing own-manager capability,
        // independent of broad content/queue read access.
        try(var db=owner()){execute(db,"delete from membership_role where school_id=? and subject=? and role_id=?",A,PRIOR,READ_ROLE);}
        req(get(staff(A)),PRIOR,null).andExpect(status().isForbidden());
        JsonNode receipt=body(req(post(path(A)),PRIOR,rev(1)).andExpect(status().isCreated())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.reviewedRevision").value(1))
            .andExpect(jsonPath("$.recordedOpenRevision").value(2)).andExpect(jsonPath("$.state").doesNotExist())
            .andExpect(jsonPath("$.assignedSubject").doesNotExist()));
        assertThat(body(req(get(receipt(A,1)),PRIOR,null).andExpect(status().isOk()))).isEqualTo(receipt);
        assertThat(body(req(post(path(A)),PRIOR,rev(1)).andExpect(status().isOk()))).isEqualTo(receipt);
        req(get(receipt(A,1)),LATER,null).andExpect(status().isNotFound());
        req(get(own(A)),OWNER,null).andExpect(status().isOk()).andExpect(jsonPath("$.body").value("Private unchanged report"))
            .andExpect(jsonPath("$.state").value("OPEN")).andExpect(jsonPath("$.revision").value(2));
        req(get(own(A)+"/messages"),OWNER,null).andExpect(status().isOk()).andExpect(content().json(messages));
        req(post(staff(A)+"/messages"),PRIOR,staffNote).andExpect(status().isForbidden());
        req(put(staff(A)+"/claim"),LATER,rev(2)).andExpect(status().isOk());
        assertThat(body(req(get(receipt(A,1)),PRIOR,null).andExpect(status().isOk()))).isEqualTo(receipt);
        assertThat(body(req(post(path(A)),PRIOR,rev(1)).andExpect(status().isOk()))).isEqualTo(receipt);
        req(post(path(A)),PRIOR,rev(3)).andExpect(status().isNotFound());
        req(put(staff(A)+"/resolution"),PRIOR,"{\"expectedRevision\":3,\"resolution\":\"Not assigned\"}").andExpect(status().isForbidden());
        req(post(staff(A)+"/messages"),LATER,note(id(52),"Synthetic new assignee follow-up")).andExpect(status().isCreated());
        req(get(own(A)+"/messages"),OWNER,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(3));
        assertClaim(A,LATER,3);assertThat(events(A)).isOne();
        try(var db=owner()){execute(db,"delete from membership_role where school_id=? and subject=? and role_id=?",A,PRIOR,MANAGE_ROLE);}
        req(post(path(A)),PRIOR,rev(1)).andExpect(status().isForbidden());
        req(get(receipt(A,1)),PRIOR,null).andExpect(status().isForbidden());
    }
    @Test void exactStrictBodyQueryAndRevisionCapNeverWrite()throws Exception{
        for(String value:List.of("{}","null","[]","{\"expectedRevision\":\"1\"}","{\"expectedRevision\":1.0}","{\"expectedRevision\":-1}",
            "{\"expectedRevision\":9007199254740991}","{\"expectedRevision\":9223372036854775808}","{\"expectedRevision\":1,\"expectedRevision\":1}",
            "{\"expectedRevision\":1,\"other\":1}","{\"expectedRevision\":1} {}"))
            req(post(path(STALE)),PRIOR,value).andExpect(status().isBadRequest());
        req(post(path(STALE)).param("unreviewed","1"),PRIOR,rev(1)).andExpect(status().isBadRequest());
        req(post(path(STALE)).queryParam("unreviewed","1"),PRIOR,rev(1)).andExpect(status().isBadRequest());
        req(get(path(STALE)+"?unreviewed=1"),PRIOR,null).andExpect(status().isBadRequest());
        req(get(receipt(STALE,1)).param("unreviewed","1"),PRIOR,null).andExpect(status().isBadRequest());
        req(get(path(STALE)+"/receipt/01"),PRIOR,null).andExpect(status().isBadRequest());
        req(get(receipt(STALE,1)),PRIOR,null).andExpect(status().isNotFound());
        req(get(path(OFF)),PRIOR,null).andExpect(status().isForbidden());
        req(post(path(OFF)),PRIOR,rev(1)).andExpect(status().isForbidden());
        req(get(path(CAP)),PRIOR,null).andExpect(status().isConflict());
        req(post(path(CAP)),PRIOR,rev(9007199254740990L)).andExpect(status().isConflict());
        req(put(staff(STALE)+"/resolution"),PRIOR,"{\"expectedRevision\":1,\"resolution\":\"Existing terminal\"}").andExpect(status().isOk());
        req(post(path(STALE)),PRIOR,rev(1)).andExpect(status().isConflict());
        assertThat(events(STALE)).isZero();assertThat(events(OFF)).isZero();assertThat(events(CAP)).isZero();
    }
    @Test void oldRecordedReleaseCannotReleaseNewClaimByTheSameActor()throws Exception{
        req(post(path(ABA)),PRIOR,rev(1)).andExpect(status().isCreated());
        req(put(staff(ABA)+"/claim"),PRIOR,rev(2)).andExpect(status().isOk());
        req(post(path(ABA)),PRIOR,rev(1)).andExpect(status().isOk()).andExpect(jsonPath("$.recordedOpenRevision").value(2));
        assertClaim(ABA,PRIOR,3);
        req(get(path(ABA)),PRIOR,null).andExpect(status().isOk()).andExpect(jsonPath("$.reviewedRevision").value(3));
        req(post(path(ABA)),PRIOR,rev(3)).andExpect(status().isCreated()).andExpect(jsonPath("$.recordedOpenRevision").value(4));
        assertThat(events(ABA)).isEqualTo(2);
    }
    @Test void collisionOrPartialMarkerNeverPretendsReleaseOccurred()throws Exception{
        try(var db=owner()){
            insertMarker(db,COLLISION,1,"synthetic.unrelated.audit");
            insertMarker(db,PARTIAL,1,ACTION);
        }
        req(post(path(COLLISION)),PRIOR,rev(1)).andExpect(status().isConflict());
        req(post(path(PARTIAL)),PRIOR,rev(1)).andExpect(status().isConflict());
        req(get(receipt(COLLISION,1)),PRIOR,null).andExpect(status().isNotFound());
        req(get(receipt(PARTIAL,1)),PRIOR,null).andExpect(status().isNotFound());
        assertClaim(COLLISION,PRIOR,1);assertClaim(PARTIAL,PRIOR,1);
        assertThat(events(COLLISION)).isZero();assertThat(events(PARTIAL)).isOne();
    }
    @Test void concurrentExactRequestsProduceOneReleaseAndOneHistoricalReceipt()throws Exception{
        try(var block=owner();var worker=Executors.newFixedThreadPool(2)){
            block.setAutoCommit(false);
            execute(block,"select id from helpdesk_ticket where school_id=? and id=? for update",RACE,TICKET);
            var a=worker.submit(()->req(post(path(RACE)),PRIOR,rev(1)).andReturn().getResponse());
            var b=worker.submit(()->req(post(path(RACE)),PRIOR,rev(1)).andReturn().getResponse());
            try{await(block,"select state,revision,assigned_subject");}finally{block.rollback();}
            var first=a.get(15,TimeUnit.SECONDS);var second=b.get(15,TimeUnit.SECONDS);
            assertThat(List.of(first.getStatus(),second.getStatus())).containsExactlyInAnyOrder(201,200);
            assertThat(json.readTree(first.getContentAsString())).isEqualTo(json.readTree(second.getContentAsString()));
        }
        assertThat(events(RACE)).isOne();
    }
    @Test void roleLossAtExactRowAndActualLateAuditInsertWaitRollsBackRelease()throws Exception{
        for(UUID school:List.of(WAIT,LATE)){
            try(var block=owner();var pool=Executors.newSingleThreadExecutor()){
                block.setAutoCommit(false);
                if(school.equals(WAIT))execute(block,"select id from helpdesk_ticket where school_id=? and id=? for update",school,TICKET);
                else insertMarker(block,school,1,ACTION);
                var pending=pool.submit(()->req(post(path(school)),PRIOR,rev(1)).andReturn().getResponse());
                try{
                    await(block,school.equals(WAIT)?"select state,revision,assigned_subject":"insert into audit_event");
                    try(var other=owner()){execute(other,"delete from membership_role where school_id=? and subject=? and role_id=?",school,PRIOR,MANAGE_ROLE);}
                }finally{block.rollback();}
                assertThat(pending.get(15,TimeUnit.SECONDS).getStatus()).isEqualTo(403);
            }
            assertClaim(school,PRIOR,1);assertThat(events(school)).isZero();
        }
    }
    private ResultActions req(MockHttpServletRequestBuilder request,String actor,String body)throws Exception{
        if(body!=null)request.contentType(MediaType.APPLICATION_JSON).content(body);
        return mvc.perform(request.with(jwt().jwt(j->j.subject(actor))));
    }
    private JsonNode body(ResultActions result)throws Exception{return json.readTree(result.andReturn().getResponse().getContentAsString());}
    private static String root(UUID school){return "/api/v1/schools/"+school;}
    private static String own(UUID school){return root(school)+"/my-helpdesk/tickets/"+TICKET;}
    private static String staff(UUID school){return root(school)+"/helpdesk/queue/"+TICKET;}
    private static String path(UUID school){return staff(school)+"/own-claim-release";}
    private static String receipt(UUID school,long revision){return path(school)+"/receipt/"+revision;}
    private static String rev(long revision){return "{\"expectedRevision\":"+revision+"}";}
    private static String note(UUID operation,String text){return "{\"operationId\":\""+operation+"\",\"body\":\""+text+"\"}";}
    private static void insertMarker(Connection db,UUID school,long revision,String action)throws Exception{
        execute(db,"insert into audit_event(id,school_id,actor_subject,action,resource_id) values (?,?,?,?,?)",marker(school,revision),school,PRIOR,action,TICKET);
    }
    private static UUID marker(UUID school,long revision)throws Exception{
        try(var bytes=new ByteArrayOutputStream();var out=new DataOutputStream(bytes)){
            out.writeUTF("eduverse-helpdesk-own-claim-release-v1");out.writeUTF(school.toString());out.writeUTF(PRIOR);out.writeUTF(TICKET.toString());out.writeLong(revision);out.flush();
            byte[] d=MessageDigest.getInstance("SHA-256").digest(bytes.toByteArray());d[6]=(byte)((d[6]&15)|128);d[8]=(byte)((d[8]&63)|128);
            var b=ByteBuffer.wrap(d);return new UUID(b.getLong(),b.getLong());
        }
    }
    private static void assertClaim(UUID school,String actor,long revision)throws Exception{
        try(var db=owner()){
            assertThat(count(db,"select count(*) from helpdesk_ticket where school_id=? and id=? and creator_subject=? and assigned_subject=? and revision=? and state='IN_PROGRESS' and resolution is null and closed_at is null and body='Private unchanged report'",school,TICKET,OWNER,actor,revision)).isEqualTo(1);
        }
    }
    private static long events(UUID school)throws Exception{try(var db=owner()){return count(db,"select count(*) from audit_event where school_id=? and action=?",school,ACTION);}}
    private static void await(Connection blocker,String query)throws Exception{
        long pid=count(blocker,"select pg_backend_pid()"),deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(blocker,"select count(*) from pg_stat_activity where ?=any(pg_blocking_pids(pid)) and query ilike ?",pid,"%"+query+"%")==0){
            if(System.nanoTime()>=deadline)throw new AssertionError("No expected wait: "+query);
            Thread.sleep(25);execute(blocker,"select pg_stat_clear_snapshot()");
        }
    }
    private static Connection owner()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static long count(Connection db,String sql,Object...args)throws Exception{
        try(var p=db.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var rows=p.executeQuery()){rows.next();return rows.getLong(1);}}
    }
    private static void execute(Connection db,String sql,Object...args)throws Exception{
        try(var p=db.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static UUID id(int n){return UUID.fromString("a132f05e-8f27-4018-8000-%012d".formatted(n));}
}
