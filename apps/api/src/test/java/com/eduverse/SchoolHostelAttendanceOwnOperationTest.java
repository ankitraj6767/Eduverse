package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.time.LocalDate;
import java.util.List;
import java.util.UUID;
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
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(SchoolHostelAttendanceTest.SyntheticJwt.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class SchoolHostelAttendanceOwnOperationTest {
    private static final UUID EAST=id(1), WEST=id(2), BUILDING=id(3), ROOM=id(4), SIBLING=id(5),
        BED=id(6), OTHER_BED=id(7), ALLOCATION=id(8), STUDENT=id(9), NEXT_ALLOCATION=id(10),
        OWNER_ROLE=id(11), PEER_ROLE=id(12), READER_ROLE=id(13), OPERATION=id(14), PRIOR=id(15);
    private static final String OWNER="hostel-operation-synthetic-owner", PEER="hostel-operation-synthetic-peer",
        READER="hostel-operation-synthetic-reader";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;

    @Test
    void originalMarkerCanVerifyExactlyOneRecordedOperationWithoutAnotherWrite() throws Exception {
        // Pick a synthetic school timezone with ample margin from midnight during this test.
        String zone;
        LocalDate day;
        try(var c=db();var clock=c.createStatement();var rows=clock.executeQuery("""
            with instant as (select clock_timestamp() as utc),
            review_clock as (select utc,case when extract(hour from utc at time zone 'UTC')<7 then 'Asia/Kolkata'
               when extract(hour from utc at time zone 'UTC')>=17 then 'Pacific/Honolulu' else 'UTC' end as zone from instant)
            select zone, (utc at time zone zone)::date from review_clock
            """)){
            assertThat(rows.next()).isTrue();
            zone=rows.getString(1);
            day=rows.getObject(2,LocalDate.class);
        }
        for(var school:List.of(EAST,WEST))seed(school,day,zone);

        // Both tenant fixtures deliberately reuse every entity and operation UUID.
        // The foreign row belongs to the other marker, despite an exact tuple of UUIDs.
        String original=body("PRESENT",OPERATION,day);
        var eastReceipt=record(EAST,OWNER,original);
        var westReceipt=record(WEST,PEER,original);
        assertThat(eastReceipt).isNotEqualTo(westReceipt);
        insertOldFixture(EAST,day.minusDays(31));
        var baseline=counts();
        assertThat(baseline).containsExactly(3L,2L);

        assertThat(read(EAST,OWNER,original)).isEqualTo(eastReceipt);
        assertThat(read(EAST,OWNER,original)).isEqualTo(eastReceipt);
        assertThat(read(WEST,PEER,original)).isEqualTo(westReceipt);

        unavailable(EAST,ROOM,ALLOCATION,PEER,original);
        unavailable(WEST,ROOM,ALLOCATION,OWNER,original);
        unavailable(EAST,SIBLING,ALLOCATION,OWNER,original);
        unavailable(EAST,ROOM,id(99),OWNER,original);
        unavailable(EAST,ROOM,ALLOCATION,OWNER,body("ABSENT",OPERATION,day));
        unavailable(EAST,ROOM,ALLOCATION,OWNER,body("PRESENT",OPERATION,day.minusDays(1)));
        unavailable(EAST,ROOM,ALLOCATION,OWNER,body("PRESENT",id(98),day));
        unavailable(EAST,ROOM,ALLOCATION,OWNER,body("PRESENT",PRIOR,day.minusDays(31)));
        denied(EAST,READER,original);
        denied(id(90),OWNER,original);
        mvc.perform(post(point(EAST,ROOM,ALLOCATION)).contentType(MediaType.APPLICATION_JSON).content(original))
            .andExpect(status().isUnauthorized());
        call(post(point(EAST,ROOM,ALLOCATION)+"?unexpected=x"),OWNER,original).andExpect(status().isBadRequest());
        call(post(point(EAST,ROOM,ALLOCATION)),OWNER,original.replace("}",",\"studentId\":\"extra\"}"))
            .andExpect(status().isBadRequest());
        call(get(point(EAST,ROOM,ALLOCATION)),OWNER,null).andExpect(status().isMethodNotAllowed());
        assertThat(counts()).isEqualTo(baseline);

        // Reversal of exact authority or module availability must stop a previously positive probe.
        change("delete from role_permission where school_id=? and role_id=? and permission='hostel.attendance.manage'",EAST,OWNER_ROLE);
        denied(EAST,OWNER,original);
        change("insert into role_permission(school_id,role_id,permission) values (?,?,'hostel.attendance.manage')",EAST,OWNER_ROLE);
        change("update school_module_setting set enabled=false,revision=revision+1 where school_id=? and module_key='hostel'",EAST);
        denied(EAST,OWNER,original);
        change("update school_module_setting set enabled=true,revision=revision+1 where school_id=? and module_key='hostel'",EAST);
        assertThat(read(EAST,OWNER,original)).isEqualTo(eastReceipt);

        // A later legitimate transfer must not turn old operation history into a current private receipt.
        change("update hostel_allocation set released_at=clock_timestamp(),released_on=? where school_id=? and id=?",day,EAST,ALLOCATION);
        change("""
            insert into hostel_allocation(school_id,id,student_id,building_id,room_id,bed_id,allocated_on)
            values (?,?,?,?,?,?,?)
            """,EAST,NEXT_ALLOCATION,STUDENT,BUILDING,SIBLING,OTHER_BED,day);
        unavailable(EAST,ROOM,ALLOCATION,OWNER,original);
        unavailable(EAST,SIBLING,NEXT_ALLOCATION,OWNER,original);
        assertThat(read(WEST,PEER,original)).isEqualTo(westReceipt);
        assertThat(counts()).isEqualTo(baseline);
    }

    private JsonNode record(UUID school,String actor,String body)throws Exception {
        return result(call(put(allocationPath(school,ROOM,ALLOCATION)),actor,body).andExpect(status().isCreated()));
    }
    private JsonNode read(UUID school,String actor,String body)throws Exception {
        return result(call(post(point(school,ROOM,ALLOCATION)),actor,body).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")));
    }
    private JsonNode result(ResultActions response)throws Exception {
        var data=json.readTree(response.andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_JSON))
            .andReturn().getResponse().getContentAsString());
        assertThat(data.size()).isEqualTo(2);
        assertThat(data.get("id").isTextual()).isTrue();
        assertThat(data.get("attendanceDay").isTextual()).isTrue();
        return data;
    }
    private void unavailable(UUID school,UUID room,UUID allocation,String actor,String body)throws Exception {
        call(post(point(school,room,allocation)),actor,body).andExpect(status().isNotFound())
            .andExpect(content().string("")).andExpect(header().string("Cache-Control","no-store"));
    }
    private void denied(UUID school,String actor,String body)throws Exception {
        var result=call(post(point(school,ROOM,ALLOCATION)),actor,body).andExpect(status().isForbidden()).andReturn().getResponse();
        assertThat(result.getContentAsString()).doesNotContain("attendanceDay",STUDENT.toString(),OPERATION.toString());
    }
    private ResultActions call(MockHttpServletRequestBuilder request,String actor,String body)throws Exception {
        if(body!=null)request.contentType(MediaType.APPLICATION_JSON).content(body);
        return mvc.perform(request.with(jwt().jwt(j->j.subject(actor))));
    }
    private static String body(String status,UUID operation,LocalDate day) {
        return """
            {"status":"%s","operationId":"%s","expectedDay":"%s"}
            """.formatted(status,operation,day);
    }
    private static String allocationPath(UUID school,UUID room,UUID allocation) {
        return "/api/v1/schools/"+school+"/hostel/buildings/"+BUILDING+"/rooms/"+room+"/attendance/allocations/"+allocation;
    }
    private static String point(UUID school,UUID room,UUID allocation) {
        return allocationPath(school,room,allocation)+"/recorded-operation";
    }
    private static void seed(UUID school,LocalDate day,String zone)throws Exception {
        String slug=school.equals(EAST)?"synthetic-hostel-operation-east":"synthetic-hostel-operation-west";
        change("insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic school','#164E63',?,'en-IN',false)",school,slug,zone);
        change("insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'hostel',true,1)",school);
        grant(school,OWNER,OWNER_ROLE,"hostel.attendance.manage");
        grant(school,PEER,PEER_ROLE,"hostel.attendance.manage");
        grant(school,READER,READER_ROLE,"hostel.attendance.read");
        change("insert into student(school_id,id,student_number,display_name) values (?,?,'HSTL-OP','Synthetic private resident')",school,STUDENT);
        change("insert into hostel_building(school_id,id,code,label) values (?,?,'BOARD','Synthetic hostel')",school,BUILDING);
        change("""
            insert into hostel_room(school_id,building_id,id,code,label,floor_label,capacity) values
              (?,?,?,'ONE','Synthetic room one','First',1),(?,?,?,'TWO','Synthetic room two','First',1)
            """,school,BUILDING,ROOM,school,BUILDING,SIBLING);
        change("""
            insert into hostel_bed(school_id,building_id,room_id,id,code) values
              (?,?,?,?,'BED-ONE'),(?,?,?,?,'BED-TWO')
            """,school,BUILDING,ROOM,BED,school,BUILDING,SIBLING,OTHER_BED);
        change("""
            insert into hostel_allocation(school_id,id,student_id,building_id,room_id,bed_id,allocated_on)
            values (?,?,?,?,?,?,?)
            """,school,ALLOCATION,STUDENT,BUILDING,ROOM,BED,day.minusDays(35));
    }
    private static void insertOldFixture(UUID school,LocalDate day)throws Exception {
        change("""
            insert into hostel_resident_attendance(school_id,id,student_id,building_id,room_id,bed_id,allocation_id,
              attendance_day,status,actor_subject,operation_id,recorded_at)
            values (?,?,?,?,?,?,?,?,'PRESENT',?,?,clock_timestamp()-interval '31 days')
            """,school,id(16),STUDENT,BUILDING,ROOM,BED,ALLOCATION,day,OWNER,PRIOR);
    }
    private static void grant(UUID school,String subject,UUID role,String permission)throws Exception {
        change("insert into school_membership(school_id,subject) values (?,?)",school,subject);
        change("insert into school_role(school_id,id,label) values (?,?,?)",school,role,subject);
        change("insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,subject,role);
        change("insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,permission);
    }
    private static List<Long> counts()throws Exception {
        try(var c=db();var q=c.prepareStatement("""
            select (select count(*) from hostel_resident_attendance where school_id in (?,?)),
                   (select count(*) from audit_event where school_id in (?,?) and action='hostel.attendance.recorded')
            """)){
            for(int i=0;i<4;i++)q.setObject(i+1,i%2==0?EAST:WEST);
            try(var r=q.executeQuery()){assertThat(r.next()).isTrue();return List.of(r.getLong(1),r.getLong(2));}
        }
    }
    private static void change(String sql,Object... args)throws Exception {
        try(var c=db();var q=c.prepareStatement(sql)){
            for(int i=0;i<args.length;i++)q.setObject(i+1,args[i]);
            assertThat(q.executeUpdate()).isPositive();
        }
    }
    private static Connection db()throws Exception {
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static UUID id(long n){return new UUID(0xc142000000004000L,0x8000000000000000L+n);}
}
