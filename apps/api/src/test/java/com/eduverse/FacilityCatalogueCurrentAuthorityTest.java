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
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(SchoolFacilitiesTest.SyntheticJwt.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class FacilityCatalogueCurrentAuthorityTest {
    private static final String ACTOR="synthetic-catalogue-manager", READER="synthetic-catalogue-reader";
    private static final UUID CATEGORY=id(1), ROOM=id(2), RESERVATION=id(3), OPERATION=id(4), ROLE=id(5), READ_ROLE=id(6);
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;

    @Test
    void exactCatalogueReceiptsUseOnlyExistingManageAuthorityAndPreservePeerAndReservations()throws Exception {
        var school=seed();
        var peer=seed();
        var peerBefore=snapshot(peer);
        var reservations=reservationFingerprint(school);
        var categoryPath=categories(school);
        var newCategory=receipt(act(post(categoryPath),ACTOR,"{\"code\":\"NEW\",\"label\":\"New category\"}"),201,0);
        var newCategoryId=UUID.fromString(newCategory.get("id").asText());
        var items=categoryPath+"/"+newCategoryId+"/items";
        var newRoom=receipt(act(post(items),ACTOR,"{\"code\":\"NEW.ROOM\",\"label\":\"New room\",\"capacity\":23}"),201,0);
        var newRoomId=UUID.fromString(newRoom.get("id").asText());
        var categoryEdit="{\"label\":\"Updated category\",\"enabled\":true,\"expectedRevision\":0}";
        var roomEdit="{\"label\":\"Updated room\",\"capacity\":24,\"expectedRevision\":0}";
        act(put(categoryPath+"/"+newCategoryId),READER,categoryEdit).andExpect(status().isForbidden());
        act(put(items+"/"+newRoomId+"/details"),READER,roomEdit).andExpect(status().isForbidden());
        assertThat(receipt(act(put(categoryPath+"/"+newCategoryId),ACTOR,categoryEdit),200,1).get("id").asText())
            .isEqualTo(newCategoryId.toString());
        assertThat(receipt(act(put(items+"/"+newRoomId+"/details"),ACTOR,roomEdit),200,1).get("id").asText())
            .isEqualTo(newRoomId.toString());
        var detail=act(get(items+"/"+newRoomId),READER,null).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store"));
        var room=json.readTree(detail.andReturn().getResponse().getContentAsByteArray());
        assertThat(room.get("id").asText()).isEqualTo(newRoomId.toString());
        assertThat(room.get("categoryId").asText()).isEqualTo(newCategoryId.toString());
        assertThat(room.get("code").asText()).isEqualTo("NEW.ROOM");
        assertThat(room.get("label").asText()).isEqualTo("Updated room");
        assertThat(room.get("capacity").asInt()).isEqualTo(24);
        assertThat(room.get("state").asText()).isEqualTo("AVAILABLE");
        assertThat(room.get("revision").asLong()).isOne();
        var owner=snapshot(school);
        act(put(categoryPath+"/"+newCategoryId),ACTOR,categoryEdit).andExpect(status().isConflict());
        act(put(items+"/"+newRoomId+"/details"),ACTOR,roomEdit).andExpect(status().isConflict());
        act(post(categoryPath),ACTOR,"{\"code\":\"NEW\",\"label\":\"Duplicate\"}").andExpect(status().isConflict());
        act(post(items),ACTOR,"{\"code\":\"NEW.ROOM\",\"label\":\"Duplicate\",\"capacity\":99}").andExpect(status().isConflict());
        assertThat(snapshot(school)).isEqualTo(owner);
        assertThat(snapshot(peer)).isEqualTo(peerBefore);
        assertThat(reservationFingerprint(school)).isEqualTo(reservations);
        try(var c=db()){
            scope(c,school);
            try(var sql=c.prepareStatement("""
                select count(*) from audit_event where school_id=? and actor_subject=?
                  and ((resource_id=? and target_resource_id is null and action in
                    ('facility.category.created','facility.category.edited'))
                    or (resource_id=? and target_resource_id=? and action in ('facility.registered','facility.edited')))
                """)){
                sql.setObject(1,school);sql.setString(2,ACTOR);sql.setObject(3,newCategoryId);
                sql.setObject(4,newRoomId);sql.setObject(5,newCategoryId);
                try(var row=sql.executeQuery()){assertThat(row.next()).isTrue();assertThat(row.getLong(1)).isEqualTo(4);}
            }
        }
    }

    @Test
    void realLateAuditWaitRevocationRollsBackAllFourExistingCatalogueWriters()throws Exception {
        var peer=seed();
        var peerBefore=snapshot(peer);
        for(var action:List.of("category-create","category-edit","room-create","room-edit")){
            var school=seed();
            var ownerBefore=snapshot(school);
            var cat=categories(school)+"/"+CATEGORY;
            var request=switch(action){
                case "category-create" -> post(categories(school));
                case "category-edit" -> put(cat);
                case "room-create" -> post(cat+"/items");
                case "room-edit" -> put(cat+"/items/"+ROOM+"/details");
                default -> throw new AssertionError();
            };
            var body=switch(action){
                case "category-create" -> "{\"code\":\"LATE\",\"label\":\"Late category\"}";
                case "category-edit" -> "{\"label\":\"Late category\",\"enabled\":false,\"expectedRevision\":0}";
                case "room-create" -> "{\"code\":\"LATE.ROOM\",\"label\":\"Late room\",\"capacity\":23}";
                case "room-edit" -> "{\"label\":\"Late room\",\"capacity\":25,\"expectedRevision\":0}";
                default -> throw new AssertionError();
            };
            try(var blocker=db();var executor=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);
                try(var stmt=blocker.createStatement()){stmt.execute("lock table audit_event in access exclusive mode");}
                var pending=executor.submit(()->act(request,ACTOR,body).andReturn().getResponse());
                try{
                    awaitWait(blocker,"insert into audit_event");
                    // The exact existing grant is removed through a separate owner
                    // connection, not via a request waiting on module/row locks.
                    try(var owner=db()){
                        scope(owner,school);
                        try(var revoke=owner.prepareStatement("delete from membership_role where school_id=? and subject=? and role_id=?")){
                            revoke.setObject(1,school);revoke.setString(2,ACTOR);revoke.setObject(3,ROLE);
                            assertThat(revoke.executeUpdate()).isOne();
                        }
                        owner.commit();
                    }
                }finally{blocker.rollback();}
                var denied=pending.get(10,TimeUnit.SECONDS);
                assertThat(denied.getStatus()).isEqualTo(403);
                var problem=json.readTree(denied.getContentAsByteArray());
                assertThat(problem.has("id")).isFalse();
                assertThat(problem.has("revision")).isFalse();
            }
            assertThat(snapshot(school)).as(action).isEqualTo(ownerBefore);
            assertThat(snapshot(peer)).isEqualTo(peerBefore);
        }
    }

    @Test
    void initialCatalogueDenialDoesNotWaitOrAdoptNewGrantAndAuthorizedWaitReproves()throws Exception{
        var peer=seed();
        var peerBefore=snapshot(peer);
        for(var action:List.of("category-create","category-edit","room-create","room-edit")){
            var school=seed();
            var ownerBefore=snapshot(school);
            var cat=categories(school)+"/"+CATEGORY;
            java.util.function.Supplier<MockHttpServletRequestBuilder> request=()->switch(action){
                case "category-create" -> post(categories(school));
                case "category-edit" -> put(cat);
                case "room-create" -> post(cat+"/items");
                case "room-edit" -> put(cat+"/items/"+ROOM+"/details");
                default -> throw new AssertionError();
            };
            var body=switch(action){
                case "category-create" -> "{\"code\":\"GATE\",\"label\":\"Gate category\"}";
                case "category-edit" -> "{\"label\":\"Gate category\",\"enabled\":false,\"expectedRevision\":0}";
                case "room-create" -> "{\"code\":\"GATE.ROOM\",\"label\":\"Gate room\",\"capacity\":23}";
                case "room-edit" -> "{\"label\":\"Gate room\",\"capacity\":25,\"expectedRevision\":0}";
                default -> throw new AssertionError();
            };
            setGrant(school,false);
            try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);
                lockModule(blocker,school);
                var denied=pool.submit(()->act(request.get(),ACTOR,body).andReturn().getResponse().getStatus());
                try{
                    // This must finish while the exact writer gate is still held.
                    assertThat(denied.get(5,TimeUnit.SECONDS)).as(action).isEqualTo(403);
                    setGrant(school,true);
                    var pending=pool.submit(()->act(request.get(),ACTOR,body).andReturn().getResponse().getStatus());
                    // A separately authorized request may wait, but revoked
                    // authority must be re-proved when the same gate opens.
                    awaitWait(blocker,"as module_lock");
                    setGrant(school,false);
                    blocker.rollback();
                    assertThat(pending.get(10,TimeUnit.SECONDS)).as(action).isEqualTo(403);
                }finally{blocker.rollback();}
            }
            assertThat(snapshot(school)).isEqualTo(ownerBefore);
            assertThat(snapshot(peer)).isEqualTo(peerBefore);
            setGrant(school,true);
            boolean creates=action.endsWith("-create");
            receipt(act(request.get(),ACTOR,body),creates?201:200,creates?0:1);
            assertThat(snapshot(peer)).isEqualTo(peerBefore);
        }
    }

    private static void setGrant(UUID school,boolean grant)throws Exception{
        try(var owner=db()){
            scope(owner,school);
            if(grant)update(owner,"insert into membership_role values (?,?,?)",school,ACTOR,ROLE);
            else update(owner,"delete from membership_role where school_id=? and subject=? and role_id=?",school,ACTOR,ROLE);
            owner.commit();
        }
    }
    private static void lockModule(Connection blocker,UUID school)throws Exception{
        try(var q=blocker.prepareStatement("select pg_advisory_xact_lock(hashtextextended(?,0))")){
            q.setString(1,"eduverse:school-module:"+school+":facilities");
            q.executeQuery().close();
        }
    }

    private JsonNode receipt(ResultActions response,int status,long revision)throws Exception{
        var raw=response.andExpect(status().is(status)).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(content().contentType(MediaType.APPLICATION_JSON)).andReturn().getResponse();
        var value=json.readTree(raw.getContentAsByteArray());
        assertThat(value.isObject()).isTrue();
        var keys=new HashSet<String>();value.fieldNames().forEachRemaining(keys::add);
        assertThat(keys).isEqualTo(Set.of("id","revision"));
        assertThat(value.get("id").isTextual()).isTrue();
        assertThat(UUID.fromString(value.get("id").asText())).isNotNull();
        assertThat(value.get("revision").isIntegralNumber()).isTrue();
        assertThat(value.get("revision").asLong()).isEqualTo(revision);
        return value;
    }
    private ResultActions act(MockHttpServletRequestBuilder request,String actor,String body)throws Exception{
        if(body!=null)request.contentType(MediaType.APPLICATION_JSON).content(body);
        return mvc.perform(request.with(jwt().jwt(j->j.subject(actor))));
    }
    private static String categories(UUID school){return "/api/v1/schools/"+school+"/facilities/categories";}
    private static UUID id(long n){return new UUID(0xa670000000004000L,0x8000000000000000L+n);}
    private static Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static void scope(Connection c,UUID school)throws Exception{
        c.setAutoCommit(false);
        try(var q=c.prepareStatement("select set_config('eduverse.school_id',?,true)")){
            q.setString(1,school.toString());q.execute();
        }
    }
    private static void update(Connection c,String sql,Object... parameters)throws Exception{
        try(var q=c.prepareStatement(sql)){
            for(int i=0;i<parameters.length;i++)q.setObject(i+1,parameters[i]);
            assertThat(q.executeUpdate()).isOne();
        }
    }
    private static UUID seed()throws Exception{
        var school=UUID.randomUUID();
        try(var c=db()){
            scope(c,school);
            update(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic catalogue school','#164E63','UTC','en-IN',false)",
                school,"catalogue-proof-"+school);
            update(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'facilities',true,1)",school);
            for(var actor:List.of(ACTOR,READER)){
                var role=actor.equals(ACTOR)?ROLE:READ_ROLE;
                update(c,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
                update(c,"insert into school_role(school_id,id,label) values (?,?,?)",school,role,actor);
                update(c,"insert into membership_role values (?,?,?)",school,actor,role);
                update(c,"insert into role_permission values (?,?,?)",school,role,actor.equals(ACTOR)?"facilities.catalog.manage":"facilities.catalog.read");
            }
            update(c,"insert into school_facility_category(school_id,id,code,label) values (?,?,'BASE','Base category')",school,CATEGORY);
            update(c,"insert into school_facility(school_id,category_id,id,code,label,capacity) values (?,?,?,'BASE.ROOM','Base room',20)",school,CATEGORY,ROOM);
            update(c,"""
                insert into school_facility_reservation(school_id,category_id,facility_id,id,operation_id,owner_subject,
                      starts_at,ends_at,timezone,starts_offset_seconds,ends_offset_seconds)
                values (?,?,?,?,?,?,'2030-01-01T10:00:00Z','2030-01-01T10:30:00Z','UTC',0,0)
                """,school,CATEGORY,ROOM,RESERVATION,OPERATION,ACTOR);
            c.commit();
        }
        return school;
    }
    private static String snapshot(UUID school)throws Exception{
        return fingerprint(school,"""
            select md5(
                coalesce((select string_agg(row_to_json(c)::text,'|' order by c.id)
                    from school_facility_category c where c.school_id=?),'')||'/'||
                coalesce((select string_agg(row_to_json(f)::text,'|' order by f.category_id,f.id)
                    from school_facility f where f.school_id=?),'')||'/'||
                coalesce((select string_agg(row_to_json(r)::text,'|' order by r.category_id,r.facility_id,r.id)
                    from school_facility_reservation r where r.school_id=?),'')||'/'||
                coalesce((select string_agg(row_to_json(a)::text,'|' order by a.id)
                    from audit_event a where a.school_id=?),''))
            """,4);
    }
    private static String reservationFingerprint(UUID school)throws Exception{
        return fingerprint(school,"""
            select md5(coalesce(string_agg(row_to_json(r)::text,'|' order by r.category_id,r.facility_id,r.id),''))
            from school_facility_reservation r where r.school_id=?
            """,1);
    }
    private static String fingerprint(UUID school,String query,int count)throws Exception{
        try(var c=db()){
            scope(c,school);
            try(var q=c.prepareStatement(query)){
                for(int i=1;i<=count;i++)q.setObject(i,school);
                try(var row=q.executeQuery()){assertThat(row.next()).isTrue();return row.getString(1);}
            }
        }
    }
    private static void awaitWait(Connection blocker,String marker)throws Exception{
        long pid;
        try(var q=blocker.createStatement();var row=q.executeQuery("select pg_backend_pid()")){
            assertThat(row.next()).isTrue();pid=row.getLong(1);
        }
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(10);
        while(System.nanoTime()<deadline){
            try(var c=db();var q=c.prepareStatement("""
                select count(*) from pg_stat_activity where usename='edu_app'
                  and ?=any(pg_blocking_pids(pid)) and query ilike ?
                """)){
                q.setLong(1,pid);q.setString(2,"%"+marker+"%");
                try(var row=q.executeQuery()){if(row.next()&&row.getLong(1)>0)return;}
            }
            Thread.sleep(20);
        }
        throw new AssertionError("Expected exact synthetic catalogue wait");
    }
}
