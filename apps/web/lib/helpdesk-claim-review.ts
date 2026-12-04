import 'server-only';
import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {staffHelpdeskId,staffHelpdeskPath,type StaffHelpdeskTicket} from './staff-helpdesk-contracts';

const issuer='eduverse-web',audience='eduverse-helpdesk-claim-review-v1',ttl='7m';
const evidence=z.strictObject({
  school:staffHelpdeskId,ticket:staffHelpdeskId,reviewedRevision:z.number().int().nonnegative().max(Number.MAX_SAFE_INTEGER-1),
  binding:z.string().regex(/^[a-f0-9]{64}$/),
});
type Evidence=z.output<typeof evidence>;
type Scope=Pick<Evidence,'school'|'ticket'>;
const binding=(token:string)=>createHash('sha256').update(audience).update('\0').update(token).digest('hex');

export const helpdeskClaimQuery=z.strictObject({review:z.string().min(1).max(1600)});
export function helpdeskClaimPath(scope:Scope,review:string){
  return staffHelpdeskPath(scope.school,'queue',scope.ticket)+'/claim-check?'+new URLSearchParams({review});
}
export async function sealHelpdeskClaimCheck(key:Uint8Array,token:string,scope:Scope,reviewedRevision:number){
  return new EncryptJWT(evidence.parse({...scope,reviewedRevision,binding:binding(token)}))
    .setProtectedHeader({alg:'dir',enc:'A256GCM'}).setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime(ttl).encrypt(key);
}
export async function openHelpdeskClaimCheck(key:Uint8Array,token:string,scope:Scope,review:string){
  try {
    const {payload}=await jwtDecrypt(review,key,{issuer,audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],
      requiredClaims:['iat','exp'],maxTokenAge:ttl});
    const parsed=evidence.parse({school:payload.school,ticket:payload.ticket,reviewedRevision:payload.reviewedRevision,binding:payload.binding});
    return parsed.binding===binding(token)&&parsed.school===scope.school&&parsed.ticket===scope.ticket?parsed:null;
  }catch{return null;}
}
export function compareHelpdeskClaim(review:Pick<Evidence,'ticket'|'reviewedRevision'>,
  row:Pick<StaffHelpdeskTicket,'id'|'state'|'revision'|'assignedToMe'|'resolution'|'closedAt'>){
  if(row.id!==review.ticket||row.revision<review.reviewedRevision)return {kind:'unavailable'} as const;
  if(row.resolution!==null||row.closedAt!==null)return {kind:'different'} as const;
  if(row.state==='IN_PROGRESS'&&row.assignedToMe&&row.revision===review.reviewedRevision+1)
    return {kind:'assigned',revision:row.revision} as const;
  if(row.state==='OPEN'&&!row.assignedToMe&&row.revision===review.reviewedRevision)return {kind:'unchanged'} as const;
  return {kind:'different'} as const;
}
