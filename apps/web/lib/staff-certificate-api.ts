import 'server-only';
import {z} from 'zod';
import {response} from './api';
import {schoolIdSchema} from './contracts';
import {hasBareNoStore} from './private-response-cache';
import {CERT_PAGE,CERT_TRANSITIONS,certActionCapabilities,certCapability,certScope,sameCertificateSnapshot,staffCertificate,
  type certDraftInput,type CertificateOperation,type CertificateScope,type StaffCertificate} from './staff-certificate-contracts';

const root=(raw:CertificateScope)=>{
  const {schoolId,studentId}=certScope.parse(raw);
  return '/api/v1/schools/'+schoolId+'/students/'+studentId+'/certificates';
};
const item=(scope:CertificateScope,id:string)=>root(scope)+'/'+schoolIdSchema.parse(id);
export async function staffCertificateCapability(token:string,scope:CertificateScope){
  return certCapability.parse(await(await response(root(scope)+'/capabilities',token)).json());
}
export async function listStaffCertificates(token:string,scope:CertificateScope,after?:string){
  const query=new URLSearchParams({limit:String(CERT_PAGE+1),...(after?{after:schoolIdSchema.parse(after)}:{})});
  const rows=z.array(staffCertificate).max(CERT_PAGE+1).parse(await(await response(root(scope)+'?'+query,token)).json());
  if(rows.some((row,index)=>row.id<=(index?rows[index-1].id:after??'')))throw new Error('Unexpected certificate order');
  return rows;
}
async function readStaffCertificate(token:string,scope:CertificateScope,id:string){
  const result=await response(item(scope,id),token);
  const row=staffCertificate.parse(await result.json());
  if(row.id!==id)throw new Error('Unexpected certificate identity');
  return {row,complete:result.status===200&&!result.headers.has('content-range')};
}
export async function exactStaffCertificate(token:string,scope:CertificateScope,id:string){
  return (await readStaffCertificate(token,scope,id)).row;
}
export async function exactStaffCertificateView(token:string,scope:CertificateScope,id:string){
  const {row,complete}=await readStaffCertificate(token,scope,id);
  if(row.state==='WITHDRAWN'&&!complete)throw new Error('Unconfirmed terminal certificate record');
  return row;
}
export async function staffCertificateActions(token:string,scope:CertificateScope,id:string){
  return certActionCapabilities.parse(await(await response(item(scope,id)+'/actions',token)).json());
}
export async function newCertificateDraft(token:string,scope:CertificateScope,input:z.output<typeof certDraftInput>){
  const result=await response(root(scope),token,input,'POST');
  // A write may have committed without a complete private receipt. Do not infer success.
  const media=result.headers.get('content-type')?.split(';',1)[0]?.trim().toLowerCase();
  if(result.status!==201||result.headers.has('content-range')||media!=='application/json'||
    !hasBareNoStore(result.headers.get('cache-control'))){
    void result.body?.cancel().catch(()=>{});
    throw new Error('Certificate draft not confirmed');
  }
  const row=staffCertificate.parse(await result.json());
  if(row.reference!==input.reference||row.state!=='DRAFT'||row.revision!==0)
    throw new Error('Certificate draft not confirmed');
  return row;
}
export async function changeStaffCertificate(token:string,scope:CertificateScope,before:StaffCertificate,operation:CertificateOperation){
  const result=await response(item(scope,before.id)+'/'+operation,token,{expectedRevision:before.revision},'PUT');
  // The write may have committed, but a partial receipt does not confirm it.
  const media=result.headers.get('content-type')?.split(';',1)[0]?.trim().toLowerCase();
  if(result.status!==200||result.headers.has('content-range')||media!=='application/json'){
    void result.body?.cancel().catch(()=>{});
    throw new Error('Exact certificate transition not confirmed');
  }
  const row=staffCertificate.parse(await result.json());
  if(row.id!==before.id||row.reference!==before.reference||row.state!==CERT_TRANSITIONS[operation].to||
    row.revision!==before.revision+1||!sameCertificateSnapshot(row,before)||(operation!=='release'&&row.issuedOn!==before.issuedOn))
    throw new Error('Exact certificate transition not confirmed');
  return row;
}
