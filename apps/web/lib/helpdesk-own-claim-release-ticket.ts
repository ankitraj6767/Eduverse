import {createHash,randomBytes} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {ownClaimReview,type OwnClaimReview,type OwnClaimScope} from './helpdesk-own-claim-release-contracts.ts';

const issuer='eduverse-web',audience='eduverse-own-helpdesk-claim-release-v1',ttl='10m';
const opaqueId=z.string().regex(/^[a-f0-9]{32}$/);
const claims=z.strictObject({binding:z.string().regex(/^[a-f0-9]{64}$/),review:ownClaimReview,epoch:opaqueId,attemptId:opaqueId});
const binding=(token:string)=>createHash('sha256').update(token).digest('hex');
export async function sealOwnClaimRelease(key:Uint8Array,token:string,review:OwnClaimReview,expectedEpoch?:string){
  const epoch=ownClaimEpoch(token,review);
  if(!epoch||(expectedEpoch!==undefined&&expectedEpoch!==epoch))throw Error('Exact claim review changed');
  return new EncryptJWT(claims.parse({binding:binding(token),review,epoch,attemptId:opaque()})).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime(ttl).encrypt(key);
}
export async function openOwnClaimReleaseAttempt(key:Uint8Array,token:string,scope:OwnClaimScope,review:string){
  if(review.length>2500)return null;
  try{
    const {payload}=await jwtDecrypt(review,key,{issuer,audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],
      requiredClaims:['iat','exp'],maxTokenAge:ttl});
    // JOSE verifies its own registered claims. Keep the application claims strict
    // without rejecting the registered metadata added by our own sealer.
    const {iss,aud,iat,exp,...custom}=payload;
    if(iss!==issuer||aud!==audience||typeof iat!=='number'||typeof exp!=='number'||
      !Number.isSafeInteger(iat)||!Number.isSafeInteger(exp)||iat<0||exp<=iat)return null;
    const data=claims.parse(custom);
    return data.binding===binding(token)&&data.review.school===scope.school&&data.review.ticket===scope.ticket?data:null;
  }catch{return null;}
}

export async function openOwnClaimRelease(key:Uint8Array,token:string,scope:OwnClaimScope,review:string){
  return (await openOwnClaimReleaseAttempt(key,token,scope,review))?.review??null;
}
// Process-local only; native exact revision remains authoritative across
// server processes and devices. No raw ticket/subject stored; pending has no TTL.
const registry=globalThis as typeof globalThis&{eduverseOwnClaimReleaseFenceV1?:Map<string,Fence>};
const fences=registry.eduverseOwnClaimReleaseFenceV1??=new Map<string,Fence>();
const ticketKey=(token:string,s:OwnClaimScope)=>createHash('sha256').update(JSON.stringify([binding(token),s.school,s.ticket])).digest('hex');
const idleTtl=20*60_000,opaque=()=>randomBytes(16).toString('hex');
type Fence={epoch:string;pending:string|null;idleUntil:number};
function sweep(now=Date.now()){
  for(const [k,v] of fences)if(v.pending===null&&v.idleUntil<=now)fences.delete(k);
}
function state(k:string,now=Date.now()):Fence|null{
  sweep(now);const existing=fences.get(k);
  if(existing){if(existing.pending===null)existing.idleUntil=now+idleTtl;return existing;}
  if(fences.size>=8192)return null;
  const created={epoch:opaque(),pending:null,idleUntil:now+idleTtl};fences.set(k,created);return created;
}
function claimKeys(keys:string[],epochs:string[],owner:string,now=Date.now()){
  const states=keys.map(k=>state(k,now));
  if(new Set(keys).size!==keys.length||states.some((s,i)=>!s||s.pending!==null||s.epoch!==epochs[i]))return false;
  for(const s of states){s!.pending=owner;s!.epoch=opaque();}return true;
}
function finishKeys(keys:string[],owner:string,now=Date.now()){
  const states=keys.map(k=>fences.get(k));
  if(states.some(s=>!s||s.pending!==owner))return false;
  for(const s of states){s!.pending=null;s!.idleUntil=now+idleTtl;}return true;
}
function legacy(keys:string[]){
  const states=keys.map(k=>state(k));
  if(new Set(keys).size!==keys.length||states.some(s=>!s||s.pending!==null))return null;
  const owner=opaque();for(const s of states){s!.pending=owner;s!.epoch=opaque();}return {keys,owner};
}

export function ownClaimEpoch(token:string,scope:OwnClaimScope){
  const current=state(ticketKey(token,scope));return current&&current.pending===null?current.epoch:null;
}
export function ownClaimBlocked(token:string,scope:OwnClaimScope){
  sweep();const current=fences.get(ticketKey(token,scope));return current?current.pending!==null:fences.size>=8192;
}
type Attempt={review:OwnClaimReview;epoch:string;attemptId:string};
export function claimOwnClaimRelease(token:string,value:Attempt){return claimKeys([ticketKey(token,value.review)],[value.epoch],value.attemptId);}
export function finishOwnClaimRelease(token:string,value:Attempt){return finishKeys([ticketKey(token,value.review)],value.attemptId);}
export function claimLegacyHelpdeskAction(token:string,scope:OwnClaimScope){return legacy([ticketKey(token,scope)]);}
export function finishLegacyHelpdeskAction(claim:{keys:string[];owner:string}){finishKeys(claim.keys,claim.owner);}
