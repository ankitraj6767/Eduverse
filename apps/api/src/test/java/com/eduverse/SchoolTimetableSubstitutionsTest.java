package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.DriverManager;
import java.time.DayOfWeek;
import java.time.LocalDate;
import java.time.temporal.TemporalAdjusters;
import java.time.ZoneId;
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
import org.springframework.web.server.ResponseStatusException;
import static org.assertj.core.api.Assertions.*;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(SchoolTimetableSubstitutionsTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class SchoolTimetableSubstitutionsTest {
    private static final UUID CEDAR=id(1),WILLOW=id(2),YEAR=id(3),TERM=id(4),SUBJECT=id(5),X=id(6),Y=id(7),Z=id(8),W=id(9),
        PX=id(11),PY=id(12),ADJ=id(13),CROSS=id(14);
    private static final String ROOT="/api/v1/schools/"+CEDAR, CAP=ROOT+"/timetable-substitutions/capabilities", OWN=ROOT+"/my-timetable-substitutions";
    private static final String READ="cover-synth-reader", DRAFTER="cover-synth-drafter", REVIEW="cover-synth-reviewer",
        COVER="cover-synth-available", OTHER="cover-synth-other", OLD="cover-synth-original", SECOND="cover-synth-peer",
        ACADEMICS="cover-synth-academic-manager", DESK="cover-synth-reviewed-desk", FAMILY="cover-synth-family", LEGACY="cover-synth-legacy";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    private LocalDate today,first,following;
    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt { @Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic identities");};} }

    @BeforeAll
    void seed()throws Exception {
        try(var c=db();var s=c.createStatement()){
            try(var r=s.executeQuery("select (clock_timestamp() at time zone 'Asia/Kolkata')::date")){
                if(!r.next())throw new AssertionError("Missing clock");today=r.getObject(1,LocalDate.class);
            }
            first=today.with(TemporalAdjusters.next(DayOfWeek.TUESDAY));following=first.plusDays(1);
            for(UUID school:List.of(CEDAR,WILLOW)){
                s.execute("insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values ('"+school+
                    "','synthetic-substitutions-"+(school.equals(CEDAR)?"cedar":"willow")+"','Synthetic class school','#123456','Asia/Kolkata','en-IN',false)");
                grant(s,school,READ,"timetable_substitutions.read");
                grant(s,school,DRAFTER,"timetable_substitutions.draft","timetable_substitutions.publish");
                grant(s,school,REVIEW,"timetable_substitutions.publish");
                grant(s,school,DESK,"timetable_substitutions.read","timetable_substitutions.draft","timetable_substitutions.publish");
                grant(s,school,COVER,"timetable_substitutions.cover");
                grant(s,school,OTHER,"timetable_substitutions.cover");grant(s,school,OLD,"timetable_substitutions.cover");
                grant(s,school,ACADEMICS,"academics.manage","academics.read");
                for(String a:List.of(SECOND,FAMILY,LEGACY))s.execute("insert into school_membership(school_id,subject) values ('"+school+"','"+a+"')");
                s.execute("insert into academic_year(school_id,id,label,starts_on,ends_on) values ('"+school+"','"+YEAR+
                    "','Synthetic current year','"+today.minusDays(21)+"','"+today.plusDays(70)+"')");
                s.execute("insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values ('"+school+"','"+YEAR+"','"+TERM+
                    "','Synthetic current term','"+today.minusDays(21)+"','"+today.plusDays(60)+"')");
                s.execute("insert into academic_subject(school_id,year_id,id,code,label) values ('"+school+"','"+YEAR+"','"+SUBJECT+
                    "','SYNTH','Synthetic period subject')");
                for(UUID cls:List.of(X,Y,Z,W))s.execute("insert into academic_class(school_id,year_id,id,label,section) values ('"+school+"','"+YEAR+"','"+cls+
                    "','Synthetic class "+cls+"','A')");
                assign(s,school,X,OLD);assign(s,school,Y,SECOND);assign(s,school,X,COVER);assign(s,school,Y,COVER);
                assign(s,school,Z,COVER);assign(s,school,W,LEGACY);assign(s,school,W,OTHER);
            }
            period(s,X,PX,first,600,660,OLD);period(s,Y,PY,first,600,660,SECOND);
            period(s,X,ADJ,first,660,720,OLD);period(s,X,CROSS,following,780,840,OLD);
            s.execute("insert into school_calendar_event(school_id,id,year_id,class_id,title,event_kind,starts_on,ends_on,state,revision) values ('"+
                CEDAR+"','"+id(25)+"','"+YEAR+"','"+X+"','Synthetic closure','CLOSURE','"+first.plusDays(21)+"','"+first.plusDays(21)+"','PUBLISHED',1)");
        }
    }

    @Test
    void exactCoverDoesNotWidenOtherGrantsAndClashesAreAtomic()throws Exception{
        mvc.perform(get(CAP)).andExpect(status().isUnauthorized());
        act(get(CAP),COVER,null).andExpect(status().isForbidden());
        var disabledPoint=ownOccurrence(CEDAR,X,ADJ,first,id(34).toString());
        mvc.perform(get(disabledPoint)).andExpect(status().isUnauthorized());
        act(get(disabledPoint),COVER,null).andExpect(status().isForbidden());
        // Old timetable scheduling is still available before the default-off feature is enabled.
        act(post(timetable(W)),ACADEMICS,recurring(first,"10:00","11:00",LEGACY)).andExpect(status().isCreated())
            .andExpect(jsonPath("$.teacherSubject").doesNotExist());
        for(UUID school:List.of(CEDAR,WILLOW))execute("insert into school_module_setting(school_id,module_key,enabled,revision) values ('"+school+
            "','timetable_substitutions',true,1)");
        act(get(CAP),COVER,null).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.canCover").value(true)).andExpect(jsonPath("$.canRead").value(false))
            .andExpect(jsonPath("$.schoolToday").value(today.toString()));
        act(get(CAP),FAMILY,null).andExpect(status().isForbidden());
        act(get(OWN+"/profile"),COVER,null).andExpect(status().isOk()).andExpect(jsonPath("$.enabled").value(false));
        var profile=parse(act(put(OWN+"/profile"),COVER,"{\"enabled\":true}").andExpect(status().isOk()));
        String candidate=profile.get("id").asText();
        assertThat(profile.get("label").asText()).isEqualTo("Synthetic Cover Teacher");
        assertThat(profile.toString()).doesNotContain(COVER,"teacherSubject");
        String other=idOf(act(put(OWN+"/profile"),OTHER,"{\"enabled\":true}").andExpect(status().isOk()));
        String original=idOf(act(put(OWN+"/profile"),OLD,"{\"enabled\":true}").andExpect(status().isOk()));
        act(put(OWN+"/profile"),FAMILY,"{\"enabled\":true}").andExpect(status().isForbidden());
        String p=path(X,PX,first),q=path(Y,PY,first);
        String snapshot=baseFingerprint(PX);
        act(get(p+"/context"),DRAFTER,null).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.length()").value(7)).andExpect(jsonPath("$.startsAt").value("10:00"))
            .andExpect(jsonPath("$.endsAt").value("11:00")).andExpect(jsonPath("$.timezone").value("Asia/Kolkata"))
            .andExpect(jsonPath("$.coverOn").value(first.toString())).andExpect(jsonPath("$.canDraftHere").value(true))
            .andExpect(jsonPath("$.subjectLabel").value("Synthetic period subject"));
        act(get(p+"/context"),READ,null).andExpect(status().isOk()).andExpect(jsonPath("$.canDraftHere").value(false));
        act(get(p+"/context"),REVIEW,null).andExpect(status().isForbidden());
        act(get(p.replace(CEDAR.toString(),WILLOW.toString())+"/context"),DRAFTER,null).andExpect(status().isNotFound());
        act(get(path(X,PX,first.plusDays(21))+"/context"),DRAFTER,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.canDraftHere").value(false));
        act(get(p+"/candidates"),DRAFTER,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1))
            .andExpect(jsonPath("$[0].id").value(candidate)).andExpect(jsonPath("$[0].teacherSubject").doesNotExist());
        act(get(p+"/candidates"),READ,null).andExpect(status().isForbidden());
        act(get(p+"/candidates").param("limit","101"),DRAFTER,null).andExpect(status().isBadRequest());
        act(get(p.replace(CEDAR.toString(),WILLOW.toString())+"/candidates"),DRAFTER,null).andExpect(status().isNotFound());
        act(get(path(Y,PX,first)+"/candidates"),DRAFTER,null).andExpect(status().isNotFound());
        act(get(path(X,PX,first.plusDays(1))+"/candidates"),DRAFTER,null).andExpect(status().isNotFound());
        act(get(path(X,PX,first.plusDays(21))+"/candidates"),DRAFTER,null).andExpect(status().isConflict());
        act(post(p),DRAFTER,draft(original)).andExpect(status().isNotFound());
        act(post(p),DRAFTER,draft(other)).andExpect(status().isNotFound());
        act(post(p),DRAFTER,draft(candidate).replace("}",",\"reason\":\"Not stored\"}")).andExpect(status().isBadRequest());
        act(post(p),FAMILY,draft(candidate)).andExpect(status().isForbidden());

        assertThat(race(post(p),DRAFTER,draft(candidate),post(p),DRAFTER,draft(candidate))).containsExactlyInAnyOrder(201,409);
        String a=parse(act(get(p),READ,null).andExpect(status().isOk())).get(0).get("id").asText();
        String b=idOf(act(post(q),DRAFTER,draft(candidate)).andExpect(status().isCreated()));
        act(get(p+"/context"),DRAFTER,null).andExpect(jsonPath("$.canDraftHere").value(false));
        var record=parse(act(get(p+"/"+a),READ,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.candidateId").value(candidate)).andExpect(jsonPath("$.length()").value(7)));
        assertThat(record.toString()).doesNotContain(OLD,DRAFTER,COVER);
        act(get(p+"/"+a),DRAFTER,null).andExpect(status().isForbidden());
        act(get(q+"/"+a),READ,null).andExpect(status().isNotFound());
        act(get(p+"/"+a+"/actions"),READ,null).andExpect(status().isForbidden());
        act(get(p+"/"+a+"/actions"),REVIEW,null).andExpect(status().isForbidden());
        act(get(p+"/"+a+"/actions"),DESK,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(2))
            .andExpect(jsonPath("$.canAssign").value(true)).andExpect(jsonPath("$.canCancel").value(true));
        act(get(q+"/"+a+"/actions"),DESK,null).andExpect(status().isNotFound());
        execute("insert into role_permission(school_id,role_id,permission) select school_id,id,'timetable_substitutions.read'"+
            " from school_role where school_id='"+CEDAR+"' and label='"+DRAFTER+"'");
        act(get(p+"/"+a+"/actions"),DRAFTER,null).andExpect(status().isOk()).andExpect(jsonPath("$.canAssign").value(false));
        act(put(state(p,a)),DRAFTER,change("ASSIGNED",0)).andExpect(status().isConflict());
        act(put(state(p,a)),REVIEW,change("ASSIGNED",1)).andExpect(status().isConflict());
        String adjacentPath=path(X,ADJ,first);
        String adjacent=idOf(act(post(adjacentPath),DRAFTER,draft(candidate)).andExpect(status().isCreated()));
        String adjacentPoint=ownOccurrence(CEDAR,X,ADJ,first,adjacent);
        unavailableCover(adjacentPoint,COVER); // a proposal is not an appointment
        act(put(state(adjacentPath,adjacent)),REVIEW,change("ASSIGNED",0)).andExpect(status().isOk());
        var two=race(put(state(p,a)),REVIEW,change("ASSIGNED",0),put(state(q,b)),REVIEW,change("ASSIGNED",0));
        assertThat(two).containsExactlyInAnyOrder(200,409);
        String winner=two.get(0)==200?a:b,ownPath=two.get(0)==200?p:q,loser=two.get(0)==200?b:a,loserPath=two.get(0)==200?q:p;
        act(get(loserPath+"/"+loser+"/actions"),DESK,null).andExpect(jsonPath("$.canAssign").value(false))
            .andExpect(jsonPath("$.canCancel").value(true));
        act(get(ownPath+"/"+winner+"/actions"),DESK,null).andExpect(jsonPath("$.canAssign").value(false))
            .andExpect(jsonPath("$.canCancel").value(true));
        var shifts=parse(act(get(OWN).param("from",first.toString()).param("to",first.toString()),COVER,null)
            .andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(2)));
        assertThat(shifts.toString()).contains(winner,adjacent,"10:00","11:00","12:00").doesNotContain(OLD,COVER,"teacherSubject");
        var fields=new ArrayList<String>();shifts.get(0).fieldNames().forEachRemaining(fields::add);
        assertThat(fields).containsExactlyInAnyOrder("id","yearId","classId","termId","periodId","coverOn","startsAt","endsAt","timezone","subjectLabel","classLabel");
        long exactAudit=count("select count(*) from audit_event where school_id='"+CEDAR+"' and resource_id='"+adjacent+"'");
        assertThat(parse(act(get(adjacentPoint),COVER,null).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")))).isEqualTo(coverRow(shifts,adjacent));
        unavailableCover(adjacentPoint,OLD); // assigned and opted-in class peer is not this recipient
        unavailableCover(ownOccurrence(WILLOW,X,ADJ,first,adjacent),COVER);
        unavailableCover(ownOccurrence(CEDAR,Y,ADJ,first,adjacent),COVER);
        unavailableCover(ownOccurrence(CEDAR,X,PX,first,adjacent),COVER);
        unavailableCover(ownOccurrence(CEDAR,X,ADJ,first.plusDays(7),adjacent),COVER);
        unavailableCover(ownOccurrence(CEDAR,X,ADJ,first.plusDays(70),adjacent),COVER);
        unavailableCover(adjacentPoint.replace("/"+TERM+"/","/"+id(92)+"/"),COVER);
        unavailableCover(adjacentPoint.replace("/"+YEAR+"/","/"+id(93)+"/"),COVER);
        act(get(adjacentPoint),READ,null).andExpect(status().isForbidden()); // desk read is not COVER
        act(get(adjacentPoint).param("after",adjacent),COVER,null).andExpect(status().isBadRequest());
        act(get(adjacentPoint.replace(first.toString(),first+"+01:00")),COVER,null).andExpect(status().isBadRequest());
        execute("insert into school_calendar_event(school_id,id,year_id,class_id,title,event_kind,starts_on,ends_on,state,revision) values ('"+
            CEDAR+"','"+id(33)+"','"+YEAR+"','"+X+"','Synthetic exact closure','CLOSURE','"+first+"','"+first+"','PUBLISHED',1)");
        unavailableCover(adjacentPoint,COVER);
        execute("update school_calendar_event set state='CANCELLED',revision=2 where school_id='"+CEDAR+"' and id='"+id(33)+"'");
        String assigned=" where school_id='"+CEDAR+"' and year_id='"+YEAR+"' and class_id='"+X+"' and subject='"+COVER+"'";
        execute("delete from class_staff"+assigned);
        unavailableCover(adjacentPoint,COVER);
        try(var c=db();var stmt=c.createStatement()){assign(stmt,CEDAR,X,COVER);}
        String ownRole="select school_id,id,'timetable_substitutions.cover' from school_role where school_id='"+CEDAR+"' and label='"+COVER+"'";
        execute("delete from role_permission where school_id='"+CEDAR+"' and permission='timetable_substitutions.cover' and role_id in "+
            "(select id from school_role where school_id='"+CEDAR+"' and label='"+COVER+"')");
        act(get(adjacentPoint),COVER,null).andExpect(status().isForbidden());
        execute("insert into role_permission(school_id,role_id,permission) "+ownRole);
        assertThat(parse(act(get(adjacentPoint),COVER,null).andExpect(status().isOk()))).isEqualTo(coverRow(shifts,adjacent));
        assertThat(count("select count(*) from audit_event where school_id='"+CEDAR+"' and resource_id='"+adjacent+"'")).isEqualTo(exactAudit);
        act(get(OWN).param("from",first.toString()).param("to",first.toString()),FAMILY,null).andExpect(status().isForbidden());
        // A dated cover does not mint timetable access for an unrelated class or any attendance capability.
        act(get(timetable(W)),COVER,null).andExpect(status().isForbidden());
        String attendance=ROOT+"/academic-years/"+YEAR+"/classes/"+X+"/attendance/"+first;
        act(get(attendance),COVER,null).andExpect(status().isOk()); // existing class_staff read, unchanged
        act(put(attendance+"/batch"),COVER,"{\"marks\":[{\"studentId\":\""+id(99)+"\",\"status\":\"PRESENT\",\"expectedRevision\":0}]}")
            .andExpect(status().isForbidden());
        act(get(attendance.replace(X.toString(),W.toString())),COVER,null).andExpect(status().isForbidden());
        act(get(ROOT+"/exam-mark-sessions"),COVER,null).andExpect(status().isForbidden());
        var nextTuesday=first.plusDays(7);
        act(get(path(X,PX,nextTuesday)),READ,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        act(get(OWN).param("from",nextTuesday.toString()).param("to",nextTuesday.toString()),COVER,null)
            .andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        act(get(timetable(X)),OLD,null).andExpect(status().isOk())
            .andExpect(jsonPath("$[?(@.id == '"+PX+"')].startsAt").isArray()); // original weekly period remains
        assertThat(baseFingerprint(PX)).isEqualTo(snapshot);
        act(put(state(loserPath,loser)),DRAFTER,change("CANCELLED",0)).andExpect(status().isOk());
        act(put(state(ownPath,winner)),DRAFTER,change("CANCELLED",1)).andExpect(status().isOk()); // drafter also explicitly delegated publish
        act(put(state(ownPath,winner)),REVIEW,change("ASSIGNED",2)).andExpect(status().isConflict());
        act(get(ownPath+"/"+winner+"/actions"),DESK,null).andExpect(jsonPath("$.canAssign").value(false))
            .andExpect(jsonPath("$.canCancel").value(false));

        // The ordinary own ledger never revives an old pointer or treats a pending decision as a new assignment.
        var adjacentBefore=coverRow(shifts,adjacent);
        var afterCancellation=ownCover(COVER,first);
        assertThat(coverIds(afterCancellation)).containsExactly(adjacent);
        unavailableCover(ownOccurrence(CEDAR,two.get(0)==200?X:Y,two.get(0)==200?PX:PY,first,winner),COVER);
        assertThat(coverRow(afterCancellation,adjacent)).isEqualTo(adjacentBefore);
        String replacement=idOf(act(post(ownPath),DRAFTER,draft(candidate)).andExpect(status().isCreated()));
        assertThat(replacement).isNotEqualTo(winner);
        assertThat(coverIds(ownCover(COVER,first))).containsExactly(adjacent);
        assertThat(coverIds(ownCover(OTHER,first))).isEmpty();
        act(put(state(ownPath,replacement)),REVIEW,change("ASSIGNED",0)).andExpect(status().isOk());
        var afterReplacement=ownCover(COVER,first);
        assertThat(coverIds(afterReplacement)).containsExactlyInAnyOrder(adjacent,replacement);
        assertThat(coverRow(afterReplacement,adjacent)).isEqualTo(adjacentBefore);
        var replacementRow=coverRow(afterReplacement,replacement);
        assertThat(replacementRow.get("periodId").asText()).isEqualTo((two.get(0)==200?PX:PY).toString());
        assertThat(replacementRow.get("coverOn").asText()).isEqualTo(first.toString());
        assertThat(coverIds(ownCover(OTHER,first))).isEmpty();
        assertThat(coverIds(ownCover(OLD,first))).isEmpty();
        act(put(state(ownPath,replacement)),REVIEW,change("CANCELLED",1)).andExpect(status().isOk());
        assertThat(coverIds(ownCover(COVER,first))).containsExactly(adjacent);

        String racePath=path(X,CROSS,following);
        String coverDraft=idOf(act(post(racePath),DRAFTER,draft(candidate)).andExpect(status().isCreated()));
        var mixed=race(put(state(racePath,coverDraft)),REVIEW,change("ASSIGNED",0),
            post(timetable(Z)),ACADEMICS,recurring(following,"13:00","14:00",COVER));
        if(mixed.get(0)==200)assertThat(mixed).containsExactly(200,409);
        else assertThat(mixed).containsExactly(409,201);
        // Regardless of mixed race order, an already assigned adjacent cover blocks
        // a newly inserted same-teacher weekly period (reverse direction explicitly).
        act(post(timetable(Z)),ACADEMICS,recurring(first,"11:15","11:45",COVER)).andExpect(status().isConflict());
        execute("update school_module_setting set enabled=false where school_id='"+CEDAR+"' and module_key='timetable_substitutions'");
        act(post(timetable(Z)),ACADEMICS,recurring(first,"11:15","11:45",COVER)).andExpect(status().isConflict());
        act(get(CAP),COVER,null).andExpect(status().isForbidden());
        execute("update school_module_setting set enabled=true where school_id='"+CEDAR+"' and module_key='timetable_substitutions'");
        act(put(OWN+"/profile"),COVER,"{\"enabled\":false}").andExpect(status().isOk());
        unavailableCover(adjacentPoint,COVER);
        act(get(OWN).param("from",first.toString()).param("to",first.toString()),COVER,null).andExpect(jsonPath("$.length()").value(0));
        act(get(p+"/candidates"),DRAFTER,null).andExpect(jsonPath("$.length()").value(0));
        act(put(state(adjacentPath,adjacent)),REVIEW,change("CANCELLED",1)).andExpect(status().isOk());
        act(post(timetable(Z)),ACADEMICS,recurring(first,"11:15","11:45",COVER)).andExpect(status().isCreated());
        act(put(OWN+"/profile"),COVER,"{\"enabled\":true}").andExpect(status().isOk());
        String baseAlreadyWon=path(X,ADJ,first.plusDays(14));
        String later=idOf(act(post(baseAlreadyWon),DRAFTER,draft(candidate)).andExpect(status().isCreated()));
        act(put(state(baseAlreadyWon,later)),REVIEW,change("ASSIGNED",0)).andExpect(status().isConflict());
        // An expired past cover is preserved as history but cannot block an
        // otherwise legal recurring edit for that weekday.
        LocalDate past=first.minusDays(14);
        execute("""
            insert into school_teacher_substitution(school_id,year_id,class_id,term_id,period_id,id,cover_on,timezone,
               starts_at,ends_at,profile_id,cover_label,author_subject,publisher_subject,state,revision)
            values('%s','%s','%s','%s','%s','%s','%s','Asia/Kolkata','%sT10:00:00+05:30','%sT11:00:00+05:30',
               '%s','Synthetic Cover Teacher','%s','%s','ASSIGNED',1)
            """.formatted(CEDAR,YEAR,X,TERM,PX,id(39),past,past,past,candidate,DRAFTER,REVIEW));
        act(post(timetable(Z)),ACADEMICS,recurring(first,"10:00","11:00",COVER)).andExpect(status().isCreated());
        assertThat(baseFingerprint(PX)).isEqualTo(snapshot);
        assertThat(count("select count(*) from audit_event where school_id='"+CEDAR+"' and resource_id='"+a+"' and target_subject is not null")).isZero();
    }

    @Test
    void rejectsNonexistentAndAmbiguousLocalTime() {
        var ny=ZoneId.of("America/New_York");
        assertThatThrownBy(()->SchoolTimetableSubstitutionService.window(LocalDate.of(2030,3,10),150,240,ny)).isInstanceOf(ResponseStatusException.class);
        assertThatThrownBy(()->SchoolTimetableSubstitutionService.window(LocalDate.of(2030,11,3),90,180,ny)).isInstanceOf(ResponseStatusException.class);
        assertThat(SchoolTimetableSubstitutionService.window(LocalDate.of(2030,3,10),210,240,ny).start().getOffset().toString()).isEqualTo("-04:00");
    }
    private static String ownOccurrence(UUID school,UUID cls,UUID period,LocalDate date,String id){
        return "/api/v1/schools/"+school+"/my-timetable-substitutions/occurrences/"+YEAR+"/"+cls+"/"+TERM+"/"+period+"/"+date+"/"+id;
    }
    private void unavailableCover(String path,String actor)throws Exception{
        act(get(path),actor,null).andExpect(status().isNotFound()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(content().string(""));
    }
    private JsonNode ownCover(String actor,LocalDate day)throws Exception{
        return parse(act(get(OWN).param("from",day.toString()).param("to",day.toString()),actor,null)
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store")));
    }
    private static List<String> coverIds(JsonNode rows){
        assertThat(rows.isArray()).isTrue();
        var ids=new ArrayList<String>();
        rows.forEach(row->ids.add(row.get("id").asText()));
        return ids;
    }
    private static JsonNode coverRow(JsonNode rows,String id){
        for(var row:rows)if(row.get("id").asText().equals(id))return row;
        throw new AssertionError("Expected one previously verified own occurrence");
    }

    private List<Integer> race(MockHttpServletRequestBuilder a,String ca,String body,MockHttpServletRequestBuilder b,String cb,String payload)throws Exception{
        var ready=new CountDownLatch(2);var go=new CountDownLatch(1);
        try(var pool=Executors.newFixedThreadPool(2)){
            var one=pool.submit(()->raced(a,ca,body,ready,go));var two=pool.submit(()->raced(b,cb,payload,ready,go));
            assertThat(ready.await(10,TimeUnit.SECONDS)).isTrue();go.countDown();
            return List.of(one.get(10,TimeUnit.SECONDS),two.get(10,TimeUnit.SECONDS));
        }
    }
    private int raced(MockHttpServletRequestBuilder q,String actor,String body,CountDownLatch ready,CountDownLatch go)throws Exception {
        ready.countDown();if(!go.await(10,TimeUnit.SECONDS))throw new AssertionError("Start barrier timed out");
        return act(q,actor,body).andReturn().getResponse().getStatus();
    }
    private static String timetable(UUID cls){return ROOT+"/academic-years/"+YEAR+"/classes/"+cls+"/terms/"+TERM+"/timetable";}
    private static String path(UUID cls,UUID p,LocalDate date){return timetable(cls)+"/"+p+"/substitutions/"+date;}
    private static String state(String path,String id){return path+"/"+id+"/state";}
    private static String draft(String candidate){return "{\"candidateId\":\""+candidate+"\"}";}
    private static String change(String state,long revision){return "{\"state\":\""+state+"\",\"expectedRevision\":"+revision+"}";}
    private static String recurring(LocalDate d,String a,String b,String subject){
        return "{\"subjectId\":\""+SUBJECT+"\",\"weekday\":"+d.getDayOfWeek().getValue()+",\"startsAt\":\""+a+"\",\"endsAt\":\""+b+
            "\",\"teacherSubject\":\""+subject+"\"}";
    }
    private JsonNode parse(ResultActions r)throws Exception{return json.readTree(r.andReturn().getResponse().getContentAsString());}
    private String idOf(ResultActions r)throws Exception{return parse(r).get("id").asText();}
    private ResultActions act(MockHttpServletRequestBuilder q,String actor,String body)throws Exception{
        if(body!=null)q.contentType(MediaType.APPLICATION_JSON).content(body);
        return mvc.perform(q.with(jwt().jwt(j->{j.subject(actor);if(actor.equals(COVER))j.claim("name","Synthetic Cover Teacher");})));
    }
    private static UUID id(long n){return new UUID(0xa730000000004000L,0x8000000000000000L+n);}
    private static java.sql.Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static void execute(String sql)throws Exception{try(var c=db();var s=c.createStatement()){s.executeUpdate(sql);}}
    private static long count(String sql)throws Exception{
        try(var c=db();var s=c.createStatement();var r=s.executeQuery(sql)){if(!r.next())throw new AssertionError("Count unavailable");return r.getLong(1);}
    }
    private static String baseFingerprint(UUID period)throws Exception{
        try(var c=db();var s=c.createStatement();var r=s.executeQuery("select to_jsonb(p)::text from class_timetable_period p where school_id='"+CEDAR+
            "' and id='"+period+"'")){if(!r.next())throw new AssertionError("Period absent");return r.getString(1);}
    }
    private static void grant(java.sql.Statement s,UUID school,String actor,String... permissions)throws Exception{
        UUID role=UUID.randomUUID();
        s.execute("insert into school_membership(school_id,subject) values ('"+school+"','"+actor+"')");
        s.execute("insert into school_role(school_id,id,label) values ('"+school+"','"+role+"','"+actor+"')");
        s.execute("insert into membership_role values ('"+school+"','"+actor+"','"+role+"')");
        for(String p:permissions)s.execute("insert into role_permission values ('"+school+"','"+role+"','"+p+"')");
    }
    private static void assign(java.sql.Statement s,UUID school,UUID cls,String actor)throws Exception{
        s.execute("insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values ('"+school+"','"+YEAR+"','"+cls+"','"+actor+"',false)");
    }
    private static void period(java.sql.Statement s,UUID cls,UUID id,LocalDate day,int from,int to,String teacher)throws Exception{
        s.execute("insert into class_timetable_period(school_id,year_id,class_id,term_id,id,subject_id,teacher_subject,weekday,starts_minute,ends_minute) values ('"+
            CEDAR+"','"+YEAR+"','"+cls+"','"+TERM+"','"+id+"','"+SUBJECT+"','"+teacher+"',"+day.getDayOfWeek().getValue()+","+from+","+to+")");
    }
}
