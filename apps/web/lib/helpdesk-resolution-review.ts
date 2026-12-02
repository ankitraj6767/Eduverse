import 'server-only';
import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {staffHelpdeskId,staffHelpdeskPath,type StaffHelpdeskTicket} from './staff-helpdesk-contracts';

const issuer='eduverse-web',audience='eduverse-helpdesk-resolution-review-v1',ttl='7m';
const digest=z.string().regex(/^[a-f0-9]{64}$/);
const evidence=z.strictObject({
  school:staffHelpdeskId,ticket:staffHelpdeskId,reviewedRevision:z.number().int().nonnegative().max(Number.MAX_SAFE_INTEGER-1),
  noteDigest:digest,binding:digest,
});
type Evidence=z.output<typeof evidence>;
type Scope=Pick<Evidence,'school'|'ticket'>;
const hash=(label:string,value:string)=>createHash('sha256').update(label).update('\0').update(value).digest('hex');
const binding=(session:string)=>hash(audience+':session',session);
const resolutionDigest=(note:string)=>hash(audience+':note',note);

export const helpdeskResolutionQuery=z.strictObject({review:z.string().min(1).max(1600)});
export function helpdeskResolutionPath(scope:Scope,review:string){
  return staffHelpdeskPath(scope.school,'queue',scope.ticket)+'/resolution-check?'+new URLSearchParams({review});
}
export async function sealHelpdeskResolutionCheck(key:Uint8Array,token:string,scope:Scope,reviewedRevision:number,note:string){
  return new EncryptJWT(evidence.parse({...scope,reviewedRevision,noteDigest:resolutionDigest(note),binding:binding(token)}))
    .setProtectedHeader({alg:'dir',enc:'A256GCM'}).setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime(ttl).encrypt(key);
}
export async function openHelpdeskResolutionCheck(key:Uint8Array,token:string,scope:Scope,review:string){
  try{
    const {payload}=await jwtDecrypt(review,key,{issuer,audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],
      requiredClaims:['iat','exp'],maxTokenAge:ttl});
    const parsed=evidence.parse({school:payload.school,ticket:payload.ticket,reviewedRevision:payload.reviewedRevision,
      noteDigest:payload.noteDigest,binding:payload.binding});
    return parsed.binding===binding(token)&&parsed.school===scope.school&&parsed.ticket===scope.ticket?parsed:null;
  }catch{return null;}
}
export function compareHelpdeskResolution(review:Evidence,row:StaffHelpdeskTicket){
  if(row.revision<review.reviewedRevision||row.id!==review.ticket)return {kind:'unavailable'} as const;
  if(row.state==='IN_PROGRESS'&&row.assignedToMe&&row.revision===review.reviewedRevision)return {kind:'unchanged'} as const;
  if(row.state==='RESOLVED'&&row.assignedToMe&&row.revision===review.reviewedRevision+1&&row.closedAt&&row.resolution&&
    resolutionDigest(row.resolution)===review.noteDigest)
    return {kind:'recorded',revision:row.revision,closedAt:row.closedAt} as const;
  return {kind:'different'} as const;
}
