package com.eduverse;

import com.fasterxml.jackson.annotation.JsonAnySetter;
import com.fasterxml.jackson.annotation.JsonInclude;
import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import java.io.IOException;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.time.ZoneId;
import java.util.UUID;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.transaction.annotation.Isolation;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/v1/schools/{school}")
class SchoolGraduationRecords {
    private static final String GRAD="/students/{student}/graduation", RECORD=GRAD+"/{record}";
    private final SchoolGraduationService service;
    SchoolGraduationRecords(SchoolGraduationService service){this.service=service;}

    @GetMapping("/graduation/capabilities")
    ResponseEntity<GraduationStaffCapability> capabilities(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school){
        return ok(service.capabilities(SchoolDirectory.subject(jwt),school));
    }
    @GetMapping(GRAD+"/context")
    ResponseEntity<GraduationDraftContext> context(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID student,@RequestParam UUID academicYearId,@RequestParam UUID classId){
        return ok(service.context(SchoolDirectory.subject(jwt),school,student,academicYearId,classId));
    }
    @PostMapping(GRAD)
    ResponseEntity<GraduationReceipt> draft(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID student,@Valid @RequestBody NewGraduationRecord input){
        return reply(HttpStatus.CREATED,service.draft(SchoolDirectory.subject(jwt),school,student,input));
    }
    @GetMapping(GRAD)
    ResponseEntity<PrivateGraduationRecord> current(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID student){
        return ok(service.record(SchoolDirectory.subject(jwt),school,student,null));
    }
    @GetMapping(RECORD)
    ResponseEntity<PrivateGraduationRecord> detail(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID student,@PathVariable UUID record){
        return ok(service.record(SchoolDirectory.subject(jwt),school,student,record));
    }
    @GetMapping(RECORD+"/actions")
    ResponseEntity<GraduationActions> actions(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID student,@PathVariable UUID record){
        return ok(service.actions(SchoolDirectory.subject(jwt),school,student,record));
    }
    @PostMapping(RECORD+"/release")
    ResponseEntity<GraduationReceipt> release(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID student,@PathVariable UUID record,@Valid @RequestBody GraduationReleaseReview input){
        return ok(service.change(SchoolDirectory.subject(jwt),school,student,record,input.expectedRevision(),true,
            input.expectedSchoolDay(),input.expectedTimezone()));
    }
    @PostMapping(RECORD+"/cancel")
    ResponseEntity<GraduationReceipt> cancel(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID student,@PathVariable UUID record,@Valid @RequestBody GraduationExpected input){
        return ok(service.change(SchoolDirectory.subject(jwt),school,student,record,input.expectedRevision(),false,null,null));
    }
    private static <T> ResponseEntity<T> ok(T body){return reply(HttpStatus.OK,body);}
    private static <T> ResponseEntity<T> reply(HttpStatus status,T body){
        return ResponseEntity.status(status).cacheControl(CacheControl.noStore()).body(body);
    }
}

record GraduationStaffCapability(boolean canRead,boolean canDraft,boolean canRelease,LocalDate schoolToday){}
record GraduationDraftContext(UUID academicYearId,UUID classId,String academicYearLabel,String classLabel,String section,LocalDate schoolToday,String timezone){}
record GraduationReceipt(UUID id,String state,long revision){}
record PrivateGraduationRecord(UUID id,UUID academicYearId,UUID classId,String academicYearLabel,String classLabel,String section,
    LocalDate draftedOn,@JsonInclude(JsonInclude.Include.ALWAYS) LocalDate releasedOn,String state,long revision){}
