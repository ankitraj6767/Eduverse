package com.eduverse;

import java.sql.Connection;
import java.sql.DriverManager;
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
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc(print=MockMvcPrint.NONE,printOnlyOnFailure=false)
@Import(HostelInventoryCurrentReadAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class HostelInventoryCurrentReadAuthorityTest {
    static final UUID B=id(1),R=id(2),D=id(3),INACTIVE=id(4),MISSING=id(5);
    static final String ACTOR="synthetic-hostel-current-reader",PEER="synthetic-hostel-current-peer",READ="hostel.inventory.read",MANAGE="hostel.inventory.manage";
    static final String BUILD="/buildings/"+B, ROOM=BUILD+"/rooms/"+R, BED=ROOM+"/beds/"+D;
    @Autowired MockMvc mvc;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic inventory identities");};}}
    record Fixture(UUID school,UUID role,String actor,String label){
        String root(){return "/api/v1/schools/"+school+"/hostel";}
    }
    @Test void exactExistingHierarchyPagingInactiveAndPeerRemainUnchanged()throws Exception{
        var f=fixture(ACTOR,"Cedar");var peer=fixture(PEER,"Willow");var a=snapshot(f);var b=snapshot(peer);
        for(String suffix:List.of("/buildings",BUILD,BUILD+"/rooms",ROOM,ROOM+"/beds",BED))
            request(f,ACTOR,suffix).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"));
        request(f,ACTOR,"/buildings").andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].label").value("Cedar building"));
        request(f,ACTOR,ROOM+"/beds").andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].id").value(D.toString()));
        request(f,ACTOR,ROOM+"/beds?after="+D).andExpect(status().isOk()).andExpect(content().json("[]"));
        request(f,ACTOR,ROOM+"/beds/"+INACTIVE).andExpect(status().isNotFound());
        request(f,ACTOR,ROOM+"/beds/"+INACTIVE+"?includeInactive=true").andExpect(status().isOk()).andExpect(jsonPath("$.active").value(false));
        request(f,ACTOR,BUILD+"/rooms/"+MISSING+"/beds").andExpect(status().isNotFound());
        request(peer,PEER,BUILD).andExpect(jsonPath("$.label").value("Willow building"));
        request(peer,ACTOR,BED).andExpect(status().isForbidden());
        try(var c=db()){
            exec(c,"delete from role_permission where school_id=? and role_id=? and permission=?",f.school(),f.role(),MANAGE);
        }
        request(f,ACTOR,BED).andExpect(status().isOk());
        request(f,ACTOR,ROOM+"/beds?includeInactive=true").andExpect(status().isForbidden());
        assertThat(snapshot(f)).isEqualTo(a);assertThat(snapshot(peer)).isEqualTo(b);
    }
    @Test void initialDenialDoesNotWaitForFutureGrantAndAuthorizedKeyWaitReproves()throws Exception{
        var f=fixture(ACTOR,"Cedar");var before=snapshot(f);
        try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            exec(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:school-module:"+f.school()+":hostel");
            try{
                exec(observer,"delete from role_permission where school_id=? and role_id=? and permission=?",f.school(),f.role(),READ);
                var denied=pool.submit(()->request(f,ACTOR,BED).andReturn().getResponse());
                assertThat(denied.get(10,TimeUnit.SECONDS).getStatus()).isEqualTo(403);
                exec(observer,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",f.school(),f.role(),READ);
            }finally{blocker.rollback();}
        }
        request(f,ACTOR,BED).andExpect(status().isOk());
        try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
            exec(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:school-module:"+f.school()+":hostel");
            var pending=pool.submit(()->request(f,ACTOR,BED).andReturn().getResponse());
            try{
                await(observer,pid,"%module_lock%",pending);
                exec(observer,"delete from role_permission where school_id=? and role_id=? and permission=?",f.school(),f.role(),READ);
            }finally{blocker.rollback();}
            assertThat(pending.get(30,TimeUnit.SECONDS).getStatus()).isEqualTo(403);
        }
        assertThat(snapshot(f)).isEqualTo(before);
    }
    @Test void actualHierarchyAndLeafWaitsReproveIncludingMissingEmptyAndInactive()throws Exception{
        for(String gate:List.of("building","room","bed","empty","missing","inactive","member","school","module")){
            var f=fixture(ACTOR,"Cedar");var peer=fixture(PEER,"Willow");var before=snapshot(f);var other=snapshot(peer);
            String table=switch(gate){case "building"->"hostel_building";case "room","missing"->"hostel_room";default->"hostel_bed";};
            String suffix=switch(gate){
                case "empty"->ROOM+"/beds?after="+INACTIVE;
                case "missing"->BUILD+"/rooms/"+MISSING+"/beds";
                case "inactive"->ROOM+"/beds/"+INACTIVE+"?includeInactive=true";
                default->BED;
            };
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                if(gate.equals("building"))exec(blocker,"select id from hostel_building where school_id=? and id=? for update",f.school(),B);
                else if(gate.equals("room"))exec(blocker,"select id from hostel_room where school_id=? and building_id=? and id=? for update",f.school(),B,R);
                else exec(blocker,"lock table "+table+" in access exclusive mode");
                var pending=pool.submit(()->request(f,ACTOR,suffix).andReturn().getResponse());
                try{
                    await(observer,pid,"%from "+table+"%",pending);
                    exec(observer,switch(gate){
                        case "member"->"update school_membership set active=false where school_id=? and subject=?";
                        case "school"->"update school set active=false where id=?";
                        case "module"->"update school_module_setting set enabled=false where school_id=? and module_key=?";
                        default->"delete from role_permission where school_id=? and role_id=? and permission=?";
                    },switch(gate){
                        case "member"->new Object[]{f.school(),ACTOR};
                        case "school"->new Object[]{f.school()};
                        case "module"->new Object[]{f.school(),"hostel"};
                        default->new Object[]{f.school(),f.role(),gate.equals("inactive")?MANAGE:READ};
                    });
                }finally{blocker.rollback();}
                var denied=pending.get(30,TimeUnit.SECONDS);
                assertThat(denied.getStatus()).as(gate).isEqualTo(403);
                assertThat(denied.getHeader("Cache-Control")).contains("no-store");
                assertThat(denied.getContentAsString()).doesNotContain("Cedar building","Synthetic room","BED-ONE","BED-TWO");
            }
            assertThat(snapshot(f)).isEqualTo(before);assertThat(snapshot(peer)).isEqualTo(other);
        }
    }
    private ResultActions request(Fixture f,String actor,String suffix)throws Exception{
        return mvc.perform(get(f.root()+suffix).with(jwt().jwt(j->j.subject(actor))));
    }
    private static Fixture fixture(String actor,String label)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic inventory','#164E63','UTC','en-IN',false)",school,"synth-hostel-ro-"+school);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'hostel',true,1)",school);
            exec(c,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic inventory reader')",school,role);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,actor,role);
            exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?),(?,?,?)",school,role,READ,school,role,MANAGE);
            exec(c,"insert into hostel_building(school_id,id,code,label) values (?,?,'BUILD-ONE',?)",school,B,label+" building");
            exec(c,"insert into hostel_room(school_id,building_id,id,code,label,floor_label,capacity) values (?,?,?,'ROOM-ONE','Synthetic room','Ground',2)",school,B,R);
            exec(c,"insert into hostel_bed(school_id,building_id,room_id,id,code,active) values (?,?,?,?,'BED-ONE',true),(?,?,?,?,'BED-TWO',false)",school,B,R,D,school,B,R,INACTIVE);
            c.commit();
        }
        return new Fixture(school,role,actor,label);
    }
    private static List<String> snapshot(Fixture f)throws Exception{
        try(var c=db()){
            var out=new java.util.ArrayList<String>();
            for(String table:List.of("hostel_building","hostel_room","hostel_bed","audit_event")){
                try(var p=c.prepareStatement("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                    p.setObject(1,f.school());try(var r=p.executeQuery()){r.next();out.add(r.getString(1));}
                }
            }
            return List.copyOf(out);
        }
    }
    private static void await(Connection observer,long blocker,String marker,java.util.concurrent.Future<?> pending)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(observer,"select count(*) from pg_stat_activity where wait_event_type='Lock' and cast(? as integer)=any(pg_blocking_pids(pid)) and query ilike ?",blocker,marker)==0){
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected inventory wait: "+marker);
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
    private static UUID id(int n){return UUID.fromString("a17d0000-0000-4000-8000-%012d".formatted(n));}
}
