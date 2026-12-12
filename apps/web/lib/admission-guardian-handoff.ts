import 'server-only';
import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {admissionCaseSchema,admissionEnrollment,admissionReturnScope} from './admission-contracts';
import {response} from './api';
import {membershipSchema} from './contracts';
import {GUARDIAN_MANAGE,GUARDIAN_PAGE_SIZE,guardianLinkSchema} from './guardian-contracts';
import {STUDENT_READ,studentRecordSchema} from './student-record-contracts';

const uuid=z.uuid();
const ticket=z.string().min(30).max(1800);
const scopeSchema=z.strictObject({
  school:uuid,student:uuid,source:admissionReturnScope,caseRevision:z.number().int().nonnegative().max(Number.MAX_SAFE_INTEGER),
  enrolledAt:admissionEnrollment.shape.enrolledAt,
});
type GuardianHandoff=z.output<typeof scopeSchema>;
const claims=z.object({binding:z.string().regex(/^[0-9a-f]{64}$/),scope:scopeSchema});
const issuer='eduverse-web',audience='eduverse-admission-guardian-handoff-v1',ttl='8m';
const hash=(value:string)=>createHash('sha256').update(value).digest('hex');
export const admissionGuardianHandoffQuery=z.strictObject({selection:ticket});
export function canUseAdmissionGuardianHandoff(permissions:readonly string[]){
  return ['admissions.read',STUDENT_READ,GUARDIAN_MANAGE].every(grant=>permissions.includes(grant));
}
export function admissionGuardianHandoffPath(school:string,caseId:string,selection:string){
  return '/workspace/'+uuid.parse(school)+'/admissions/'+uuid.parse(caseId)+'/guardian-access?'+new URLSearchParams({selection:ticket.parse(selection)});
}
export async function sealAdmissionGuardianHandoff(key:Uint8Array,token:string,scope:GuardianHandoff){
  return new EncryptJWT(claims.parse({binding:hash(token),scope})).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime(ttl).encrypt(key);
}
export async function openAdmissionGuardianHandoff(key:Uint8Array,token:string,school:string,value:unknown){
  if(!ticket.safeParse(value).success)return null;
  try{
    const {payload}=await jwtDecrypt(ticket.parse(value),key,{issuer,audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],
      requiredClaims:['iat','exp'],maxTokenAge:ttl});
    const decoded=claims.parse(payload);
    return decoded.binding===hash(token)&&decoded.scope.school===school?decoded.scope:null;
  }catch{return null;}
}

export class IncompleteAdmissionGuardianEvidence extends Error {}
async function checkedJson(path:string,token:string){
  const result=await response(path,token);
  if(result.status!==200||result.headers.has('Content-Range')){
    await result.body?.cancel().catch(()=>{});
    throw new IncompleteAdmissionGuardianEvidence();
  }
  return result.json().catch(()=>{throw new IncompleteAdmissionGuardianEvidence();}) as Promise<unknown>;
}
const base=(school:string)=>'/api/v1/schools/'+uuid.parse(school);
const studentPath=(scope:GuardianHandoff)=>base(scope.school)+'/students/'+scope.student;

export async function currentAdmissionGuardianTarget(token:string,scope:GuardianHandoff){
  const verified=scopeSchema.parse(scope);
  const caseId=verified.source.caseId;
  const record=admissionCaseSchema.parse(await checkedJson(base(verified.school)+'/admission-cases/'+caseId,token));
  if(record.id!==caseId||record.outcome!=='ADMITTED'||record.revision!==verified.caseRevision)return null;
  const enrolled=admissionEnrollment.parse(await checkedJson(base(verified.school)+'/admission-cases/'+caseId+'/enrollment',token));
  if(enrolled.caseId!==caseId||enrolled.studentId!==verified.student||enrolled.enrolledAt!==verified.enrolledAt)return null;
  const student=studentRecordSchema.parse(await checkedJson(studentPath(verified),token));
  return student.id===enrolled.studentId&&student.studentNumber===enrolled.studentNumber?student:null;
}

export async function currentAdmissionGuardianAuthority(token:string,school:string){
  const schoolId=uuid.parse(school);
  const rows=z.array(membershipSchema).parse(await checkedJson('/api/v1/me/schools',token));
  const exact=rows.filter(row=>row.id===schoolId);
  return exact.length===1&&canUseAdmissionGuardianHandoff(exact[0].permissions);
}

export async function currentAdmissionGuardianLinks(token:string,scope:GuardianHandoff){
  const verified=scopeSchema.parse(scope);
  const rows=z.array(guardianLinkSchema).max(GUARDIAN_PAGE_SIZE+1)
    .parse(await checkedJson(studentPath(verified)+'/guardians?limit='+String(GUARDIAN_PAGE_SIZE+1),token));
  if(new Set(rows.map(row=>row.subject)).size!==rows.length)throw new IncompleteAdmissionGuardianEvidence();
  // This continuation only needs a bounded count. Account identities stay in
  // the independently authorized Guardian Access directory.
  return {visible:Math.min(rows.length,GUARDIAN_PAGE_SIZE),more:rows.length>GUARDIAN_PAGE_SIZE};
}
