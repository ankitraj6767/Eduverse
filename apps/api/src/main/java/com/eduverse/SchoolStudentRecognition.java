package com.eduverse;

import com.fasterxml.jackson.annotation.JsonInclude;
import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.HexFormat;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import org.springframework.dao.DuplicateKeyException;
import org.springframework.http.CacheControl;
import org.springframework.http.MediaType;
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
class SchoolStudentRecognition {
    private static final String STAFF="/students/{student}/recognition", ITEM=STAFF+"/{record}";
    private static final String MEMBER="/my-recognition", CHILD=MEMBER+"/children/{child}";
    private final SchoolStudentRecognitionService service;
    SchoolStudentRecognition(SchoolStudentRecognitionService service){this.service=service;}

    @GetMapping("/recognition/capabilities")
    ResponseEntity<RecognitionStaffCapability> capabilities(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school) {
        return ok(service.staffCapability(SchoolDirectory.subject(jwt),school));
    }
    @GetMapping(MEMBER+"/capabilities")
    ResponseEntity<RecognitionFamilyCapability> familyCapabilities(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school) {
        return ok(service.familyCapability(SchoolDirectory.subject(jwt),school));
    }
    @GetMapping(STAFF)
    ResponseEntity<List<StaffStudentHonour>> list(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID student,
        @RequestParam(defaultValue="30") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after,HttpServletRequest request) {
        String actor=SchoolDirectory.subject(jwt);
        String[] view=request.getParameterValues("view");
        if(view==null)return ok(service.staff(actor,school,student,limit,after));
        if(view.length!=1||!"approved-sports".equals(view[0]))throw SchoolStudentRecognitionService.invalid();
        return ok(service.approvedSports(actor,school,student,limit,after));
    }
    @PostMapping(STAFF)
    ResponseEntity<StudentHonourReceipt> draft(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID student,
        @RequestBody StudentHonourInput input){
        input.exact("academicYearId","kind","title");
        return ResponseEntity.status(HttpStatus.CREATED).cacheControl(CacheControl.noStore()).body(
            service.draft(SchoolDirectory.subject(jwt),school,student,input.year(),input.kind(),input.title()));
    }
    @PostMapping(value=STAFF+"/reviewed-draft/review",consumes=MediaType.APPLICATION_JSON_VALUE)
    ResponseEntity<RecognitionReviewedDraft> reviewDraft(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID student,@RequestBody RecognitionReviewedDraftInput input,HttpServletRequest request){
        reviewedRequest(request);
        if(input.operation()!=null)throw SchoolStudentRecognitionService.invalid();
        return ok(service.reviewDraft(SchoolDirectory.subject(jwt),school,student,input.draft()));
    }
    @PostMapping(value=STAFF+"/reviewed-draft/confirm",consumes=MediaType.APPLICATION_JSON_VALUE)
    ResponseEntity<RecognitionReviewedReceipt> confirmDraft(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID student,@RequestBody RecognitionReviewedDraftInput input,HttpServletRequest request){
        reviewedRequest(request);
        if(input.operation()==null)throw SchoolStudentRecognitionService.invalid();
        return ResponseEntity.status(HttpStatus.CREATED).cacheControl(CacheControl.noStore()).body(
            service.confirmDraft(SchoolDirectory.subject(jwt),school,student,input));
    }
    private static void reviewedRequest(HttpServletRequest request){
        if(request.getQueryString()!=null||!request.getParameterMap().isEmpty())throw SchoolStudentRecognitionService.invalid();
    }
    @GetMapping(STAFF+"/draft-context")
    ResponseEntity<RecognitionDraftContext> draftContext(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID student) {
        return ok(service.draftContext(SchoolDirectory.subject(jwt),school,student));
    }
    @GetMapping(ITEM+"/actions")
    ResponseEntity<RecognitionActions> actions(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID student,
        @PathVariable UUID record) {
        return ok(service.actions(SchoolDirectory.subject(jwt),school,student,record));
    }
    @GetMapping(ITEM)
    ResponseEntity<StaffStudentHonour> detail(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID student,
        @PathVariable UUID record) {
        return ok(service.staffOne(SchoolDirectory.subject(jwt),school,student,record));
    }
    @PutMapping(ITEM+"/state")
    ResponseEntity<StudentHonourReceipt> state(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID student,
        @PathVariable UUID record,@RequestBody StudentHonourInput input){
        input.exact("state","expectedRevision");
        return ok(service.change(SchoolDirectory.subject(jwt),school,student,record,input.state(),input.revision()));
    }
    @GetMapping(MEMBER)
    ResponseEntity<List<PrivateStudentHonour>> mine(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @RequestParam(defaultValue="30") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after){
        return ok(service.family(SchoolDirectory.subject(jwt),school,null,limit,after));
    }
    @GetMapping(MEMBER+"/{record}")
    ResponseEntity<PrivateStudentHonour> ownOne(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID record){
        return ok(service.familyOne(SchoolDirectory.subject(jwt),school,null,record));
    }
    @GetMapping(CHILD)
    ResponseEntity<List<PrivateStudentHonour>> child(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID child,
        @RequestParam(defaultValue="30") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after){
        return ok(service.family(SchoolDirectory.subject(jwt),school,child,limit,after));
    }
    @GetMapping(CHILD+"/{record}")
    ResponseEntity<PrivateStudentHonour> childOne(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID child,
        @PathVariable UUID record){
        return ok(service.familyOne(SchoolDirectory.subject(jwt),school,child,record));
    }
    private static <T> ResponseEntity<T> ok(T body){return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(body);}
}

