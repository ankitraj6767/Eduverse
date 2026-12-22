package com.eduverse;

import jakarta.validation.Valid;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;
import java.util.Arrays;
import java.util.Collection;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import java.util.stream.Collectors;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.http.CacheControl;
import org.springframework.http.ResponseEntity;
import org.springframework.transaction.annotation.Isolation;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/v1")
class AdmissionDocuments {
    private final AdmissionDocumentService docs;
    AdmissionDocuments(AdmissionDocumentService docs) { this.docs=docs; }

    @GetMapping("/schools/{school}/admission-cases/{caseId}/documents")
    ResponseEntity<List<AdmissionDocument>> list(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID caseId,
            @RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(docs.list(SchoolDirectory.subject(jwt),school,caseId,limit,after));
    }

    @PostMapping("/schools/{school}/admission-cases/{caseId}/document-intents")
    ResponseEntity<DocumentIntent> intent(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID caseId,
            @Valid @RequestBody NewDocument input) {
        return ResponseEntity.status(HttpStatus.CREATED).cacheControl(CacheControl.noStore())
            .body(docs.intent(SchoolDirectory.subject(jwt),school,caseId,input.label()));
    }

    @PutMapping("/internal/schools/{school}/admission-documents/{doc}/object")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    void bind(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID doc,
            @Valid @RequestBody BindDocument object) {
        docs.bind(jwt,school,doc,object);
    }

    @PostMapping("/internal/schools/{school}/admission-documents/{doc}/scan-results")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    void result(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID doc,
            @Valid @RequestBody ScanResult event) {
        docs.result(jwt,school,doc,event);
    }
}

record AdmissionDocument(UUID id,String label,String state) {}
record DocumentIntent(UUID id,String objectKey,String state) {}
record NewDocument(@NotBlank @Size(max=100) String label) {}
record BindDocument(@NotBlank @Pattern(regexp="^staging/[a-f0-9-]{36}$") String objectKey,
                    @NotBlank @Size(max=256) String objectVersion,
                    @NotBlank @Pattern(regexp="^[a-f0-9]{64}$") String sha256,
                    @NotNull @Min(1) @Max(10485760) Long sizeBytes) {}
record ScanResult(@NotBlank @Pattern(regexp="^[A-Za-z0-9._:-]{1,128}$") String eventId,
                  @NotBlank @Pattern(regexp="^staging/[a-f0-9-]{36}$") String objectKey,
                  @NotBlank @Size(max=256) String objectVersion,
                  @NotBlank @Pattern(regexp="^[a-f0-9]{64}$") String sha256,
                  @NotBlank @Pattern(regexp="CLEAN|MALICIOUS|UNSUPPORTED|FAILED") String verdict) {}
record BoundDocument(String objectKey,String objectVersion,String sha256,Long sizeBytes,String state) {}
record StoredVerdict(String objectVersion,String sha256,String verdict) {}

@Service
class AdmissionDocumentService {
    private final JdbcClient db;
    private final SchoolService schools;
    private final Set<String> ingest;
    private final Set<String> scanners;

