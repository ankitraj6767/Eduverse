package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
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

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(HelpdeskOrphanRecoveryTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class HelpdeskOrphanRecoveryTest {
    private static final UUID SCOPE=id(1), OFF=id(2), HISTORY=id(3), RESTORE=id(4), REVOKE=id(5), CANCEL=id(6), CAP=id(7), ADD=id(14);
    private static final UUID CATEGORY=id(8), TICKET=id(9), RECOVERY_ROLE=id(10), OWNER_MANAGE_ROLE=id(11);
    private static final String OWNER="synthetic-recovery-member", PRIOR="synthetic-recovery-prior",
        LATER="synthetic-recovery-later", SUPERVISOR="synthetic-recovery-supervisor";
    private static final String READ="helpdesk.queue.read", MANAGE="helpdesk.queue.manage", RECOVER="helpdesk.queue.recover";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder decoder() { return token->{throw new JwtException("Synthetic injected principals only");}; }
    }

    @BeforeAll
    void seed() throws Exception {
        for(var school:List.of(SCOPE,OFF,HISTORY,RESTORE,REVOKE,CANCEL,CAP,ADD)) {
            execute("""
                insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                values('%s','recovery-%s','Synthetic helpdesk','#164E63','Asia/Kolkata','en-IN',false)
                """.formatted(school,school.toString().substring(34)));
            if(!school.equals(OFF)) execute("""
                insert into school_module_setting(school_id,module_key,enabled,revision) values('%s','helpdesk',true,1)
                """.formatted(school));
            for(String actor:List.of(OWNER,PRIOR,LATER,SUPERVISOR)) execute("""
                insert into school_membership(school_id,subject) values('%s','%s')
                """.formatted(school,actor));
            grant(school,RECOVERY_ROLE,SUPERVISOR,RECOVER);
            grant(school,OWNER_MANAGE_ROLE,PRIOR,MANAGE);
            grant(school,id(12),PRIOR,READ);
            grant(school,id(13),LATER,READ,MANAGE);
            execute("""
                insert into helpdesk_category(school_id,id,code,label) values('%1$s','%2$s','DEVICE','Synthetic device category');
                insert into helpdesk_ticket(school_id,id,creator_subject,category_id,category_label,title,body)
                values('%1$s','%3$s','%4$s','%2$s','Synthetic device category','Synthetic device ticket','Synthetic immutable report');
                """.formatted(school,CATEGORY,TICKET,OWNER));
        }
    }

    @Test
    void exactIndependentGateStrictRevisionAndTerminalState() throws Exception {
        var p=recovery(SCOPE);
        mvc.perform(get(p)).andExpect(status().isUnauthorized());
        req(get(recovery(OFF)),SUPERVISOR,null).andExpect(status().isForbidden());
        req(put(recovery(OFF)),SUPERVISOR,rev(0)).andExpect(status().isForbidden());
        req(get(p),OWNER,null).andExpect(status().isForbidden());
        req(get(p),LATER,null).andExpect(status().isForbidden());
        req(get(p.replace(TICKET.toString(),id(88).toString())),SUPERVISOR,null).andExpect(status().isNotFound());
        req(put(p.replace(TICKET.toString(),id(88).toString())),SUPERVISOR,rev(0)).andExpect(status().isNotFound());
        req(get(staff(SCOPE)),SUPERVISOR,null).andExpect(status().isForbidden());
        req(get(staff(SCOPE)+"/messages"),SUPERVISOR,null).andExpect(status().isForbidden());
        req(get(p),SUPERVISOR,null).andExpect(status().isOk()).andExpect(jsonPath("$.canReturnToQueue").value(false));
        req(put(p),SUPERVISOR,rev(0)).andExpect(status().isConflict());
        for(String invalid:List.of("{}", "null", "[]", "{\"expectedRevision\":\"0\"}", "{\"expectedRevision\":0.0}",
            "{\"expectedRevision\":-1}", "{\"expectedRevision\":9007199254740991}",
            "{\"expectedRevision\":9223372036854775808}", "{\"expectedRevision\":0,\"assignee\":\"unexpected\"}"))
            req(put(p),SUPERVISOR,invalid).andExpect(status().isBadRequest());
        claim(SCOPE,PRIOR,0);
        // Prior still has exact V59 resolver authority even when broad queue READ is removed.
        execute("delete from membership_role where school_id='%s' and role_id='%s'".formatted(SCOPE,id(12)));
        req(get(p),SUPERVISOR,null).andExpect(status().isOk()).andExpect(jsonPath("$.canReturnToQueue").value(false));
        req(put(p),SUPERVISOR,rev(1)).andExpect(status().isConflict());
        req(put(staff(SCOPE)+"/resolution"),PRIOR,"{\"expectedRevision\":1,\"resolution\":\"Synthetic terminal\"}").andExpect(status().isOk());
        remove(SCOPE,PRIOR,OWNER_MANAGE_ROLE);
        req(get(p),SUPERVISOR,null).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(2))
            .andExpect(jsonPath("$.canReturnToQueue").value(false));
        req(put(p),SUPERVISOR,rev(2)).andExpect(status().isConflict());
        assertThat(recoveries(SCOPE)).isZero();
        assertThat(recoveries(OFF)).isZero();
    }

    @Test
    void inactivePriorExactRecoveryPreservesHistoryAndOnlyNewClaimAuthorizesWrite() throws Exception {
        claim(HISTORY,PRIOR,0);
        String member=note(UUID.randomUUID(),"Synthetic member follow-up");
        String prior=note(UUID.randomUUID(),"Synthetic earlier staff follow-up");
        req(post(own(HISTORY)+"/messages"),OWNER,member).andExpect(status().isCreated());
        req(post(staff(HISTORY)+"/messages"),PRIOR,prior).andExpect(status().isCreated());
        String before=req(get(own(HISTORY)+"/messages"),OWNER,null).andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        execute("update school_membership set active=false where school_id='%s' and subject='%s'".formatted(HISTORY,PRIOR));
        var p=recovery(HISTORY);
        var context=body(req(get(p),SUPERVISOR,null).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.revision").value(1))
            .andExpect(jsonPath("$.canReturnToQueue").value(true)));
        assertThat(fields(context)).containsExactlyInAnyOrder("revision","canReturnToQueue");
        req(put(p),SUPERVISOR,rev(0)).andExpect(status().isConflict());
        for(String invalid:List.of("{\"expectedRevision\":0,\"expectedRevision\":1}",
            "{\"expectedRevision\":1,\"expectedRevision\":1}", "{\"expectedRevision\":1} {}"))
            req(put(p),SUPERVISOR,invalid).andExpect(status().isBadRequest());
        assertThat(recoveries(HISTORY)).isZero();
        var receipt=body(req(put(p),SUPERVISOR,rev(1)).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.id").value(TICKET.toString()))
            .andExpect(jsonPath("$.state").value("OPEN")).andExpect(jsonPath("$.revision").value(2)));
        assertThat(fields(receipt)).containsExactlyInAnyOrder("id","state","revision");
        req(put(p),SUPERVISOR,rev(1)).andExpect(status().isConflict());
        req(get(own(HISTORY)),OWNER,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.body").value("Synthetic immutable report"))
            .andExpect(jsonPath("$.state").value("OPEN")).andExpect(jsonPath("$.revision").value(2));
        req(get(own(HISTORY)+"/messages"),OWNER,null).andExpect(status().isOk()).andExpect(content().json(before));
        req(post(staff(HISTORY)+"/messages"),PRIOR,prior).andExpect(status().isForbidden());

        // A deliberate V59 self-claim, not the recovery, assigns the exact new actor.
        claim(HISTORY,LATER,2);
        execute("update school_membership set active=true where school_id='%s' and subject='%s'".formatted(HISTORY,PRIOR));
        req(get(staff(HISTORY)+"/messages"),PRIOR,null).andExpect(status().isOk()).andExpect(content().json(before));
        req(post(staff(HISTORY)+"/messages"),PRIOR,prior).andExpect(status().isForbidden());
        req(put(staff(HISTORY)+"/resolution"),PRIOR,"{\"expectedRevision\":3,\"resolution\":\"Not authorized\"}")
            .andExpect(status().isForbidden());
        req(post(staff(HISTORY)+"/messages"),LATER,note(UUID.randomUUID(),"Synthetic new owner"))
            .andExpect(status().isCreated()).andExpect(jsonPath("$.sequence").value(3));
        req(get(own(HISTORY)+"/messages"),OWNER,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(3));
        assertThat(recoveries(HISTORY)).isOne();
        assertThat(scalar("""
            select count(*) from helpdesk_ticket where school_id='%s' and id='%s' and creator_subject='%s'
              and assigned_subject='%s' and revision=3 and state='IN_PROGRESS' and closed_at is null and resolution is null
            """.formatted(HISTORY,TICKET,OWNER,LATER))).isOne();
    }

    @Test
    void restoredPriorManageWhileWaitingPreventsRecovery() throws Exception {
        claim(RESTORE,PRIOR,0);
        remove(RESTORE,PRIOR,OWNER_MANAGE_ROLE);
        req(get(recovery(RESTORE)),SUPERVISOR,null).andExpect(status().isOk()).andExpect(jsonPath("$.canReturnToQueue").value(true));
        assertThat(duringLock(RESTORE, ()->addMemberRole(RESTORE,PRIOR,OWNER_MANAGE_ROLE))).isEqualTo(409);
        req(get(recovery(RESTORE)),SUPERVISOR,null).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1))
            .andExpect(jsonPath("$.canReturnToQueue").value(false));
        assertThat(recoveries(RESTORE)).isZero();
    }

    @Test
    void recoveryAuthorityIsReprovedAfterExactRowWait() throws Exception {
        claim(REVOKE,PRIOR,0);
        remove(REVOKE,PRIOR,OWNER_MANAGE_ROLE);
        assertThat(duringLock(REVOKE, ()->remove(REVOKE,SUPERVISOR,RECOVERY_ROLE))).isEqualTo(403);
        req(get(own(REVOKE)),OWNER,null).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1))
            .andExpect(jsonPath("$.state").value("IN_PROGRESS"));
        assertThat(recoveries(REVOKE)).isZero();
    }

    @Test
    void exactConcurrentMemberCancellationAndRecoveryAcceptOnlyOneRevision() throws Exception {
        claim(CANCEL,PRIOR,0);
        remove(CANCEL,PRIOR,OWNER_MANAGE_ROLE);
        try(var pool=Executors.newFixedThreadPool(2)){
            var go=new CountDownLatch(1);
            var recovery=pool.submit(()->{gate(go);return code(req(put(recovery(CANCEL)),SUPERVISOR,rev(1)));});
            var cancellation=pool.submit(()->{gate(go);return code(req(put(own(CANCEL)+"/cancellation"),OWNER,rev(1)));});
            go.countDown();
            int recovered=recovery.get(15,TimeUnit.SECONDS), cancelled=cancellation.get(15,TimeUnit.SECONDS);
            assertThat(List.of(recovered,cancelled)).containsExactlyInAnyOrder(200,409);
            assertThat(recoveries(CANCEL)).isEqualTo(recovered==200?1:0);
            req(get(own(CANCEL)),OWNER,null).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(2))
                .andExpect(jsonPath("$.state").value(recovered==200?"OPEN":"CANCELLED"));
        }
    }

    @Test
    void ownMemberAppendSerializesThroughRecoveryWithoutLosingHistory() throws Exception {
        claim(ADD,PRIOR,0);
        remove(ADD,PRIOR,OWNER_MANAGE_ROLE);
        try(var pool=Executors.newFixedThreadPool(2)){
            var go=new CountDownLatch(1);
            var recovery=pool.submit(()->{gate(go);return code(req(put(recovery(ADD)),SUPERVISOR,rev(1)));});
            var append=pool.submit(()->{gate(go);return code(req(post(own(ADD)+"/messages"),OWNER,
                note(id(50),"Synthetic append alongside recovery")));});
            go.countDown();
            assertThat(recovery.get(15,TimeUnit.SECONDS)).isEqualTo(200);
            assertThat(append.get(15,TimeUnit.SECONDS)).isEqualTo(201);
        }
        req(get(own(ADD)+"/messages"),OWNER,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1))
            .andExpect(jsonPath("$[0].body").value("Synthetic append alongside recovery"));
        req(get(own(ADD)),OWNER,null).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(2))
            .andExpect(jsonPath("$.state").value("OPEN"));
        assertThat(recoveries(ADD)).isOne();
        assertThat(scalar("select count(*) from audit_event where school_id='%s' and action='helpdesk.message.appended'".formatted(ADD)))
            .isOne();
    }

    @Test
    void cappedRevisionIsNeverOfferedForRecovery() throws Exception {
        claim(CAP,PRIOR,0);
        remove(CAP,PRIOR,OWNER_MANAGE_ROLE);
        execute("update helpdesk_ticket set revision=9007199254740991 where school_id='%s' and id='%s'".formatted(CAP,TICKET));
        req(get(recovery(CAP)),SUPERVISOR,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.revision").value(9007199254740991L)).andExpect(jsonPath("$.canReturnToQueue").value(false));
        req(put(recovery(CAP)),SUPERVISOR,rev(9007199254740990L)).andExpect(status().isConflict());
        assertThat(recoveries(CAP)).isZero();
    }

    private int duringLock(UUID school,Operation mutation)throws Exception {
        try(var pool=Executors.newSingleThreadExecutor(); var block=db()){
            block.setAutoCommit(false);
            try(var statement=block.createStatement()){
                statement.execute("select id from helpdesk_ticket where school_id='%s' and id='%s' for update".formatted(school,TICKET));
            }
            var pending=pool.submit(()->code(req(put(recovery(school)),SUPERVISOR,rev(1))));
            try{
                var until=System.nanoTime()+TimeUnit.SECONDS.toNanos(7);
                boolean waiting=false;
                while(System.nanoTime()<until&&!waiting) {
                    waiting=scalar("""
                        select count(*) from pg_stat_activity where datname=current_database() and usename='edu_app'
                          and wait_event_type='Lock' and query ilike '%select state,revision,assigned_subject%'
                          and query ilike '%for update%'
                        """)>0;
                    if(!waiting)Thread.sleep(15);
                }
                assertThat(waiting).isTrue();
                mutation.run();
            }finally{block.rollback();}
            return pending.get(10,TimeUnit.SECONDS);
        }
    }

    private interface Operation {void run()throws Exception;}
    private static void gate(CountDownLatch go)throws Exception{if(!go.await(5,TimeUnit.SECONDS))throw new AssertionError("Synthetic timing");}
    private void claim(UUID school,String actor,long revision)throws Exception{
        req(put(staff(school)+"/claim"),actor,rev(revision)).andExpect(status().isOk());
    }
    private ResultActions req(MockHttpServletRequestBuilder request,String actor,String value)throws Exception {
        if(value!=null)request.contentType(MediaType.APPLICATION_JSON).content(value);
        return mvc.perform(request.with(jwt().jwt(j->j.subject(actor))));
    }
    private static int code(ResultActions result)throws Exception{return result.andReturn().getResponse().getStatus();}
    private JsonNode body(ResultActions result)throws Exception{return json.readTree(result.andReturn().getResponse().getContentAsString());}
    private static List<String> fields(JsonNode body){var list=new ArrayList<String>();body.fieldNames().forEachRemaining(list::add);return list;}
    private static String root(UUID school){return "/api/v1/schools/"+school;}
    private static String own(UUID school){return root(school)+"/my-helpdesk/tickets/"+TICKET;}
    private static String staff(UUID school){return root(school)+"/helpdesk/queue/"+TICKET;}
    private static String recovery(UUID school){return staff(school)+"/recovery";}
    private static String rev(long revision){return "{\"expectedRevision\":"+revision+"}";}
    private static String note(UUID op,String body){return "{\"operationId\":\""+op+"\",\"body\":\""+body+"\"}";}
    private static UUID id(int tail){return UUID.fromString("aa890000-0000-0000-0000-%012x".formatted(tail));}
    private static Connection db()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),
        System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static void execute(String sql)throws Exception{try(var c=db();var s=c.createStatement()){s.execute(sql);}}
    private static long scalar(String sql)throws Exception{try(var c=db();var s=c.createStatement();var r=s.executeQuery(sql)){r.next();return r.getLong(1);}}
    private static long recoveries(UUID school)throws Exception{
        return scalar("select count(*) from audit_event where school_id='%s' and action='helpdesk.ticket.requeued'".formatted(school));
    }
    private static void addMemberRole(UUID school,String actor,UUID role)throws Exception{
        execute("insert into membership_role values('%s','%s','%s')".formatted(school,actor,role));
    }
    private static void remove(UUID school,String actor,UUID role)throws Exception{
        execute("delete from membership_role where school_id='%s' and subject='%s' and role_id='%s'".formatted(school,actor,role));
    }
    private static void grant(UUID school,UUID role,String actor,String... permissions)throws Exception {
        execute("insert into school_role(school_id,id,label) values('%s','%s','Synthetic support %s')".formatted(school,role,role.toString().substring(34)));
        addMemberRole(school,actor,role);
        for(String p:permissions)execute("insert into role_permission values('%s','%s','%s')".formatted(school,role,p));
    }
}