record RecognitionStaffCapability(boolean canRead,boolean canDraft,boolean canReview,boolean canPublish,LocalDate schoolToday,String titleGuidance) {}
record RecognitionFamilyCapability(boolean canReadSelf,boolean canReadLinkedChildren) {}
record StudentHonourReceipt(UUID id,String state,long revision) {}
@JsonInclude(JsonInclude.Include.ALWAYS)
record StaffStudentHonour(UUID id,String kind,String title,String academicYearLabel,String classLabel,String section,
    LocalDate recordedOn,LocalDate releasedOn,String state,long revision) {}
record PrivateStudentHonour(UUID id,String kind,String title,LocalDate recordedOn,LocalDate releasedOn) {}
record RecognitionPlacement(UUID classId,String academicYearLabel,String classLabel,String section) {}
record RecognitionDraftPlacement(UUID academicYearId,String academicYearLabel,String classLabel,String section) {}
record RecognitionDraftContext(List<RecognitionDraftPlacement> placements) {}
// Placement identity remains internal; these labels and the day are review
// context, not an authorization or a reservation.
record RecognitionReviewedDraft(String academicYearLabel,String classLabel,String section,LocalDate schoolDay,
    String kind,String title,UUID operationId,String expectedFingerprint){
    @Override public String toString(){return "RecognitionReviewedDraft";}
}
record RecognitionReviewedReceipt(UUID id,String state,long revision,UUID operationId,String intentFingerprint){}
record RecognitionReviewedBasis(RecognitionClock clock,RecognitionPlacement placement){}
record RecognitionStoredDraft(UUID academicYearId,UUID classId,String academicYearLabel,String classLabel,String section,
    LocalDate recordedOn,String kind,String title,String authorSubject,String state,long revision){
    @Override public String toString(){return "RecognitionStoredDraft";}
}
record RecognitionGuardedPlacement(UUID academicYearId,UUID classId,String academicYearLabel,String classLabel,String section) {}
record RecognitionActions(boolean canApprove,boolean canDecline,boolean canRelease,boolean canWithdraw) {}
record RecognitionClock(LocalDate schoolDay,OffsetDateTime happenedAt) {}
record RecognitionReview(String state,long revision,UUID academicYearId,UUID classId,String authorSubject,String reviewerSubject) {}
record RecognitionLink(UUID studentId,OffsetDateTime verifiedAt) {}

@JsonDeserialize(using=StudentHonourInput.Decoder.class)
record StudentHonourInput(Map<String,JsonNode> fields) {
    void exact(String... keys){if(!fields.keySet().equals(Set.of(keys)))throw SchoolStudentRecognitionService.invalid();}
    private String text(String key) {
        var field=fields.get(key);
        if(field==null||!field.isTextual())throw SchoolStudentRecognitionService.invalid();
        return field.textValue();
    }
    UUID year(){
        var value=text("academicYearId");
        if(!value.matches("[a-fA-F0-9]{8}(?:-[a-fA-F0-9]{4}){3}-[a-fA-F0-9]{12}"))throw SchoolStudentRecognitionService.invalid();
        return UUID.fromString(value);
    }
    String title(){
        var value=text("title");
        if(value.isBlank()||value.length()>100||value.codePoints().anyMatch(c->Character.isISOControl(c)
           ||Character.getType(c)==Character.FORMAT||Character.getType(c)==Character.LINE_SEPARATOR||Character.getType(c)==Character.PARAGRAPH_SEPARATOR))
            throw SchoolStudentRecognitionService.invalid();
        return value.strip();
    }
    String kind(){
        var value=text("kind");
        if(!Set.of("ACADEMIC","SPORT","ARTS","SERVICE","TEAMWORK","OTHER_POSITIVE").contains(value))throw SchoolStudentRecognitionService.invalid();
        return value;
    }
    String state(){
        var value=text("state");
        if(!Set.of("APPROVED","DECLINED","RELEASED","WITHDRAWN").contains(value))throw SchoolStudentRecognitionService.invalid();
        return value;
    }
    long revision(){
        var value=fields.get("expectedRevision");
        if(value==null||!value.isIntegralNumber()||!value.canConvertToLong()||value.longValue()<0||value.longValue()>3)
            throw SchoolStudentRecognitionService.invalid();
        return value.longValue();
    }
    static class Decoder extends JsonDeserializer<StudentHonourInput> {
        @Override public StudentHonourInput deserialize(JsonParser parser,DeserializationContext context)throws IOException {
            if(!parser.isExpectedStartObjectToken())return invalid(context);
            Map<String,JsonNode> values=new HashMap<>();
            while(parser.nextToken()==JsonToken.FIELD_NAME) {
                String field=parser.currentName();var token=parser.nextToken();
                if(values.size()>=3||values.containsKey(field)||token==null||
                   (token!=JsonToken.VALUE_STRING&&token!=JsonToken.VALUE_NUMBER_INT))return invalid(context);
                values.put(field,parser.readValueAsTree());
            }
            // Both recognition commands consume one standalone JSON object.
            if(parser.currentToken()!=JsonToken.END_OBJECT||parser.nextToken()!=null)return invalid(context);
            return new StudentHonourInput(Map.copyOf(values));
        }
        private static StudentHonourInput invalid(DeserializationContext context)throws IOException {
            return context.reportInputMismatch(StudentHonourInput.class,"Expected exact recognition fields");
        }
    }
}