record GraduationActions(boolean canRelease,boolean canCancel,
    @JsonInclude(JsonInclude.Include.ALWAYS) LocalDate schoolToday,@JsonInclude(JsonInclude.Include.ALWAYS) String timezone){
    static GraduationActions unavailable(boolean canCancel){return new GraduationActions(false,canCancel,null,null);}
}
record GraduationSource(String academicYearLabel,String classLabel,String section,boolean outgoing){}
record GraduationState(UUID academicYearId,UUID classId,LocalDate draftedOn,OffsetDateTime draftedAt,String authorSubject,String state,long revision){}
record GraduationClock(LocalDate schoolDay,OffsetDateTime happenedAt){}
record NewGraduationRecord(@NotNull UUID academicYearId,@NotNull UUID classId,
    @JsonDeserialize(using=GraduationDateToken.class) @NotNull LocalDate expectedSchoolDay,
    @JsonDeserialize(using=GraduationZoneToken.class) @NotNull String expectedTimezone){
    @JsonAnySetter void reject(String ignored,JsonNode value){throw new IllegalArgumentException("Unexpected graduation record field");}
}
record GraduationExpected(@JsonDeserialize(using=GraduationRevisionToken.class) @NotNull @Min(1) @Max(2) Long expectedRevision){
    @JsonAnySetter void reject(String ignored,JsonNode value){throw new IllegalArgumentException("Unexpected graduation record field");}
}
record GraduationReleaseReview(
    @JsonDeserialize(using=GraduationRevisionToken.class) @NotNull @Min(1) @Max(2) Long expectedRevision,
    @JsonDeserialize(using=GraduationDateToken.class) @NotNull LocalDate expectedSchoolDay,
    @JsonDeserialize(using=GraduationZoneToken.class) @NotNull String expectedTimezone){
    @JsonAnySetter void reject(String ignored,JsonNode value){throw new IllegalArgumentException("Unexpected graduation record field");}
}
final class GraduationDateToken extends JsonDeserializer<LocalDate> {
    @Override public LocalDate deserialize(JsonParser parser,DeserializationContext context)throws IOException{
        if(!parser.hasToken(JsonToken.VALUE_STRING)||!parser.getText().matches("[0-9]{4}-[0-9]{2}-[0-9]{2}"))
            return context.reportInputMismatch(LocalDate.class,"Expected a reviewed ISO school calendar date");
        try{return LocalDate.parse(parser.getText());}
        catch(java.time.format.DateTimeParseException invalid){
            return context.reportInputMismatch(LocalDate.class,"Expected a valid reviewed school calendar date");
        }
    }
}
final class GraduationZoneToken extends JsonDeserializer<String> {
    @Override public String deserialize(JsonParser parser,DeserializationContext context)throws IOException{
        if(!parser.hasToken(JsonToken.VALUE_STRING)||parser.getText().length()>64||!ZoneId.getAvailableZoneIds().contains(parser.getText()))
            return context.reportInputMismatch(String.class,"Expected a reviewed IANA school timezone");
        return parser.getText();
    }
}
final class GraduationRevisionToken extends JsonDeserializer<Long> {
    @Override public Long deserialize(JsonParser parser,DeserializationContext context)throws IOException{
        if(!parser.hasToken(JsonToken.VALUE_NUMBER_INT))return context.reportInputMismatch(Long.class,"Expected a graduation record revision integer");
        return parser.getLongValue();
    }
}

@Service
class SchoolGraduationService {
    private static final String MODULE="graduation", READ=MODULE+".read", DRAFT=MODULE+".draft", RELEASE=MODULE+".release";
    private static final String FROM=" from school_graduation_record where school_id=:school and student_id=:student";
    private static final String RECORD_FIELDS="id,academic_year_id,class_id,academic_year_label,class_label,section,drafted_on,released_on,state,revision";
    private static final String STATE_FIELDS="academic_year_id,class_id,drafted_on,drafted_at,author_subject,state,revision";
    private final JdbcClient db;
    private final SchoolService schools;
    @Value("${eduverse.withdrawal.graduation-guard-enabled:false}")
    private boolean withdrawalGraduationGuardEnabled;
    @Value("${eduverse.withdrawal.cross-domain-gates-approved:false}")
    private boolean withdrawalCrossDomainGatesApproved;
    SchoolGraduationService(JdbcClient db,SchoolService schools){this.db=db;this.schools=schools;}