    AdmissionDocumentService(JdbcClient db,SchoolService schools,
            @Value("${EDU_DOCUMENT_INGEST_SUBJECTS:}") String ingress,
            @Value("${EDU_DOCUMENT_SCANNER_SUBJECTS:}") String scanner) {
        this.db=db; this.schools=schools; this.ingest=principals(ingress); this.scanners=principals(scanner);
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    List<AdmissionDocument> list(String actor,UUID school,UUID caseId,int limit,UUID after) {
        schools.scope(school);
        var basis=caseBasis(actor,school,caseId);
        var query=db.sql("""
            select id,label,state from admission_document where school_id=:school and case_id=:case
            """+(after==null?"":" and id>:after")+" order by id limit :limit")
            .param("school",school).param("case",caseId).param("limit",limit);
        if (after!=null) query.param("after",after);
        var rows=query.query(AdmissionDocument.class).list();
        if(!basis.equals(caseBasis(actor,school,caseId)))throw new ResponseStatusException(HttpStatus.CONFLICT);
        return rows;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    DocumentIntent intent(String actor,UUID school,UUID caseId,String label) {
        String cleanLabel=validLabel(label);
        schools.scope(school);
        var basis=caseBasis(actor,school,caseId);
        UUID doc=UUID.randomUUID();
        String key="staging/"+UUID.randomUUID();
        db.sql("""
            insert into admission_document(school_id,case_id,id,label,object_key)
            values(:school,:case,:doc,:label,:key)
            """).param("school",school).param("case",caseId).param("doc",doc)
            .param("label",cleanLabel).param("key",key).update();
        audit(actor,school,doc,"admissions.document.intent-created");
        // FK checks and the audit insert may wait after initial authorization.
        // Recheck both effective grants and the exact case revision in one
        // fresh statement after every write, before returning a staging key.
        // A concurrent case transition is a new review, not a new restriction
        // on documents belonging to a case already in a terminal state.
        if(!basis.equals(caseBasis(actor,school,caseId)))throw new ResponseStatusException(HttpStatus.CONFLICT);
        return new DocumentIntent(doc,key,"PENDING");
    }

    private record DocumentCaseBasis(UUID pipelineId,String stageKey,Long revision){}
    private DocumentCaseBasis caseBasis(String actor,UUID school,UUID caseId){
        if(actor.codePoints().anyMatch(cp->cp==0||Character.getType(cp)==Character.SURROGATE))
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED);
        var basis=db.sql("""
            with permitted as materialized (
                select s.id from school s join school_membership m on m.school_id=s.id and m.subject=:actor and m.active
                where s.id=:school and s.active and (
                    select count(distinct rp.permission) from membership_role mr
                    join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                    left join school_module_catalog cat on cat.module_key=split_part(rp.permission,'.',1)
                    left join school_module_setting pref on pref.school_id=m.school_id and pref.module_key=cat.module_key
                    where mr.school_id=m.school_id and mr.subject=m.subject
                      and rp.permission in ('admissions.read','admissions.documents.manage')
                      and coalesce(pref.enabled,cat.default_enabled,true)
                )=2
            )
            select c.pipeline_id,c.stage_key,c.revision from permitted p
            left join admission_case c on c.school_id=p.id and c.id=:case
            """).param("actor",actor).param("school",school).param("case",caseId)
            .query(DocumentCaseBasis.class).optional().orElseThrow(()->new ResponseStatusException(HttpStatus.FORBIDDEN));
        if(basis.pipelineId()==null)throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        return basis;
    }

    private static String validLabel(String raw){
        if(raw==null||raw.length()>100||raw.codePoints().anyMatch(cp->Character.isISOControl(cp)||Character.getType(cp)==Character.SURROGATE))
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        String label=raw.strip();
        if(label.isBlank())throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        return label;
    }

    @Transactional
    void bind(Jwt jwt,UUID school,UUID doc,BindDocument object) {
        String actor=machine(jwt,ingest,"eduverse-document-ingest");
        requireRepresentableVersion(object.objectVersion());
        var row=locked(school,doc);
        if(!row.objectKey().equals(object.objectKey())) throw new ResponseStatusException(HttpStatus.CONFLICT);
        if(row.objectVersion()!=null) {
            if (!row.objectVersion().equals(object.objectVersion()) || !row.sha256().equals(object.sha256())
                || !row.sizeBytes().equals(object.sizeBytes())) throw new ResponseStatusException(HttpStatus.CONFLICT);
            return;
        }
        db.sql("""
            update admission_document set object_version=:version,sha256=:digest,size_bytes=:size,state='SCANNING'
            where school_id=:school and id=:doc
            """).param("school",school).param("doc",doc).param("version",object.objectVersion())
            .param("digest",object.sha256()).param("size",object.sizeBytes()).update();
        audit(actor,school,doc,"admissions.document.version-bound");
        // Binding never consumes a pre-existing verdict: the scanner must
        // submit (or deliberately retry) against the exact bound object.
    }

    @Transactional
    void result(Jwt jwt,UUID school,UUID doc,ScanResult event) {
        String actor=machine(jwt,scanners,"eduverse-document-scanner");
        requireRepresentableVersion(event.objectVersion());
        var row=locked(school,doc);
        if(row.objectVersion()==null||!row.objectKey().equals(event.objectKey())
          ||!row.objectVersion().equals(event.objectVersion())||!row.sha256().equals(event.sha256()))
            throw new ResponseStatusException(HttpStatus.CONFLICT);
        int fresh=db.sql("""
            insert into admission_document_verdict(school_id,document_id,event_id,object_version,sha256,verdict,scanner_subject)
            values(:school,:doc,:event,:version,:digest,:verdict,:scanner) on conflict do nothing
            """).param("school",school).param("doc",doc).param("event",event.eventId()).param("version",event.objectVersion())
            .param("digest",event.sha256()).param("verdict",event.verdict()).param("scanner",actor).update();
        if(fresh==0) {
            var stored=db.sql("""
                select object_version,sha256,verdict from admission_document_verdict
                where school_id=:school and document_id=:doc and event_id=:event
                """).param("school",school).param("doc",doc).param("event",event.eventId()).query(StoredVerdict.class).single();
            if(!stored.equals(new StoredVerdict(event.objectVersion(),event.sha256(),event.verdict())))
                throw new ResponseStatusException(HttpStatus.CONFLICT);
            // An exact ordered retry of a legacy early verdict is accepted only
            // now that a machine has actually proved the version/digest again.
            if(!row.state().equals("SCANNING"))return;
        }
        recompute(actor,school,doc,row.objectVersion(),row.sha256());
    }

    private void recompute(String actor,UUID school,UUID doc,String version,String digest) {
        String state=db.sql("""
            select case when coalesce(bool_or(verdict<>'CLEAN'),false) then 'QUARANTINED'
                        when coalesce(bool_or(verdict='CLEAN'),false) then 'CLEAN' else 'SCANNING' end
            from admission_document_verdict where school_id=:school and document_id=:doc
                and object_version=:version and sha256=:digest
            """).param("school",school).param("doc",doc).param("version",version).param("digest",digest)
            .query(String.class).single();
        int changed=db.sql("""
            update admission_document set state=:state where school_id=:school and id=:doc and state<>:state
            """).param("school",school).param("doc",doc).param("state",state).update();
        if(changed!=0) audit(actor,school,doc,state.equals("CLEAN")?"admissions.document.clean":"admissions.document.quarantined");
    }

    private static void requireRepresentableVersion(String version) {
        // Provider versions are opaque, but must survive the UTF-8 database binding unmodified.
        if(version==null||version.codePoints().anyMatch(cp->cp==0||Character.getType(cp)==Character.SURROGATE))
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST,"Invalid document object version");
    }

