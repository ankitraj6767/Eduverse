package com.eduverse;

import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.constraints.*;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.util.Base64;
import java.util.HexFormat;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.Semaphore;
import javax.crypto.Cipher;
import javax.crypto.spec.GCMParameterSpec;
import javax.crypto.spec.SecretKeySpec;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.http.CacheControl;
import org.springframework.http.ContentDisposition;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/v1")
@ConditionalOnProperty(name="eduverse.admissions-test-blob-store",havingValue="true")
class AdmissionContent {
    private final AdmissionContentService contents;
    private final Semaphore slots=new Semaphore(4);
    AdmissionContent(AdmissionContentService contents) { this.contents=contents; }

    @GetMapping("/schools/{school}/admission-cases/{caseId}/document-content-capability")
    ResponseEntity<AdmissionLocalContentEnabled> capability(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID caseId) {
        contents.authorizeCase(SchoolDirectory.subject(jwt),school,caseId);
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(new AdmissionLocalContentEnabled(true));
    }

    @GetMapping("/schools/{school}/admission-cases/{caseId}/documents/{doc}/content/availability")
    ResponseEntity<AdmissionContentAvailability> availability(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID caseId,@PathVariable UUID doc) {
        String actor=SchoolDirectory.subject(jwt);
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(contents.available(actor,school,caseId,doc));
    }

    @PutMapping("/schools/{school}/admission-cases/{caseId}/documents/{doc}/content")
    ResponseEntity<BasicDocumentReceipt> upload(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID caseId,
        @PathVariable UUID doc,HttpServletRequest request) throws IOException {
        String actor=SchoolDirectory.subject(jwt);
        contents.checkStaff(actor,school,caseId,doc);
        if(!slots.tryAcquire()) throw unavailable();
        try {
            long reported=request.getContentLengthLong();
            if(reported>AdmissionContentService.LIMIT) throw new ResponseStatusException(HttpStatus.PAYLOAD_TOO_LARGE);
            String mime=request.getContentType();
            if(!AdmissionContentService.supported(mime)) throw new ResponseStatusException(HttpStatus.UNSUPPORTED_MEDIA_TYPE);
            byte[] bytes=request.getInputStream().readNBytes(AdmissionContentService.LIMIT+1);
            if(bytes.length>AdmissionContentService.LIMIT) throw new ResponseStatusException(HttpStatus.PAYLOAD_TOO_LARGE);
            var receipt=contents.put(actor,school,caseId,doc,mime,bytes);
            return ResponseEntity.status(HttpStatus.CREATED).cacheControl(CacheControl.noStore()).body(receipt);
        } finally { slots.release(); }
    }

    @GetMapping("/schools/{school}/admission-cases/{caseId}/documents/{doc}/content")
    ResponseEntity<byte[]> download(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID caseId,
        @PathVariable UUID doc) {
        String actor=SchoolDirectory.subject(jwt);
        if(!slots.tryAcquire()) throw unavailable();
        try {
            var item=contents.staffRead(actor,school,caseId,doc);
            contents.staffStillClean(actor,school,caseId,doc,item.version(),item.sha256(),item.sizeBytes());
            return bytes(item);
        } finally { slots.release(); }
    }

    @GetMapping("/internal/schools/{school}/admission-document-scan-queue")
    ResponseEntity<List<AdmissionScanQueueItem>> scanQueue(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @RequestParam(defaultValue="20") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(contents.queue(jwt,school,limit,after));
    }

    @GetMapping("/internal/schools/{school}/admission-documents/{doc}/scan-source")
    ResponseEntity<byte[]> scan(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID doc,
        @RequestParam @Pattern(regexp="^pblob:[a-f0-9-]{36}$") String version,
        @RequestParam @Pattern(regexp="^[a-f0-9]{64}$") String sha256) {
        if(!slots.tryAcquire()) throw unavailable();
        try { return bytes(contents.scan(jwt,school,doc,version,sha256)); }
        finally { slots.release(); }
    }

    private static ResponseEntity<byte[]> bytes(AdmissionDownloaded content) {
        String extension=switch(content.mediaType()) {
            case "application/pdf" -> ".pdf";
            case "image/png" -> ".png";
            case "image/jpeg" -> ".jpg";
            default -> throw unavailable();
        };
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .header("Content-Disposition",ContentDisposition.attachment().filename("Eduverse-Admission-Document"+extension).build().toString())
            .header("X-Content-Type-Options","nosniff")
            .contentType(MediaType.parseMediaType(content.mediaType())).body(content.bytes());
    }

    static ResponseStatusException unavailable() { return new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE); }
}

record AdmissionLocalContentEnabled(boolean enabled) {}
record AdmissionContentAvailability(String state,boolean canUpload,boolean canDownload) {}
record BasicDocumentReceipt(UUID id,String state) {}
record AdmissionBlobRow(UUID caseId,String objectVersion,String sha256,long sizeBytes,String mediaType,byte[] nonce,byte[] ciphertext) {}
record AdmissionDownloaded(String version,String sha256,long sizeBytes,String mediaType,byte[] bytes) {}
record AdmissionScanQueueItem(UUID id,String objectKey,String objectVersion,String sha256,long sizeBytes,String mediaType) {}
record AdmissionUploadState(String state,String objectVersion,String sha256,Long sizeBytes) {}

