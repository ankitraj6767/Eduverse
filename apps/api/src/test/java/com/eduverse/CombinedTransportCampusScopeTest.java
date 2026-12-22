package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.LinkOption;
import java.nio.file.attribute.PosixFilePermission;
import java.sql.Connection;
import java.sql.DriverManager;
import java.util.List;
import java.util.Set;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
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
import org.springframework.test.web.servlet.request.RequestPostProcessor;
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

/** Narrow C/H composition of independent existing exact route and campus scopes.
 * Ordinary PG lane uses injected synthetic claims; opt-in signed profile mode
 * requires a separately qualified disposable Keycloak launcher. No medical,
 * physical transport, campus-to-route relationship or installed-client claim.
 */
@SpringBootTest
@AutoConfigureMockMvc(print=MockMvcPrint.NONE,printOnlyOnFailure=false)
@Import(CombinedTransportCampusScopeTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class CombinedTransportCampusScopeTest {
    private static final UUID A=id(1),B=id(2),ROUTE=id(3),PEER_ROUTE=id(4),FOREIGN_ROUTE=id(5),
        CAMPUS=id(6),PEER_CAMPUS=id(7),FOREIGN_CAMPUS=id(8),ROUTE_GRANT=id(9),CAMPUS_GRANT=id(10),
        PEER_ROUTE_GRANT=id(11),PEER_CAMPUS_GRANT=id(12),ROLE=id(13),ADMIN_ROLE=id(14),
        PEER_ROLE=id(15),STUDENT=id(16),STOP=id(17);
    private static final String SUPERVISOR="river",ADMIN="sky",PEER="grove";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @Value("${eduverse.qa.profile.signed:false}") boolean signed;
    @Value("${eduverse.qa.profile.token.file:}") String tokenFile;
    private JsonNode tokens;

    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{
        @Bean
        @ConditionalOnProperty(name="eduverse.qa.profile.signed",havingValue="false",matchIfMissing=true)
        JwtDecoder decoder(){return token->{throw new JwtException("Injected synthetic claims only");};}
    }

    @Test void exactRouteAndCampusGrantRevocationRemainIndependentForSameActor()throws Exception{
        loadTokens();
        seed();
        // Both same-school peer and foreign routes/campuses really exist.
        route(A,PEER_ROUTE,ADMIN,false,200).andExpect(jsonPath("$.route.id").value(PEER_ROUTE.toString()));
        mvc.perform(get(base(A)+"/campuses/"+PEER_CAMPUS).with(actor(ADMIN)))
            .andExpect(status().isOk()).andExpect(jsonPath("$.id").value(PEER_CAMPUS.toString()));
        route(B,FOREIGN_ROUTE,PEER,true,200).andExpect(jsonPath("$.route.id").value(FOREIGN_ROUTE.toString()));
        campus(B,FOREIGN_CAMPUS,PEER,200);
        mvc.perform(get(base(A)+"/students/"+STUDENT).with(actor(ADMIN)))
            .andExpect(status().isOk()).andExpect(jsonPath("$.id").value(STUDENT.toString()));

        ownRoute();
        ownCampus();
        route(A,PEER_ROUTE,SUPERVISOR,true,404);
        campus(A,PEER_CAMPUS,SUPERVISOR,404);
        route(A,FOREIGN_ROUTE,SUPERVISOR,true,404);
        campus(A,FOREIGN_CAMPUS,SUPERVISOR,404);
        route(B,FOREIGN_ROUTE,SUPERVISOR,true,403);
        campus(B,FOREIGN_CAMPUS,SUPERVISOR,403);
        mvc.perform(get(base(A)+"/campuses").with(actor(SUPERVISOR))).andExpect(status().isForbidden());
        mvc.perform(get(base(A)+"/campuses/"+CAMPUS).with(actor(SUPERVISOR))).andExpect(status().isForbidden());
        mvc.perform(get(base(A)+"/students/"+STUDENT).with(actor(SUPERVISOR))).andExpect(status().isForbidden());
        mvc.perform(get(base(A)+"/transport/routes/"+ROUTE+"?assignedOnly=true")).andExpect(status().isUnauthorized());
        mvc.perform(get(base(A)+"/my-campus-access/"+CAMPUS)).andExpect(status().isUnauthorized());

        // Same signed/injected actor, independently revoked exact route grant.
        String supervisorPath=base(A)+"/transport/routes/"+ROUTE+"/supervisors";
        mvc.perform(put(supervisorPath+"/"+ROUTE_GRANT+"/revoke").with(actor(ADMIN)))
            .andExpect(status().isOk()).andExpect(jsonPath("$.id").value(ROUTE_GRANT.toString()))
            .andExpect(jsonPath("$.active").value(false));
        route(A,ROUTE,SUPERVISOR,true,404);
        ownCampus();

        // Restore only this route through the existing native exact issuer.
        var response=mvc.perform(post(supervisorPath).with(actor(ADMIN))
            .contentType(MediaType.APPLICATION_JSON).content(json.writeValueAsString(java.util.Map.of("subject",subject(SUPERVISOR)))))
            .andExpect(status().isCreated()).andExpect(jsonPath("$.active").value(true)).andReturn().getResponse();
        UUID next=UUID.fromString(json.readTree(response.getContentAsByteArray()).path("id").asText());
        assertThat(next).isNotEqualTo(ROUTE_GRANT);
        ownRoute();ownCampus();
        mvc.perform(put(base(A)+"/campuses/"+CAMPUS+"/access-grants/"+CAMPUS_GRANT+"/revocation").with(actor(ADMIN)))
            .andExpect(status().isOk()).andExpect(jsonPath("$.id").value(CAMPUS_GRANT.toString()))
            .andExpect(jsonPath("$.revoked").value(true));
        campus(A,CAMPUS,SUPERVISOR,404);
        ownRoute();
        route(A,PEER_ROUTE,SUPERVISOR,true,404);
        campus(A,PEER_CAMPUS,SUPERVISOR,404);
        route(B,FOREIGN_ROUTE,PEER,true,200);
        campus(B,FOREIGN_CAMPUS,PEER,200);
        try(var db=owner()){
            assertThat(number(db,"select count(*) from transport_supervisor_grant where school_id=? and route_id=? and id=? and revoked_at is not null",A,ROUTE,ROUTE_GRANT)).isEqualTo(1);
            assertThat(number(db,"select count(*) from transport_supervisor_grant where school_id=? and route_id=? and id=? and revoked_at is null and subject=?",A,ROUTE,next,subject(SUPERVISOR))).isEqualTo(1);
            assertThat(number(db,"select count(*) from school_campus_access_grant where school_id=? and campus_id=? and id=? and revoked_at is not null",A,CAMPUS,CAMPUS_GRANT)).isEqualTo(1);
            assertThat(number(db,"select count(*) from transport_supervisor_grant where school_id=? and route_id=? and id=? and revoked_at is null",B,FOREIGN_ROUTE,PEER_ROUTE_GRANT)).isEqualTo(1);
            assertThat(number(db,"select count(*) from school_campus_access_grant where school_id=? and campus_id=? and id=? and revoked_at is null",B,FOREIGN_CAMPUS,PEER_CAMPUS_GRANT)).isEqualTo(1);
            assertThat(number(db,"select count(*) from transport_route where school_id in (?,?) and state='PUBLISHED' and revision=2",A,B)).isEqualTo(3);
            assertThat(number(db,"select count(*) from school_campus where school_id in (?,?) and state='ACTIVE' and revision=0",A,B)).isEqualTo(3);
            assertThat(number(db,"select count(*) from student where school_id=? and id=? and display_name='Synthetic unrelated learner' and revision=0",A,STUDENT)).isEqualTo(1);
            audit(db,"transport.supervisor.revoked",ROUTE_GRANT,ROUTE);
            audit(db,"transport.supervisor.granted",next,ROUTE);
            audit(db,"campus.access.revoked",CAMPUS_GRANT,CAMPUS);
            assertThat(number(db,"select count(*) from audit_event where school_id in (?,?)",A,B)).isEqualTo(3);
        }
    }

    private void ownRoute()throws Exception{
        var detail=route(A,ROUTE,SUPERVISOR,true,200).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.route.id").value(ROUTE.toString()))
            .andExpect(jsonPath("$.stops.length()").value(1)).andExpect(jsonPath("$.stops[0].id").value(STOP.toString()))
            .andReturn().getResponse();
        var view=json.readTree(detail.getContentAsByteArray());
        assertThat(view.size()).isEqualTo(2);
        assertThat(view.path("route").size()).isEqualTo(5);
        assertThat(view.path("stops").get(0).size()).isEqualTo(5);
        mvc.perform(get(base(A)+"/transport/routes?assignedOnly=true").with(actor(SUPERVISOR)))
            .andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].id").value(ROUTE.toString()));
    }
    private void ownCampus()throws Exception{
        var result=campus(A,CAMPUS,SUPERVISOR,200).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.id").value(CAMPUS.toString())).andExpect(jsonPath("$.code").value("QA-ONE"))
            .andExpect(jsonPath("$.label").value("Synthetic campus one")).andReturn().getResponse();
        assertThat(json.readTree(result.getContentAsByteArray()).size()).isEqualTo(3);
    }
    private ResultActions route(UUID school,UUID route,String actor,boolean assigned,int expected)throws Exception{
        return mvc.perform(get(base(school)+"/transport/routes/"+route+"?assignedOnly="+assigned).with(actor(actor)))
            .andExpect(status().is(expected));
    }
    private ResultActions campus(UUID school,UUID campus,String actor,int expected)throws Exception{
        return mvc.perform(get(base(school)+"/my-campus-access/"+campus).with(actor(actor))).andExpect(status().is(expected));
    }
    private void loadTokens()throws Exception{
        String requested=System.getenv("EDUVERSE_QA_PROFILE_SIGNED");
        if(requested!=null&&(!List.of("true","false").contains(requested)||Boolean.parseBoolean(requested)!=signed))
            throw new IllegalStateException("Signed profile mode mismatch");
        if(!signed){
            if(!tokenFile.isEmpty())throw new IllegalStateException("Signed profile fixture requires signed mode");
            return;
        }
        try{
            // The launcher must create its own disposable synthetic realm and
            // mode-0600 fixture in a private real directory, not a live token.
            Path file=Path.of(tokenFile).toAbsolutePath().normalize();
            if(!file.equals(file.toRealPath())||!file.getParent().getFileName().toString().startsWith("eduverse-school-profiles-")||
                !file.getFileName().toString().equals("bearers.json")||!Files.isRegularFile(file,LinkOption.NOFOLLOW_LINKS)||
                Files.size(file)<1||Files.size(file)>65_536||
                !Files.getPosixFilePermissions(file).equals(Set.of(PosixFilePermission.OWNER_READ,PosixFilePermission.OWNER_WRITE))||
                !Files.getPosixFilePermissions(file.getParent()).equals(Set.of(PosixFilePermission.OWNER_READ,PosixFilePermission.OWNER_WRITE,PosixFilePermission.OWNER_EXECUTE)))
                throw new IllegalStateException();
            try(var input=Files.newInputStream(file)){tokens=json.readTree(input);}
            if(tokens==null||!tokens.isObject()||tokens.size()!=4||
                List.of("river","sky","grove","curriculum-reviewer").stream().anyMatch(k->!tokens.path(k).isTextual()||
                    !tokens.path(k).asText().matches("[A-Za-z0-9_-]+\\.[A-Za-z0-9_-]+\\.[A-Za-z0-9_-]+")))
                throw new IllegalStateException();
        }catch(Exception rejected){throw new IllegalStateException("Missing private disposable signed profile fixture");}
    }
    private String subject(String key){
        int n=switch(key){case SUPERVISOR->1;case ADMIN->2;case PEER->3;default->throw new IllegalArgumentException();};
        return signed?new UUID(0xd15c201000004000L,0x8000000000000080L+n).toString():"synthetic-combined-scope-"+key;
    }
    private RequestPostProcessor actor(String key){
        if(!signed)return jwt().jwt(t->t.subject(subject(key)));
        return request->{request.addHeader("Authorization","Bearer "+tokens.path(key).asText());return request;};
    }
    private void seed()throws Exception{
        try(var db=owner()){
            db.setAutoCommit(false);
            for(var school:List.of(A,B)){
                execute(db,"insert into school(id,slug,display_name,brand_color,timezone,locale) values (?,?,'Synthetic combined scope school','#164E63','Asia/Kolkata','en-IN')",school,"synthetic-combined-scope-"+school.toString().substring(34));
                for(var module:List.of("transport","campuses","campus_access"))
                    execute(db,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,?,true,1)",school,module);
                execute(db,"insert into school_membership(school_id,subject) values (?,?)",school,subject(SUPERVISOR));
            }
            role(db,A,SUPERVISOR,ROLE,List.of("transport.routes.assigned","campus_access.assigned.read"));
            execute(db,"insert into school_membership(school_id,subject) values (?,?)",A,subject(ADMIN));
            role(db,A,ADMIN,ADMIN_ROLE,List.of("transport.routes.read","transport.supervisors.manage","campuses.directory.read","campus_access.grants.manage","students.read"));
            execute(db,"insert into school_membership(school_id,subject) values (?,?)",B,subject(PEER));
            role(db,B,PEER,PEER_ROLE,List.of("transport.routes.assigned","campus_access.assigned.read"));
            execute(db,"insert into transport_route(school_id,id,code,label,state,revision) values (?,?,'QA-ONE','Synthetic route one','PUBLISHED',2),(?,?,'QA-PEER','Synthetic route peer','PUBLISHED',2),(?,?,'QA-FOREIGN','Synthetic route foreign','PUBLISHED',2)",A,ROUTE,A,PEER_ROUTE,B,FOREIGN_ROUTE);
            execute(db,"insert into transport_stop(school_id,route_id,id,position,label,pickup,drop_off) values (?,?,?,1,'Synthetic stop',time '07:00',time '15:00')",A,ROUTE,STOP);
            execute(db,"insert into school_campus(school_id,id,code,label) values (?,?,'QA-ONE','Synthetic campus one'),(?,?,'QA-PEER','Synthetic campus peer'),(?,?,'QA-FOREIGN','Synthetic campus foreign')",A,CAMPUS,A,PEER_CAMPUS,B,FOREIGN_CAMPUS);
            execute(db,"insert into transport_supervisor_grant(school_id,route_id,id,subject) values (?,?,?,?),(?,?,?,?)",A,ROUTE,ROUTE_GRANT,subject(SUPERVISOR),B,FOREIGN_ROUTE,PEER_ROUTE_GRANT,subject(PEER));
            for(boolean own:List.of(true,false)){
                execute(db,"""
                    insert into school_campus_access_grant(school_id,campus_id,id,subject,membership_generation)
                    select m.school_id,?,?,m.subject,coalesce(m.campus_access_generation,'00000000-0000-0000-0000-000000000000'::uuid)
                    from school_membership m where m.school_id=? and m.subject=?
                    """,own?CAMPUS:FOREIGN_CAMPUS,own?CAMPUS_GRANT:PEER_CAMPUS_GRANT,own?A:B,subject(own?SUPERVISOR:PEER));
            }
            execute(db,"insert into student(school_id,id,student_number,display_name) values (?,?,'QA-COMPOSE','Synthetic unrelated learner')",A,STUDENT);
            db.commit();
        }
    }
    private void role(Connection db,UUID school,String key,UUID role,List<String> permissions)throws Exception{
        execute(db,"insert into school_role(school_id,id,label) values (?,?,?)",school,role,"Synthetic combined "+key);
        execute(db,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,subject(key),role);
        for(var p:permissions)execute(db,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,p);
    }
    private void audit(Connection db,String action,UUID grant,UUID target)throws Exception{
        assertThat(number(db,"select count(*) from audit_event where school_id=? and actor_subject=? and action=? and resource_id=? and target_resource_id=?",A,subject(ADMIN),action,grant,target)).isEqualTo(1);
    }
    private static Connection owner()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static long number(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var rows=p.executeQuery()){rows.next();return rows.getLong(1);}}
    }
    private static void execute(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static UUID id(int n){return UUID.fromString("a132f0b4-8f27-4018-8000-%012d".formatted(n));}
    private static String base(UUID school){return "/api/v1/schools/"+school;}
}
