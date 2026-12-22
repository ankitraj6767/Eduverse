package com.eduverse;

import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import jakarta.servlet.http.HttpServletRequest;
import java.io.IOException;
import java.util.HashMap;
import java.util.HashSet;
import java.util.Optional;
import java.util.Set;
import java.util.UUID;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Isolation;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@ConditionalOnProperty(name="eduverse.class-staff.reviewed-enabled",havingValue="true")
@RequestMapping("/api/v1/schools/{school}/academic-years/{year}/classes/{classId}/staff/reviewed")
class ReviewedClassStaff {
    private final ReviewedClassStaffService service;
    ReviewedClassStaff(ReviewedClassStaffService service){this.service=service;}
    @GetMapping("/inspection")
    ResponseEntity<ClassStaffRevision> inspect(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,
            @PathVariable String year,@PathVariable String classId,HttpServletRequest request){
        String subject=ClassStaffInspectionInput.subject(request);
        if(!validSubject(subject))throw invalid();
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(service.inspect(
            actor(jwt),id(school),id(year),id(classId),subject));
    }
    @PostMapping
    ResponseEntity<ClassStaffOperationReceipt> change(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,
            @PathVariable String year,@PathVariable String classId,@RequestBody ReviewedClassStaffInput body,HttpServletRequest request){
        if(!request.getParameterMap().isEmpty())throw invalid();
        var result=service.change(actor(jwt),id(school),id(year),id(classId),body);
        return ResponseEntity.status(result.created()?HttpStatus.CREATED:HttpStatus.OK)
            .cacheControl(CacheControl.noStore()).body(result.receipt());
    }
    @GetMapping("/{operation}")
    ResponseEntity<ClassStaffOperationReceipt> receipt(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,
            @PathVariable String year,@PathVariable String classId,@PathVariable String operation,HttpServletRequest request){
        if(!request.getParameterMap().isEmpty())throw invalid();
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(service.receipt(
            actor(jwt),id(school),id(year),id(classId),id(operation)));
    }
    private static String actor(Jwt jwt){
        String value=SchoolDirectory.subject(jwt);
        if(value.codePoints().anyMatch(cp->cp==0||Character.getType(cp)==Character.SURROGATE))
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED);
        return value;
    }
    static UUID id(String raw){
        if(raw==null||raw.length()!=36)throw invalid();
        try{
            UUID result=UUID.fromString(raw);
            if(!result.toString().equals(raw)||(result.getMostSignificantBits()==0&&result.getLeastSignificantBits()==0))throw invalid();
            return result;
        }catch(IllegalArgumentException bad){throw invalid();}
    }
    static boolean validSubject(String subject){
        return subject!=null&&subject.length()<=255&&!subject.isBlank()&&subject.equals(subject.strip())&&
            subject.codePoints().noneMatch(cp->Character.isISOControl(cp)||Character.getType(cp)==Character.SURROGATE);
    }
    static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST);}
}

@JsonDeserialize(using=ReviewedClassStaffInput.Input.class)
record ReviewedClassStaffInput(UUID operationId,String subject,long expectedRevision,String expectedState,String desiredState){
    static final Set<String> STATES=Set.of("ABSENT","VIEW","MARK");
    static final class Input extends JsonDeserializer<ReviewedClassStaffInput>{
        private static final Set<String> FIELDS=Set.of("operationId","subject","expectedRevision","expectedState","desiredState");
        @Override public ReviewedClassStaffInput deserialize(JsonParser p,DeserializationContext c)throws IOException{
            if(p.currentToken()!=JsonToken.START_OBJECT)return bad(c);
            var names=new HashSet<String>();
            var strings=new HashMap<String,String>();
            Long revision=null;
            while(p.nextToken()!=JsonToken.END_OBJECT){
                if(p.currentToken()!=JsonToken.FIELD_NAME)return bad(c);
                String field=p.currentName();
                if(!FIELDS.contains(field)||!names.add(field))return bad(c);
                JsonToken token=p.nextToken();
                if(field.equals("expectedRevision")){
                    if(token!=JsonToken.VALUE_NUMBER_INT)return bad(c);
                    revision=p.getLongValue();
                    if(revision<0||revision>9_007_199_254_740_990L)return bad(c);
                }else{
                    if(token!=JsonToken.VALUE_STRING)return bad(c);
                    String value=p.getText();
                    int max=field.equals("subject")?255:field.equals("operationId")?36:6;
                    if(value.length()>max)return bad(c);
                    strings.put(field,value);
                }
            }
            if(names.size()!=FIELDS.size()||revision==null||p.nextToken()!=null)return bad(c);
            String subject=strings.get("subject"),from=strings.get("expectedState"),to=strings.get("desiredState");
            if(!ReviewedClassStaff.validSubject(subject)||!STATES.contains(from)||!STATES.contains(to))return bad(c);
            return new ReviewedClassStaffInput(ReviewedClassStaff.id(strings.get("operationId")),subject,revision,from,to);
        }
        private static <T>T bad(DeserializationContext c)throws IOException{
            return c.reportInputMismatch(ReviewedClassStaffInput.class,"Expected exact reviewed assignment operation");
        }
    }
}
record ClassStaffOperationReceipt(UUID operationId,String subject,long expectedRevision,String expectedState,String desiredState,long resultRevision){}
record ClassStaffOperationResult(boolean created,ClassStaffOperationReceipt receipt){}
record ClassStaffStoredOperation(UUID yearId,UUID classId,String issuer,ClassStaffOperationReceipt receipt){}

