import 'server-only';
import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {ApiError,response} from './api';
import {key} from './auth';
import {helpdeskRecoveryContext,helpdeskRecoveryScope,recoveryRevision} from './helpdesk-orphan-recovery-contracts';
import {staffHelpdeskPath} from './staff-helpdesk-contracts';

const id=z.uuid().refine(v=>v===v.toLowerCase()&&v!=='00000000-0000-0000-0000-000000000000');
export const knownHelpdeskRecoveryReference=z.string().max(64).trim().toLowerCase().pipe(id);
const issuer='eduverse-web',audience='eduverse-helpdesk-known-recovery-status-v1';
const session=(token:string)=>createHash('sha256').update(token).digest('hex');
const view=z.discriminatedUnion('kind',[z.strictObject({kind:z.literal('invalid')}),
  z.strictObject({kind:z.literal('exact'),ticket:id})]);
const claims=z.object({school:id,session:z.string().regex(/^[a-f0-9]{64}$/),view});
export type KnownHelpdeskRecoveryStatus=z.output<typeof view>;
const sealed=z.string().max(1600).regex(/^[A-Za-z0-9_-]+\.\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/);
export const helpdeskRecoveryStatusQuery=z.strictObject({check:sealed.optional()});

export function helpdeskRecoveryStatusUrl(school:string,check?:string){
  const base=staffHelpdeskPath(school)+'/recovery-status';
  return check?base+'?'+new URLSearchParams({check:sealed.parse(check)}):base;
}
export async function sealKnownHelpdeskRecoveryStatus(token:string,school:string,choice:KnownHelpdeskRecoveryStatus){
  return new EncryptJWT(claims.parse({school,session:session(token),view:choice}))
    .setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime('7m').encrypt(key());
}
export async function openKnownHelpdeskRecoveryStatus(raw:string,token:string,school:string){
  try{
    const {payload}=await jwtDecrypt(sealed.parse(raw),key(),{issuer,audience,keyManagementAlgorithms:['dir'],
      contentEncryptionAlgorithms:['A256GCM'],requiredClaims:['iat','exp'],maxTokenAge:'7m'});
    const data=claims.parse(payload);
    return data.school===school&&data.session===session(token)?data.view:null;
  }catch{return null;}
}
export async function checkKnownHelpdeskRecoveryEligibility(token:string,school:string,ticket:string){
  const exact=helpdeskRecoveryScope.parse({school,ticket});
  try{
    const reply=await response('/api/v1/schools/'+exact.school+'/helpdesk/queue/'+exact.ticket+'/recovery',token);
    const mime=reply.headers.get('content-type')?.split(';')[0]?.trim().toLowerCase();
    const cache=reply.headers.get('cache-control')?.split(',').map(v=>v.trim().toLowerCase());
    if(reply.status!==200||reply.headers.has('content-range')||mime!=='application/json'||!cache?.includes('no-store')){
      void reply.body?.cancel().catch(()=>{});
      return false;
    }
    const status=helpdeskRecoveryContext.safeParse(await reply.json());
    return status.success&&status.data.canReturnToQueue&&recoveryRevision.safeParse(status.data.revision).success;
  }catch(cause){
    if(cause instanceof ApiError&&[404,429,502,503,504].includes(cause.status)||
      cause instanceof SyntaxError||cause instanceof TypeError||
      (cause instanceof DOMException&&cause.name==='TimeoutError'))return false;
    throw cause;
  }
}
