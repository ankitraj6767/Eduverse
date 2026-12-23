package com.eduverse;

import com.fasterxml.jackson.annotation.JsonAnySetter;
import com.fasterxml.jackson.annotation.JsonInclude;
import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.core.type.TypeReference;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import java.io.IOException;
import java.text.Normalizer;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.time.ZoneId;
import java.util.List;
import java.util.Locale;
import java.util.UUID;
import java.util.regex.Pattern;
import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Isolation;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.util.MultiValueMap;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/v1/schools/{school}/academic-years/{year}/classes/{classId}/terms/{term}/timetable/{period}/lesson-plans/{date}")
class SchoolLessonPlans {
    private final LessonPlanService service;
    SchoolLessonPlans(LessonPlanService service){this.service=service;}

    @GetMapping("/context")
    ResponseEntity<LessonPlanContext> context(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID year,@PathVariable UUID classId,@PathVariable UUID term,@PathVariable UUID period,
        @PathVariable @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate date,@RequestParam MultiValueMap<String,String> query){
        boolean originalOnly=assignmentOnly(query);
        return writeScope(service.context(SchoolDirectory.subject(jwt),new LessonPlanPath(school,year,classId,term,period,date),originalOnly),originalOnly);
    }
    @GetMapping
    ResponseEntity<PrivateLessonPlan> current(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID year,@PathVariable UUID classId,@PathVariable UUID term,@PathVariable UUID period,
        @PathVariable @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate date,@RequestParam MultiValueMap<String,String> query){
        return ok(service.current(SchoolDirectory.subject(jwt),new LessonPlanPath(school,year,classId,term,period,date),assignmentOnly(query)));
    }
    @PutMapping
    ResponseEntity<LessonPlanReceipt> draft(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID year,@PathVariable UUID classId,@PathVariable UUID term,@PathVariable UUID period,
        @PathVariable @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate date,@Valid @RequestBody LessonPlanInput input,
        @RequestParam MultiValueMap<String,String> query){
        if(!query.isEmpty()&&!query.keySet().equals(java.util.Set.of("originalAssignmentOnly")))
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        boolean originalOnly=assignmentOnly(query);
        return writeScope(service.draft(SchoolDirectory.subject(jwt),new LessonPlanPath(school,year,classId,term,period,date),input,originalOnly),originalOnly);
    }
    private static boolean assignmentOnly(MultiValueMap<String,String> query){
        var values=query.get("originalAssignmentOnly");
        if(values==null)return false;
        if(values.size()!=1||!"true".equals(values.getFirst()))throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        return true;
    }
    private static <T> ResponseEntity<T> ok(T body){return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(body);}
    private static <T> ResponseEntity<T> writeScope(T body,boolean originalOnly){
        var response=ResponseEntity.ok().cacheControl(CacheControl.noStore());
        if(originalOnly)response.header("X-Eduverse-Lesson-Write-Scope","original-v1");
        return response.body(body);
    }
}

record LessonPlanPath(UUID school,UUID year,UUID classId,UUID term,UUID period,LocalDate lessonOn){}
record LessonPlanContext(LocalDate lessonOn,String startsAt,String endsAt,String timezone,LocalDate schoolToday,
    String classLabel,String subjectLabel,boolean closed,boolean canDraft){}
record PrivateLessonPlan(UUID snapshotId,long revision,LocalDate lessonOn,String plannedTimezone,String objective,List<String> activities,
    @JsonInclude(JsonInclude.Include.ALWAYS) String wrapUp){}
record LessonPlanReceipt(UUID snapshotId,long revision){}
record LessonPlanOccurrence(int weekday,int startsMinute,int endsMinute,LocalDate startsOn,LocalDate endsOn,
    String classLabel,String subjectLabel,String teacherSubject){}
