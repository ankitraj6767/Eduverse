import {createHash,randomBytes} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {moveTicket,type MoveTicket,type MoveReviewed,type MoveScope,type MoveEpoch} from './conference-reschedule-contracts.ts';

const issuer='eduverse-web',audience='eduverse-conference-reschedule-v1',ttl='10m';
const claims=z.object({binding:z.string().length(64).regex(/^[a-f0-9]{64}$/),selection:moveTicket});
const bind=(token:string)=>createHash('sha256').update(token).digest('hex');
type MoveTicketInput=Extract<MoveTicket,{kind:'choice'}>|Omit<MoveReviewed,'epochs'|'attemptId'>;
export async function sealConferenceMove(key:Uint8Array,token:string,selection:MoveTicketInput,epochs?:MoveEpoch){
  let value:MoveTicket;
  if(selection.kind==='review'){
    const current=conferenceMoveEpochs(token,selection.scope,selection.review.target.id);
    if(!epochs||!current||current.source!==epochs.source||current.target!==epochs.target)
      throw new Error('Exact conference review changed');
    value={...selection,epochs,attemptId:opaque()};
  }else value=selection;
  return new EncryptJWT(claims.parse({binding:bind(token),selection:value})).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime(ttl).encrypt(key);
}
export async function openConferenceMove(key:Uint8Array,token:string,school:string,value:string){
  if(value.length>14000)return null;
  try{
    const {payload}=await jwtDecrypt(value,key,{issuer,audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],
      requiredClaims:['iat','exp'],maxTokenAge:ttl});
    const data=claims.parse(payload);
    return data.binding===bind(token)&&data.selection.scope.school===school?data.selection:null;
  }catch{return null;}
}

// Only opaque per-account token / school / child / original-booking or
// target-slot keys. This local process guard cannot replace native atomic
// CAS across devices or server instances. Pending reschedules never expire
// just because time passed; capacity exhaustion fails closed.
type Kind='book'|'cancel';
type Fence={epoch:string;pending:string|null;idleUntil:number};
// A page-render bundle and a server-action bundle can evaluate this module
// separately in one Next.js process. Share the same bounded opaque fence;
// native scope/locking remains authoritative across processes.
const registry=globalThis as typeof globalThis&{eduverseConferenceMoveFenceV1?:Map<string,Fence>};
const fences=registry.eduverseConferenceMoveFenceV1??=new Map<string,Fence>();
const idleTtl=20*60_000;
const opaque=()=>randomBytes(16).toString('hex');
const actionKey=(token:string,school:string,child:string,kind:Kind,id:string)=>createHash('sha256')
  .update(JSON.stringify([bind(token),school,child,kind,id])).digest('hex');
function sweep(now=Date.now()){
  for(const [k,v] of fences)if(v.pending===null&&v.idleUntil<=now)fences.delete(k);
}
function state(k:string,now=Date.now()):Fence|null{
  sweep(now);
  const existing=fences.get(k);
  if(existing){if(existing.pending===null)existing.idleUntil=now+idleTtl;return existing;}
  if(fences.size>=8192)return null;
  const created={epoch:opaque(),pending:null,idleUntil:now+idleTtl};
  fences.set(k,created);return created;
}
function pair(token:string,scope:MoveScope,target:string){
  return [actionKey(token,scope.school,scope.child,'cancel',scope.booking),
    actionKey(token,scope.school,scope.child,'book',target)] as const;
}
export function conferenceMoveEpochs(token:string,scope:MoveScope,target:string):MoveEpoch|null{
  const [a,b]=pair(token,scope,target),source=state(a),to=state(b);
  return source&&to&&a!==b&&source.pending===null&&to.pending===null
    ? {source:source.epoch,target:to.epoch}:null;
}
export function conferenceMoveBlocked(token:string,school:string,child:string,kind:Kind,id:string){
  sweep();
  const current=fences.get(actionKey(token,school,child,kind,id));
  return current?current.pending!==null:fences.size>=8192;
}
export function claimConferenceMove(token:string,value:MoveReviewed,now=Date.now()){
  const [a,b]=pair(token,value.scope,value.review.target.id),source=state(a,now),target=state(b,now);
  if(a===b||!source||!target||source.pending!==null||target.pending!==null||
    source.epoch!==value.epochs.source||target.epoch!==value.epochs.target)return false;
  source.pending=value.attemptId;target.pending=value.attemptId;
  source.epoch=opaque();target.epoch=opaque();return true;
}
export function finishConferenceMove(token:string,value:MoveReviewed,now=Date.now()){
  const [a,b]=pair(token,value.scope,value.review.target.id),source=fences.get(a),target=fences.get(b);
  if(!source||!target||source.pending!==value.attemptId||target.pending!==value.attemptId)return false;
  source.pending=null;target.pending=null;source.idleUntil=now+idleTtl;target.idleUntil=now+idleTtl;return true;
}
// Existing ordinary action's in-flight guard only. Its existing response
// semantics stay intact; every dispatch advances the relevant review epoch.
export function claimConferenceLegacyAction(token:string,school:string,child:string,kind:Kind,id:string){
  const k=actionKey(token,school,child,kind,id),current=state(k);
  if(!current||current.pending!==null)return null;
  const owner=opaque();current.pending=owner;current.epoch=opaque();return {k,owner};
}
export function finishConferenceLegacyAction(claim:{k:string;owner:string}){
  const current=fences.get(claim.k);
  if(current?.pending===claim.owner){current.pending=null;current.idleUntil=Date.now()+idleTtl;}
}
