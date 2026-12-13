import 'server-only';
import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {admissionCaseSchema,admissionEnrollment,admissionReturnScope} from './admission-contracts';
import {exactYearPlacement} from './academic-placement-api';
import {canOpenAcademicPlacement} from './academic-placement-entry';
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
const recordedScope=z.strictObject({school:uuid,student:uuid,year:uuid,classId:uuid,source:admissionReturnScope});
type RecordedGuardianEntry=z.output<typeof recordedScope>;
const recordedClaims=claims.extend({scope:recordedScope});
const issuer='eduverse-web',audience='eduverse-admission-guardian-handoff-v1',ttl='8m';
const recordedAudience='eduverse-admission-recorded-placement-guardian-entry-v1';
const hash=(value:string)=>createHash('sha256').update(value).digest('hex');
export const admissionGuardianHandoffQuery=z.strictObject({selection:ticket});
export const recordedPlacementGuardianQuery=z.strictObject({recordedPlacement:ticket});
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

export function canContinueRecordedPlacementToGuardian(permissions:readonly string[]){
  return canOpenAcademicPlacement(permissions)&&canUseAdmissionGuardianHandoff(permissions);
}

export function recordedPlacementGuardianPath(school:string,caseId:string,entry:string){
  return '/workspace/'+uuid.parse(school)+'/admissions/'+uuid.parse(caseId)+'/guardian-access?'+
    new URLSearchParams({recordedPlacement:ticket.parse(entry)});
}

export async function sealRecordedPlacementGuardianEntry(key:Uint8Array,token:string,scope:RecordedGuardianEntry){
  return new EncryptJWT(recordedClaims.parse({binding:hash(token),scope})).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(recordedAudience).setIssuedAt().setExpirationTime(ttl).encrypt(key);
}

export async function openRecordedPlacementGuardianEntry(key:Uint8Array,token:string,school:string,value:unknown){
  const parsed=ticket.safeParse(value);
  if(!parsed.success)return null;
  try{
    const {payload}=await jwtDecrypt(parsed.data,key,{issuer,audience:recordedAudience,keyManagementAlgorithms:['dir'],
      contentEncryptionAlgorithms:['A256GCM'],requiredClaims:['iat','exp'],maxTokenAge:ttl});
    const decoded=recordedClaims.parse(payload);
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

export async function currentRecordedPlacementGuardianScope(token:string,entry:RecordedGuardianEntry){
  const {school,student,year,classId,source}=recordedScope.parse(entry);
  const casePath=base(school)+'/admission-cases/'+source.caseId;
  const record=admissionCaseSchema.parse(await checkedJson(casePath,token));
  if(record.id!==source.caseId||record.outcome!=='ADMITTED')return null;
  const enrolled=admissionEnrollment.parse(await checkedJson(casePath+'/enrollment',token));
  if(enrolled.caseId!==source.caseId||enrolled.studentId!==student)return null;
  const placement=await exactYearPlacement(token,school,student,year).catch((error:unknown)=>{
    if(error instanceof SyntaxError)throw new IncompleteAdmissionGuardianEvidence();
    throw error;
  });
  if(placement.kind==='unverified')throw new IncompleteAdmissionGuardianEvidence();
  if(placement.kind!=='placed'||placement.placement.classId!==classId)return null;
  const memberships=z.array(membershipSchema).parse(await checkedJson('/api/v1/me/schools',token));
  const exact=memberships.filter(row=>row.id===school);
  if(exact.length!==1||!canContinueRecordedPlacementToGuardian(exact[0].permissions))return null;
  return {school,student,source,caseRevision:record.revision,enrolledAt:enrolled.enrolledAt};
}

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
