package com.eduverse;

import java.sql.Connection;
import java.sql.DriverManager;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Import;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.test.web.servlet.MockMvc;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest(properties={"eduverse.admissions-test-blob-store=false"})
@AutoConfigureMockMvc
@Import(AdmissionDocumentEvidenceDisabledTest.SyntheticJwt.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class AdmissionDocumentEvidenceDisabledTest {
    private static final UUID A=id(1),B=id(2),ROLE=id(3),PIPELINE=id(4),CASE=id(5),DOC=id(6);
    private static final String STAFF="synthetic-private-custody-evidence",VERSION="synthetic-recorded-version";
    @Autowired MockMvc mvc;
    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic injected principal only");};}
    }

    @Test void providerOffEvidenceDoesNotReportStoredBlobPresenceAndKeepsSameIdsTenantScoped()throws Exception{
        try(var db=owner()){
            db.setAutoCommit(false);
            seed(db,A,true);seed(db,B,false);
            db.commit();
        }
        var actor=jwt().jwt(j->j.subject(STAFF));
        mvc.perform(get(path(A)+"/custody-evidence").with(actor))
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.length()").value(4))
            .andExpect(jsonPath("$.recordedState").value("CLEAN"))
            .andExpect(jsonPath("$.bindingEvidence").value("RECORDED"))
            .andExpect(jsonPath("$.matchingVerdictEvidence").value("CLEAN_ONLY"))
            .andExpect(jsonPath("$.syntheticMetadataEvidence").value("NOT_INSPECTED"));
        mvc.perform(get(path(B)+"/custody-evidence").with(actor))
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.length()").value(4))
            .andExpect(jsonPath("$.recordedState").value("SCANNING"))
            .andExpect(jsonPath("$.bindingEvidence").value("RECORDED"))
            .andExpect(jsonPath("$.matchingVerdictEvidence").value("NO_MATCHING_VERDICT"))
            .andExpect(jsonPath("$.syntheticMetadataEvidence").value("NOT_INSPECTED"));
        // A metadata read does not activate the separately disabled byte route.
        mvc.perform(get(path(A)+"/content").with(actor)).andExpect(status().isNotFound());
        try(var db=owner();var p=db.prepareStatement("""
            select (select count(*) from admission_document_blob where school_id in (?,?)),
                (select count(*) from admission_document_verdict where school_id in (?,?)),
                (select count(*) from audit_event where school_id in (?,?))
            """)){
            for(int i=1;i<6;i+=2){p.setObject(i,A);p.setObject(i+1,B);}
            try(var rows=p.executeQuery()){
                assertThat(rows.next()).isTrue();
                assertThat(rows.getLong(1)).isEqualTo(2);
                assertThat(rows.getLong(2)).isEqualTo(2);
                assertThat(rows.getLong(3)).isZero();
            }
        }
    }

    private static void seed(Connection db,UUID school,boolean clean)throws Exception{
        execute(db,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic evidence school','#123456','UTC','en-IN',false)",
            school,"synthetic-evidence-off-"+school.toString().substring(34));
        execute(db,"insert into school_membership(school_id,subject) values (?,?)",school,STAFF);
        execute(db,"insert into school_role(school_id,id,label) values (?,?,'Synthetic evidence staff')",school,ROLE);
        execute(db,"insert into membership_role values (?,?,?)",school,STAFF,ROLE);
        execute(db,"insert into role_permission values (?,?,'admissions.read'),(?,?,'admissions.documents.manage')",school,ROLE,school,ROLE);
        execute(db,"insert into admission_pipeline(school_id,id,label) values (?,?,'Synthetic pipeline')",school,PIPELINE);
        execute(db,"insert into admission_stage(school_id,pipeline_id,stage_key,label,entry_point,outcome,sort_order) values (?,?,'open','Open',true,'OPEN',0)",school,PIPELINE);
        execute(db,"insert into admission_case(school_id,id,pipeline_id,reference,applicant_name,stage_key) values (?,?,?,'SYNTH','Synthetic applicant','open')",school,CASE,PIPELINE);
        execute(db,"""
            insert into admission_document(school_id,case_id,id,label,object_key,object_version,sha256,size_bytes,state)
            values (?,?,?,'Synthetic document',?,?,?,1,?)
            """,school,CASE,DOC,"staging/"+school,VERSION,"a".repeat(64),clean?"CLEAN":"SCANNING");
        execute(db,"""
            insert into admission_document_verdict(school_id,document_id,event_id,object_version,sha256,verdict)
            values (?,?,'synthetic-observation',?,?,'CLEAN')
            """,school,DOC,VERSION,(clean?"a":"b").repeat(64));
        // Inert arbitrary synthetic cipher-shaped bytes, never decrypted. The
        // provider-off observation cannot inspect or disclose even metadata.
        execute(db,"""
            insert into admission_document_blob(school_id,document_id,object_version,media_type,nonce,ciphertext)
            values (?,?,?,'application/pdf',decode(repeat('00',12),'hex'),decode(repeat('00',17),'hex'))
            """,school,DOC,clean?VERSION:"synthetic-other-version");
    }

    private static String path(UUID school){
        return "/api/v1/schools/"+school+"/admission-cases/"+CASE+"/documents/"+DOC;
    }
    private static UUID id(int n){return new UUID(0xa127aabb00004000L,0x8000000000000000L+n);}
    private static Connection owner()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static void execute(Connection db,String sql,Object...values)throws Exception{
        try(var p=db.prepareStatement(sql)){
            for(int i=0;i<values.length;i++)p.setObject(i+1,values[i]);
            p.execute();
        }
    }
}
