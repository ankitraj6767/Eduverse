package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(SchoolHostelInventoryTest.TestJwt.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class HostelInventoryCreateAuthorityTest {
    private static final String MANAGER="synthetic-hostel-create-manager",READER="synthetic-hostel-create-reader";
    private static final UUID BUILDING=id(1),ROOM=id(2),BED=id(3),STUDENT=id(4),ALLOCATION=id(5),ROLE=id(6),READ_ROLE=id(7);
    private static final Set<String> BUILDING_FIELDS=Set.of("id","code","label","active","revision");
    private static final Set<String> ROOM_FIELDS=Set.of("id","buildingId","code","label","floorLabel","capacity","active","revision");
    private static final Set<String> BED_FIELDS=Set.of("id","buildingId","roomId","code","active","revision");
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;

    @Test
    void exactPrivateCreateReceiptsAndPointReadPreserveExistingAllocationAndPeer()throws Exception{
        var school=seed();
        var peer=seed();
        var peerBefore=snapshot(peer);
        var allocationBefore=allocations(school);
        for(String kind:List.of("building","room","bed"))create(school,kind,READER).andExpect(status().isForbidden());
        var building=receipt(create(school,"building",MANAGER),"building");
        UUID newBuilding=UUID.fromString(building.get("id").asText());
        assertThat(building.get("code").asText()).isEqualTo("NEW-BUILDING");
        assertThat(building.get("label").asText()).isEqualTo("New building");
        assertThat(point(school,buildings(school)+"/"+newBuilding)).isEqualTo(building);
        var room=receipt(act(post(buildings(school)+"/"+newBuilding+"/rooms"),MANAGER,
            "{\"code\":\"new-room\",\"label\":\"New room\",\"floorLabel\":\"Floor 1\",\"capacity\":1}"),"room");
        UUID newRoom=UUID.fromString(room.get("id").asText());
        assertThat(room.get("buildingId").asText()).isEqualTo(newBuilding.toString());
        assertThat(room.get("code").asText()).isEqualTo("NEW-ROOM");
        assertThat(room.get("label").asText()).isEqualTo("New room");
        assertThat(room.get("floorLabel").asText()).isEqualTo("Floor 1");
        assertThat(room.get("capacity").asInt()).isOne();
        var roomPath=buildings(school)+"/"+newBuilding+"/rooms/"+newRoom;
        assertThat(point(school,roomPath)).isEqualTo(room);
        var bed=receipt(act(post(roomPath+"/beds"),MANAGER,"{\"code\":\"new-bed\"}"),"bed");
        UUID newBed=UUID.fromString(bed.get("id").asText());
        assertThat(bed.get("buildingId").asText()).isEqualTo(newBuilding.toString());
        assertThat(bed.get("roomId").asText()).isEqualTo(newRoom.toString());
        assertThat(bed.get("code").asText()).isEqualTo("NEW-BED");
        assertThat(point(school,roomPath+"/beds/"+newBed)).isEqualTo(bed);
        var before=snapshot(school);
        create(school,"building",MANAGER).andExpect(status().isConflict());
        act(post(buildings(school)+"/"+newBuilding+"/rooms"),MANAGER,
            "{\"code\":\"new-room\",\"label\":\"Duplicate\",\"floorLabel\":\"Floor 2\",\"capacity\":2}").andExpect(status().isConflict());
        act(post(roomPath+"/beds"),MANAGER,"{\"code\":\"other-bed\"}").andExpect(status().isConflict());
        act(post(buildings(school)+"/"+id(999)+"/rooms"),MANAGER,
            "{\"code\":\"missing\",\"label\":\"Missing\",\"floorLabel\":\"Floor 2\",\"capacity\":2}").andExpect(status().isNotFound());
        assertThat(snapshot(school)).isEqualTo(before);
        assertThat(snapshot(peer)).isEqualTo(peerBefore);
        assertThat(allocations(school)).isEqualTo(allocationBefore);
        try(var c=db()){
            scope(c,school);
            try(var q=c.prepareStatement("""
                select count(*) from audit_event where school_id=? and actor_subject=? and
                ((action='hostel.building.created' and resource_id=? and target_resource_id is null)
                 or (action='hostel.room.created' and resource_id=? and target_resource_id=?)
                 or (action='hostel.bed.created' and resource_id=? and target_resource_id=?))
                """)){
                q.setObject(1,school);q.setString(2,MANAGER);
                q.setObject(3,newBuilding);q.setObject(4,newRoom);q.setObject(5,newBuilding);
                q.setObject(6,newBed);q.setObject(7,newRoom);
                try(var row=q.executeQuery()){assertThat(row.next()).isTrue();assertThat(row.getLong(1)).isEqualTo(3);}
            }
        }
    }

    @Test
    void threeRealAuditWaitsRevokeExistingCreateAuthorityAndRollBackExactOwnerRows()throws Exception{
        var peer=seed();
        var peerBefore=snapshot(peer);
        for(String kind:List.of("building","room","bed")){
            var school=seed();
            var before=snapshot(school);
            try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);
                try(var q=blocker.createStatement()){q.execute("lock table audit_event in access exclusive mode");}
                var pending=pool.submit(()->create(school,kind,MANAGER).andReturn().getResponse());
                try{
                    awaitWait(blocker,"insert into audit_event");
                    setGrant(school,false);
                }finally{blocker.rollback();}
                var denied=pending.get(10,TimeUnit.SECONDS);
                assertThat(denied.getStatus()).as(kind).isEqualTo(403);
                var problem=json.readTree(denied.getContentAsByteArray());
                assertThat(problem.has("id")).isFalse();
                assertThat(problem.has("revision")).isFalse();
            }
            assertThat(snapshot(school)).as(kind).isEqualTo(before);
            assertThat(snapshot(peer)).isEqualTo(peerBefore);
        }
    }

    @Test
    void initiallyDeniedCreatesNeverWaitForModuleGrantAndFreshAuthorizedWaitReproves()throws Exception{
        var peer=seed();
        var peerBefore=snapshot(peer);
        for(String kind:List.of("building","room","bed")){
            var school=seed();
            var before=snapshot(school);
            var allocationBefore=allocations(school);
            setGrant(school,false);
            try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);
                try(var q=blocker.prepareStatement("select pg_advisory_xact_lock(hashtextextended(?,0))")){
                    q.setString(1,"eduverse:school-module:"+school+":hostel");q.executeQuery().close();
                }
                var denied=pool.submit(()->create(school,kind,MANAGER).andReturn().getResponse().getStatus());
                try{
                    assertThat(denied.get(5,TimeUnit.SECONDS)).as(kind).isEqualTo(403);
                    setGrant(school,true);
                    var pending=pool.submit(()->create(school,kind,MANAGER).andReturn().getResponse().getStatus());
                    awaitWait(blocker,"as module_lock");
                    setGrant(school,false);
                    blocker.rollback();
                    assertThat(pending.get(10,TimeUnit.SECONDS)).as(kind).isEqualTo(403);
                }finally{blocker.rollback();}
            }
            assertThat(snapshot(school)).isEqualTo(before);
            assertThat(snapshot(peer)).isEqualTo(peerBefore);
            setGrant(school,true);
            receipt(create(school,kind,MANAGER),kind);
            assertThat(allocations(school)).isEqualTo(allocationBefore);
            assertThat(snapshot(peer)).isEqualTo(peerBefore);
        }
    }

    private ResultActions create(UUID school,String kind,String actor)throws Exception{
        var root=buildings(school);
        return switch(kind){
            case "building" -> act(post(root),actor,"{\"code\":\" new-building \",\"label\":\" New building \"}");
            case "room" -> act(post(root+"/"+BUILDING+"/rooms"),actor,
                "{\"code\":\"new-room\",\"label\":\"New room\",\"floorLabel\":\"Floor 1\",\"capacity\":2}");
            case "bed" -> act(post(root+"/"+BUILDING+"/rooms/"+ROOM+"/beds"),actor,"{\"code\":\"new-bed\"}");
            default -> throw new AssertionError("Unexpected synthetic create kind");
        };
    }
    private JsonNode point(UUID school,String path)throws Exception{
        var raw=mvc.perform(get(path).with(jwt().jwt(j->j.subject(READER))))
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(content().contentType(MediaType.APPLICATION_JSON)).andReturn().getResponse();
        return json.readTree(raw.getContentAsByteArray());
    }
    private ResultActions act(org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder request,String actor,String body)throws Exception{
        return mvc.perform(request.with(jwt().jwt(j->j.subject(actor))).contentType(MediaType.APPLICATION_JSON).content(body));
    }
    private JsonNode receipt(ResultActions response,String kind)throws Exception{
        var raw=response.andExpect(status().isCreated()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(content().contentType(MediaType.APPLICATION_JSON)).andReturn().getResponse();
        assertThat(raw.getContentAsByteArray().length).isBetween(1,4096);
        assertThat(raw.getHeader("Content-Range")).isNull();
        var value=json.readTree(raw.getContentAsByteArray());
        assertThat(value.isObject()).isTrue();
        var keys=new HashSet<String>();value.fieldNames().forEachRemaining(keys::add);
        assertThat(keys).isEqualTo(switch(kind){
            case "building" -> BUILDING_FIELDS;
            case "room" -> ROOM_FIELDS;
            case "bed" -> BED_FIELDS;
            default -> throw new AssertionError();
        });
        assertThat(UUID.fromString(value.get("id").asText()).version()).isEqualTo(4);
        assertThat(value.get("active").isBoolean()).isTrue();
        assertThat(value.get("active").asBoolean()).isTrue();
        assertThat(value.get("revision").isIntegralNumber()).isTrue();
        assertThat(value.get("revision").asLong()).isZero();
        return value;
    }
    private static String buildings(UUID school){return "/api/v1/schools/"+school+"/hostel/buildings";}
    private static UUID id(long n){return new UUID(0xa680000000004000L,0x8000000000000000L+n);}
    private static Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static void scope(Connection c,UUID school)throws Exception{
        c.setAutoCommit(false);
        try(var q=c.prepareStatement("select set_config('eduverse.school_id',?,true)")){
            q.setString(1,school.toString());q.execute();
        }
    }
    private static void update(Connection c,String sql,Object...params)throws Exception{
        try(var q=c.prepareStatement(sql)){
            for(int i=0;i<params.length;i++)q.setObject(i+1,params[i]);
            assertThat(q.executeUpdate()).isOne();
        }
    }
    private static void setGrant(UUID school,boolean enabled)throws Exception{
        try(var c=db()){
            scope(c,school);
            if(enabled)update(c,"insert into membership_role values (?,?,?)",school,MANAGER,ROLE);
            else update(c,"delete from membership_role where school_id=? and subject=? and role_id=?",school,MANAGER,ROLE);
            c.commit();
        }
    }
    private static UUID seed()throws Exception{
        var school=UUID.randomUUID();
        try(var c=db()){
            scope(c,school);
            update(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic hostel school','#164E63','UTC','en-IN',false)",
                school,"hostel-proof-"+school);
            update(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'hostel',true,1)",school);
            for(String actor:List.of(MANAGER,READER)){
                var role=actor.equals(MANAGER)?ROLE:READ_ROLE;
                update(c,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
                update(c,"insert into school_role(school_id,id,label) values (?,?,?)",school,role,actor);
                update(c,"insert into membership_role values (?,?,?)",school,actor,role);
                update(c,"insert into role_permission values (?,?,?)",school,role,actor.equals(MANAGER)?"hostel.inventory.manage":"hostel.inventory.read");
            }
            update(c,"insert into hostel_building(school_id,id,code,label) values (?,?,'BASE','Base building')",school,BUILDING);
            update(c,"insert into hostel_room(school_id,building_id,id,code,label,floor_label,capacity) values (?,?,?,'BASE','Base room','Ground',3)",school,BUILDING,ROOM);
            update(c,"insert into hostel_bed(school_id,building_id,room_id,id,code) values (?,?,?,?,'BASE')",school,BUILDING,ROOM,BED);
            update(c,"insert into student(school_id,id,student_number,display_name) values (?,?,'SYN-HOSTEL','Synthetic resident')",school,STUDENT);
            update(c,"""
                insert into hostel_allocation(school_id,id,student_id,building_id,room_id,bed_id,allocated_on)
                values (?,?,?,?,?,?,'2025-07-01')
                """,school,ALLOCATION,STUDENT,BUILDING,ROOM,BED);
            c.commit();
        }
        return school;
    }
    private static String snapshot(UUID school)throws Exception{
        return fingerprint(school,"""
            select md5(
                coalesce((select string_agg(row_to_json(b)::text,'|' order by b.id) from hostel_building b where b.school_id=?),'')||'/'||
                coalesce((select string_agg(row_to_json(r)::text,'|' order by r.building_id,r.id) from hostel_room r where r.school_id=?),'')||'/'||
                coalesce((select string_agg(row_to_json(b)::text,'|' order by b.building_id,b.room_id,b.id) from hostel_bed b where b.school_id=?),'')||'/'||
                coalesce((select string_agg(row_to_json(a)::text,'|' order by a.id) from hostel_allocation a where a.school_id=?),'')||'/'||
                coalesce((select string_agg(row_to_json(a)::text,'|' order by a.id) from audit_event a where a.school_id=?),''))
            """,5);
    }
    private static String allocations(UUID school)throws Exception{
        return fingerprint(school,"""
            select md5(coalesce(string_agg(row_to_json(a)::text,'|' order by a.id),''))
            from hostel_allocation a where a.school_id=?
            """,1);
    }
    private static String fingerprint(UUID school,String sql,int count)throws Exception{
        try(var c=db()){
            scope(c,school);
            try(var q=c.prepareStatement(sql)){
                for(int i=1;i<=count;i++)q.setObject(i,school);
                try(var row=q.executeQuery()){assertThat(row.next()).isTrue();return row.getString(1);}
            }
        }
    }
    private static void awaitWait(Connection blocker,String marker)throws Exception{
        int pid;
        try(var q=blocker.createStatement();var row=q.executeQuery("select pg_backend_pid()")){
            assertThat(row.next()).isTrue();pid=row.getInt(1);
        }
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(10);
        while(System.nanoTime()<deadline){
            try(var c=db();var q=c.prepareStatement("""
                select count(*) from pg_stat_activity where usename='edu_app'
                  and ?=any(pg_blocking_pids(pid)) and query ilike ?
                """)){
                q.setInt(1,pid);q.setString(2,"%"+marker+"%");
                try(var row=q.executeQuery()){if(row.next()&&row.getLong(1)>0)return;}
            }
            Thread.sleep(20);
        }
        throw new AssertionError("Expected exact synthetic hostel create wait");
    }
}