    private BoundDocument locked(UUID school,UUID doc) {
        schools.scope(school);
        return db.sql("""
            select object_key,object_version,sha256,size_bytes,state from admission_document
            where school_id=:school and id=:doc for update
            """).param("school",school).param("doc",doc).query(BoundDocument.class).optional()
            .orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
    }

    void authorizeStaff(String actor,UUID school,UUID caseId) {
        schools.require(actor,school,"admissions.read");
        schools.require(actor,school,"admissions.documents.manage");
        schools.scope(school);
        boolean exists=db.sql("select exists(select 1 from admission_case where school_id=:school and id=:case)")
            .param("school",school).param("case",caseId).query(Boolean.class).single();
        if(!exists) throw new ResponseStatusException(HttpStatus.NOT_FOUND);
    }

    String authorizeScanner(Jwt jwt) {
        return machine(jwt,scanners,"eduverse-document-scanner");
    }

    private String machine(Jwt jwt,Set<String> allowed,String role) {
        String actor=SchoolDirectory.subject(jwt);
        Object realm=jwt.getClaim("realm_access");
        if (!allowed.contains(actor) || !(realm instanceof Map<?,?> map)
            || !(map.get("roles") instanceof Collection<?> roles) || !roles.contains(role))
            throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        return actor;
    }

    private static Set<String> principals(String list) {
        return Arrays.stream(list.split(",")).map(String::strip).filter(s->!s.isEmpty()).collect(Collectors.toUnmodifiableSet());
    }

    private void audit(String actor,UUID school,UUID doc,String action) {
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id)
            values(:id,:school,:actor,:action,:doc)
            """).param("id",UUID.randomUUID()).param("school",school).param("actor",actor).param("action",action)
            .param("doc",doc).update();
    }
}
