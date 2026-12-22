package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.nio.charset.StandardCharsets;
import java.sql.Connection;
import java.sql.DriverManager;
import java.util.Base64;
import java.util.List;
import java.util.Map;
import java.util.UUID;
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
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import static org.assertj.core.api.Assertions.*;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest(properties={"eduverse.admissions-test-blob-store=true",
    "EDU_DOCUMENT_INGEST_SUBJECTS=custody-synth-ingest","EDU_DOCUMENT_SCANNER_SUBJECTS=custody-synth-scanner"})
@AutoConfigureMockMvc
@Import(AdmissionDocumentCustodyTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class AdmissionDocumentCustodyTest {
    private static final UUID CEDAR=id(1), PIPELINE=id(2), CASE=id(3), ROLE=id(4), REGISTER_CASE=id(5);
    private static final String ROOT="/api/v1/schools/"+CEDAR+"/admission-cases/"+CASE,
        REGISTER_ROOT="/api/v1/schools/"+CEDAR+"/admission-cases/"+REGISTER_CASE,
        INTERNAL="/api/v1/internal/schools/"+CEDAR+"/admission-documents/";
    private static final String STAFF="custody-synth-staff", SCAN="custody-synth-scanner", INGEST="custody-synth-ingest",
        SCAN_ROLE="eduverse-document-scanner", INGEST_ROLE="eduverse-document-ingest";
    private static final byte[] SAMPLE="%PDF-1.7\nFictional synthetic custody bytes only.\n".getBytes(StandardCharsets.US_ASCII);
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt { @Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic identities");};} }
    @DynamicPropertySource static void secret(DynamicPropertyRegistry registry){
        byte[] value=new byte[32];new java.security.SecureRandom().nextBytes(value);
        String base64=Base64.getEncoder().encodeToString(value);java.util.Arrays.fill(value,(byte)0);
        registry.add("EDU_ADMISSIONS_TEST_BLOB_KEY",()->base64);
    }
    @BeforeAll
    void seed()throws Exception {
        try(var c=db();var s=c.createStatement()){
            s.execute("insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values ('"+
                CEDAR+"','synthetic-document-custody','Synthetic school','#123456','Asia/Kolkata','en-IN',false)");
            s.execute("insert into school_membership(school_id,subject) values ('"+CEDAR+"','"+STAFF+"')");
            s.execute("insert into school_role(school_id,id,label) values ('"+CEDAR+"','"+ROLE+"','Synthetic custody staff')");
            s.execute("insert into membership_role values ('"+CEDAR+"','"+STAFF+"','"+ROLE+"')");
            s.execute("insert into role_permission values ('"+CEDAR+"','"+ROLE+"','admissions.read'),('"+CEDAR+"','"+ROLE+"','admissions.documents.manage')");
            s.execute("insert into admission_pipeline(school_id,id,label) values ('"+CEDAR+"','"+PIPELINE+"','Synthetic custody')");
            s.execute("insert into admission_stage(school_id,pipeline_id,stage_key,label,entry_point,outcome,sort_order) values ('"+CEDAR+
                "','"+PIPELINE+"','open','Open',true,'OPEN',0)");
            s.execute("insert into admission_case(school_id,id,pipeline_id,reference,applicant_name,stage_key) values ('"+CEDAR+"','"+CASE+
                "','"+PIPELINE+"','SYNTH-CUSTODY','Synthetic fictional applicant','open'),('"+CEDAR+
                "','"+REGISTER_CASE+"','"+PIPELINE+"','SYNTH-CUSTODY-REGISTER','Synthetic register applicant','open')");
        }
    }

    @Test
    void preBindFailsWithoutStateVerdictOrAuditAndLegacyRowsCannotPromoteBinding()throws Exception {
        var intent=intent("Synthetic legacy recovery");
        String doc=intent.get("id").asText(),key=intent.get("objectKey").asText(),version="synthetic-version-v1",digest="a".repeat(64);
        var before=auditCount(doc);
        var event=verdict("early-exact",key,version,digest,"CLEAN");
        for(int attempt=0;attempt<2;attempt++)callback(doc,event).andExpect(status().isConflict());
        assertThat(verdictCount(doc)).isZero();
        assertThat(auditCount(doc)).isEqualTo(before);
        assertThat(state(doc)).isEqualTo("PENDING");
        // Simulate an old stored early event from before the ordering guard.
        execute("""
            insert into admission_document_verdict(school_id,document_id,event_id,object_version,sha256,verdict)
            values('%s','%s','early-exact','%s','%s','CLEAN')
            """.formatted(CEDAR,doc,version,digest));
        String stored="""
            {"objectKey":"%s","objectVersion":"%s","sha256":"%s","sizeBytes":12}
            """.formatted(key,version,digest);
        mvc.perform(put(INTERNAL+doc+"/object").with(machine(INGEST,INGEST_ROLE)).contentType(MediaType.APPLICATION_JSON).content(stored))
            .andExpect(status().isNoContent());
        assertThat(state(doc)).isEqualTo("SCANNING");
        callback(doc,event.replace(digest,"b".repeat(64))).andExpect(status().isConflict());
        assertThat(auditCount(doc)).isEqualTo(before+1);
        callback(doc,event).andExpect(status().isNoContent()); // now an authorized, exact post-bind retry
        assertThat(verdictCount(doc)).isOne();
        assertThat(state(doc)).isEqualTo("CLEAN");
        callback(doc,event).andExpect(status().isNoContent());
        assertThat(auditCount(doc)).isEqualTo(before+2);
        callback(doc,verdict("quarantine",key,version,digest,"UNSUPPORTED")).andExpect(status().isNoContent());
        callback(doc,verdict("later-clean",key,version,digest,"CLEAN")).andExpect(status().isNoContent());
        assertThat(state(doc)).isEqualTo("QUARANTINED");
    }

    @Test
    void queuedQuarantineAndRevokedStaffCannotFinishAuthorizationOrAuditDownload()throws Exception{
        var clean=putAndClean("Synthetic ordering fixture");
        String path=contentRoute(clean.doc());
        mvc.perform(get(path).with(jwt().jwt(j->j.subject(STAFF)))).andExpect(status().isOk()).andExpect(content().bytes(SAMPLE));
        assertThat(downloads(clean.doc())).isOne();
        try(var workers=Executors.newFixedThreadPool(2);var blocker=locked(clean.doc())){
            var scanner=workers.submit(()->callback(clean.doc(),verdict("queued-quarantine",clean.key(),clean.version(),clean.digest(),"FAILED"))
                .andReturn().getResponse().getStatus());
            awaitDocumentLock("for update");
            var reader=workers.submit(()->downloadStatus(clean.doc()));
            awaitDocumentLock("for share");
            blocker.commit();
            assertThat(scanner.get(10,TimeUnit.SECONDS)).isEqualTo(204);
            assertThat(reader.get(10,TimeUnit.SECONDS)).isEqualTo(404);
        }
        assertThat(state(clean.doc())).isEqualTo("QUARANTINED");
        assertThat(downloads(clean.doc())).isOne();

        var second=putAndClean("Synthetic permission revocation fixture");
        try(var worker=Executors.newSingleThreadExecutor();var blocker=locked(second.doc())){
            var reader=worker.submit(()->downloadStatus(second.doc()));
            awaitDocumentLock("for share"); // initial decrypt + permission succeeded; final proof is waiting
            execute("delete from role_permission where school_id='"+CEDAR+"' and role_id='"+ROLE+"' and permission='admissions.documents.manage'");
            blocker.commit();
            assertThat(reader.get(10,TimeUnit.SECONDS)).isEqualTo(403);
        } finally{
            execute("insert into role_permission values ('"+CEDAR+"','"+ROLE+"','admissions.documents.manage') on conflict do nothing");
        }
        assertThat(state(second.doc())).isEqualTo("CLEAN");
        assertThat(downloads(second.doc())).isZero();
    }

    @Test
    void exactCaseRegisterKeepsMinimalCursorRowsAcrossQuarantineWithoutChangingEvidence()throws Exception{
        String changingLabel="Synthetic changing custody state", pendingLabel="Synthetic independent pending row";
        var document=putAndClean(REGISTER_ROOT,changingLabel);
        String peer=intent(REGISTER_ROOT,pendingLabel).path("id").asText();
        String outside=intent("Synthetic different case row").path("id").asText();
        var baseline=List.of(custodyEvidence(document.doc()),custodyEvidence(peer),custodyEvidence(outside));

        assertExactRegisterPages(document.doc(),changingLabel,"CLEAN",peer,pendingLabel,outside);
        assertThat(List.of(custodyEvidence(document.doc()),custodyEvidence(peer),custodyEvidence(outside))).isEqualTo(baseline);

        callback(document.doc(),verdict("custody-register-quarantine",document.key(),document.version(),document.digest(),"FAILED"))
            .andExpect(status().isNoContent());
        var quarantined=List.of(custodyEvidence(document.doc()),custodyEvidence(peer),custodyEvidence(outside));
        assertThat(quarantined).containsExactly(
            new CustodyEvidence(baseline.getFirst().audit()+1,baseline.getFirst().verdicts()+1,0),
            baseline.get(1),baseline.get(2));
        assertExactRegisterPages(document.doc(),changingLabel,"QUARANTINED",peer,pendingLabel,outside);
        assertThat(List.of(custodyEvidence(document.doc()),custodyEvidence(peer),custodyEvidence(outside))).isEqualTo(quarantined);
    }

    @Test
    void exactRecordedCustodyEvidenceDistinguishesBoundVerdictsWithoutExposingOrMutatingContent()throws Exception{
        var pending=intent("Synthetic private evidence label");
        String doc=pending.path("id").asText(),key=pending.path("objectKey").asText();
        String version="synthetic-evidence-version",digest="c".repeat(64);
        assertCustodyEvidence(ROOT,doc,"PENDING","UNBOUND","NOT_BOUND","NO_LOCAL_RECORD");
        execute("""
            insert into admission_document_verdict(school_id,document_id,event_id,object_version,sha256,verdict)
            values('%s','%s','legacy-evidence','%s','%s','CLEAN')
            """.formatted(CEDAR,doc,version,digest));
        assertCustodyEvidence(ROOT,doc,"PENDING","UNBOUND","NOT_BOUND","NO_LOCAL_RECORD");
        mvc.perform(put(INTERNAL+doc+"/object").with(machine(INGEST,INGEST_ROLE)).contentType(MediaType.APPLICATION_JSON)
            .content("""
                {"objectKey":"%s","objectVersion":"%s","sha256":"%s","sizeBytes":12}
                """.formatted(key,version,digest))).andExpect(status().isNoContent());
        assertCustodyEvidence(ROOT,doc,"SCANNING","RECORDED","CLEAN_ONLY","NO_LOCAL_RECORD");
        // A legacy verdict for different bytes is not evidence for the exact
        // current binding, even if the old verdict was non-clean.
        execute("""
            insert into admission_document_verdict(school_id,document_id,event_id,object_version,sha256,verdict)
            values('%s','%s','legacy-other-bytes','%s','%s','FAILED')
            """.formatted(CEDAR,doc,version,"d".repeat(64)));
        assertCustodyEvidence(ROOT,doc,"SCANNING","RECORDED","CLEAN_ONLY","NO_LOCAL_RECORD");
        callback(doc,verdict("legacy-evidence",key,version,digest,"CLEAN")).andExpect(status().isNoContent());
        assertCustodyEvidence(ROOT,doc,"CLEAN","RECORDED","CLEAN_ONLY","NO_LOCAL_RECORD");
        callback(doc,verdict("later-unsafe-evidence",key,version,digest,"FAILED")).andExpect(status().isNoContent());
        assertCustodyEvidence(ROOT,doc,"QUARANTINED","RECORDED","NON_CLEAN_PRESENT","NO_LOCAL_RECORD");

        var newlyBound=intent("Synthetic no verdict");
        String newDoc=newlyBound.path("id").asText();
        mvc.perform(put(INTERNAL+newDoc+"/object").with(machine(INGEST,INGEST_ROLE)).contentType(MediaType.APPLICATION_JSON)
            .content("""
                {"objectKey":"%s","objectVersion":"synthetic-no-verdict","sha256":"%s","sizeBytes":12}
                """.formatted(newlyBound.path("objectKey").asText(),"e".repeat(64)))).andExpect(status().isNoContent());
        assertCustodyEvidence(ROOT,newDoc,"SCANNING","RECORDED","NO_MATCHING_VERDICT","NO_LOCAL_RECORD");

        var local=putAndClean("Synthetic encrypted metadata");
        assertCustodyEvidence(ROOT,local.doc(),"CLEAN","RECORDED","CLEAN_ONLY","MATCHING_VERSION");
        // Owner-only disposable mismatch, not a runtime content update:
        // no decryption/delivery is attempted by the metadata view.
        execute("update admission_document_blob set object_version='pblob:"+id(80)+"' where school_id='"+CEDAR+"' and document_id='"+local.doc()+"'");
        try{
            assertCustodyEvidence(ROOT,local.doc(),"CLEAN","RECORDED","CLEAN_ONLY","OTHER_VERSION");
        }finally{
            execute("update admission_document_blob set object_version='"+local.version()+"' where school_id='"+CEDAR+"' and document_id='"+local.doc()+"'");
        }
        callback(local.doc(),verdict("local-unsafe-evidence",local.key(),local.version(),local.digest(),"MALICIOUS")).andExpect(status().isNoContent());
        assertCustodyEvidence(ROOT,local.doc(),"QUARANTINED","RECORDED","NON_CLEAN_PRESENT","MATCHING_VERSION");

        String path=ROOT+"/documents/"+doc+"/custody-evidence";
        var before=evidenceFingerprint(doc);
        mvc.perform(get(path)).andExpect(status().isUnauthorized());
        mvc.perform(get(path).with(machine(SCAN,SCAN_ROLE))).andExpect(status().isForbidden());
        mvc.perform(get(REGISTER_ROOT+"/documents/"+doc+"/custody-evidence").with(jwt().jwt(j->j.subject(STAFF))))
            .andExpect(status().isNotFound());
        mvc.perform(get(path.replace(CEDAR.toString(),id(90).toString())).with(jwt().jwt(j->j.subject(STAFF))))
            .andExpect(status().isForbidden());
        mvc.perform(get(path).param("unexpected","true").with(jwt().jwt(j->j.subject(STAFF))))
            .andExpect(status().isBadRequest());
        mvc.perform(get(ROOT+"/documents/00000000-0000-0000-0000-000000000000/custody-evidence")
            .with(jwt().jwt(j->j.subject(STAFF)))).andExpect(status().isBadRequest());
        execute("delete from role_permission where school_id='"+CEDAR+"' and role_id='"+ROLE+"' and permission='admissions.documents.manage'");
        try{
            mvc.perform(get(path).with(jwt().jwt(j->j.subject(STAFF)))).andExpect(status().isForbidden())
                .andExpect(jsonPath("$.recordedState").doesNotExist());
        }finally{
            execute("insert into role_permission values ('"+CEDAR+"','"+ROLE+"','admissions.documents.manage')");
        }
        assertThat(evidenceFingerprint(doc)).isEqualTo(before);
    }

    private void assertCustodyEvidence(String root,String doc,String state,String binding,String verdict,String synthetic)throws Exception{
        var before=evidenceFingerprint(doc);
        var response=mvc.perform(get(root+"/documents/"+doc+"/custody-evidence").with(jwt().jwt(j->j.subject(STAFF))))
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(header().doesNotExist("Content-Disposition"));
        var actual=parse(response);
        assertThat(actual).isEqualTo(json.createObjectNode().put("recordedState",state).put("bindingEvidence",binding)
            .put("matchingVerdictEvidence",verdict).put("syntheticMetadataEvidence",synthetic));
        assertThat(evidenceFingerprint(doc)).isEqualTo(before);
    }

    private static List<String> evidenceFingerprint(String doc)throws Exception{
        try(var c=db();var p=c.prepareStatement("""
            select (select md5(to_jsonb(d)::text) from admission_document d where d.school_id=? and d.id=?),
                (select coalesce(md5(string_agg(to_jsonb(v)::text,'|' order by event_id)),'-')
                    from admission_document_verdict v where v.school_id=? and v.document_id=?),
                (select coalesce(md5(string_agg(to_jsonb(b)::text,'|' order by document_id)),'-')
                    from admission_document_blob b where b.school_id=? and b.document_id=?),
                (select coalesce(md5(string_agg(to_jsonb(a)::text,'|' order by id)),'-')
                    from audit_event a where a.school_id=? and a.resource_id=?)
            """)){
            for(int i=1;i<=7;i+=2){p.setObject(i,CEDAR);p.setObject(i+1,UUID.fromString(doc));}
            try(var rows=p.executeQuery()){
                if(!rows.next())throw new AssertionError("Missing synthetic evidence fingerprint");
                return List.of(rows.getString(1),rows.getString(2),rows.getString(3),rows.getString(4));
            }
        }
    }

    private void assertExactRegisterPages(String document,String label,String state,String peer,String peerLabel,
            String outside)throws Exception{
        var changed=json.createObjectNode().put("id",document).put("label",label).put("state",state);
        var pending=json.createObjectNode().put("id",peer).put("label",peerLabel).put("state","PENDING");
        var sorted=document.compareTo(peer)<0?List.of(changed,pending):List.of(pending,changed);
        String cursor=sorted.getFirst().path("id").asText();
        assertThat(registerPage(null)).isEqualTo(json.createArrayNode().add(sorted.getFirst()));
        assertThat(registerPage(cursor)).isEqualTo(json.createArrayNode().add(sorted.getLast()));
        assertThat(registerPage(sorted.getLast().path("id").asText())).isEqualTo(json.createArrayNode());

        // Verify the control really lives in the other authorized case without disclosing custody metadata.
        var other=parse(mvc.perform(get(ROOT+"/documents").with(jwt().jwt(j->j.subject(STAFF))))
            .andExpect(status().isOk()).andExpect(header().doesNotExist("Content-Disposition")));
        var outsideRow=json.createObjectNode().put("id",outside).put("label","Synthetic different case row").put("state","PENDING");
        assertThat(other.findValuesAsText("id")).doesNotContain(document,peer).contains(outside);
        assertThat(java.util.stream.StreamSupport.stream(other.spliterator(),false).anyMatch(outsideRow::equals)).isTrue();
    }

    private JsonNode registerPage(String after)throws Exception{
        var request=get(REGISTER_ROOT+"/documents").param("limit","1");
        if(after!=null)request.param("after",after);
        return parse(mvc.perform(request.with(jwt().jwt(j->j.subject(STAFF))))
            .andExpect(status().isOk()).andExpect(header().doesNotExist("Content-Disposition")));
    }

    private record CustodyEvidence(long audit,long verdicts,long downloads){}
    private static CustodyEvidence custodyEvidence(String doc)throws Exception {
        return new CustodyEvidence(auditCount(doc),verdictCount(doc),downloads(doc));
    }

    private CleanFixture putAndClean(String label)throws Exception {
        return putAndClean(ROOT,label);
    }

    private CleanFixture putAndClean(String caseRoot,String label)throws Exception {
        var object=intent(caseRoot,label);String doc=object.get("id").asText();
        mvc.perform(put(caseRoot+"/documents/"+doc+"/content").with(jwt().jwt(j->j.subject(STAFF)))
            .contentType(MediaType.APPLICATION_PDF).content(SAMPLE))
            .andExpect(status().isCreated());
        String find="/api/v1/internal/schools/"+CEDAR+"/admission-document-scan-queue";
        var queue=parse(mvc.perform(get(find).with(machine(SCAN,SCAN_ROLE))).andExpect(status().isOk()));
        for(var row:queue)if(row.get("id").asText().equals(doc)) {
            var fixture=new CleanFixture(doc,row.get("objectKey").asText(),row.get("objectVersion").asText(),row.get("sha256").asText());
            callback(doc,verdict("exact-clean",fixture.key(),fixture.version(),fixture.digest(),"CLEAN")).andExpect(status().isNoContent());
            return fixture;
        }
        throw new AssertionError("Exact synthetic document not queued");
    }
    private JsonNode intent(String label)throws Exception{
        return intent(ROOT,label);
    }

    private JsonNode intent(String caseRoot,String label)throws Exception{
        return parse(mvc.perform(post(caseRoot+"/document-intents").with(jwt().jwt(j->j.subject(STAFF))).contentType(MediaType.APPLICATION_JSON)
            .content("{\"label\":\""+label+"\"}")).andExpect(status().isCreated()));
    }
    private static String contentRoute(String doc){return ROOT+"/documents/"+doc+"/content";}
    private int downloadStatus(String doc)throws Exception{
        var response=mvc.perform(get(contentRoute(doc)).with(jwt().jwt(j->j.subject(STAFF)))).andReturn().getResponse();
        assertThat(response.getContentAsString()).doesNotContain(new String(SAMPLE,StandardCharsets.US_ASCII));
        return response.getStatus();
    }
    private ResultActions callback(String doc,String value)throws Exception{
        return mvc.perform(post(INTERNAL+doc+"/scan-results").with(machine(SCAN,SCAN_ROLE)).contentType(MediaType.APPLICATION_JSON).content(value));
    }
    private static String verdict(String event,String key,String version,String digest,String state) {
        return "{\"eventId\":\""+event+"\",\"objectKey\":\""+key+"\",\"objectVersion\":\""+version+"\",\"sha256\":\""+digest+
            "\",\"verdict\":\""+state+"\"}";
    }
    private static org.springframework.test.web.servlet.request.RequestPostProcessor machine(String subject,String role){
        return jwt().jwt(j->j.subject(subject).claim("realm_access",Map.of("roles",List.of(role))));
    }
    private JsonNode parse(ResultActions r)throws Exception{return json.readTree(r.andReturn().getResponse().getContentAsString());}
    private static UUID id(long n){return new UUID(0xa760000000004000L,0x8000000000000000L+n);}
    private static Connection db()throws Exception {
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static void execute(String sql)throws Exception{try(var c=db();var s=c.createStatement()){s.executeUpdate(sql);}}
    private static Connection locked(String doc)throws Exception{
        var c=db();c.setAutoCommit(false);
        try(var s=c.createStatement();var r=s.executeQuery("select id from admission_document where school_id='"+CEDAR+"' and id='"+doc+"' for update")){
            if(!r.next())throw new AssertionError("Missing exact document for custody lock");
            return c;
        }catch(Exception|Error ex){c.close();throw ex;}
    }
    private static void awaitDocumentLock(String clause)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(8);
        while(System.nanoTime()<deadline){
            try(var c=db();var s=c.prepareStatement("""
                select exists(select 1 from pg_stat_activity where datname=current_database() and usename='edu_app'
                    and wait_event_type='Lock' and query ilike '%from admission_document%'
                    and lower(query) like ?)
                """)){
                s.setString(1,"%"+clause+"%");
                try(var r=s.executeQuery()){if(r.next()&&r.getBoolean(1))return;}
            }
            Thread.sleep(15);
        }
        throw new AssertionError("Matching document lock did not wait: "+clause);
    }
    private static String state(String doc)throws Exception{
        try(var c=db();var s=c.createStatement();var r=s.executeQuery("select state from admission_document where school_id='"+CEDAR+"' and id='"+doc+"'")){
            if(!r.next())throw new AssertionError("Document absent");return r.getString(1);
        }
    }
    private static long downloads(String doc)throws Exception{
        return count("select count(*) from audit_event where school_id='"+CEDAR+"' and resource_id='"+doc+"' and action='admissions.document.clean-download-requested'");
    }
    private static long auditCount(String doc)throws Exception{
        return count("select count(*) from audit_event where school_id='"+CEDAR+"' and resource_id='"+doc+"'");
    }
    private static long verdictCount(String doc)throws Exception{
        return count("select count(*) from admission_document_verdict where school_id='"+CEDAR+"' and document_id='"+doc+"'");
    }
    private static long count(String q)throws Exception{
        try(var c=db();var s=c.createStatement();var r=s.executeQuery(q)){
            if(!r.next())throw new AssertionError("Count absent");return r.getLong(1);
        }
    }
    record CleanFixture(String doc,String key,String version,String digest) {}
}
