package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.util.List;
import java.util.Set;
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
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc(print=MockMvcPrint.NONE,printOnlyOnFailure=false)
@Import(OwnConferenceScheduleTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class OwnConferenceScheduleTest {
    private static final String ACTOR="synthetic-own-conference-actor",PEER="synthetic-own-conference-peer",
        MANAGER="synthetic-own-conference-manager",FOREIGN="synthetic-own-conference-foreign";
    private static final UUID YEAR=id(1),CLASS=id(2),OTHER_CLASS=id(3),
        FIRST=id(11),PEER_SLOT=id(12),SECOND=id(13),OTHER_SLOT=id(14),CHILD=id(15),BOOKING=id(16);
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic identities only");};}}
    record Fixture(UUID school,UUID role,String actor){
        String own(UUID cls){return "/api/v1/schools/"+school+"/academic-years/"+YEAR+"/classes/"+cls+"/my-conference-slots";}
        String legacy(){return "/api/v1/schools/"+school+"/academic-years/"+YEAR+"/classes/"+CLASS+"/conference-slots";}
    }

    @Test void ownOnlyCurrentAssignedGrantEvenWithManagerAndExactPaginationNoIdentities()throws Exception{
        var f=fixture(ACTOR);var foreign=fixture(FOREIGN);
        var before=snapshot(f);var foreignBefore=snapshot(foreign);
        var response=read(f,ACTOR,CLASS).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.length()").value(2)).andExpect(jsonPath("$[0].id").value(FIRST.toString()))
            .andExpect(jsonPath("$[0].reserved").value(true)).andExpect(jsonPath("$[1].id").value(SECOND.toString()))
            .andExpect(jsonPath("$[1].state").value("CANCELLED")).andReturn().getResponse();
        var rows=json.readTree(response.getContentAsByteArray());
        for(var row:rows){
            var fields=new java.util.HashSet<String>();row.fieldNames().forEachRemaining(fields::add);
            assertThat(fields).isEqualTo(Set.of("id","label","facilitatorLabel","startsAt","endsAt","timezone","state","revision","reserved"));
        }
        assertThat(response.getContentAsString()).doesNotContain("Synthetic peer slot","Synthetic other class slot",PEER,ACTOR,CHILD.toString(),BOOKING.toString());
        mvc.perform(get(f.own(CLASS)).queryParam("limit","1").with(auth(ACTOR)))
            .andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].id").value(FIRST.toString()));
        mvc.perform(get(f.own(CLASS)).queryParam("limit","1").queryParam("after",FIRST.toString()).with(auth(ACTOR)))
            .andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].id").value(SECOND.toString()));
        mvc.perform(get(f.own(CLASS)).queryParam("after",SECOND.toString()).with(auth(ACTOR)))
            .andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        read(f,PEER,CLASS).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1))
            .andExpect(jsonPath("$[0].id").value(PEER_SLOT.toString()));
        read(f,ACTOR,OTHER_CLASS).andExpect(status().isForbidden());
        read(f,MANAGER,CLASS).andExpect(status().isForbidden());
        read(foreign,ACTOR,CLASS).andExpect(status().isForbidden());
        // Existing manager and own lanes remain distinct even with both grants.
        try(var c=db()){exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'conferences.slots.manage')",f.school(),f.role());}
        read(f,ACTOR,CLASS).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(2));
        mvc.perform(get(f.legacy()).with(auth(ACTOR))).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(3));
        assertThat(snapshot(f)).isEqualTo(before);assertThat(snapshot(foreign)).isEqualTo(foreignBefore);
    }

    @Test void exactClosedQueriesAndMalformedActorAreRejectedBeforePrivateRows()throws Exception{
        var f=fixture(ACTOR);var before=snapshot(f);
        for(var req:List.of(get(f.own(CLASS)).queryParam("facilitatorSubject",PEER),
            get(f.own(CLASS)).queryParam("limit","01"),get(f.own(CLASS)).queryParam("limit","1","2"),
            get(f.own(CLASS)).queryParam("limit","0"),get(f.own(CLASS)).queryParam("after",""),
            get(f.own(CLASS)).content("{}"))){
            mvc.perform(req.with(auth(ACTOR))).andExpect(status().isBadRequest());
        }
        for(var malformed:List.of(ACTOR+Character.toString(0),ACTOR+(char)0xD83D,ACTOR+(char)0xDE00)){
            read(f,malformed,CLASS).andExpect(status().isUnauthorized());
        }
        try(var c=db()){exec(c,"update school_module_setting set enabled=false where school_id=? and module_key='conferences'",f.school());}
        read(f,ACTOR,CLASS).andExpect(status().isForbidden());
        assertThat(snapshot(f)).isEqualTo(before);
    }

    @Test void actualSlotQueryWaitRechecksAllCurrentScopeAndNeverBroadensOnManagerGain()throws Exception{
        for(String mode:List.of("grant","member","module","assignment","managerGain")){
            var f=fixture(ACTOR);var foreign=fixture(FOREIGN);var before=snapshot(f);var foreignBefore=snapshot(foreign);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                exec(blocker,"lock table school_conference_slot in access exclusive mode");
                var pending=pool.submit(()->read(f,ACTOR,CLASS).andReturn().getResponse());
                try{
                    await(observer,pid,pending);
                    try(var c=db()){
                        switch(mode){
                            case "grant"->exec(c,"delete from role_permission where school_id=? and role_id=? and permission='conferences.slots.assigned'",f.school(),f.role());
                            case "member"->exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),ACTOR);
                            case "module"->exec(c,"update school_module_setting set enabled=false where school_id=? and module_key='conferences'",f.school());
                            case "assignment"->exec(c,"delete from class_staff where school_id=? and year_id=? and class_id=? and subject=?",f.school(),YEAR,CLASS,ACTOR);
                            case "managerGain"->exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'conferences.slots.manage')",f.school(),f.role());
                            default->throw new AssertionError();
                        }
                    }
                }finally{blocker.rollback();}
                var result=pending.get(30,TimeUnit.SECONDS);
                assertThat(result.getStatus()).as(mode).isEqualTo(mode.equals("managerGain")?200:403);
                assertThat(result.getHeader("Cache-Control")).contains("no-store");
                assertThat(result.getContentAsString()).doesNotContain("Synthetic peer slot","Synthetic other class slot",CHILD.toString(),BOOKING.toString());
                if(mode.equals("managerGain"))assertThat(json.readTree(result.getContentAsByteArray()).size()).isEqualTo(2);
                else assertThat(result.getContentAsString()).doesNotContain("Synthetic first slot","Synthetic second slot");
            }
            assertThat(snapshot(f)).isEqualTo(before);assertThat(snapshot(foreign)).isEqualTo(foreignBefore);
        }
    }

    private ResultActions read(Fixture f,String actor,UUID cls)throws Exception{
        return mvc.perform(get(f.own(cls)).with(auth(actor)));
    }
    private static org.springframework.test.web.servlet.request.RequestPostProcessor auth(String actor){return jwt().jwt(j->j.subject(actor));}
    private static Fixture fixture(String actor)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID(),peerRole=UUID.randomUUID(),managerRole=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic conference school','#164E63','UTC','en-IN',false)",school,"synth-own-conference-"+school);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'conferences',true,1)",school);
            exec(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',current_date-4,current_date+14)",school,YEAR);
            exec(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A'),(?,?,?,'Synthetic class','B')",school,YEAR,CLASS,school,YEAR,OTHER_CLASS);
            exec(c,"insert into school_membership(school_id,subject) values (?,?),(?,?),(?,?)",school,actor,school,PEER,school,MANAGER);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic assigned'),(?,?,'Synthetic peer'),(?,?,'Synthetic manager')",school,role,school,peerRole,school,managerRole);
            exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'conferences.slots.assigned'),(?,?,'conferences.slots.assigned'),(?,?,'conferences.slots.manage')",school,role,school,peerRole,school,managerRole);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?),(?,?,?),(?,?,?)",school,actor,role,school,PEER,peerRole,school,MANAGER,managerRole);
            exec(c,"insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values (?,?,?,?,false),(?,?,?,?,false),(?,?,?,?,false)",school,YEAR,CLASS,actor,school,YEAR,CLASS,PEER,school,YEAR,CLASS,MANAGER);
            exec(c,"insert into student(school_id,id,student_number,display_name) values (?,?,'SYN-CONF-OWN','Synthetic learner')",school,CHILD);
            exec(c,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,YEAR,CHILD,CLASS);
            exec(c,"insert into guardian_relationship(school_id,student_id,subject) values (?,?,?)",school,CHILD,PEER);
            for(var id:List.of(FIRST,PEER_SLOT,SECOND,OTHER_SLOT)){
                exec(c,"""
                    insert into school_conference_slot(school_id,year_id,class_id,id,facilitator_subject,facilitator_label,label,timezone,service_on,starts_at,ends_at,state,revision)
                    values (?,?,?,?,?,'Synthetic educator',?,'UTC',current_date+1,
                      (current_date+1+time '09:00') at time zone 'UTC',(current_date+1+time '09:20') at time zone 'UTC',?,?)
                    """,school,YEAR,id.equals(OTHER_SLOT)?OTHER_CLASS:CLASS,id,id.equals(PEER_SLOT)?PEER:actor,
                    id.equals(FIRST)?"Synthetic first slot":id.equals(SECOND)?"Synthetic second slot":id.equals(PEER_SLOT)?"Synthetic peer slot":"Synthetic other class slot",
                    id.equals(SECOND)?"CANCELLED":"OPEN",id.equals(SECOND)?1:0);
            }
            exec(c,"insert into school_conference_booking(school_id,id,slot_id,student_id,guardian_subject) values (?,?,?,?,?)",school,BOOKING,FIRST,CHILD,PEER);
            c.commit();return new Fixture(school,role,actor);
        }
    }

    private static List<String> snapshot(Fixture f)throws Exception{
        try(var c=db()){
            var result=new java.util.ArrayList<String>();
            for(String table:List.of("school_conference_slot","school_conference_booking","audit_event")){
                try(var p=c.prepareStatement("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                    p.setObject(1,f.school());try(var r=p.executeQuery()){r.next();result.add(r.getString(1));}
                }
            }
            return List.copyOf(result);
        }
    }
    private static void await(Connection observer,long blocker,java.util.concurrent.Future<?> pending)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(observer,"select count(*) from pg_stat_activity where datname=current_database() and usename='edu_app' and wait_event_type='Lock' and cast(? as integer)=any(pg_blocking_pids(pid)) and query ilike '%from school_conference_slot c%'",blocker)==0){
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected own slot read wait");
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
    private static UUID id(int n){return UUID.fromString("a82e0000-0000-4000-8000-%012d".formatted(n));}
}