@Service
@ConditionalOnProperty(name="eduverse.admissions-test-blob-store",havingValue="true")
class AdmissionContentService {
    static final int LIMIT=10_485_760;
    private final JdbcClient db;
    private final SchoolService schools;
    private final AdmissionDocumentService docs;
    private final SecretKeySpec key;
    private final SecureRandom random=new SecureRandom();

    AdmissionContentService(JdbcClient db,SchoolService schools,AdmissionDocumentService docs,
        @Value("${EDU_ADMISSIONS_TEST_BLOB_KEY:}") String rawKey) {
        this.db=db; this.schools=schools; this.docs=docs;
        byte[] supplied;
        try {supplied=Base64.getDecoder().decode(rawKey);}
        catch(IllegalArgumentException malformed) {throw new IllegalStateException("Synthetic admissions blob key is invalid");}
        if(supplied.length!=32) throw new IllegalStateException("Synthetic admissions blob key must contain 32 bytes");
        this.key=new SecretKeySpec(supplied,"AES");
        java.util.Arrays.fill(supplied,(byte)0);
    }

    @Transactional
    void authorizeCase(String actor,UUID school,UUID caseId) {
        docs.authorizeStaff(actor,school,caseId);
    }

    @Transactional
    AdmissionContentAvailability available(String actor,UUID school,UUID caseId,UUID doc) {
        docs.authorizeStaff(actor,school,caseId);
        return query("""
            select d.state,(d.state='PENDING') as can_upload,
                (d.state='CLEAN' and exists(select 1 from admission_document_blob b where b.school_id=d.school_id
                    and b.document_id=d.id and b.object_version=d.object_version)) as can_download
            from admission_document d where d.school_id=:school and d.case_id=:case and d.id=:doc
            """,school,doc).param("case",caseId).query(AdmissionContentAvailability.class).optional()
            .orElseThrow(AdmissionContentService::notFound);
    }

    @Transactional
    void checkStaff(String actor,UUID school,UUID caseId,UUID doc) {
        docs.authorizeStaff(actor,school,caseId);
        state(school,caseId,doc,false);
    }

    @Transactional
    BasicDocumentReceipt put(String actor,UUID school,UUID caseId,UUID doc,String type,byte[] bytes) {
        docs.authorizeStaff(actor,school,caseId);
        if(bytes.length==0||bytes.length>LIMIT||!signature(type,bytes)) throw new ResponseStatusException(HttpStatus.UNSUPPORTED_MEDIA_TYPE);
        var state=state(school,caseId,doc,true);
        if(!state.state().equals("PENDING")) throw new ResponseStatusException(HttpStatus.CONFLICT);
        var version="pblob:"+UUID.randomUUID();
        var digest=sha256(bytes);
        byte[] nonce=new byte[12]; random.nextBytes(nonce);
        byte[] encrypted=crypt(Cipher.ENCRYPT_MODE,school,caseId,doc,version,digest,bytes.length,type,nonce,bytes);
        query("""
            insert into admission_document_blob(school_id,document_id,object_version,media_type,nonce,ciphertext)
            values(:school,:doc,:version,:type,:nonce,:ciphertext)
            """,school,doc).param("version",version).param("type",type).param("nonce",nonce).param("ciphertext",encrypted).update();
        query("""
            update admission_document set object_version=:version,sha256=:digest,size_bytes=:size,state='SCANNING'
            where school_id=:school and id=:doc
            """,school,doc).param("version",version).param("digest",digest).param("size",bytes.length).update();
        audit(actor,school,doc,"admissions.document.encrypted-bytes-bound");
        return new BasicDocumentReceipt(doc,"SCANNING");
    }

    @Transactional
    AdmissionDownloaded staffRead(String actor,UUID school,UUID caseId,UUID doc) {
        docs.authorizeStaff(actor,school,caseId);
        var row=query(blobSql()+" and d.case_id=:case and d.state='CLEAN'",school,doc).param("case",caseId)
            .query(AdmissionBlobRow.class).optional().orElseThrow(AdmissionContentService::notFound);
        return decode(school,doc,row);
    }

    @Transactional
    void staffStillClean(String actor,UUID school,UUID caseId,UUID doc,String version,String digest,long size) {
        docs.authorizeStaff(actor,school,caseId);
        // Order the final decision and audit against the document-only write
        // lock used by scan callbacks. No lock is kept during HTTP transfer.
        var state=state(school,caseId,doc," for share");
        docs.authorizeStaff(actor,school,caseId);
        if(!state.state().equals("CLEAN")||!version.equals(state.objectVersion())||
            !digest.equals(state.sha256())||state.sizeBytes()==null||state.sizeBytes()!=size) throw notFound();
        audit(actor,school,doc,"admissions.document.clean-download-requested");
    }