record LessonPlanClock(LocalDate schoolDay,OffsetDateTime moment){}
record LessonPlanStored(UUID snapshotId,long revision,LocalDate lessonOn,String plannedTimezone,String objective,String activities,String wrapUp){}
record LessonPlanAccess(boolean read,boolean draft){}
record LessonPlanText(String objective,List<String> activities,String wrapUp){}
record LessonPlanInput(
    @JsonDeserialize(using=LessonPlanRevisionToken.class) @NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision,
    @JsonDeserialize(using=LessonPlanDateToken.class) @NotNull LocalDate expectedSchoolDay,
    @JsonDeserialize(using=LessonPlanZoneToken.class) @NotNull String expectedTimezone,
    @JsonDeserialize(using=LessonPlanStringToken.class) @NotNull String objective,
    @JsonDeserialize(contentUsing=LessonPlanStringToken.class) @NotNull @Size(min=1,max=8) List<@NotNull String> activities,
    @JsonDeserialize(using=LessonPlanStringToken.class) String wrapUp){
    @JsonAnySetter void reject(String ignored,JsonNode value){throw new IllegalArgumentException("Unexpected lesson planning field");}
}
final class LessonPlanRevisionToken extends JsonDeserializer<Long> {
    @Override public Long deserialize(JsonParser parser,DeserializationContext context)throws IOException{
        if(!parser.hasToken(JsonToken.VALUE_NUMBER_INT))return context.reportInputMismatch(Long.class,"Expected an exact lesson plan revision");
        return parser.getLongValue();
    }
}
final class LessonPlanDateToken extends JsonDeserializer<LocalDate> {
    @Override public LocalDate deserialize(JsonParser parser,DeserializationContext context)throws IOException{
        if(!parser.hasToken(JsonToken.VALUE_STRING)||!parser.getText().matches("[0-9]{4}-[0-9]{2}-[0-9]{2}"))
            return context.reportInputMismatch(LocalDate.class,"Expected a reviewed ISO school calendar date");
        try{return LocalDate.parse(parser.getText());}
        catch(java.time.format.DateTimeParseException invalid){
            return context.reportInputMismatch(LocalDate.class,"Expected a valid reviewed school calendar date");
        }
    }
}
final class LessonPlanZoneToken extends JsonDeserializer<String> {
    @Override public String deserialize(JsonParser parser,DeserializationContext context)throws IOException{
        if(!parser.hasToken(JsonToken.VALUE_STRING)||parser.getText().length()>64||!ZoneId.getAvailableZoneIds().contains(parser.getText()))
            return context.reportInputMismatch(String.class,"Expected a reviewed IANA school timezone");
        return parser.getText();
    }
}
final class LessonPlanStringToken extends JsonDeserializer<String> {
    @Override public String deserialize(JsonParser parser,DeserializationContext context)throws IOException{
        if(!parser.hasToken(JsonToken.VALUE_STRING))return context.reportInputMismatch(String.class,"Expected plain lesson planning text");
        return parser.getText();
    }
}

@Service
class LessonPlanService {
    private static final String MODULE="lesson_plans", READ=MODULE+".read", DRAFT=MODULE+".draft", ASSIGNED=MODULE+".assigned";
    private static final String EXACT="school_id=:school and year_id=:year and class_id=:class and term_id=:term and period_id=:period and lesson_on=:day";
    private static final long MAX=9007199254740991L;
    private static final Pattern UNSUPPORTED_TEXT=Pattern.compile(
        "</?\\s*[\\p{L}][^>]*>|<!--|(?i)(?:\\b[a-z][a-z0-9+.-]*://|\\b(?:mailto|tel|javascript|data):|\\bwww\\.|"
        + "[\\p{L}0-9._%+-]+@[\\p{L}0-9.-]+|"
        + "\\b(?:[\\p{L}0-9](?:[\\p{L}0-9-]*[\\p{L}0-9])?\\.)+(?:[\\p{L}]{2,24}|xn--[a-z0-9-]{1,59})\\b)",Pattern.UNICODE_CASE);
    private final JdbcClient db;
    private final SchoolService schools;
    private final ClassStaffService staff;
    private final ObjectMapper json;
    LessonPlanService(JdbcClient db,SchoolService schools,ClassStaffService staff,ObjectMapper json){
        this.db=db;this.schools=schools;this.staff=staff;this.json=json;
    }

    @Transactional
    LessonPlanContext context(String actor,LessonPlanPath key,boolean originalAssignmentOnly){
        scope(actor,key.school());
        var basis=occurrence(key);
        var zone=zone(key.school());
        boolean closed=closed(key);
        protectAssignment(actor,key,basis);
        var allowed=readAccess(actor,key,basis,originalAssignmentOnly);
        var tick=clock(zone);
        boolean canDraft=allowed.draft()&&!closed&&actionable(key,basis,zone,tick);
        var rechecked=readAccess(actor,key,basis,originalAssignmentOnly);
        return new LessonPlanContext(key.lessonOn(),wall(basis.startsMinute()),wall(basis.endsMinute()),zone.getId(),tick.schoolDay(),
            basis.classLabel(),basis.subjectLabel(),closed,canDraft&&rechecked.draft());
    }

