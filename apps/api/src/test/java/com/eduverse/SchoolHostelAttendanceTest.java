package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.DriverManager;
import java.time.LocalDate;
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
@Import(SchoolHostelAttendanceTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class SchoolHostelAttendanceTest {
    private static final UUID SCHOOL=id(1), SECOND=id(2), BUILDING=id(3), ROOM_A=id(4), ROOM_B=id(5);
    private static final UUID BED_A=id(6), BED_B=id(7), STUDENT=id(8), ALLOCATION=id(9), YEAR=id(10), CLASS=id(11);
    private static final UUID PREVIOUS_MARK=id(30), PREVIOUS_OPERATION=id(31);
    private static final UUID ROOM_C=id(40), BED_C=id(41), SPARE_A=id(42), OCCUPANT=id(43), OCCUPIED=id(44);
    private static final String GUARDIAN="rollcall-test-guardian";
    private static final String ROOT="/api/v1/schools/"+SCHOOL+"/hostel";
    private static final String A=ROOT+"/buildings/"+BUILDING+"/rooms/"+ROOM_A+"/attendance";
    private static final String B=ROOT+"/buildings/"+BUILDING+"/rooms/"+ROOM_B+"/attendance";
    private static final String V54=ROOT+"/students/"+STUDENT+"/allocation";
    private static final String TRANSFER=V54+"/"+ALLOCATION+"/transfer";
    private static final String READ="rollcall-test-reader", MANAGE="rollcall-test-marker", PEER="rollcall-test-peer-marker";
    private static final String ALLOCATOR="rollcall-test-placement-manager", ALLOCATOR_PEER="rollcall-test-placement-peer";
    private static final String TZ="Pacific/Kiritimati";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    private LocalDate today;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Use injected synthetic identities");};}
    }

    @BeforeAll
    void seed() throws Exception {
        try(var c=db();var s=c.createStatement()){
            try(var rows=s.executeQuery("select (clock_timestamp() at time zone '"+TZ+"')::date")){
                assertThat(rows.next()).isTrue();
                today=rows.getObject(1,LocalDate.class);
            }
            for(UUID school:List.of(SCHOOL,SECOND)){
                s.execute("""
                    insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                    values ('%s','%s','Synthetic roll call school','#164E63','%s','en-IN',false)
                    """.formatted(school,school.equals(SCHOOL)?"synthetic-rollcall-cedar":"synthetic-rollcall-willow",TZ));
                grant(s,school,READ,List.of("hostel.attendance.read"));
                grant(s,school,MANAGE,List.of("hostel.attendance.manage"));
                grant(s,school,PEER,List.of("hostel.attendance.manage"));
                grant(s,school,ALLOCATOR,List.of("hostel.allocations.manage","students.read"));
                grant(s,school,ALLOCATOR_PEER,List.of("hostel.allocations.manage","students.read"));
            }
            s.execute("""
                insert into student(school_id,id,student_number,display_name) values ('%1$s','%2$s','ROLL-1','Synthetic private boarder');
                insert into academic_year(school_id,id,label,starts_on,ends_on)
                  values ('%1$s','%3$s','Synthetic year','%4$s','%5$s');
                insert into academic_class(school_id,year_id,id,label,section)
                  values ('%1$s','%3$s','%6$s','Synthetic class','A');
                insert into student_placement(school_id,year_id,student_id,class_id)
                  values ('%1$s','%3$s','%2$s','%6$s');
                insert into hostel_building(school_id,id,code,label) values ('%1$s','%7$s','BLDG','Synthetic hostel');
                insert into hostel_room(school_id,building_id,id,code,label,floor_label,capacity) values
                  ('%1$s','%7$s','%8$s','ROOM-A','Synthetic Room A','Floor',1),('%1$s','%7$s','%9$s','ROOM-B','Synthetic Room B','Floor',1);
                insert into hostel_bed(school_id,building_id,room_id,id,code) values
                  ('%1$s','%7$s','%8$s','%10$s','OLD-BED'),('%1$s','%7$s','%9$s','%11$s','NEW-BED');
                insert into hostel_allocation(school_id,id,student_id,building_id,room_id,bed_id,allocated_on)
                  values ('%1$s','%12$s','%2$s','%7$s','%8$s','%10$s','%4$s');
                """.formatted(SCHOOL,STUDENT,YEAR,today.minusDays(30),today.plusDays(30),CLASS,BUILDING,ROOM_A,ROOM_B,BED_A,BED_B,ALLOCATION));
            s.execute("""
                insert into student(school_id,id,student_number,display_name) values ('%1$s','%2$s','ROLL-2','Synthetic occupied bed');
                update hostel_room set capacity=2 where school_id='%1$s' and building_id='%3$s' and id='%4$s';
                insert into hostel_room(school_id,building_id,id,code,label,floor_label,capacity)
                  values ('%1$s','%3$s','%5$s','ROOM-C','Synthetic Room C','Floor',1);
                insert into hostel_bed(school_id,building_id,room_id,id,code) values
                  ('%1$s','%3$s','%4$s','%6$s','SPARE-OLD'),('%1$s','%3$s','%5$s','%7$s','SPARE-NEW');
                insert into hostel_allocation(school_id,id,student_id,building_id,room_id,bed_id,allocated_on)
                  values ('%1$s','%8$s','%2$s','%3$s','%9$s','%10$s','%11$s');
                insert into school_membership(school_id,subject) values ('%1$s','%12$s'),('%13$s','%12$s');
                insert into guardian_relationship(school_id,student_id,subject) values ('%1$s','%14$s','%12$s');
                """.formatted(SCHOOL,OCCUPANT,BUILDING,ROOM_A,ROOM_C,SPARE_A,BED_C,OCCUPIED,
                    ROOM_B,BED_B,today.minusDays(1),GUARDIAN,SECOND,STUDENT));
            s.execute("""
                insert into hostel_resident_attendance(school_id,id,student_id,building_id,room_id,bed_id,
                    allocation_id,attendance_day,status,actor_subject,operation_id,recorded_at)
                values ('%1$s','%2$s','%3$s','%4$s','%5$s','%6$s','%7$s','%8$s','PRESENT','%9$s','%10$s',clock_timestamp()-interval '1 day')
                """.formatted(SCHOOL,PREVIOUS_MARK,STUDENT,BUILDING,ROOM_A,BED_A,ALLOCATION,today.minusDays(1),MANAGE,PREVIOUS_OPERATION));
        }
    }

    @Test
    void exactOneMarkPerResidentDayAcrossTransfers() throws Exception {
        String initial=A+"/allocations/"+ALLOCATION;
        mvc.perform(get(A+"/roster")).andExpect(status().isUnauthorized());
        mvc.perform(get(A+"/capabilities")).andExpect(status().isUnauthorized());
        act(get(A+"/roster"),READ,null).andExpect(status().isForbidden());
        act(get(A+"/capabilities"),READ,null).andExpect(status().isForbidden());
        // The Web transfer recovery reads this exact record before accepting a private student identity.
        String studentRecord="/api/v1/schools/"+SCHOOL+"/students/"+STUDENT;
        var homeRecord=act(get(studentRecord).accept(MediaType.APPLICATION_JSON),ALLOCATOR,null)
            .andExpect(status().isOk()).andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_JSON))
            .andExpect(header().doesNotExist("Content-Range"))
            .andExpect(jsonPath("$.id").value(STUDENT.toString()))
            .andExpect(jsonPath("$.studentNumber").value("ROLL-1"))
            .andExpect(jsonPath("$.displayName").value("Synthetic private boarder"))
            .andExpect(jsonPath("$.revision").value(0))
            .andReturn().getResponse();
        assertThat(homeRecord.getHeaders("Cache-Control").stream()
            .flatMap(value->java.util.Arrays.stream(value.split(",")))
            .map(String::strip).anyMatch("no-store"::equalsIgnoreCase))
            .as("exact student read has a standalone no-store directive").isTrue();
        var crossSchool=act(get("/api/v1/schools/"+SECOND+"/students/"+STUDENT)
                .accept(MediaType.APPLICATION_JSON),ALLOCATOR,null)
            .andExpect(status().isNotFound()).andReturn().getResponse();
        assertThat(crossSchool.getContentAsString())
            .doesNotContain("ROLL-1","Synthetic private boarder","studentNumber","displayName");

        String toB=destination(ROOM_B,BED_B);
        act(post(TRANSFER),ALLOCATOR,toB).andExpect(status().isForbidden());
        enable(SCHOOL);enable(SECOND);
        checkCapability(READ,true,false);
        checkCapability(MANAGE,false,true);
        act(get(A+"/capabilities"),ALLOCATOR,null).andExpect(status().isForbidden());
        act(get(A.replace(SCHOOL.toString(),SECOND.toString())+"/capabilities"),READ,null).andExpect(status().isNotFound());
        act(get(A.replace(ROOM_A.toString(),id(25).toString())+"/capabilities"),MANAGE,null).andExpect(status().isNotFound());
        act(get(A.replace(BUILDING.toString(),id(26).toString())+"/capabilities"),READ,null).andExpect(status().isNotFound());
        act(get(A+"/roster"),MANAGE,null).andExpect(status().isForbidden());
        act(get(A+"/roster"),ALLOCATOR,null).andExpect(status().isForbidden());
        act(get(A.replace(SCHOOL.toString(),SECOND.toString())+"/roster"),READ,null).andExpect(status().isNotFound());
        act(put(initial),READ,mark("PRESENT",UUID.randomUUID())).andExpect(status().isForbidden());
        act(put(initial.replace(ROOM_A.toString(),ROOM_B.toString())),MANAGE,mark("PRESENT",UUID.randomUUID()))
            .andExpect(status().isNotFound());
        act(put(initial),MANAGE,"{\"status\":0,\"operationId\":\""+UUID.randomUUID()+"\",\"expectedDay\":\""+today+"\"}")
            .andExpect(status().isBadRequest());
        act(put(initial),MANAGE,mark("PRESENT",UUID.randomUUID()).replace("}",",\"note\":\"Unsupported\"}"))
            .andExpect(status().isBadRequest());
        act(put(initial),MANAGE,"{\"status\":\"PRESENT\",\"operationId\":\""+UUID.randomUUID()+"\"}")
            .andExpect(status().isBadRequest());
        act(put(initial),MANAGE,mark("PRESENT",UUID.randomUUID(),today.minusDays(1))).andExpect(status().isConflict());
        act(put(initial),MANAGE,mark("PRESENT",UUID.randomUUID(),today.plusDays(1))).andExpect(status().isConflict());
        act(put(initial),MANAGE,mark("PRESENT",PREVIOUS_OPERATION,today.minusDays(1))).andExpect(status().isOk())
            .andExpect(jsonPath("$.id").value(PREVIOUS_MARK.toString())).andExpect(jsonPath("$.attendanceDay").value(today.minusDays(1).toString()));
        act(put(initial),MANAGE,mark("PRESENT",PREVIOUS_OPERATION)).andExpect(status().isConflict());
        act(get(A+"/roster"),READ,null).andExpect(status().isOk()).andExpect(jsonPath("$[0].status").value("UNMARKED"))
            .andExpect(jsonPath("$[0].allocationId").value(ALLOCATION.toString()));

        UUID one=UUID.randomUUID(), two=UUID.randomUUID();
        var ready=new CountDownLatch(2);var go=new CountDownLatch(1);
        int a,b;
        try(var threads=Executors.newFixedThreadPool(2)){
            var first=threads.submit(()->concurrent(initial,one,ready,go));
            var second=threads.submit(()->concurrent(initial,two,ready,go));
            assertThat(ready.await(10,TimeUnit.SECONDS)).isTrue();go.countDown();
            a=first.get(15,TimeUnit.SECONDS);b=second.get(15,TimeUnit.SECONDS);
            assertThat(List.of(a,b)).containsExactlyInAnyOrder(201,409);
        }
        UUID winner=a==201?one:two;
        var receipt=parse(act(put(initial),MANAGE,mark("PRESENT",winner)).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.attendanceDay").value(today.toString())));
        assertThat(receipt.size()).isEqualTo(2);
        act(put(initial),MANAGE,mark("ABSENT",winner)).andExpect(status().isConflict());
        act(put(initial),PEER,mark("PRESENT",winner)).andExpect(status().isConflict());
        var history=parse(act(get(A).param("day",today.toString()).param("limit","1"),READ,null).andExpect(status().isOk())
            .andExpect(jsonPath("$[0].id").value(receipt.get("id").asText()))
            .andExpect(jsonPath("$[0].status").value("PRESENT")).andExpect(jsonPath("$[0].bedCode").value("OLD-BED")));
        assertThat(history.toString()).doesNotContain(STUDENT.toString(),MANAGE,winner.toString(),"Synthetic private boarder","studentId","actorSubject");
        act(get(A).param("day",today.toString()).param("after",ALLOCATION.toString()),READ,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.length()").value(0));
        act(get(A).param("day",today.minusDays(30).toString()),READ,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        act(get(A).param("day",today.minusDays(31).toString()),READ,null).andExpect(status().isBadRequest());
        act(get(A).param("day",today.plusDays(1).toString()),READ,null).andExpect(status().isBadRequest());

        String member="/api/v1/schools/"+SCHOOL+"/my-hostel/children/"+STUDENT+"/allocation";
        act(get(member),GUARDIAN,null).andExpect(status().isOk()).andExpect(jsonPath("$.bedCode").value("OLD-BED"));
        mvc.perform(post(TRANSFER).contentType(MediaType.APPLICATION_JSON).content(toB)).andExpect(status().isUnauthorized());
        act(post(TRANSFER),MANAGE,toB).andExpect(status().isForbidden());
        act(post(TRANSFER.replace(SCHOOL.toString(),SECOND.toString())),ALLOCATOR,toB).andExpect(status().isNotFound());
        act(post(TRANSFER.replace(STUDENT.toString(),OCCUPANT.toString())),ALLOCATOR,destination(ROOM_C,BED_C))
            .andExpect(status().isNotFound());
        act(post(TRANSFER).param("force","true"),ALLOCATOR,toB).andExpect(status().isBadRequest());
        act(post(TRANSFER),ALLOCATOR,toB.replace("}",",\"reason\":\"not in contract\"}")).andExpect(status().isBadRequest());
        act(post(TRANSFER),ALLOCATOR,toB.replace("}",",\"bedId\":\""+BED_C+"\"}")).andExpect(status().isBadRequest());
        act(post(TRANSFER),ALLOCATOR,toB.replace("\""+BED_B+"\"","42")).andExpect(status().isBadRequest());
        act(post(TRANSFER),ALLOCATOR,toB+"{}").andExpect(status().isBadRequest());
        act(post(TRANSFER),ALLOCATOR,destination(ROOM_A,SPARE_A)).andExpect(status().isConflict());
        act(post(TRANSFER),ALLOCATOR,toB).andExpect(status().isConflict());
        act(get(V54),ALLOCATOR,null).andExpect(status().isOk()).andExpect(jsonPath("$.id").value(ALLOCATION.toString()));
        checkTransferRows(false);
        act(put(ROOT+"/students/"+OCCUPANT+"/allocation/"+OCCUPIED+"/release"),ALLOCATOR,null).andExpect(status().isOk());
        String replacement=parse(act(post(TRANSFER),ALLOCATOR,toB).andExpect(status().isCreated())
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.active").value(true)).andExpect(jsonPath("$.bedId").value(BED_B.toString()))
            .andExpect(jsonPath("$.allocatedOn").value(today.toString()))).get("id").asText();
        assertThat(replacement).isNotEqualTo(ALLOCATION.toString());
        act(post(TRANSFER),ALLOCATOR,destination(ROOM_C,BED_C)).andExpect(status().isConflict());
        act(get(V54),ALLOCATOR,null).andExpect(status().isOk()).andExpect(jsonPath("$.id").value(replacement));
        checkTransferRows(true);
        act(put(initial),MANAGE,mark("PRESENT",winner)).andExpect(status().isConflict());
        act(get(A+"/roster"),READ,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        var linked=parse(act(get(member),GUARDIAN,null).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.bedCode").value("NEW-BED")));
        assertThat(linked.size()).isEqualTo(4);
        assertThat(linked.toString()).doesNotContain(replacement,STUDENT.toString(),OCCUPANT.toString(),"OLD-BED");
        act(get(member.replace(STUDENT.toString(),OCCUPANT.toString())),GUARDIAN,null).andExpect(status().isNotFound());
        act(get(member.replace(SCHOOL.toString(),SECOND.toString())),GUARDIAN,null).andExpect(status().isNotFound());
        act(get(B+"/roster"),READ,null).andExpect(status().isOk()).andExpect(jsonPath("$[0].allocationId").value(replacement))
            .andExpect(jsonPath("$[0].bedCode").value("NEW-BED")).andExpect(jsonPath("$[0].status").value("MARKED_ELSEWHERE"));
        act(put(B+"/allocations/"+replacement),MANAGE,mark("ABSENT",UUID.randomUUID())).andExpect(status().isConflict());
        act(get(B).param("day",today.toString()),READ,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        act(get(A).param("day",today.toString()),READ,null).andExpect(status().isOk()).andExpect(jsonPath("$[0].id").value(receipt.get("id").asText()));
        try(var c=db();var s=c.createStatement()){
            s.execute("update school_membership set active=false where school_id='"+SCHOOL+"' and subject='"+MANAGE+"'");
        }
        act(put(B+"/allocations/"+replacement),MANAGE,mark("PRESENT",UUID.randomUUID())).andExpect(status().isForbidden());
        act(get(B+"/capabilities"),MANAGE,null).andExpect(status().isForbidden());
        assertOnlyOneExactTransferFrom(replacement);
        try(var c=db();var s=c.createStatement();var rows=s.executeQuery("select count(*) from audit_event where school_id='"+SCHOOL
            +"' and target_resource_id='"+ALLOCATION+"' and action='hostel.attendance.recorded'")){
            assertThat(rows.next()).isTrue();assertThat(rows.getLong(1)).isEqualTo(1);
        }
    }

    private void assertOnlyOneExactTransferFrom(String source)throws Exception{
        String path=V54+"/"+source+"/transfer";
        var ready=new CountDownLatch(2);var go=new CountDownLatch(1);
        int a,b;
        try(var threads=Executors.newFixedThreadPool(2)){
            var first=threads.submit(()->concurrentTransfer(path,ALLOCATOR,destination(ROOM_A,SPARE_A),ready,go));
            var second=threads.submit(()->concurrentTransfer(path,ALLOCATOR_PEER,destination(ROOM_C,BED_C),ready,go));
            assertThat(ready.await(10,TimeUnit.SECONDS)).isTrue();go.countDown();
            a=first.get(15,TimeUnit.SECONDS);b=second.get(15,TimeUnit.SECONDS);
            assertThat(List.of(a,b)).containsExactlyInAnyOrder(201,409);
        }
        act(get(V54),ALLOCATOR,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.bedId").value((a==201?SPARE_A:BED_C).toString()));
        try(var c=db();var q=c.prepareStatement("""
            select count(*),count(*) filter(where released_at is null)
            from hostel_allocation where school_id=? and student_id=?
            """)){
            q.setObject(1,SCHOOL);q.setObject(2,STUDENT);
            try(var rows=q.executeQuery()){
                assertThat(rows.next()).isTrue();
                assertThat(rows.getLong(1)).isEqualTo(3);
                assertThat(rows.getLong(2)).isEqualTo(1);
            }
        }
    }
    private int concurrentTransfer(String path,String actor,String body,CountDownLatch ready,CountDownLatch go)throws Exception{
        ready.countDown();if(!go.await(10,TimeUnit.SECONDS))throw new AssertionError("Synthetic start barrier timed out");
        return act(post(path),actor,body).andReturn().getResponse().getStatus();
    }
    private static String destination(UUID room,UUID bed) {
        return "{\"buildingId\":\""+BUILDING+"\",\"roomId\":\""+room+"\",\"bedId\":\""+bed+"\"}";
    }
    private void checkTransferRows(boolean transferred)throws Exception{
        try(var c=db()){
            try(var q=c.prepareStatement("""
                select count(*),count(*) filter(where released_at is null),
                       max(released_at) filter(where id=?),max(allocated_at) filter(where released_at is null)
                from hostel_allocation where school_id=? and student_id=?
                """)){
                q.setObject(1,ALLOCATION);q.setObject(2,SCHOOL);q.setObject(3,STUDENT);
                try(var rows=q.executeQuery()){
                    assertThat(rows.next()).isTrue();
                    assertThat(rows.getLong(1)).isEqualTo(transferred?2:1);
                    assertThat(rows.getLong(2)).isEqualTo(1);
                    if(transferred) assertThat(rows.getTimestamp(3)).isNotNull().isEqualTo(rows.getTimestamp(4));
                    else assertThat(rows.getTimestamp(3)).isNull();
                }
            }
            try(var q=c.prepareStatement("""
                select count(*) filter(where action='hostel.allocation.released'),
                       count(*) filter(where action='hostel.allocation.created')
                from audit_event where school_id=? and target_resource_id=?
                """)){
                q.setObject(1,SCHOOL);q.setObject(2,STUDENT);
                try(var rows=q.executeQuery()){
                    assertThat(rows.next()).isTrue();
                    assertThat(rows.getLong(1)).isEqualTo(transferred?1:0);
                    assertThat(rows.getLong(2)).isEqualTo(transferred?1:0);
                }
            }
        }
    }
    private void checkCapability(String actor,boolean read,boolean manage)throws Exception{
        var data=parse(act(get(A+"/capabilities"),actor,null).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.canRead").value(read)).andExpect(jsonPath("$.canManage").value(manage))
            .andExpect(jsonPath("$.schoolToday").value(today.toString()))
            .andExpect(jsonPath("$.earliestDay").value(today.minusDays(30).toString()))
            .andExpect(jsonPath("$.timezone").value(TZ)));
        assertThat(data.size()).isEqualTo(5);
    }
    private int concurrent(String path,UUID key,CountDownLatch ready,CountDownLatch go)throws Exception{
        ready.countDown();if(!go.await(10,TimeUnit.SECONDS))throw new AssertionError("Synthetic start barrier timed out");
        return act(put(path),MANAGE,mark("PRESENT",key)).andReturn().getResponse().getStatus();
    }
    private ResultActions act(MockHttpServletRequestBuilder method,String actor,String body)throws Exception{
        if(body!=null)method.contentType(MediaType.APPLICATION_JSON).content(body);
        return mvc.perform(method.with(jwt().jwt(j->j.subject(actor))));
    }
    private JsonNode parse(ResultActions result)throws Exception{return json.readTree(result.andReturn().getResponse().getContentAsString());}
    private String mark(String status,UUID key){return mark(status,key,today);}
    private static String mark(String status,UUID key,LocalDate day){
        return "{\"status\":\""+status+"\",\"operationId\":\""+key+"\",\"expectedDay\":\""+day+"\"}";
    }
    private static UUID id(long suffix){return new UUID(0xa630000000004000L,0x8000000000000000L+suffix);}
    private static java.sql.Connection db() throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static void enable(UUID school)throws Exception{
        try(var c=db();var s=c.createStatement()){
            s.execute("insert into school_module_setting(school_id,module_key,enabled,revision) values ('"+school+"','hostel',true,1)");
        }
    }
    private static void grant(java.sql.Statement s,UUID school,String actor,List<String> permissions)throws Exception{
        UUID role=UUID.randomUUID();
        s.execute("insert into school_membership(school_id,subject) values ('"+school+"','"+actor+"')");
        s.execute("insert into school_role(school_id,id,label) values ('"+school+"','"+role+"','"+actor+"')");
        s.execute("insert into membership_role values ('"+school+"','"+actor+"','"+role+"')");
        for(String permission:permissions)s.execute("insert into role_permission values ('"+school+"','"+role+"','"+permission+"')");
    }
}
