package com.eduverse;

import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.Size;
import java.util.List;
import java.util.UUID;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.*;

@RestController
@RequestMapping("/api/v1/schools/{school}/members")
class SchoolMembers {
    private final SchoolMemberService members;
    SchoolMembers(SchoolMemberService members) { this.members=members; }

    @GetMapping
    List<MemberIdentity> list(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,
            @RequestParam(defaultValue="") @Size(max=255) String after) {
        return members.list(SchoolDirectory.subject(jwt),school,limit,after);
    }
}

record MemberIdentity(String subject) {}

@Service
class SchoolMemberService {
    private final JdbcClient db;
    private final SchoolService schools;
    SchoolMemberService(JdbcClient db,SchoolService schools) { this.db=db; this.schools=schools; }

    @Transactional(readOnly=true)
    List<MemberIdentity> list(String actor,UUID school,int limit,String after) {
        schools.require(actor,school,"schools.roles.manage");
        var rows=db.sql("""
            select subject from school_membership where school_id=:school and active and subject>:after
            order by subject limit :limit
            """).param("school",school).param("after",after).param("limit",limit)
            .query(MemberIdentity.class).list();
        schools.require(actor,school,"schools.roles.manage");
        return rows;
    }
}