@JsonDeserialize(using=RecognitionReviewedDraftInput.Decoder.class)
record RecognitionReviewedDraftInput(StudentHonourInput draft,UUID operation,String fingerprint){
    @Override public String toString(){return "RecognitionReviewedDraftInput";}
    static class Decoder extends JsonDeserializer<RecognitionReviewedDraftInput>{
        @Override public RecognitionReviewedDraftInput deserialize(JsonParser parser,DeserializationContext context)throws IOException{
            if(!parser.isExpectedStartObjectToken())return bad(context);
            var fields=new HashMap<String,JsonNode>();
            while(parser.nextToken()==JsonToken.FIELD_NAME){
                String name=parser.currentName();
                if(fields.size()>=5||fields.containsKey(name)||parser.nextToken()!=JsonToken.VALUE_STRING)return bad(context);
                int bound=switch(name){case "title"->100;case "academicYearId","operationId"->36;
                    case "kind"->14;case "expectedFingerprint"->64;default->0;};
                if(bound==0||parser.getTextLength()>bound)return bad(context);
                fields.put(name,parser.readValueAsTree());
            }
            if(parser.currentToken()!=JsonToken.END_OBJECT||parser.nextToken()!=null)return bad(context);
            boolean confirm=fields.keySet().equals(Set.of("academicYearId","kind","title","operationId","expectedFingerprint"));
            if(!confirm&&!fields.keySet().equals(Set.of("academicYearId","kind","title")))return bad(context);
            UUID operation=null;String proof=null;
            if(confirm){
                String value=fields.remove("operationId").textValue();proof=fields.remove("expectedFingerprint").textValue();
                try{operation=UUID.fromString(value);}
                catch(IllegalArgumentException malformed){return bad(context);}
                if(!operation.toString().equals(value)||operation.version()!=4||operation.variant()!=2||
                    !proof.matches("[0-9a-f]{64}"))return bad(context);
            }
            var draft=new StudentHonourInput(Map.copyOf(fields));
            draft.year();draft.kind();draft.title();
            // The framed intent uses only canonical UTF-8 strings.
            if(!draft.year().toString().equals(fields.get("academicYearId").textValue())||
                !draft.title().equals(fields.get("title").textValue())||
                draft.title().codePoints().anyMatch(cp->Character.getType(cp)==Character.SURROGATE))return bad(context);
            return new RecognitionReviewedDraftInput(draft,operation,proof);
        }
        private static <T>T bad(DeserializationContext context)throws IOException{
            return context.reportInputMismatch(RecognitionReviewedDraftInput.class,"Expected exact reviewed recognition draft fields");
        }
    }
}

@Service
class SchoolStudentRecognitionService {
    private static final String MODULE="recognition", READ="recognition.records.read", DRAFT="recognition.draft",
        REVIEW="recognition.review", PUBLISH="recognition.publish";
    private static final String FROM=" from school_student_honour where school_id=:school and student_id=:student";
    private static final String EXACT=" and id=:record";
    private static final String STAFF="id,kind,title,academic_year_label,class_label,section,recorded_on,released_on,state,revision";
    private static final String PRIVATE="id,kind,title,recorded_on,released_on";
    private static final String RECEIPT="id,state,revision";
    static final String GUIDANCE="Use one short, positive achievement title. Do not include names, marks, rankings, behavior or discipline, counselling, health information, or other sensitive personal details.";
    private final JdbcClient db;
    private final SchoolService schools;
    @Value("${eduverse.withdrawal.recognition-guard-enabled:false}")
    private boolean withdrawalRecognitionGuardEnabled;
    @Value("${eduverse.withdrawal.cross-domain-gates-approved:false}")
    private boolean withdrawalCrossDomainGatesApproved;
    SchoolStudentRecognitionService(JdbcClient db,SchoolService schools){this.db=db;this.schools=schools;}