    @Transactional(readOnly=true)
    GraduationStaffCapability capabilities(String actor,UUID school){
        scope(school,actor);
        var read=allowed(actor,school,READ);
        var draft=allowed(actor,school,DRAFT);
        var release=allowed(actor,school,RELEASE);
        if(!read&&!draft&&!release)throw forbidden();
        return new GraduationStaffCapability(read,draft,release,clock(zone(school,false)).schoolDay());
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    GraduationDraftContext context(String actor,UUID school,UUID student,UUID year,UUID cls){
        prospectiveGate(actor,school,null);
        scope(school,actor);
        requireAuthoring(actor,school);
        var zone=zone(school,true);
        promotionLock(school,year,student);
        requireAuthoring(actor,school);
        var day=clock(zone).schoolDay();
        var source=placement(school,student,year,cls,day);
        requireAuthoring(actor,school);
        if(withdrawalGraduationGuardEnabled){
            var fresh=clock(zone);
            if(!fresh.schoolDay().equals(day))throw conflict();
            guardCurrentAssertion(school,student,year,cls,fresh);
            requireAuthoring(actor,school);
        }
        return new GraduationDraftContext(year,cls,source.academicYearLabel(),source.classLabel(),source.section(),day,zone);
    }

    private static final String CURRENT_RECORD_AUTHORITY="""
        select count(distinct rp.permission)=2 as allowed
        from school_membership m join school s on s.id=m.school_id and s.active
        join membership_role mr on mr.school_id=m.school_id and mr.subject=m.subject
        join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
        left join school_module_catalog c on c.module_key=split_part(rp.permission,'.',1)
        left join school_module_setting p on p.school_id=m.school_id and p.module_key=c.module_key
        where m.school_id=:school and m.subject=:actor and m.active
          and rp.permission in ('students.read','graduation.read')
          and coalesce(p.enabled,c.default_enabled,true)
        """;
    private record GraduationRecordObservation(boolean allowed,UUID id,UUID academicYearId,UUID classId,
            String academicYearLabel,String classLabel,String section,LocalDate draftedOn,LocalDate releasedOn,
            String state,Long revision){}

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    PrivateGraduationRecord record(String actor,UUID school,UUID student,UUID id){
        scope(school,actor);
        if(!db.sql(CURRENT_RECORD_AUTHORITY).param("school",school).param("actor",actor).query(Boolean.class).single())
            throw forbidden();
        // An initial exact read may wait to obtain relation locks. Retain
        // those locks, discard that observation and use a fresh joint snapshot
        // of current authority and the exact projected row (or absence).
        recordObservation(actor,school,student,id);
        var row=recordObservation(actor,school,student,id);
        if(!row.allowed())throw forbidden();
        if(row.id()==null)throw notFound();
        return new PrivateGraduationRecord(row.id(),row.academicYearId(),row.classId(),
            row.academicYearLabel(),row.classLabel(),row.section(),row.draftedOn(),row.releasedOn(),row.state(),row.revision());
    }
    private GraduationRecordObservation recordObservation(String actor,UUID school,UUID student,UUID id){
        var query=scoped("with authority as materialized ("+CURRENT_RECORD_AUTHORITY+")"+
            " select a.allowed,r.* from authority a left join lateral (select "+RECORD_FIELDS+FROM+
            (id==null?" and state in ('DRAFT','RELEASED')":" and id=:id")+" and a.allowed) r on true",school,student)
            .param("actor",actor);
        if(id!=null)query.param("id",id);
        return query.query(GraduationRecordObservation.class).single();
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    GraduationActions actions(String actor,UUID school,UUID student,UUID id){
        if(withdrawalGraduationGuardEnabled){
            schools.scope(school);
            require(actor,school,READ);
            requireAuthoring(actor,school);
            EnrollmentCutoverLock.prospectiveWriter(db,school);
        }
        scope(school,actor);
        require(actor,school,READ);
        var old=readState(school,student,id,false);
        if(!allowed(actor,school,DRAFT)&&!allowed(actor,school,RELEASE))throw forbidden();
        if(!old.state().equals("DRAFT"))return GraduationActions.unavailable(false);
        var zone=zone(school,true);
        promotionLock(school,old.academicYearId(),student);
        old=readState(school,student,id,true);
        require(actor,school,READ);
        var canDraft=allowed(actor,school,DRAFT);var canRelease=allowed(actor,school,RELEASE);
        if(!canDraft&&!canRelease)throw forbidden();
        if(!old.state().equals("DRAFT"))return GraduationActions.unavailable(false);
        boolean canCancel=canRelease||(canDraft&&old.authorSubject().equals(actor));
        LocalDate releaseDay=null;
        if(canRelease&&!old.authorSubject().equals(actor)){
            var tick=clock(zone);
            try{
                placement(school,student,old.academicYearId(),old.classId(),tick.schoolDay());
                if(withdrawalGraduationGuardEnabled){
                    var fresh=clock(zone);
                    if(!fresh.schoolDay().equals(tick.schoolDay()))throw conflict();
                    guardCurrentAssertion(school,student,old.academicYearId(),old.classId(),fresh);
                    require(actor,school,READ);
                    require(actor,school,RELEASE);
                }
                if(!tick.schoolDay().isBefore(old.draftedOn())&&!tick.happenedAt().isBefore(old.draftedAt())) releaseDay=tick.schoolDay();
            }catch(ResponseStatusException denied){
                if(denied.getStatusCode()!=HttpStatus.NOT_FOUND&&denied.getStatusCode()!=HttpStatus.CONFLICT&&
                    !(withdrawalGraduationGuardEnabled&&(denied.getStatusCode()==HttpStatus.SERVICE_UNAVAILABLE||
                        denied.getStatusCode()==HttpStatus.FORBIDDEN)))throw denied;
                if(withdrawalGraduationGuardEnabled){
                    // A lost release grant or unavailable prospective assertion must not
                    // invent or retain cancellation authority. Recheck the existing rules.
                    require(actor,school,READ);
                    canDraft=allowed(actor,school,DRAFT);canRelease=allowed(actor,school,RELEASE);
                    if(!canDraft&&!canRelease)throw forbidden();
                    canCancel=canRelease||(canDraft&&old.authorSubject().equals(actor));
                }
            }
        }
        return releaseDay==null?GraduationActions.unavailable(canCancel):new GraduationActions(true,canCancel,releaseDay,zone);
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    GraduationReceipt draft(String actor,UUID school,UUID student,NewGraduationRecord input){
        UUID year=input.academicYearId(),cls=input.classId();
        prospectiveGate(actor,school,DRAFT);
        scope(school,actor);
        require(actor,school,DRAFT);
        var zone=zone(school,true);
        promotionLock(school,year,student);
        learnerLock(school,student);
        require(actor,school,DRAFT);
        var tick=clock(zone);
        sameReview(zone,tick,input.expectedSchoolDay(),input.expectedTimezone());
        var source=placement(school,student,year,cls,tick.schoolDay());
        if(scoped("select exists(select 1"+FROM+" and state in ('DRAFT','RELEASED'))",school,student)
            .query(Boolean.class).single())throw conflict();
        if(withdrawalGraduationGuardEnabled){
            var fresh=clock(zone);
            sameReview(zone,fresh,input.expectedSchoolDay(),input.expectedTimezone());
            guardCurrentAssertion(school,student,year,cls,fresh);
            require(actor,school,DRAFT);
        }
        var result=scoped("""
            insert into school_graduation_record(school_id,student_id,id,academic_year_id,class_id,
                academic_year_label,class_label,section,drafted_on,drafted_at,drafted_timezone,author_subject)
            values(:school,:student,:id,:year,:class,:yearLabel,:classLabel,:section,:day,:moment,:zone,:actor)
            returning id,state,revision
            """,school,student).param("id",UUID.randomUUID()).param("year",year).param("class",cls)
            .param("yearLabel",source.academicYearLabel()).param("classLabel",source.classLabel()).param("section",source.section())
            .param("day",tick.schoolDay()).param("moment",tick.happenedAt()).param("zone",zone).param("actor",actor)
            .query(GraduationReceipt.class).single();
        require(actor,school,DRAFT);
        sameReview(zone,clock(zone),input.expectedSchoolDay(),input.expectedTimezone());
        audit(actor,school,result.id(),"graduation.record.drafted",tick.happenedAt());
        if(withdrawalGraduationGuardEnabled){
            var fresh=clock(zone);
            sameReview(zone,fresh,input.expectedSchoolDay(),input.expectedTimezone());
            guardCurrentAssertion(school,student,year,cls,fresh);
            require(actor,school,DRAFT);
        }
        return result;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    GraduationReceipt change(String actor,UUID school,UUID student,UUID id,long expected,boolean release,LocalDate expectedDay,String expectedTimezone){
        if(release)prospectiveGate(actor,school,RELEASE);
        scope(school,actor);
        if(release)require(actor,school,RELEASE);else requireAuthoring(actor,school);
        var zone=zone(school,true);
        var pre=readState(school,student,id,false);
        promotionLock(school,pre.academicYearId(),student);
        learnerLock(school,student);
        var old=readState(school,student,id,true);
        reauthorizeChange(actor,school,old,release);
        if(old.revision()!=expected||!old.state().equals("DRAFT"))throw conflict();
        var tick=clock(zone);
        if(tick.happenedAt().isBefore(old.draftedAt()))throw conflict();
        if(release){
            sameReview(zone,tick,expectedDay,expectedTimezone);
            if(old.authorSubject().equals(actor)||tick.schoolDay().isBefore(old.draftedOn()))throw conflict();
            placement(school,student,old.academicYearId(),old.classId(),tick.schoolDay());
            if(withdrawalGraduationGuardEnabled){
                var fresh=clock(zone);
                sameReview(zone,fresh,expectedDay,expectedTimezone);
                guardCurrentAssertion(school,student,old.academicYearId(),old.classId(),fresh);
                require(actor,school,RELEASE);
            }
        }
        var stmt=scoped("update school_graduation_record set state=:state,revision=revision+1,settled_at=:moment,settled_timezone=:zone,"
                +"settled_by=:actor,released_on="+(release?":day":"null")
                +" where school_id=:school and student_id=:student and id=:id and revision=:previous and state='DRAFT' returning id,state,revision",
            school,student).param("state",release?"RELEASED":"CANCELLED").param("moment",tick.happenedAt()).param("zone",zone)
            .param("actor",actor).param("id",id).param("previous",expected);
        if(release)stmt.param("day",tick.schoolDay());
        var result=stmt.query(GraduationReceipt.class).optional().orElseThrow(SchoolGraduationService::conflict);
        reauthorizeChange(actor,school,old,release);
        if(release)sameReview(zone,clock(zone),expectedDay,expectedTimezone);
        audit(actor,school,result.id(),release?"graduation.record.released":"graduation.record.cancelled",tick.happenedAt());
        if(release&&withdrawalGraduationGuardEnabled){
            var fresh=clock(zone);
            sameReview(zone,fresh,expectedDay,expectedTimezone);
            guardCurrentAssertion(school,student,old.academicYearId(),old.classId(),fresh);
            require(actor,school,RELEASE);
        }
        return result;
    }

    private void prospectiveGate(String actor,UUID school,String permission){
        if(!withdrawalGraduationGuardEnabled)return;
        schools.scope(school);
        if(permission==null)requireAuthoring(actor,school);else require(actor,school,permission);
        // Shared cutover must be outermost, before graduation module, clock,
        // V24 source and graduation learner locks. Never upgrade this lock.
        EnrollmentCutoverLock.prospectiveWriter(db,school);
    }

    private void guardCurrentAssertion(UUID school,UUID student,UUID year,UUID cls,GraduationClock observed){
        if(!withdrawalCrossDomainGatesApproved||!db.sql("""
            select has_table_privilege(current_user,'school_withdrawal_intent','SELECT')
               and has_table_privilege(current_user,'school_withdrawal_intent_revision','SELECT')
               and has_table_privilege(current_user,'school_withdrawal_approval_evidence','SELECT')
            """).query(Boolean.class).single())throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE);
        // Graduation is a new assertion at an actual instant, not scheduled
        // attendance. A later timezone change must not shift the frozen onset.
        switch(WithdrawalParticipationEvidence.atInstant(db,new WithdrawalParticipationEvidence.Scope(school,student,year,cls),
                observed.happenedAt().toInstant())){
            case NO_RECORDED_CUTOFF,BEFORE_RECORDED_CUTOFF -> {}
            case SCOPE_ABSENT -> throw notFound();
            case EXCLUDED_BY_CUTOFF,UNVERIFIED_RECORDED_EVIDENCE -> throw conflict();
        }
    }

    private GraduationSource placement(UUID school,UUID student,UUID year,UUID cls,LocalDate day){
        // V6 placements and academic labels/windows are insert-only for the runtime role.
        // V24 requires the same source lock and never mutates that placement. This is not enrollment status.
        var source=scoped("""
            select y.label as academic_year_label,c.label as class_label,c.section,
                   exists(select 1 from student_promotion pr where pr.school_id=p.school_id
                          and pr.source_year_id=p.year_id and pr.student_id=p.student_id) as outgoing
            from student_placement p join academic_year y on y.school_id=p.school_id and y.id=p.year_id
            join academic_class c on c.school_id=p.school_id and c.year_id=p.year_id and c.id=p.class_id
            where p.school_id=:school and p.student_id=:student and p.year_id=:year and p.class_id=:class
                and :day between y.starts_on and y.ends_on
            """,school,student).param("year",year).param("class",cls).param("day",day)
            .query(GraduationSource.class).optional().orElseThrow(SchoolGraduationService::notFound);
        if(source.outgoing())throw conflict();
        return source;
    }

    private GraduationState readState(UUID school,UUID student,UUID id,boolean lock){
        return scoped("select "+STATE_FIELDS+FROM+" and id=:id"+(lock?" for update":""),school,student).param("id",id)
            .query(GraduationState.class).optional().orElseThrow(SchoolGraduationService::notFound);
    }
    private void scope(UUID school,String actor){
        schools.scope(school);
        SchoolModuleService.lock(db,school,MODULE,true);
        schools.require(actor,school,"students.read");
    }
    private boolean allowed(String actor,UUID school,String permission){
        return schools.hasPermission(actor,school,"students.read")
            &&(permission.equals(READ)||schools.hasPermission(actor,school,"academics.read"))
            &&schools.hasPermission(actor,school,permission);
    }
    private void require(String actor,UUID school,String permission){if(!allowed(actor,school,permission))throw forbidden();}
    private void requireAuthoring(String actor,UUID school){
        if(!allowed(actor,school,DRAFT)&&!allowed(actor,school,RELEASE))throw forbidden();
    }
    private void reauthorizeChange(String actor,UUID school,GraduationState old,boolean release){
        if(release){require(actor,school,RELEASE);return;}
        if(!allowed(actor,school,RELEASE)&&!(old.authorSubject().equals(actor)&&allowed(actor,school,DRAFT)))throw forbidden();
    }
    private void promotionLock(UUID school,UUID year,UUID student){
        // Same key and shared counterpart of V24's exact exclusive source lock. No new school-wide placement lock.
        db.sql("select 1 from (select pg_advisory_xact_lock_shared(hashtextextended(:key,0))) as graduation_promotion_lock")
            .param("key","eduverse:promotion:"+school+":"+year+":"+student).query(Integer.class).single();
    }
    private void learnerLock(UUID school,UUID student){
        db.sql("select 1 from (select pg_advisory_xact_lock(hashtextextended(:key,0))) as graduation_learner_lock")
            .param("key","eduverse:graduation:"+school+":"+student).query(Integer.class).single();
    }
    private String zone(UUID school,boolean lock){
        return db.sql("select timezone from school where id=:school and active"+(lock?" for share":""))
            .param("school",school).query(String.class).optional().orElseThrow(SchoolGraduationService::forbidden);
    }
    private GraduationClock clock(String zone){
        return db.sql("""
            with tick as materialized(select clock_timestamp() as happened_at)
            select (happened_at at time zone :zone)::date as school_day,happened_at from tick
            """).param("zone",zone).query(GraduationClock.class).single();
    }
    private void sameReview(String zone,GraduationClock tick,LocalDate expectedDay,String expectedTimezone){
        if(!zone.equals(expectedTimezone)||!tick.schoolDay().equals(expectedDay))throw conflict();
    }
    private JdbcClient.StatementSpec scoped(String sql,UUID school,UUID student){
        return db.sql(sql).param("school",school).param("student",student);
    }
    private void audit(String actor,UUID school,UUID id,String action,OffsetDateTime moment){
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,occurred_at)
            values(:audit,:school,:actor,:action,:id,:moment)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor).param("action",action)
            .param("id",id).param("moment",moment).update();
    }
    private static ResponseStatusException forbidden(){return new ResponseStatusException(HttpStatus.FORBIDDEN);}
    private static ResponseStatusException notFound(){return new ResponseStatusException(HttpStatus.NOT_FOUND);}
    private static ResponseStatusException conflict(){return new ResponseStatusException(HttpStatus.CONFLICT);}
}