    @Transactional(readOnly=true)
    PrivateLessonPlan current(String actor,LessonPlanPath key,boolean originalAssignmentOnly){
        scope(actor,key.school());
        var basis=occurrence(key);
        protectAssignment(actor,key,basis);
        readAccess(actor,key,basis,originalAssignmentOnly);
        var saved=bind("""
            select s.id as snapshot_id,s.revision,s.lesson_on,s.planned_timezone,s.objective,s.activities::text as activities,s.wrap_up
            from school_lesson_plan_pointer p join school_lesson_plan_snapshot s
               on (p.school_id,p.year_id,p.class_id,p.term_id,p.period_id,p.lesson_on,p.revision,p.snapshot_id)
                = (s.school_id,s.year_id,s.class_id,s.term_id,s.period_id,s.lesson_on,s.revision,s.id)
            where p.school_id=:school and p.year_id=:year and p.class_id=:class and p.term_id=:term and p.period_id=:period and p.lesson_on=:day
            """,key).query(LessonPlanStored.class).optional().orElseThrow(LessonPlanService::notFound);
        readAccess(actor,key,basis,originalAssignmentOnly);
        return new PrivateLessonPlan(saved.snapshotId(),saved.revision(),saved.lessonOn(),saved.plannedTimezone(),saved.objective(),
            decode(saved.activities()),saved.wrapUp());
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    LessonPlanReceipt draft(String actor,LessonPlanPath key,LessonPlanInput input,boolean originalAssignmentOnly){
        scope(actor,key.school());
        var basis=occurrence(key);
        var zone=zone(key.school());
        // V40 takes calendar module -> year on closure changes. V73 also takes
        // zone before calendar before class staff. Do not acquire any V19/V73 lock.
        boolean closed=closed(key);
        protectAssignment(actor,key,basis);
        requireDraft(actor,key,basis,originalAssignmentOnly);
        if(closed)throw new ResponseStatusException(HttpStatus.LOCKED);
        var body=new LessonPlanText(plain(input.objective()),input.activities().stream().map(LessonPlanService::plain).toList(),
            input.wrapUp()==null?null:plain(input.wrapUp()));
        writeLock(key);
        var revision=bind("select revision from school_lesson_plan_pointer where "+EXACT+" for update",key)
            .query(Long.class).optional().orElse(0L);
        requireDraft(actor,key,basis,originalAssignmentOnly);
        var tick=originalAssignmentOnly?originalDraftClock(actor,key,zone):clock(zone);
        sameReview(input,zone,tick);
        var time=expectedWindow(key,basis,zone,tick);
        if(revision>=MAX||revision!=input.expectedRevision())throw conflict();
        long next=revision+1;
        UUID snapshot=UUID.randomUUID();
        bind("""
            insert into school_lesson_plan_snapshot(school_id,year_id,class_id,term_id,period_id,lesson_on,revision,
                id,author_subject,planned_timezone,planned_on,observed_at,starts_at,ends_at,objective,activities,wrap_up)
            values(:school,:year,:class,:term,:period,:day,:revision,:id,:actor,:zone,:plannedOn,:observed,:starts,:ends,
                :objective,cast(:activities as jsonb),:wrapUp)
            """,key).param("revision",next).param("id",snapshot).param("actor",actor).param("zone",zone.getId())
            .param("plannedOn",tick.schoolDay()).param("observed",tick.moment()).param("starts",time.start()).param("ends",time.end())
            .param("objective",body.objective()).param("activities",encode(body.activities()))
            .param("wrapUp",body.wrapUp(),java.sql.Types.VARCHAR).update();
        if(revision==0){
            bind("""
                insert into school_lesson_plan_pointer(school_id,year_id,class_id,term_id,period_id,lesson_on,revision,snapshot_id)
                values(:school,:year,:class,:term,:period,:day,:revision,:id)
                """,key).param("revision",next).param("id",snapshot).update();
        }else if(bind("update school_lesson_plan_pointer set revision=:next,snapshot_id=:id where "+EXACT+" and revision=:expected",key)
            .param("next",next).param("id",snapshot).param("expected",revision).update()!=1)throw conflict();
        requireDraft(actor,key,basis,originalAssignmentOnly);
        var finalTick=originalAssignmentOnly?originalDraftClock(actor,key,zone):clock(zone);
        sameReview(input,zone,finalTick);
        if(!time.start().isAfter(finalTick.moment()))throw conflict();
        audit(actor,key,snapshot);
        if(originalAssignmentOnly){
            // The audit insert and FK checks may wait after the ordinary
            // writer's final clock/grant check. Verify the current immutable
            // pointer and reprove the exact original authority after that wait.
            var saved=bind("""
                select s.id as snapshot_id,s.revision,s.lesson_on,s.planned_timezone,s.objective,
                    s.activities::text as activities,s.wrap_up,s.author_subject,s.planned_on
                from school_lesson_plan_pointer p join school_lesson_plan_snapshot s
                    on (p.school_id,p.year_id,p.class_id,p.term_id,p.period_id,p.lesson_on,p.revision,p.snapshot_id)
                      = (s.school_id,s.year_id,s.class_id,s.term_id,s.period_id,s.lesson_on,s.revision,s.id)
                where p.school_id=:school and p.year_id=:year and p.class_id=:class and p.term_id=:term
                    and p.period_id=:period and p.lesson_on=:day
                """,key).query(OriginalDraftStored.class).optional().orElseThrow(LessonPlanService::conflict);
            if(!saved.snapshotId().equals(snapshot)||saved.revision()!=next||!saved.lessonOn().equals(key.lessonOn())
                ||!saved.plannedTimezone().equals(zone.getId())||!saved.authorSubject().equals(actor)
                ||!saved.plannedOn().equals(input.expectedSchoolDay())||!saved.objective().equals(body.objective())
                ||!decode(saved.activities()).equals(body.activities())||!java.util.Objects.equals(saved.wrapUp(),body.wrapUp()))throw conflict();
            var afterAudit=originalDraftClock(actor,key,zone);
            sameReview(input,zone,afterAudit);
            if(!time.start().isAfter(afterAudit.moment()))throw conflict();
        }
        return new LessonPlanReceipt(snapshot,next);
    }

    private LessonPlanOccurrence occurrence(LessonPlanPath key){
        if(key.lessonOn().getYear()<1900||key.lessonOn().getYear()>9999)throw invalid();
        // Base table/term/class/subject are insert-only (V5/V18/V19). V73 is not used as assignment authority.
        var value=db.sql("""
            select p.weekday,p.starts_minute,p.ends_minute,t.starts_on,t.ends_on,c.label as class_label,
                s.label as subject_label,p.teacher_subject
            from class_timetable_period p join academic_term t on t.school_id=p.school_id and t.year_id=p.year_id and t.id=p.term_id
            join academic_class c on c.school_id=p.school_id and c.year_id=p.year_id and c.id=p.class_id
            join academic_subject s on s.school_id=p.school_id and s.year_id=p.year_id and s.id=p.subject_id
            where p.school_id=:school and p.year_id=:year and p.class_id=:class and p.term_id=:term and p.id=:period
            """).param("school",key.school()).param("year",key.year()).param("class",key.classId())
                .param("term",key.term()).param("period",key.period()).query(LessonPlanOccurrence.class)
                .optional().orElseThrow(LessonPlanService::notFound);
        if(key.lessonOn().getDayOfWeek().getValue()!=value.weekday()||key.lessonOn().isBefore(value.startsOn())
            ||key.lessonOn().isAfter(value.endsOn()))throw notFound();
        return value;
    }

    private void protectAssignment(String actor,LessonPlanPath key,LessonPlanOccurrence basis){
        if(actor.equals(basis.teacherSubject()))ClassStaffService.scopedLock(db,key.school(),key.year(),key.classId(),actor,true);
    }
    private void scope(String actor,UUID school){
        schools.scope(school);SchoolModuleService.lock(db,school,MODULE,true);
        if(!schools.hasPermission(actor,school,ASSIGNED)
            &&!(schools.hasPermission(actor,school,"academics.read")
             &&(schools.hasPermission(actor,school,READ)||schools.hasPermission(actor,school,DRAFT))))throw forbidden();
    }
    private LessonPlanAccess readAccess(String actor,LessonPlanPath key,LessonPlanOccurrence basis,boolean originalAssignmentOnly){
        boolean academic=schools.hasPermission(actor,key.school(),"academics.read");
        boolean broadDraft=academic&&schools.hasPermission(actor,key.school(),DRAFT);
        boolean broadRead=academic&&schools.hasPermission(actor,key.school(),READ);
        boolean original=actor.equals(basis.teacherSubject())&&schools.hasPermission(actor,key.school(),ASSIGNED)
            &&staff.assigned(actor,key.school(),key.year(),key.classId(),false);
        if(originalAssignmentOnly){
            if(!original)throw notFound();
            return new LessonPlanAccess(true,true);
        }
        if(!broadRead&&!broadDraft&&!original)throw notFound();
        return new LessonPlanAccess(true,broadDraft||original);
    }
    private void requireDraft(String actor,LessonPlanPath key,LessonPlanOccurrence basis,boolean originalAssignmentOnly){
        if(!readAccess(actor,key,basis,originalAssignmentOnly).draft())throw forbidden();
    }
    private record OriginalDraftStored(UUID snapshotId,long revision,LocalDate lessonOn,String plannedTimezone,
        String objective,String activities,String wrapUp,String authorSubject,LocalDate plannedOn){}
    private record OriginalDraftBasis(boolean allowed,String timezone,LocalDate schoolDay,OffsetDateTime moment,boolean closed){}
    private LessonPlanClock originalDraftClock(String actor,LessonPlanPath key,ZoneId expectedZone){
        // The initial writer already holds the normal lesson module, school
        // zone, calendar policy and original-class advisory locks. Do not take
        // a new lock after the snapshot/pointer/audit waits. Current role,
        // module, school, original teacher/assignment and closure are observed
        // together, with one school-local clock sample.
        var basis=db.sql("""
            with tick as materialized(select clock_timestamp() as moment),
            member as materialized(
                select s.id,s.timezone from school s join school_membership m
                    on m.school_id=s.id and m.subject=:actor and m.active
                where s.id=:school and s.active
            )
            select exists(
                select 1 from member m
                join school_module_catalog module on module.module_key='lesson_plans'
                left join school_module_setting setting on setting.school_id=m.id and setting.module_key=module.module_key
                where coalesce(setting.enabled,module.default_enabled,false)
                and exists(select 1 from membership_role mr join role_permission rp
                    on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                    where mr.school_id=m.id and mr.subject=:actor and rp.permission='lesson_plans.assigned')
                and exists(select 1 from class_staff a join class_timetable_period p
                    on p.school_id=a.school_id and p.year_id=a.year_id and p.class_id=a.class_id and p.teacher_subject=a.subject
                    where a.school_id=m.id and a.year_id=:year and a.class_id=:class and a.subject=:actor
                        and p.term_id=:term and p.id=:period)
            ) as allowed,
            (select timezone from member) timezone,
            (tick.moment at time zone (select timezone from member))::date school_day,
            tick.moment,
            exists(select 1 from school_module_catalog module
                left join school_module_setting setting on setting.school_id=:school and setting.module_key=module.module_key
                where module.module_key='calendar' and coalesce(setting.enabled,module.default_enabled,false))
            and exists(select 1 from school_calendar_event
                where school_id=:school and year_id=:year and state='PUBLISHED' and event_kind='CLOSURE'
                and starts_on<=:day and ends_on>=:day and (class_id is null or class_id=:class)) as closed
            from tick
            """).param("actor",actor).param("school",key.school()).param("year",key.year())
            .param("class",key.classId()).param("term",key.term()).param("period",key.period()).param("day",key.lessonOn())
            .query(OriginalDraftBasis.class).single();
        if(!basis.allowed())throw notFound();
        if(!expectedZone.getId().equals(basis.timezone())||basis.schoolDay()==null)throw conflict();
        if(basis.closed())throw new ResponseStatusException(HttpStatus.LOCKED);
        return new LessonPlanClock(basis.schoolDay(),basis.moment());
    }
    private ZoneId zone(UUID school){
        return ZoneId.of(db.sql("select timezone from school where id=:school and active for share")
            .param("school",school).query(String.class).optional().orElseThrow(LessonPlanService::forbidden));
    }
    private LessonPlanClock clock(ZoneId zone){
        return db.sql("""
            with tick as materialized(select clock_timestamp() as moment)
            select (moment at time zone :zone)::date as school_day,moment from tick
            """).param("zone",zone.getId()).query(LessonPlanClock.class).single();
    }
    private boolean closed(LessonPlanPath key){
        return SchoolCalendarService.closed(db,key.school(),key.year(),key.classId(),key.lessonOn());
    }
    private static void sameReview(LessonPlanInput input,ZoneId zone,LessonPlanClock tick){
        if(!input.expectedTimezone().equals(zone.getId())||!input.expectedSchoolDay().equals(tick.schoolDay()))throw conflict();
    }
    static CoverWindow expectedWindow(LessonPlanPath key,LessonPlanOccurrence basis,ZoneId zone,LessonPlanClock tick){
        if(key.lessonOn().isBefore(tick.schoolDay())||key.lessonOn().isAfter(tick.schoolDay().plusDays(30)))throw conflict();
        var time=SchoolTimetableSubstitutionService.window(key.lessonOn(),basis.startsMinute(),basis.endsMinute(),zone);
        // V73 rejects ambiguous/nonexistent endpoints. Be conservative for an interior transition too.
        var transition=zone.getRules().nextTransition(time.start().toInstant());
        if(transition!=null&&transition.getInstant().isBefore(time.end().toInstant()))throw invalid();
        if(!time.start().isAfter(tick.moment()))throw conflict();
        return time;
    }
    private static boolean actionable(LessonPlanPath key,LessonPlanOccurrence basis,ZoneId zone,LessonPlanClock tick){
        try{expectedWindow(key,basis,zone,tick);return true;}
        catch(ResponseStatusException denied){
            if(denied.getStatusCode()==HttpStatus.BAD_REQUEST||denied.getStatusCode()==HttpStatus.CONFLICT)return false;
            throw denied;
        }
    }
    private void writeLock(LessonPlanPath key){
        db.sql("select 1 from (select pg_advisory_xact_lock(hashtextextended(:key,0))) as lesson_plan_occurrence_lock")
            .param("key","eduverse:lesson-plan:"+key.school()+":"+key.year()+":"+key.classId()+":"+key.term()+":"+key.period()+":"+key.lessonOn())
            .query(Integer.class).single();
    }
    private static String wall(int minute){return String.format(Locale.ROOT,"%02d:%02d",minute/60,minute%60);}
    private static String plain(String raw){
        if(raw.length()>1024||raw.codePoints().anyMatch(LessonPlanService::notPlain))throw invalid();
        String normalized=Normalizer.normalize(raw.strip(),Normalizer.Form.NFC);
        if(normalized.isBlank()||normalized.codePointCount(0,normalized.length())>240||UNSUPPORTED_TEXT.matcher(normalized).find())
            throw invalid();
        return normalized;
    }
    private static boolean notPlain(int cp){
        return switch(Character.getType(cp)){
            case Character.CONTROL,Character.FORMAT,Character.LINE_SEPARATOR,Character.PARAGRAPH_SEPARATOR,Character.SURROGATE -> true;
            default -> false;
        };
    }
    private String encode(List<String> text){
        try{return json.writeValueAsString(text);}catch(JsonProcessingException broken){throw new IllegalStateException("Invalid lesson activity encoding",broken);}
    }
    private List<String> decode(String text){
        try{return json.readValue(text,new TypeReference<List<String>>(){});}
        catch(JsonProcessingException broken){throw new IllegalStateException("Invalid stored lesson activity type",broken);}
    }
    private JdbcClient.StatementSpec bind(String statement,LessonPlanPath key){
        return db.sql(statement).param("school",key.school()).param("year",key.year()).param("class",key.classId())
            .param("term",key.term()).param("period",key.period()).param("day",key.lessonOn());
    }
    private void audit(String actor,LessonPlanPath key,UUID snapshot){
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id,occurred_at)
            values(:event,:school,:actor,'curriculum.lesson-plan.drafted',:snapshot,:period,clock_timestamp())
            """).param("event",UUID.randomUUID()).param("school",key.school()).param("actor",actor)
            .param("snapshot",snapshot).param("period",key.period()).update();
    }
    private static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST);}
    private static ResponseStatusException forbidden(){return new ResponseStatusException(HttpStatus.FORBIDDEN);}
    private static ResponseStatusException notFound(){return new ResponseStatusException(HttpStatus.NOT_FOUND);}
    private static ResponseStatusException conflict(){return new ResponseStatusException(HttpStatus.CONFLICT);}
}