    @Transactional
    RecognitionStaffCapability staffCapability(String actor,UUID school){
        scope(school);
        boolean read=schools.hasPermission(actor,school,READ),draft=schools.hasPermission(actor,school,DRAFT),
            review=schools.hasPermission(actor,school,REVIEW),publish=schools.hasPermission(actor,school,PUBLISH);
        if(!read&&!draft&&!review&&!publish)throw forbidden();
        return new RecognitionStaffCapability(read,draft,review,publish,clock(school).schoolDay(),GUIDANCE);
    }
    @Transactional
    RecognitionFamilyCapability familyCapability(String actor,UUID school){
        scope(school);
        if(!enabled(school))return new RecognitionFamilyCapability(false,false);
        return db.sql("""
            select exists(select 1 from student_account a where a.school_id=m.school_id and a.subject=m.subject and a.revoked_at is null) can_read_self,
                   exists(select 1 from guardian_relationship g where g.school_id=m.school_id and g.subject=m.subject and g.revoked_at is null) can_read_linked_children
            from school_membership m join school s on s.id=m.school_id and s.active
            where m.school_id=:school and m.subject=:actor and m.active
            """).param("school",school).param("actor",actor).query(RecognitionFamilyCapability.class)
            .optional().orElseGet(()->new RecognitionFamilyCapability(false,false));
    }
    @Transactional
    List<StaffStudentHonour> staff(String actor,UUID school,UUID student,int limit,UUID after){
        staffAccess(actor,school,READ);
        if(!student(school,student))throw notFound();
        return paginate(scope(db.sql("select "+STAFF+FROM+page(after)),school,student),limit,after).query(StaffStudentHonour.class).list();
    }
    @Transactional
    List<StaffStudentHonour> approvedSports(String actor,UUID school,UUID student,int limit,UUID after){
        staffAccess(actor,school,READ);
        schools.require(actor,school,PUBLISH);
        if(!student(school,student))throw notFound();
        var rows=paginate(scope(db.sql("select "+STAFF+FROM+
            " and kind='SPORT' and state='APPROVED' and revision=1"+page(after)),school,student),limit,after)
            .query(StaffStudentHonour.class).list();
        schools.require(actor,school,READ);
        schools.require(actor,school,PUBLISH);
        return rows;
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    RecognitionDraftContext draftContext(String actor,UUID school,UUID student){
        prospectiveGate(actor,school,DRAFT);
        staffAccess(actor,school,DRAFT);
        if(!student(school,student))throw notFound();
        if(withdrawalRecognitionGuardEnabled)return guardedDraftContext(actor,school,student);
        var rows=scope(db.sql("""
            select p.year_id academic_year_id,y.label academic_year_label,c.label class_label,c.section
            from student_placement p join academic_year y on y.school_id=p.school_id and y.id=p.year_id
                join academic_class c on c.school_id=p.school_id and c.year_id=p.year_id and c.id=p.class_id
            where p.school_id=:school and p.student_id=:student and :day between y.starts_on and y.ends_on
            order by y.starts_on desc,p.year_id limit 20
            """),school,student).param("day",clock(school).schoolDay()).query(RecognitionDraftPlacement.class).list();
        schools.require(actor,school,DRAFT);
        return new RecognitionDraftContext(rows);
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    RecognitionActions actions(String actor,UUID school,UUID student,UUID id){
        // Capture only the existing literal reviewer branch before module/row
        // waits; a concurrently gained review grant cannot upgrade this read.
        schools.scope(school);
        boolean reviewAtEntry=schools.hasPermission(actor,school,REVIEW);
        boolean releaseGateHeld=false;
        if(withdrawalRecognitionGuardEnabled){
            schools.scope(school);
            schools.require(actor,school,READ);
            boolean publish=schools.hasPermission(actor,school,PUBLISH);
            if(!publish&&!schools.hasPermission(actor,school,REVIEW))throw forbidden();
            // A reviewer-only action read need not wait behind a prospective
            // transition. A late new publish grant cannot upgrade this request.
            if(publish){EnrollmentCutoverLock.prospectiveWriter(db,school);releaseGateHeld=true;}
        }
        staffAccess(actor,school,READ);
        if(!schools.hasPermission(actor,school,REVIEW)&&!schools.hasPermission(actor,school,PUBLISH))throw forbidden();
        var current=scope(db.sql("select state,revision,academic_year_id,class_id,author_subject,reviewer_subject"+FROM+EXACT+" for share"),
            school,student).param("record",id).query(RecognitionReview.class).optional().orElseThrow(SchoolStudentRecognitionService::notFound);
        schools.require(actor,school,READ);
        boolean review=schools.hasPermission(actor,school,REVIEW),publish=schools.hasPermission(actor,school,PUBLISH);
        if(!review&&!publish)throw forbidden();
        boolean mayReview=reviewAtEntry&&review&&current.state().equals("DRAFT")&&!current.authorSubject().equals(actor);
        boolean mayRelease=publish&&current.state().equals("APPROVED")&&!current.authorSubject().equals(actor)&&!actor.equals(current.reviewerSubject())
            &&(!withdrawalRecognitionGuardEnabled||releaseGateHeld);
        boolean currentPlacement=false;
        if(mayReview||mayRelease) {
            try {
                placement(school,student,current.academicYearId(),clock(school).schoolDay(),current.classId());
                currentPlacement=true;
            } catch(ResponseStatusException e) {
                if(e.getStatusCode()!=HttpStatus.NOT_FOUND)throw e;
            }
        }
        boolean releaseCurrent=mayRelease&&currentPlacement;
        if(withdrawalRecognitionGuardEnabled&&releaseCurrent){
            try{
                var fresh=clock(school);
                verifyPlacement(school,student,current,fresh.schoolDay());
                guardAssertion(school,student,current.academicYearId(),current.classId(),fresh);
                schools.require(actor,school,READ);schools.require(actor,school,PUBLISH);
            }catch(ResponseStatusException denied){
                if(!List.of(HttpStatus.NOT_FOUND,HttpStatus.CONFLICT,HttpStatus.FORBIDDEN,HttpStatus.SERVICE_UNAVAILABLE)
                    .contains(denied.getStatusCode()))throw denied;
                releaseCurrent=false;
            }
            schools.require(actor,school,READ);
            if(!schools.hasPermission(actor,school,REVIEW)&&!schools.hasPermission(actor,school,PUBLISH))throw forbidden();
            // The general action permission check must not preserve a stale
            // release option when only REVIEW remains current.
            releaseCurrent=releaseCurrent&&schools.hasPermission(actor,school,PUBLISH);
        }
        boolean reviewCurrent=mayReview&&currentPlacement;
        if(mayReview){
            // The first placement read can wait. Recheck the same exact
            // placement on the current school day; do not resurrect a false
            // prior projection or permit a late role gain.
            schools.require(actor,school,READ);
            reviewCurrent=reviewCurrent&&schools.hasPermission(actor,school,REVIEW);
            if(reviewCurrent){
                try{placement(school,student,current.academicYearId(),clock(school).schoolDay(),current.classId());}
                catch(ResponseStatusException denied){
                    if(denied.getStatusCode()!=HttpStatus.NOT_FOUND)throw denied;
                    reviewCurrent=false;
                }
            }
            var authority=currentReviewActionAuthority(actor,school);
            if(!authority.canRead()||(!authority.canReview()&&!authority.canPublish()))throw forbidden();
            reviewCurrent=reviewCurrent&&authority.canReview();
        }
        return new RecognitionActions(reviewCurrent,reviewCurrent,
            releaseCurrent,publish&&current.state().equals("RELEASED"));
    }
    private record ReviewActionAuthority(boolean canRead,boolean canReview,boolean canPublish) {}
    private ReviewActionAuthority currentReviewActionAuthority(String actor,UUID school){
        // One READ_COMMITTED observation, matching SchoolService.permission's
        // tenant, active school/member and current module availability rules.
        // Separate READ and REVIEW statements could mix different snapshots.
        return db.sql("""
            select coalesce(bool_or(rp.permission='recognition.records.read'),false) can_read,
                   coalesce(bool_or(rp.permission='recognition.review'),false) can_review,
                   coalesce(bool_or(rp.permission='recognition.publish'),false) can_publish
            from school_membership m
            join school s on s.id=m.school_id and s.active
            join membership_role mr on mr.school_id=m.school_id and mr.subject=m.subject
            join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
            where m.school_id=:school and m.subject=:actor and m.active
              and rp.permission in ('recognition.records.read','recognition.review','recognition.publish')
              and not exists(
                select 1 from school_module_catalog module
                left join school_module_setting setting on setting.school_id=m.school_id and setting.module_key=module.module_key
                where module.module_key=split_part(rp.permission,'.',1) and not coalesce(setting.enabled,module.default_enabled))
            """).param("school",school).param("actor",actor).query(ReviewActionAuthority.class).single();
    }
    @Transactional
    StaffStudentHonour staffOne(String actor,UUID school,UUID student,UUID id){
        staffAccess(actor,school,READ);
        var row=scope(db.sql("select "+STAFF+FROM+EXACT+" for share"),school,student).param("record",id).query(StaffStudentHonour.class)
            .optional().orElseThrow(SchoolStudentRecognitionService::notFound);
        schools.require(actor,school,READ);
        return row;
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    StudentHonourReceipt draft(String actor,UUID school,UUID student,UUID year,String kind,String title){
        prospectiveGate(actor,school,DRAFT);
        staffAccess(actor,school,DRAFT);
        // V6 placement rows are insert-once for the runtime role; read the
        // exact current placement without broadening its database privileges.
        var day=clock(school);
        var p=placement(school,student,year,day.schoolDay(),null);
        schools.require(actor,school,DRAFT);
        day=clock(school);
        p=placement(school,student,year,day.schoolDay(),p.classId());
        if(withdrawalRecognitionGuardEnabled){
            var fresh=clock(school);
            if(!fresh.schoolDay().equals(day.schoolDay()))throw conflict();
            guardAssertion(school,student,year,p.classId(),fresh);
            schools.require(actor,school,DRAFT);
        }
        return writeDraft(actor,school,student,year,kind,title,day,p,UUID.randomUUID());
    }
    private StudentHonourReceipt writeDraft(String actor,UUID school,UUID student,UUID year,String kind,String title,
        RecognitionClock day,RecognitionPlacement p,UUID record){
        var saved=scope(db.sql("""
            insert into school_student_honour(school_id,student_id,id,academic_year_id,class_id,title,kind,
                academic_year_label,class_label,section,recorded_on,author_subject)
            values(:school,:student,:record,:year,:class,:title,:kind,:yearLabel,:classLabel,:section,:day,:actor)
            returning id,state,revision
            """),school,student).param("record",record).param("year",year).param("class",p.classId()).param("title",title).param("kind",kind)
            .param("yearLabel",p.academicYearLabel()).param("classLabel",p.classLabel()).param("section",p.section())
            .param("day",day.schoolDay()).param("actor",actor).query(StudentHonourReceipt.class).single();
        schools.require(actor,school,DRAFT);
        placement(school,student,year,day.schoolDay(),p.classId());
        audit(actor,school,saved.id(),"recognition.record.drafted");
        // Retain the existing independent draft grant. The audit and final
        // placement reads may wait even with the prospective guard disabled.
        schools.require(actor,school,DRAFT);
        var fresh=clock(school);
        if(!fresh.schoolDay().equals(day.schoolDay()))throw conflict();
        try{
            if(!p.equals(placement(school,student,year,fresh.schoolDay(),p.classId())))throw conflict();
        }catch(ResponseStatusException denied){
            if(denied.getStatusCode()==HttpStatus.NOT_FOUND)throw conflict();
            throw denied;
        }
        if(withdrawalRecognitionGuardEnabled)guardAssertion(school,student,year,p.classId(),fresh);
        schools.require(actor,school,DRAFT);
        if(!clock(school).schoolDay().equals(day.schoolDay()))throw conflict();
        schools.require(actor,school,DRAFT);
        if(!saved.equals(new StudentHonourReceipt(record,"DRAFT",0)))throw conflict();
        return saved;
    }
    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    RecognitionReviewedDraft reviewDraft(String actor,UUID school,UUID student,StudentHonourInput input){
        var year=input.year();
        var basis=reviewedBasis(actor,school,student,year);
        UUID operation=UUID.randomUUID();
        var p=basis.placement();
        return new RecognitionReviewedDraft(p.academicYearLabel(),p.classLabel(),p.section(),basis.clock().schoolDay(),
            input.kind(),input.title(),operation,reviewedProof(actor,school,student,year,input,basis,operation));
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    RecognitionReviewedReceipt confirmDraft(String actor,UUID school,UUID student,RecognitionReviewedDraftInput request){
        var input=request.draft();UUID year=input.year(),operation=request.operation();
        var basis=reviewedBasis(actor,school,student,year);
        String proof=reviewedProof(actor,school,student,year,input,basis,operation);
        if(!proof.equals(request.fingerprint()))throw conflict();
        UUID record=reviewedId(actor,school,student,operation);
        StudentHonourReceipt saved;
        try{saved=writeDraft(actor,school,student,year,input.kind(),input.title(),basis.clock(),basis.placement(),record);}
        catch(DuplicateKeyException duplicate){throw conflict();}
        // Existing draft-only internal insertion proof, no extra record-read
        // grant or operation lookup exposed. Never replay a prior mutation.
        var p=basis.placement();
        var row=scope(db.sql("""
            select academic_year_id,class_id,academic_year_label,class_label,section,recorded_on,
                kind,title,author_subject,state,revision
            """+FROM+EXACT),school,student).param("record",record).query(RecognitionStoredDraft.class)
            .optional().orElseThrow(SchoolStudentRecognitionService::conflict);
        var expected=new RecognitionStoredDraft(year,p.classId(),p.academicYearLabel(),p.classLabel(),p.section(),
            basis.clock().schoolDay(),input.kind(),input.title(),actor,"DRAFT",0);
        if(!expected.equals(row))throw conflict();
        var fresh=reviewedBasis(actor,school,student,year);
        if(!proof.equals(reviewedProof(actor,school,student,year,input,fresh,operation)))throw conflict();
        return new RecognitionReviewedReceipt(saved.id(),saved.state(),saved.revision(),operation,proof);
    }

    private RecognitionReviewedBasis reviewedBasis(String actor,UUID school,UUID student,UUID year){
        prospectiveGate(actor,school,DRAFT);
        staffAccess(actor,school,DRAFT);
        var first=clock(school);
        var selected=placement(school,student,year,first.schoolDay(),null);
        schools.require(actor,school,DRAFT);
        var fresh=clock(school);
        if(!first.schoolDay().equals(fresh.schoolDay()))throw conflict();
        var current=placement(school,student,year,fresh.schoolDay(),selected.classId());
        if(!selected.equals(current))throw conflict();
        if(withdrawalRecognitionGuardEnabled)guardAssertion(school,student,year,current.classId(),fresh);
        schools.require(actor,school,DRAFT);
        if(!clock(school).schoolDay().equals(fresh.schoolDay()))throw conflict();
        schools.require(actor,school,DRAFT);
        return new RecognitionReviewedBasis(fresh,current);
    }

    // Publicly recomputable consistency fingerprint, never proof of authority.
    private static String reviewedProof(String actor,UUID school,UUID student,UUID year,StudentHonourInput input,
        RecognitionReviewedBasis basis,UUID operation){
        var p=basis.placement();
        return HexFormat.of().formatHex(reviewedDigest("eduverse:recognition-reviewed-intent-v1",actor,school.toString(),
            student.toString(),year.toString(),p.classId().toString(),p.academicYearLabel(),p.classLabel(),p.section(),
            basis.clock().schoolDay().toString(),input.kind(),input.title(),operation.toString()));
    }
    private static UUID reviewedId(String actor,UUID school,UUID student,UUID operation){
        byte[] value=reviewedDigest("eduverse:recognition-reviewed-record-v1",actor,school.toString(),student.toString(),operation.toString());
        value[6]=(byte)((value[6]&0x0f)|0x80);value[8]=(byte)((value[8]&0x3f)|0x80);
        var bytes=ByteBuffer.wrap(value);return new UUID(bytes.getLong(),bytes.getLong());
    }
    private static byte[] reviewedDigest(String... fields){
        try{
            var digest=MessageDigest.getInstance("SHA-256");
            for(String field:fields){
                if(field.codePoints().anyMatch(cp->Character.getType(cp)==Character.SURROGATE))throw invalid();
                byte[] value=field.getBytes(StandardCharsets.UTF_8);
                digest.update(ByteBuffer.allocate(4).putInt(value.length).array());digest.update(value);
            }
            return digest.digest();
        }catch(java.security.NoSuchAlgorithmException impossible){throw new IllegalStateException(impossible);}
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    StudentHonourReceipt change(String actor,UUID school,UUID student,UUID id,String target,long expected){
        boolean reviews=target.equals("APPROVED")||target.equals("DECLINED");
        boolean withdrawing=target.equals("WITHDRAWN");
        String permission=reviews?REVIEW:PUBLISH;
        boolean releases=target.equals("RELEASED");
        if(releases)prospectiveGate(actor,school,PUBLISH);
        if(reviews){
            schools.scope(school);
            schools.require(actor,school,REVIEW);
        }
        staffAccess(actor,school,permission);
        var old=scope(db.sql("select state,revision,academic_year_id,class_id,author_subject,reviewer_subject"+FROM+EXACT+" for update"),
            school,student).param("record",id).query(RecognitionReview.class).optional().orElseThrow(SchoolStudentRecognitionService::notFound);
        schools.require(actor,school,permission);
        if(old.revision()!=expected||
           (reviews&&(!old.state().equals("DRAFT")||old.authorSubject().equals(actor)))||
           (!reviews&&!withdrawing&&(!old.state().equals("APPROVED")||old.authorSubject().equals(actor)||actor.equals(old.reviewerSubject())))||
           (withdrawing&&!old.state().equals("RELEASED")))throw conflict();
        var time=clock(school);
        if(!withdrawing) {
            verifyPlacement(school,student,old,time.schoolDay());
            schools.require(actor,school,permission);
            var observed=clock(school);
            if(!observed.schoolDay().equals(time.schoolDay())) {
                verifyPlacement(school,student,old,observed.schoolDay());
            }
            time=observed;
        }
        if(releases&&withdrawalRecognitionGuardEnabled){
            var fresh=clock(school);
            if(!fresh.schoolDay().equals(time.schoolDay()))throw conflict();
            guardAssertion(school,student,old.academicYearId(),old.classId(),fresh);
            schools.require(actor,school,PUBLISH);
        }
        var updates=reviews?"reviewer_subject=:actor":
            withdrawing?"withdrawn_at=greatest(:moment,released_at)":"publisher_subject=:actor,released_at=:moment,released_on=:day";
        var command=scope(db.sql("update school_student_honour set state=:target,revision=revision+1,"+updates+
            " where school_id=:school and student_id=:student"+EXACT+" returning "+RECEIPT),school,student)
            .param("record",id).param("target",target);
        if(!withdrawing)command.param("actor",actor);
        if(!reviews)command.param("moment",time.happenedAt());
        if(!reviews&&!withdrawing)command.param("day",time.schoolDay());
        var saved=command.query(StudentHonourReceipt.class).single();
        if(!withdrawing)verifyPlacement(school,student,old,time.schoolDay());
        audit(actor,school,saved.id(),"recognition.record."+target.toLowerCase(Locale.ROOT));
        if(reviews){
            // A blocked audit insert or final placement query cannot commit a
            // stale reviewer decision. Preserve the existing review-only grant
            // and exact author/placement CAS; never add a release guard here.
            schools.require(actor,school,REVIEW);
            verifyPlacement(school,student,old,clock(school).schoolDay());
            schools.require(actor,school,REVIEW);
        }
        if(releases&&withdrawalRecognitionGuardEnabled){
            var fresh=clock(school);
            if(!fresh.schoolDay().equals(time.schoolDay()))throw conflict();
            verifyPlacement(school,student,old,fresh.schoolDay());
            guardAssertion(school,student,old.academicYearId(),old.classId(),fresh);
            schools.require(actor,school,PUBLISH);
        }
        return saved;
    }
    @Transactional
    List<PrivateStudentHonour> family(String actor,UUID school,UUID child,int limit,UUID after){
        familyAccess(school);
        var proved=link(actor,school,child);
        var rows=paginate(familyQuery(actor,school,child,proved,page(after)+" for share"),limit,after).query(PrivateStudentHonour.class).list();
        if(!proved.equals(link(actor,school,child)))throw notFound();
        return rows;
    }
    @Transactional
    PrivateStudentHonour familyOne(String actor,UUID school,UUID child,UUID id){
        familyAccess(school);
        var proved=link(actor,school,child);
        var result=familyQuery(actor,school,child,proved,EXACT+" for share").param("record",id)
            .query(PrivateStudentHonour.class).optional().orElseThrow(SchoolStudentRecognitionService::notFound);
        if(!proved.equals(link(actor,school,child)))throw notFound();
        return result;
    }
    private JdbcClient.StatementSpec familyQuery(String actor,UUID school,UUID child,RecognitionLink proved,String suffix){
        String table=child==null?"student_account":"guardian_relationship";
        String stamp=child==null?"linked_at":"verified_at";
        return scope(db.sql("select "+PRIVATE+FROM+" and state='RELEASED' and released_at>:verified and exists(select 1 from "+table+
            " l join school_membership m on m.school_id=l.school_id and m.subject=l.subject and m.active"+
            " where l.school_id=:school and l.student_id=:student and l.subject=:actor and l.revoked_at is null and l."+stamp+"=:verified)"+suffix),
            school,proved.studentId()).param("verified",proved.verifiedAt()).param("actor",actor);
    }
    private RecognitionLink link(String actor,UUID school,UUID child){
        String table=child==null?"student_account":"guardian_relationship";
        String stamp=child==null?"linked_at":"verified_at";
        var query=db.sql("select l.student_id,l."+stamp+" verified_at from "+table+
            " l join school_membership m on m.school_id=l.school_id and m.subject=l.subject and m.active"+
            " join school s on s.id=l.school_id and s.active"+
            " where l.school_id=:school and l.subject=:actor and l.revoked_at is null"+(child==null?"":" and l.student_id=:child"))
            .param("school",school).param("actor",actor);
        if(child!=null)query.param("child",child);
        return query.query(RecognitionLink.class).optional().orElseThrow(SchoolStudentRecognitionService::notFound);
    }
    private void prospectiveGate(String actor,UUID school,String permission){
        if(!withdrawalRecognitionGuardEnabled)return;
        schools.scope(school);
        schools.require(actor,school,permission);
        EnrollmentCutoverLock.prospectiveWriter(db,school);
    }
    private void requireWithdrawalEvidence(){
        if(!withdrawalCrossDomainGatesApproved||!db.sql("""
            select has_table_privilege(current_user,'school_withdrawal_intent','SELECT')
               and has_table_privilege(current_user,'school_withdrawal_intent_revision','SELECT')
               and has_table_privilege(current_user,'school_withdrawal_approval_evidence','SELECT')
            """).query(Boolean.class).single())throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE);
    }
    private void guardAssertion(UUID school,UUID student,UUID year,UUID clazz,RecognitionClock observed){
        requireWithdrawalEvidence();
        // Current recognition is an assertion at the actual instant, not
        // scheduled attendance. Preserve the immutable reviewed-zone onset.
        switch(WithdrawalParticipationEvidence.atInstant(db,new WithdrawalParticipationEvidence.Scope(school,student,year,clazz),
                observed.happenedAt().toInstant())){
            case NO_RECORDED_CUTOFF,BEFORE_RECORDED_CUTOFF -> {}
            case SCOPE_ABSENT -> throw notFound();
            case EXCLUDED_BY_CUTOFF,UNVERIFIED_RECORDED_EVIDENCE -> throw conflict();
        }
    }
    private RecognitionDraftContext guardedDraftContext(String actor,UUID school,UUID student){
        requireWithdrawalEvidence();
        var day=clock(school).schoolDay();
        var rows=scope(db.sql("""
            select p.year_id academic_year_id,p.class_id,y.label academic_year_label,c.label class_label,c.section
            from student_placement p join academic_year y on y.school_id=p.school_id and y.id=p.year_id
                join academic_class c on c.school_id=p.school_id and c.year_id=p.year_id and c.id=p.class_id
            where p.school_id=:school and p.student_id=:student and :day between y.starts_on and y.ends_on
            order by y.starts_on desc,p.year_id limit 20
            """),school,student).param("day",day).query(RecognitionGuardedPlacement.class).list();
        var eligible=new java.util.ArrayList<RecognitionDraftPlacement>();
        for(var row:rows){
            schools.require(actor,school,DRAFT);
            var fresh=clock(school);
            if(!fresh.schoolDay().equals(day))throw conflict();
            try{
                guardAssertion(school,student,row.academicYearId(),row.classId(),fresh);
                eligible.add(new RecognitionDraftPlacement(row.academicYearId(),row.academicYearLabel(),row.classLabel(),row.section()));
            }catch(ResponseStatusException denied){
                if(denied.getStatusCode()!=HttpStatus.NOT_FOUND&&denied.getStatusCode()!=HttpStatus.CONFLICT)throw denied;
            }
        }
        // Recheck the eligible rows after the remaining bounded reads; no
        // new grant, class identifier, raw evidence or inferred enrollment leaks.
        var retained=new java.util.ArrayList<RecognitionDraftPlacement>();
        for(var row:rows){
            var projected=new RecognitionDraftPlacement(row.academicYearId(),row.academicYearLabel(),row.classLabel(),row.section());
            if(!eligible.contains(projected))continue;
            var fresh=clock(school);
            if(!fresh.schoolDay().equals(day))throw conflict();
            try{guardAssertion(school,student,row.academicYearId(),row.classId(),fresh);retained.add(projected);}
            catch(ResponseStatusException denied){
                if(denied.getStatusCode()!=HttpStatus.NOT_FOUND&&denied.getStatusCode()!=HttpStatus.CONFLICT)throw denied;
            }
        }
        schools.require(actor,school,DRAFT);
        if(!clock(school).schoolDay().equals(day))throw conflict();
        return new RecognitionDraftContext(List.copyOf(retained));
    }
    private void verifyPlacement(UUID school,UUID student,RecognitionReview old,LocalDate day) {
        try{placement(school,student,old.academicYearId(),day,old.classId());}
        catch(ResponseStatusException ex){if(ex.getStatusCode()==HttpStatus.NOT_FOUND)throw conflict();throw ex;}
    }
    private RecognitionPlacement placement(UUID school,UUID student,UUID year,LocalDate day,UUID expectedClass){
        var query=scope(db.sql("""
            select p.class_id,y.label academic_year_label,c.label class_label,c.section
            from student_placement p join academic_year y on y.school_id=p.school_id and y.id=p.year_id
                join academic_class c on c.school_id=p.school_id and c.year_id=p.year_id and c.id=p.class_id
            where p.school_id=:school and p.student_id=:student and p.year_id=:year and :day between y.starts_on and y.ends_on
            """+(expectedClass==null?"":" and p.class_id=:class")),school,student).param("year",year).param("day",day);
        if(expectedClass!=null)query.param("class",expectedClass);
        return query.query(RecognitionPlacement.class).optional().orElseThrow(SchoolStudentRecognitionService::notFound);
    }
    private boolean student(UUID school,UUID student){
        return scope(db.sql("select exists(select 1 from student where school_id=:school and id=:student)"),school,student).query(Boolean.class).single();
    }
    private RecognitionClock clock(UUID school){
        return db.sql("""
            select (t.happened_at at time zone s.timezone)::date school_day,t.happened_at
            from school s cross join(select clock_timestamp() happened_at)t where s.id=:school and s.active
            """).param("school",school).query(RecognitionClock.class).optional().orElseThrow(SchoolStudentRecognitionService::forbidden);
    }
    private void scope(UUID school){schools.scope(school);SchoolModuleService.lock(db,school,MODULE,true);}
    private void staffAccess(String actor,UUID school,String p){scope(school);schools.require(actor,school,p);}
    private void familyAccess(UUID school){scope(school);if(!enabled(school))throw forbidden();}
    private boolean enabled(UUID school){
        return db.sql("""
            select coalesce(st.enabled,c.default_enabled) from school_module_catalog c
            left join school_module_setting st on st.school_id=:school and st.module_key=c.module_key where c.module_key='recognition'
            """).param("school",school).query(Boolean.class).single();
    }
    private static String page(UUID after){return (after==null?"":" and id>:after")+" order by id limit :limit";}
    private static JdbcClient.StatementSpec paginate(JdbcClient.StatementSpec q,int limit,UUID after){
        q.param("limit",limit);return after==null?q:q.param("after",after);
    }
    private static JdbcClient.StatementSpec scope(JdbcClient.StatementSpec q,UUID school,UUID student){return q.param("school",school).param("student",student);}
    private void audit(String actor,UUID school,UUID id,String action){
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,occurred_at)
            values(:id,:school,:actor,:action,:resource,clock_timestamp())
            """).param("id",UUID.randomUUID()).param("school",school).param("actor",actor).param("action",action).param("resource",id).update();
    }
    static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST);}
    private static ResponseStatusException forbidden(){return new ResponseStatusException(HttpStatus.FORBIDDEN);}
    private static ResponseStatusException conflict(){return new ResponseStatusException(HttpStatus.CONFLICT);}
    private static ResponseStatusException notFound(){return new ResponseStatusException(HttpStatus.NOT_FOUND);}
}