    @Transactional
    List<AdmissionScanQueueItem> queue(Jwt jwt,UUID school,int limit,UUID after) {
        docs.authorizeScanner(jwt);
        schools.scope(school);
        var sql=db.sql("""
            select d.id,d.object_key,d.object_version,d.sha256,d.size_bytes,b.media_type from admission_document d
            join admission_document_blob b on b.school_id=d.school_id and b.document_id=d.id and b.object_version=d.object_version
            join school s on s.id=d.school_id and s.active
            where d.school_id=:school and d.state='SCANNING'
            """+(after==null?"":" and d.id>:after")+" order by d.id limit :limit").param("school",school).param("limit",limit);
        if(after!=null) sql.param("after",after);
        return sql.query(AdmissionScanQueueItem.class).list();
    }

    @Transactional
    AdmissionDownloaded scan(Jwt jwt,UUID school,UUID doc,String version,String digest) {
        docs.authorizeScanner(jwt);
        schools.scope(school);
        var row=query(blobSql()+" and d.state='SCANNING' and d.object_version=:version and d.sha256=:digest",school,doc)
            .param("version",version).param("digest",digest).query(AdmissionBlobRow.class).optional().orElseThrow(AdmissionContentService::notFound);
        return decode(school,doc,row);
    }

    private AdmissionDownloaded decode(UUID school,UUID doc,AdmissionBlobRow row) {
        byte[] plaintext=crypt(Cipher.DECRYPT_MODE,school,row.caseId(),doc,row.objectVersion(),row.sha256(),
            row.sizeBytes(),row.mediaType(),row.nonce(),row.ciphertext());
        if(plaintext.length!=row.sizeBytes()||!row.sha256().equals(sha256(plaintext))||!signature(row.mediaType(),plaintext))
            throw AdmissionContent.unavailable();
        return new AdmissionDownloaded(row.objectVersion(),row.sha256(),row.sizeBytes(),row.mediaType(),plaintext);
    }

    private static String blobSql() {
        return """
            select d.case_id,d.object_version,d.sha256,d.size_bytes,b.media_type,b.nonce,b.ciphertext from admission_document d
            join admission_document_blob b on b.school_id=d.school_id and b.document_id=d.id and b.object_version=d.object_version
            join school s on s.id=d.school_id and s.active
            where d.school_id=:school and d.id=:doc
            """;
    }

    private AdmissionUploadState state(UUID school,UUID caseId,UUID doc,boolean lock) {
        return state(school,caseId,doc,lock?" for update":"");
    }
    private AdmissionUploadState state(UUID school,UUID caseId,UUID doc,String lock) {
        return query("select state,object_version,sha256,size_bytes from admission_document where school_id=:school and id=:doc and case_id=:case"+
            lock,school,doc).param("case",caseId).query(AdmissionUploadState.class).optional()
            .orElseThrow(AdmissionContentService::notFound);
    }

    private byte[] crypt(int mode,UUID school,UUID caseId,UUID doc,String version,String digest,long size,String mime,byte[] nonce,byte[] body) {
        try {
            var cipher=Cipher.getInstance("AES/GCM/NoPadding");
            cipher.init(mode,key,new GCMParameterSpec(128,nonce));
            cipher.updateAAD((school+"|"+caseId+"|"+doc+"|"+version+"|"+digest+"|"+size+"|"+mime).getBytes(StandardCharsets.UTF_8));
            return cipher.doFinal(body);
        } catch(GeneralSecurityException failure) { throw AdmissionContent.unavailable(); }
    }

    private static String sha256(byte[] bytes) {
        try {return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(bytes));}
        catch(GeneralSecurityException impossible) {throw new IllegalStateException("SHA-256 is unavailable");}
    }

    static boolean supported(String type) {
        return type!=null&&switch(type) {case "application/pdf","image/png","image/jpeg" -> true; default -> false;};
    }

    private static boolean signature(String type,byte[] bytes) {
        if(type==null) return false;
        return switch(type) {
            case "application/pdf" -> prefix(bytes,0x25,0x50,0x44,0x46,0x2d);
            case "image/png" -> prefix(bytes,0x89,0x50,0x4e,0x47,0x0d,0x0a,0x1a,0x0a);
            case "image/jpeg" -> prefix(bytes,0xff,0xd8,0xff);
            default -> false;
        };
    }
    private static boolean prefix(byte[] bytes,int... signature) {
        if(bytes.length<signature.length) return false;
        for(int i=0;i<signature.length;i++) if((bytes[i]&255)!=signature[i]) return false;
        return true;
    }

    private JdbcClient.StatementSpec query(String sql,UUID school,UUID doc) {
        return db.sql(sql).param("school",school).param("doc",doc);
    }

    private void audit(String actor,UUID school,UUID doc,String action) {
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id)
            values(:audit,:school,:actor,:action,:doc)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor).param("action",action).param("doc",doc).update();
    }
    private static ResponseStatusException notFound() { return new ResponseStatusException(HttpStatus.NOT_FOUND); }
}
