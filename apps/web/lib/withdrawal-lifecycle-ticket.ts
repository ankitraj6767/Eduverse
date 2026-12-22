import {createHash,randomBytes} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {withdrawalScope,withdrawalChange,changeScopeMatches,type WithdrawalScope,type WithdrawalChange} from './withdrawal-lifecycle-contracts.ts';

const issuer='eduverse-web',audience='eduverse-withdrawal-review-v1',ttl='8m';
const actor=(token:string)=>createHash('sha256').update(token).digest('hex');
const epochValue=z.string().length(32).regex(/^[0-9a-f]{32}$/);
const claim=z.discriminatedUnion('kind',[
  z.object({kind:z.literal('scope'),actor:z.string().length(64).regex(/^[0-9a-f]{64}$/),scope:withdrawalScope,epoch:epochValue.nullable()}),
  z.object({kind:z.literal('confirm'),actor:z.string().length(64).regex(/^[0-9a-f]{64}$/),scope:withdrawalScope,change:withdrawalChange,epoch:epochValue,attemptId:epochValue}),
]);
type Claim=z.infer<typeof claim>;
type ScopeSelection=Omit<Extract<Claim,{kind:'scope'}>,'actor'>;
type Confirmation=Omit<Extract<Claim,{kind:'confirm'}>,'actor'>;
async function seal(secret:Uint8Array,token:string,data:ScopeSelection|Confirmation){
  if(data.kind==='confirm'&&!changeScopeMatches(data.scope,data.change))throw new Error('Invalid withdrawal proof');
  return new EncryptJWT(claim.parse({actor:actor(token),...data})).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime(ttl).encrypt(secret);
}
// Navigation-only tickets need no mutation state. The exact destination
// explicitly opens an author/reviewer review after current scoped proof.
export function sealWithdrawalScope(secret:Uint8Array,token:string,scope:WithdrawalScope,review=false){
  return seal(secret,token,{kind:'scope',scope,epoch:review?state(token,scope)?.epoch??null:null});
}
export async function sealWithdrawalChange(secret:Uint8Array,token:string,scope:WithdrawalScope,change:WithdrawalChange,epoch:string|null){
  if(epoch===null)throw new Error('Exact withdrawal review changed');
  const current=state(token,scope);
  if(!current||current.pending!==null||epoch!==current.epoch)throw new Error('Exact withdrawal review changed');
  return seal(secret,token,{kind:'confirm',scope,change,epoch,attemptId:opaque()});
}
export async function openWithdrawal(secret:Uint8Array,token:string,selection:string):Promise<Claim|null>{
  if(selection.length>5000||selection.length<80)return null;
  try{
    const {payload}=await jwtDecrypt(selection,secret,{issuer,audience,keyManagementAlgorithms:['dir'],
      contentEncryptionAlgorithms:['A256GCM'],requiredClaims:['iat','exp'],maxTokenAge:ttl});
    const data=claim.parse(payload);
    return data.actor===actor(token)&&(data.kind==='scope'||changeScopeMatches(data.scope,data.change))?data:null;
  }catch{return null;}
}
// A bounded process-local session/scope fence only. Native immutable
// revision/actor constraints remain authoritative across processes/restarts.
// Pending entries are never aged out while unresolved. No raw learner IDs,
// operation text, access tokens or intent IDs are retained in this map.
type AttemptState={epoch:string;pending:string|null;idleUntil:number};
const states=new Map<string,AttemptState>();
const idleTtl=15*60_000; // longer than the eight-minute sealed ticket lifetime
const opaque=()=>randomBytes(16).toString('hex');
const scopeKey=(token:string,scope:WithdrawalScope)=>createHash('sha256')
  .update(JSON.stringify([actor(token),scope.schoolId,scope.studentId,scope.scope,scope.yearId,scope.classId])).digest('hex');
function state(token:string,scope:WithdrawalScope,now=Date.now()):AttemptState|null{
  for(const [id,current] of states)if(current.pending===null&&current.idleUntil<=now)states.delete(id);
  const id=scopeKey(token,scope),existing=states.get(id);
  if(existing){if(existing.pending===null)existing.idleUntil=now+idleTtl;return existing;}
  if(states.size>=8192)return null;
  const created={epoch:opaque(),pending:null,idleUntil:now+idleTtl};
  states.set(id,created);return created;
}
export function withdrawalMutationFenced(token:string,scope:WithdrawalScope){
  const current=state(token,scope);
  return !current||current.pending!==null;
}
export function claimWithdrawalAttempt(token:string,scope:WithdrawalScope,epoch:string,attemptId:string,now=Date.now()){
  if(!epochValue.safeParse(epoch).success||!epochValue.safeParse(attemptId).success)return false;
  const current=state(token,scope,now);
  if(!current||current.pending!==null||current.epoch!==epoch)return false;
  current.pending=attemptId;
  current.epoch=opaque();
  return true;
}
export function finishWithdrawalAttempt(token:string,scope:WithdrawalScope,attemptId:string,now=Date.now()){
  const current=states.get(scopeKey(token,scope));
  if(!current||current.pending!==attemptId)return false;
  current.pending=null;
  current.idleUntil=now+idleTtl;
  return true;
}