@Service
@ConditionalOnProperty(name="eduverse.class-staff.reviewed-enabled",havingValue="true")
class ReviewedClassStaffService{
    private final JdbcClient db;
    private final SchoolService schools;
    private final ClassStaffService staff;
    ReviewedClassStaffService(JdbcClient db,SchoolService schools,ClassStaffService staff){this.db=db;this.schools=schools;this.staff=staff;}

    @Transactional(isolation=Isolation.READ_COMMITTED)
    ClassStaffRevision inspect(String actor,UUID school,UUID year,UUID cls,String subject){
        schools.scope(school);
        snapshot(actor,school,year,cls,subject,"ABSENT");
        ClassStaffService.scopedLock(db,school,year,cls,subject,true);
        return snapshot(actor,school,year,cls,subject,"ABSENT");
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    ClassStaffOperationResult change(String actor,UUID school,UUID year,UUID cls,ReviewedClassStaffInput input){
        schools.scope(school);
        manager(actor,school);
        // All assigning writers take attendance before the exact assignment.
        // Do not add a cross-module/roles lock ordering assumption.
        if(!input.desiredState().equals("ABSENT"))SchoolModuleService.lock(db,school,"attendance",true);
        operationLock(school,input.operationId(),false);
        var previous=stored(actor,school,input.operationId());
        if(previous.isPresent()){
            if(!matches(previous.get(),actor,year,cls,input))throw conflict();
            return new ClassStaffOperationResult(false,previous.get().receipt());
        }
        snapshot(actor,school,year,cls,input.subject(),input.desiredState());
        ClassStaffService.scopedLock(db,school,year,cls,input.subject(),false);
        var before=snapshot(actor,school,year,cls,input.subject(),input.desiredState());
        if(before.revision()!=input.expectedRevision()||!before.state().equals(input.expectedState())||
            before.state().equals(input.desiredState()))throw conflict();
        Boolean marking=input.desiredState().equals("ABSENT")?null:input.desiredState().equals("MARK");
        var result=staff.mutate(actor,school,year,cls,input.subject(),marking);
        if(result.revision()!=before.revision()+1||!result.state().equals(input.desiredState()))throw conflict();
        snapshot(actor,school,year,cls,input.subject(),input.desiredState());
        db.sql("""
            insert into class_staff_reviewed_operation(school_id,operation_id,year_id,class_id,subject,result_revision,issuer_subject)
            values(:school,:operation,:year,:class,:subject,:revision,:actor)
            """).param("school",school).param("operation",input.operationId()).param("year",year).param("class",cls)
            .param("subject",input.subject()).param("revision",result.revision()).param("actor",actor).update();
        // Late FK waits (including issuer FK) can independently outlive authority.
        var recorded=stored(actor,school,input.operationId()).orElseThrow(ReviewedClassStaffService::conflict);
        if(!matches(recorded,actor,year,cls,input))throw conflict();
        var fresh=snapshot(actor,school,year,cls,input.subject(),input.desiredState());
        if(!fresh.equals(result))throw conflict();
        return new ClassStaffOperationResult(true,recorded.receipt());
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    ClassStaffOperationReceipt receipt(String actor,UUID school,UUID year,UUID cls,UUID operation){
        schools.scope(school);
        manager(actor,school);
        operationLock(school,operation,true);
        return stored(actor,school,operation).filter(row->row.issuer().equals(actor)&&row.yearId().equals(year)&&row.classId().equals(cls))
            .orElseThrow(ReviewedClassStaffService::absent).receipt();
    }

    private void manager(String actor,UUID school){
        if(!db.sql(ClassStaffService.INSPECTION_SCOPE+" select exists(select 1 from permitted)")
            .param("actor",actor).param("school",school).query(Boolean.class).single())throw denied();
    }
    private ClassStaffRevision snapshot(String actor,UUID school,UUID year,UUID cls,String subject,String desired){
        // Effective manager and action grants, active target, live state and
        // latest ledger are observed in one READ COMMITTED statement.
        String sql=ClassStaffService.INSPECTION_SCOPE+"""
            select c.id as class_id,member.subject,
                case when a.subject is null then 'ABSENT' when a.can_mark_attendance then 'MARK' else 'VIEW' end as state,
                coalesce(h.revision,0) as revision,h.after_state,
                (:desired='ABSENT' or (
                    select count(distinct rp.permission) from membership_role mr
                    join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                    left join school_module_catalog mod on mod.module_key=split_part(rp.permission,'.',1)
                    left join school_module_setting pref on pref.school_id=mr.school_id and pref.module_key=mod.module_key
                    where mr.school_id=p.id and mr.subject=:actor
                    and (rp.permission in ('students.read','attendance.read') or (:desired='MARK' and rp.permission='attendance.manage'))
                    and coalesce(pref.enabled,mod.default_enabled,true)
                )=case when :desired='MARK' then 3 else 2 end) as action_allowed
            from permitted p
            left join academic_class c on c.school_id=p.id and c.year_id=:year and c.id=:class
            left join school_membership member on member.school_id=p.id and member.subject=:subject and member.active
            left join class_staff a on a.school_id=p.id and a.year_id=:year and a.class_id=c.id and a.subject=member.subject
            left join lateral (select revision,after_state from class_staff_transition
                where school_id=p.id and year_id=:year and class_id=c.id and subject=member.subject
                order by revision desc limit 1) h on true
            """;
        return db.sql(sql).param("actor",actor).param("school",school).param("year",year).param("class",cls)
            .param("subject",subject).param("desired",desired).query((rs,n)->{
                if(!rs.getBoolean("action_allowed"))throw denied();
                if(rs.getObject("class_id")==null||rs.getString("subject")==null)throw absent();
                long revision=rs.getLong("revision");String state=rs.getString("state");
                if(revision>0&&!state.equals(rs.getString("after_state")))throw conflict();
                return new ClassStaffRevision(revision,state);
            }).optional().orElseThrow(ReviewedClassStaffService::denied);
    }
    private Optional<ClassStaffStoredOperation> stored(String actor,UUID school,UUID operation){
        var row=db.sql(ClassStaffService.INSPECTION_SCOPE+"""
            select o.year_id,o.class_id,o.issuer_subject,o.subject,t.revision,t.before_state,t.after_state
            from permitted p left join class_staff_reviewed_operation o on o.school_id=p.id and o.operation_id=:operation
            left join class_staff_transition t on (t.school_id,t.year_id,t.class_id,t.subject,t.revision)=
                (o.school_id,o.year_id,o.class_id,o.subject,o.result_revision)
            """).param("actor",actor).param("school",school).param("operation",operation)
            .query((rs,n)->new ClassStaffStoredOperation(rs.getObject("year_id",UUID.class),rs.getObject("class_id",UUID.class),
                rs.getString("issuer_subject"),new ClassStaffOperationReceipt(operation,rs.getString("subject"),
                    rs.getLong("revision")-1,rs.getString("before_state"),rs.getString("after_state"),rs.getLong("revision"))))
            .optional().orElseThrow(ReviewedClassStaffService::denied);
        if(row.yearId()==null)return Optional.empty();
        if(row.receipt().resultRevision()<=0||row.receipt().expectedState()==null||row.receipt().desiredState()==null)throw conflict();
        return Optional.of(row);
    }
    private boolean matches(ClassStaffStoredOperation row,String actor,UUID year,UUID cls,ReviewedClassStaffInput expected){
        var r=row.receipt();
        return row.issuer().equals(actor)&&row.yearId().equals(year)&&row.classId().equals(cls)&&r.subject().equals(expected.subject())&&
            r.expectedRevision()==expected.expectedRevision()&&r.expectedState().equals(expected.expectedState())&&r.desiredState().equals(expected.desiredState());
    }
    private void operationLock(UUID school,UUID operation,boolean shared){
        String function=shared?"pg_advisory_xact_lock_shared":"pg_advisory_xact_lock";
        db.sql("select 1 from (select "+function+"(hashtextextended(:key,0))) as class_staff_operation_lock")
            .param("key","eduverse:class-staff-reviewed:"+school+":"+operation).query(Integer.class).single();
    }
    private static ResponseStatusException denied(){return new ResponseStatusException(HttpStatus.FORBIDDEN);}
    private static ResponseStatusException absent(){return new ResponseStatusException(HttpStatus.NOT_FOUND);}
    private static ResponseStatusException conflict(){return new ResponseStatusException(HttpStatus.CONFLICT);}
}
