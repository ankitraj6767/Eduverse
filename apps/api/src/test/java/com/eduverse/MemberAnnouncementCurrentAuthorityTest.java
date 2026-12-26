package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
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
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;

@SpringBootTest
@AutoConfigureMockMvc(print=MockMvcPrint.NONE,printOnlyOnFailure=false)
@Import(MemberAnnouncementCurrentAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class MemberAnnouncementCurrentAuthorityTest {
    private static final String GUARDIAN="synthetic-current-announcement-guardian", LEARNER="synthetic-current-announcement-learner",
        MEMBER="synthetic-current-announcement-member";
    private static final UUID YEAR=id(1),CLASS=id(2),OTHER_CLASS=id(3),CHILD=id(4),OTHER_CHILD=id(5),
        GLOBAL=id(6),NOTICE=id(7),OTHER_NOTICE=id(8),DRAFT=id(9);
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture only");};}}
    record Fixture(UUID school){
        String path(){return "/api/v1/schools/"+school+"/my-announcements";}
        String child(UUID child){return path()+"/children/"+child;}
    }
    @Test void currentMemberModesKeepOnlyExactPublishedPageAndDisabledCapability()throws Exception{
        var f=fixture();var peer=fixture();
        var before=stored(f);var peerBefore=stored(peer);
        titles(read(f.path(),MEMBER),"Synthetic global announcement");
        titles(read(f.path(),LEARNER),"Synthetic global announcement","Synthetic current class announcement");
        titles(read(f.path(),GUARDIAN),"Synthetic global announcement");
        titles(read(f.child(CHILD),GUARDIAN),"Synthetic global announcement","Synthetic current class announcement");
        titles(read(f.child(CHILD)+"?limit=1",GUARDIAN),"Synthetic global announcement");
        titles(read(f.child(CHILD)+"?limit=1&after="+GLOBAL,GUARDIAN),"Synthetic current class announcement");
        titles(read(f.child(CHILD)+"?after="+DRAFT,GUARDIAN));
        deny(read(f.child(OTHER_CHILD),GUARDIAN),404,f.child(OTHER_CHILD));
        assertThat(read(f.path()+"/capabilities",MEMBER).getContentAsString()).isEqualTo("{\"enabled\":true}");
        try(var c=owner()){exec(c,"update school_module_setting set enabled=false,revision=revision+1 where school_id=? and module_key='announcements'",f.school());}
        var capability=read(f.path()+"/capabilities",MEMBER);
        assertThat(capability.getStatus()).isEqualTo(200);
        assertThat(capability.getContentAsString()).isEqualTo("{\"enabled\":false}");
        deny(read(f.path(),MEMBER),403,f.path());
        deny(read(f.child(CHILD),GUARDIAN),403,f.child(CHILD));
        assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
    }
    @Test void exactChildReadRetainsNoPrivateContentAfterCurrentMemberLinkOrModuleLoss()throws Exception{
        for(String loss:List.of("link","member","module","school","ownMember")){
            var f=fixture();var peer=fixture();
            var before=stored(f);var peerBefore=stored(peer);
            String requestedPath=loss.equals("ownMember")?f.path():f.child(CHILD);
            var result=afterPageWait(requestedPath,loss.equals("ownMember")?MEMBER:GUARDIAN,blocker->{
                try(var c=owner()){
                    switch(loss){
                        case "link"->exec(c,"update guardian_relationship set revoked_at=now() where school_id=? and student_id=? and subject=?",f.school(),CHILD,GUARDIAN);
                        case "member","ownMember"->exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),loss.equals("member")?GUARDIAN:MEMBER);
                        case "school"->exec(c,"update school set active=false where id=?",f.school());
                        case "module"->exec(c,"update school_module_setting set enabled=false,revision=revision+1 where school_id=? and module_key='announcements'",f.school());
                        default->throw new IllegalArgumentException("Unknown synthetic loss");
                    }
                }
            });
            deny(result,loss.equals("link")?404:403,requestedPath);
            assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
            titles(read(peer.child(CHILD),GUARDIAN),"Synthetic global announcement","Synthetic current class announcement");
        }
    }
    @Test void freshPublishedPageKeepsGlobalButNotFormerClassOrWithdrawnAnnouncement()throws Exception{
        for(String loss:List.of("learner","placement","year","publication")){
            var f=fixture();var peer=fixture();
            var peerBefore=stored(peer);
            var result=afterPageWait(loss.equals("learner")?f.path():f.child(CHILD),
                loss.equals("learner")?LEARNER:GUARDIAN,blocker->{
                    if(loss.equals("publication")){
                        exec(blocker,"update school_announcement set state='WITHDRAWN',revision=revision+1 where school_id=? and id=?",f.school(),NOTICE);
                    }else try(var c=owner()){
                        if(loss.equals("learner"))exec(c,"update student_account set revoked_at=now() where school_id=? and student_id=? and subject=?",f.school(),CHILD,LEARNER);
                        else if(loss.equals("placement"))exec(c,"delete from student_placement where school_id=? and year_id=? and student_id=?",f.school(),YEAR,CHILD);
                        else exec(c,"update academic_year set ends_on=current_date-1 where school_id=? and id=?",f.school(),YEAR);
                    }
                });
            titles(result,"Synthetic global announcement");
            try(var c=owner()){
                assertThat(count(c,"select count(*) from audit_event where school_id=?",f.school())).isZero();
                assertThat(count(c,"select count(*) from school_announcement where school_id=?",f.school())).isEqualTo(4);
                assertThat(count(c,"select count(*) from school_announcement where school_id=? and id=? and state=? and revision=?",f.school(),NOTICE,
                    loss.equals("publication")?"WITHDRAWN":"PUBLISHED",loss.equals("publication")?2:1)).isOne();
            }
            assertThat(stored(peer)).isEqualTo(peerBefore);
        }
    }
    @Test void currentSchoolZoneAfterPageWaitDeterminesActiveAcademicDay()throws Exception{
        var f=fixture();var peer=fixture();
        final String initialZone,finalZone;
        try(var c=owner()){
            // The paired zones are exactly one calendar day apart. Near the
            // first pair's local midnight use a second pair a full hour earlier,
            // so the bounded wait cannot cross their day boundary.
            boolean alternate=count(c,"select case when extract(hour from clock_timestamp() at time zone 'Pacific/Kiritimati')=23 then 1 else 0 end")==1;
            initialZone=alternate?"Pacific/Apia":"Pacific/Kiritimati";
            finalZone=alternate?"Pacific/Pago_Pago":"Pacific/Honolulu";
            c.setAutoCommit(false);
            exec(c,"update school set timezone=? where id=?",initialZone,f.school());
            exec(c,"update academic_year set starts_on=(statement_timestamp() at time zone ?)::date,ends_on=(statement_timestamp() at time zone ?)::date+1 where school_id=? and id=?",
                initialZone,initialZone,f.school(),YEAR);
            c.commit();
            assertThat(count(c,"select count(*) from academic_year y join school s on s.id=y.school_id where y.school_id=? and y.id=? and (statement_timestamp() at time zone s.timezone)::date between y.starts_on and y.ends_on and (statement_timestamp() at time zone ?)::date<y.starts_on",
                f.school(),YEAR,finalZone)).isOne();
        }
        titles(read(f.child(CHILD),GUARDIAN),"Synthetic global announcement","Synthetic current class announcement");
        var before=stored(f);var peerBefore=stored(peer);
        var result=afterPageWait(f.child(CHILD),GUARDIAN,blocker->{
            try(var c=owner()){exec(c,"update school set timezone=? where id=?",finalZone,f.school());}
        });
        titles(result,"Synthetic global announcement");
        titles(read(f.child(CHILD),GUARDIAN),"Synthetic global announcement");
        assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        titles(read(peer.child(CHILD),GUARDIAN),"Synthetic global announcement","Synthetic current class announcement");
    }
    @Test void capabilityReobservesMembershipAfterModuleSettingWait()throws Exception{
        var f=fixture();var peer=fixture();var before=stored(f);var peerBefore=stored(peer);
        try(var blocker=owner();var observer=owner();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
            exec(blocker,"lock table school_module_setting in access exclusive mode");
            var pending=pool.submit(()->read(f.path()+"/capabilities",MEMBER));
            try{
                await(observer,pid,"%school_module_setting%",pending);
                try(var c=owner()){exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),MEMBER);}
            }finally{blocker.rollback();}
            deny(pending.get(20,TimeUnit.SECONDS),403,f.path()+"/capabilities");
        }
        assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
    }
    @FunctionalInterface interface SyntheticChange{void apply(Connection blocker)throws Exception;}
    private org.springframework.mock.web.MockHttpServletResponse afterPageWait(String path,String actor,SyntheticChange change)throws Exception{
        try(var blocker=owner();var observer=owner();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
            exec(blocker,"lock table school_announcement in access exclusive mode");
            var pending=pool.submit(()->read(path,actor));
            try{
                await(observer,pid,"%from school_announcement%",pending);
                change.apply(blocker);blocker.commit();
            }finally{blocker.rollback();}
            return pending.get(20,TimeUnit.SECONDS);
        }
    }
    private org.springframework.mock.web.MockHttpServletResponse read(String path,String actor)throws Exception{
        return mvc.perform(get(path).with(jwt().jwt(j->j.subject(actor)))).andReturn().getResponse();
    }
    private void titles(org.springframework.mock.web.MockHttpServletResponse response,String... expected)throws Exception{
        assertThat(response.getStatus()).isEqualTo(200);
        assertThat(response.getHeader("Cache-Control")).contains("no-store");
        JsonNode rows=json.readTree(response.getContentAsByteArray());assertThat(rows.isArray()).isTrue();
        var titles=new java.util.ArrayList<String>();
        for(JsonNode row:rows){
            var names=new java.util.HashSet<String>();row.fieldNames().forEachRemaining(names::add);
            assertThat(names).containsExactlyInAnyOrder("cursor","title","body","audience","publishedAt");
            titles.add(row.path("title").asText());
            boolean global=row.path("title").asText().equals("Synthetic global announcement");
            assertThat(row.path("cursor").asText()).isEqualTo((global?GLOBAL:NOTICE).toString());
            assertThat(row.path("body").asText()).isEqualTo(global?"Synthetic global announcement body":"Synthetic current class announcement body");
            assertThat(row.path("audience").asText()).isEqualTo(global?"SCHOOL":"CLASS");
            assertThat(row.path("publishedAt").isTextual()).isTrue();
        }
        assertThat(titles).containsExactly(expected);
    }
    private void deny(org.springframework.mock.web.MockHttpServletResponse response,int status,String requestedPath)throws Exception{
        assertThat(response.getStatus()).isEqualTo(status);
        var problem=json.readTree(response.getContentAsByteArray());
        // The generic ProblemDetail echoes only the caller's own exact request
        // path as instance. No learner or announcement data may appear elsewhere.
        assertThat(problem).isEqualTo(json.createObjectNode().put("type","about:blank")
            .put("title",status==403?"Forbidden":"Not Found").put("status",status).put("instance",requestedPath));
        var withoutInstance=((com.fasterxml.jackson.databind.node.ObjectNode)problem).deepCopy();
        withoutInstance.remove("instance");
        assertThat(withoutInstance.toString()).doesNotContain("Synthetic global announcement","Synthetic current class announcement",
            "Synthetic other class announcement","Synthetic private draft",GLOBAL.toString(),NOTICE.toString(),CHILD.toString(),
            OTHER_CHILD.toString(),OTHER_NOTICE.toString(),DRAFT.toString(),YEAR.toString(),CLASS.toString(),OTHER_CLASS.toString(),
            GUARDIAN,LEARNER,MEMBER);
    }
    private static Fixture fixture()throws Exception{
        UUID school=UUID.randomUUID();
        try(var c=owner()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic member announcement school','#164E63','UTC','en-IN',false)",school,"synth-member-ann-"+school);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'announcements',true,1)",school);
            for(String actor:List.of(GUARDIAN,LEARNER,MEMBER))exec(c,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
            exec(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',current_date-30,current_date+30)",school,YEAR);
            exec(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A'),(?,?,?,'Synthetic other class','B')",school,YEAR,CLASS,school,YEAR,OTHER_CLASS);
            exec(c,"insert into student(school_id,id,student_number,display_name) values (?,?,'SYN-01','Synthetic child'),(?,?,'SYN-02','Synthetic other child')",school,CHILD,school,OTHER_CHILD);
            exec(c,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?),(?,?,?,?)",school,YEAR,CHILD,CLASS,school,YEAR,OTHER_CHILD,OTHER_CLASS);
            exec(c,"insert into guardian_relationship(school_id,student_id,subject) values (?,?,?)",school,CHILD,GUARDIAN);
            exec(c,"insert into student_account(school_id,student_id,subject) values (?,?,?)",school,CHILD,LEARNER);
            for(var item:List.of(GLOBAL,NOTICE,OTHER_NOTICE,DRAFT)){
                String title=item.equals(GLOBAL)?"Synthetic global announcement":item.equals(NOTICE)?"Synthetic current class announcement":
                    item.equals(OTHER_NOTICE)?"Synthetic other class announcement":"Synthetic private draft";
                boolean draft=item.equals(DRAFT),global=item.equals(GLOBAL);
                exec(c,"insert into school_announcement(school_id,id,year_id,class_id,title,body,state,revision,published_at) values (?,?,?,?,?,?,?,?,case when ? then null else now() end)",
                    school,item,global?null:YEAR,global?null:item.equals(OTHER_NOTICE)?OTHER_CLASS:CLASS,title,title+" body",draft?"DRAFT":"PUBLISHED",draft?0:1,draft);
            }
            c.commit();
        }
        return new Fixture(school);
    }
    private static List<String> stored(Fixture f)throws Exception{
        try(var c=owner()){
            var values=new java.util.ArrayList<String>();
            for(String table:List.of("school_announcement","audit_event")){
                try(var p=c.prepareStatement("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                    p.setObject(1,f.school());try(var r=p.executeQuery()){r.next();values.add(r.getString(1));}
                }
            }
            return List.copyOf(values);
        }
    }
    private static void await(Connection observer,long pid,String marker,Future<?> pending)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(observer,"select count(*) from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and query ilike ?",pid,marker)==0){
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected member announcement wait");
            Thread.sleep(25);exec(observer,"select pg_stat_clear_snapshot()");
        }
    }
    private static Connection owner()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static long count(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var r=p.executeQuery()){r.next();return r.getLong(1);}}
    }
    private static void exec(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static UUID id(int n){return UUID.fromString("a1830000-0000-4000-8000-%012d".formatted(n));}
}
