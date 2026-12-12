import 'server-only';

import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {admissionCaseSchema,admissionEnrollment,admissionReturnScope} from './admission-contracts';
import {response} from './api';
import {hasBareNoStore} from './private-response-cache';
import {CERT_GRANTS,CERT_PAGE,certCapability,certificateGrants,staffCertificate} from './staff-certificate-contracts';
import {STUDENT_READ,studentRecordSchema} from './student-record-contracts';

const id=z.uuid().refine(value=>value===value.toLowerCase());
const selection=z.string().min(30).max(1800);
export const admissionCertificateQuery=z.strictObject({selection});
const scopeSchema=z.strictObject({
  school:id,student:id,pipeline:id,source:admissionReturnScope,
  revision:z.number().int().nonnegative().max(Number.MAX_SAFE_INTEGER),
  enrolledAt:admissionEnrollment.shape.enrolledAt,after:id.optional(),
});
export type AdmissionCertificateScope=z.output<typeof scopeSchema>;
const claims=z.object({binding:z.string().regex(/^[0-9a-f]{64}$/),scope:scopeSchema});
const issuer='eduverse-web',audience='eduverse-admission-bonafide-review-v1',ttl='8m';
const hash=(value:string)=>createHash('sha256').update(value).digest('hex');
const base=(school:string)=>'/api/v1/schools/'+id.parse(school);
const student=(scope:AdmissionCertificateScope)=>base(scope.school)+'/students/'+scope.student;

export function canReviewAdmissionCertificates(grants:readonly string[]){
  return grants.includes('admissions.read')&&grants.includes(STUDENT_READ)&&CERT_GRANTS.some(grant=>grants.includes(grant));
}
export function admissionCertificateReviewPath(school:string,caseId:string,ticket:string){
  return '/workspace/'+id.parse(school)+'/admissions/'+id.parse(caseId)+'/certificates?'+
    new URLSearchParams({selection:selection.parse(ticket)});
}
export async function sealAdmissionCertificateReview(key:Uint8Array,token:string,scope:AdmissionCertificateScope){
  return new EncryptJWT(claims.parse({binding:hash(token),scope})).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime(ttl).encrypt(key);
}
export async function openAdmissionCertificateReview(key:Uint8Array,token:string,school:string,caseId:string,value:string){
  try{
    const {payload}=await jwtDecrypt(selection.parse(value),key,{issuer,audience,keyManagementAlgorithms:['dir'],
      contentEncryptionAlgorithms:['A256GCM'],requiredClaims:['iat','exp'],maxTokenAge:ttl});
    const decoded=claims.parse(payload);
    return decoded.binding===hash(token)&&decoded.scope.school===school&&decoded.scope.source.caseId===caseId?decoded.scope:null;
  }catch{return null;}
}

export class IncompleteAdmissionCertificateEvidence extends Error {}
async function complete<T>(path:string,token:string,schema:z.ZodType<T>,privateResponse=false):Promise<T>{
  const reply=await response(path,token);
  const media=reply.headers.get('Content-Type');
  // All these private requests already bypass caches at the shared API
  // boundary; certificates additionally promise no-store on native 200s.
  if(reply.status!==200||reply.headers.has('Content-Range')||
    media?.split(';',1)[0]?.trim().toLowerCase()!=='application/json'||media?.includes(',')||
    (privateResponse&&!hasBareNoStore(reply.headers.get('Cache-Control')))){
    void reply.body?.cancel().catch(()=>{});
    throw new IncompleteAdmissionCertificateEvidence();
  }
  try{return schema.parse(await reply.json());}
  catch{throw new IncompleteAdmissionCertificateEvidence();}
}

export async function currentAdmissionCertificateStudent(token:string,scope:AdmissionCertificateScope){
  const path=base(scope.school)+'/admission-cases/'+scope.source.caseId;
  const record=await complete(path,token,admissionCaseSchema);
  if(record.id!==scope.source.caseId||record.pipelineId!==scope.pipeline||record.outcome!=='ADMITTED'||
    record.revision!==scope.revision)return false;
  const enrolled=await complete(path+'/enrollment',token,admissionEnrollment);
  if(enrolled.caseId!==scope.source.caseId||enrolled.studentId!==scope.student||enrolled.enrolledAt!==scope.enrolledAt)return false;
  const verified=await complete(student(scope),token,studentRecordSchema);
  return verified.id===scope.student&&verified.studentNumber===enrolled.studentNumber;
}

export async function currentAdmissionCertificateAccess(token:string,scope:AdmissionCertificateScope,permissions:readonly string[]){
  if(!canReviewAdmissionCertificates(permissions))return false;
  const cap=await complete(student(scope)+'/certificates/capabilities',token,certCapability,true);
  return Object.values(certificateGrants(cap,permissions)).some(Boolean);
}

export async function admissionCertificateReferences(token:string,scope:AdmissionCertificateScope){
  const query=new URLSearchParams({limit:String(CERT_PAGE+1),...(scope.after?{after:scope.after}:{})});
  const wire=await complete(student(scope)+'/certificates?'+query,token,z.array(staffCertificate).max(CERT_PAGE+1),true);
  let previous=scope.after??'';
  for(const row of wire){
    if(!id.safeParse(row.id).success||row.id<=previous)throw new IncompleteAdmissionCertificateEvidence();
    previous=row.id;
  }
  const page=wire.slice(0,CERT_PAGE);
  // Do not propagate captured student/class labels, record IDs, or dates to
  // the view. Only exact references and the staff-visible current state.
  return {rows:page.map(({reference,state})=>({reference,state})),
    next:wire.length>page.length?page.at(-1)?.id:undefined};
}
