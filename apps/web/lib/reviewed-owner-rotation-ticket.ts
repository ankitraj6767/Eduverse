import {createHash,randomBytes} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {ownerRotationSelection,type OwnerRotationSelection,type OwnerRotationScope} from './reviewed-owner-rotation-contracts.ts';
const issuer='eduverse-web',audience='eduverse-reviewed-owner-rotation-v1',ttl='10m';
const opaqueId=z.string().regex(/^[a-f0-9]{32}$/);
const claims=z.strictObject({binding:z.string().regex(/^[a-f0-9]{64}$/),selection:ownerRotationSelection,epoch:opaqueId});
const binding=(token:string)=>createHash('sha256').update(token).digest('hex');
export async function sealOwnerRotation(key:Uint8Array,token:string,selection:OwnerRotationSelection,expectedEpoch?:string){
  const epoch=ownerRotationEpoch(token,selection.scope.school);
  if(!epoch||(expectedEpoch!==undefined&&epoch!==expectedEpoch))throw Error('Exact owner rotation review changed');
  return new EncryptJWT(claims.parse({binding:binding(token),selection,epoch})).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime(ttl).encrypt(key);
}
export async function openOwnerRotationAttempt(key:Uint8Array,token:string,value:string){
  if(value.length>5000)return null;
  try{
    const {payload}=await jwtDecrypt(value,key,{issuer,audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],
      requiredClaims:['iat','exp'],maxTokenAge:ttl});
    // JOSE verifies its own registered claims. Keep the application claims strict
    // without rejecting the registered metadata added by our own sealer.
    const {iss,aud,iat,exp,...custom}=payload;
    if(iss!==issuer||aud!==audience||typeof iat!=='number'||typeof exp!=='number'||
      !Number.isSafeInteger(iat)||!Number.isSafeInteger(exp)||iat<0||exp<=iat)return null;
    const data=claims.parse(custom);
    return data.binding===binding(token)?data:null;
  }catch{return null;}
}

export async function openOwnerRotation(key:Uint8Array,token:string,value:string){
  return (await openOwnerRotationAttempt(key,token,value))?.selection??null;
}
// Existing legacy rotation takes only school, so share the exact opaque
// school/session key. Native bootstrap lock is authoritative cross-process.
// Pending reviewed attempts have no time-based release. Only a matching
// exact historical receipt verified by the caller can finish the operation.
type Fence={epoch:string;pending:string|null;idleUntil:number};
const registry=globalThis as typeof globalThis&{eduverseOwnerRotationFenceV1?:Map<string,Fence>};
const fences=registry.eduverseOwnerRotationFenceV1??=new Map<string,Fence>();
const idleTtl=20*60_000,opaque=()=>randomBytes(16).toString('hex');
const schoolKey=(token:string,school:string)=>createHash('sha256')
  .update(JSON.stringify([binding(token),school.toLowerCase()])).digest('hex');
const operationKey=(token:string,scope:OwnerRotationScope,operation:string)=>createHash('sha256')
  .update(JSON.stringify([schoolKey(token,scope.school),scope.prior,operation])).digest('hex');
function sweep(now=Date.now()){
  for(const [k,v] of fences)if(v.pending===null&&v.idleUntil<=now)fences.delete(k);
}
function state(k:string,now=Date.now()):Fence|null{
  sweep(now);const current=fences.get(k);
  if(current){if(current.pending===null)current.idleUntil=now+idleTtl;return current;}
  if(fences.size>=8192)return null;
  const created={epoch:opaque(),pending:null,idleUntil:now+idleTtl};fences.set(k,created);return created;
}
export function ownerRotationEpoch(token:string,school:string){
  const current=state(schoolKey(token,school));return current&&current.pending===null?current.epoch:null;
}
export function ownerRotationBlocked(token:string,school:string){
  sweep();const current=fences.get(schoolKey(token,school));return current?current.pending!==null:fences.size>=8192;
}
export function claimOwnerRotation(token:string,value:{selection:OwnerRotationSelection;epoch:string}){
  const {scope,operation}=value.selection,current=state(schoolKey(token,scope.school));
  if(!current||current.pending!==null||current.epoch!==value.epoch)return false;
  current.pending=operationKey(token,scope,operation);current.epoch=opaque();return true;
}
export function finishOwnerRotation(token:string,scope:OwnerRotationScope,operation:string){
  const current=fences.get(schoolKey(token,scope.school));
  if(!current||current.pending!==operationKey(token,scope,operation))return false;
  current.pending=null;current.idleUntil=Date.now()+idleTtl;return true;
}
export function claimLegacyOwnerRotation(token:string,school:string){
  const key=schoolKey(token,school),current=state(key);
  if(!current||current.pending!==null)return null;
  const owner=opaque();current.pending=owner;current.epoch=opaque();return {key,owner};
}
export function finishLegacyOwnerRotation(claim:{key:string;owner:string}){
  const current=fences.get(claim.key);
  if(current?.pending===claim.owner){current.pending=null;current.idleUntil=Date.now()+idleTtl;}
}
