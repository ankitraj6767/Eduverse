import 'server-only';
import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {ACADEMICS_MANAGE,ACADEMICS_READ,schoolIdSchema} from './contracts.ts';
import {admissionReturnScope} from './admission-contracts.ts';
import {STUDENT_READ} from './student-record-contracts.ts';

const audience='eduverse-academic-placement-entry',issuer='eduverse-web';
const targetScope=z.strictObject({year:schoolIdSchema,classId:schoolIdSchema});
type PlacementTarget=z.output<typeof targetScope>;
type AdmissionReturn=z.output<typeof admissionReturnScope>;
const scope=z.strictObject({school:schoolIdSchema,student:schoolIdSchema,binding:z.string().regex(/^[a-f0-9]{64}$/),
  target:targetScope.optional(),admissionReturn:admissionReturnScope.optional()})
  .refine((entry)=>!(entry.target&&entry.admissionReturn));
const binding=(token:string)=>createHash('sha256').update(token).digest('hex');
export const academicPlacementToken=z.string().min(80).max(1500).regex(/^[A-Za-z0-9_-]+\.\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/);

export function canOpenAcademicPlacement(permissions:readonly string[]){
  return [ACADEMICS_READ,ACADEMICS_MANAGE,STUDENT_READ].every((permission)=>permissions.includes(permission));
}
async function sealPlacementEntry(key:Uint8Array,entry:z.input<typeof scope>){
  return new EncryptJWT(scope.parse(entry))
    .setProtectedHeader({alg:'dir',enc:'A256GCM'}).setIssuer(issuer).setAudience(audience)
    .setIssuedAt().setExpirationTime('10m').encrypt(key);
}
export async function sealAcademicPlacement(key:Uint8Array,token:string,school:string,student:string,target?:PlacementTarget){
  return sealPlacementEntry(key,{school,student,binding:binding(token),target});
}
export async function sealAdmissionPlacement(key:Uint8Array,token:string,school:string,student:string,admissionReturn:AdmissionReturn){
  return sealPlacementEntry(key,{school,student,binding:binding(token),admissionReturn});
}
export async function openAcademicPlacement(key:Uint8Array,selection:unknown,token:string,school:string){
  const parsed=academicPlacementToken.safeParse(selection);
  if(!parsed.success)return null;
  try{
    const {payload}=await jwtDecrypt(parsed.data,key,{issuer,audience,keyManagementAlgorithms:['dir'],
      contentEncryptionAlgorithms:['A256GCM'],requiredClaims:['iat','exp'],maxTokenAge:'10m'});
    const entry=scope.parse({school:payload.school,student:payload.student,binding:payload.binding,target:payload.target,
      admissionReturn:payload.admissionReturn});
    return entry.school===school&&entry.binding===binding(token)?{
      student:entry.student,target:entry.target,...(entry.admissionReturn?{admissionReturn:entry.admissionReturn}:{}),
    }:null;
  }catch{return null;}
}
export function academicPlacementPath(school:string,selection:string){
  return '/workspace/'+schoolIdSchema.parse(school)+'/academics?'+new URLSearchParams({placement:academicPlacementToken.parse(selection)});
}

/** An origin link only; the case route still reauthorizes the session and reads the exact case. */
export function admissionPlacementReturnPath(school:string,value:AdmissionReturn){
  const {caseId,caseListAfter,revisionAfter}=admissionReturnScope.parse(value);
  const query=new URLSearchParams();
  if(caseListAfter)query.set('caseListAfter',caseListAfter);
  if(revisionAfter!==undefined)query.set('revisionAfter',String(revisionAfter));
  return '/workspace/'+schoolIdSchema.parse(school)+'/admissions/'+caseId+(query.size?'?'+query:'');
}
