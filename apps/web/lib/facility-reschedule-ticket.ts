import {createHash,randomBytes} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {facilityMoveSelection,type FacilityMoveSelection,type FacilityMoveScope,type FacilityMoveInterval} from './facility-reschedule-contracts.ts';
const issuer='eduverse-web',audience='eduverse-facility-own-reschedule-v1',ttl='10m';
const opaqueId=z.string().regex(/^[a-f0-9]{32}$/);
const claims=z.strictObject({binding:z.string().regex(/^[a-f0-9]{64}$/),selection:facilityMoveSelection,epochs:z.tuple([opaqueId,opaqueId]).optional(),attemptId:opaqueId.optional()});
const binding=(token:string)=>createHash('sha256').update(token).digest('hex');
export async function sealFacilityMove(key:Uint8Array,token:string,selection:FacilityMoveSelection,expectedEpochs?:readonly [string,string]){
  let extra={};
  if(selection.kind==='review'){
    const epochs=facilityMoveEpochs(token,selection.scope,selection.review.target);
    if(!epochs||(expectedEpochs&&(epochs[0]!==expectedEpochs[0]||epochs[1]!==expectedEpochs[1])))throw Error('Exact facility review changed');
    extra={epochs,attemptId:opaque()};
  }
  return new EncryptJWT(claims.parse({binding:binding(token),selection,...extra})).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime(ttl).encrypt(key);
}
export async function openFacilityMoveAttempt(key:Uint8Array,token:string,school:string,value:string){
  if(value.length>7000)return null;
  try{
    const {payload}=await jwtDecrypt(value,key,{issuer,audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],
      requiredClaims:['iat','exp'],maxTokenAge:ttl});
    // JOSE verifies its own registered claims. Keep the application claims strict
    // without rejecting the registered metadata added by our own sealer.
    const {iss,aud,iat,exp,...custom}=payload;
    if(iss!==issuer||aud!==audience||typeof iat!=='number'||typeof exp!=='number'||
      !Number.isSafeInteger(iat)||!Number.isSafeInteger(exp)||iat<0||exp<=iat)return null;
    const data=claims.parse(custom);
    return data.binding===binding(token)&&data.selection.scope.school===school&&
      (data.selection.kind==='source'?data.epochs===undefined&&data.attemptId===undefined:!!data.epochs&&!!data.attemptId)?data:null;
  }catch{return null;}
}

export async function openFacilityMove(key:Uint8Array,token:string,school:string,value:string){
  return (await openFacilityMoveAttempt(key,token,school,value))?.selection??null;
}
// Exact source reservation and exact target interval (not every overlapping
// interval). Native room lock and overlap rules remain authoritative across
// processes, devices and other intervals. No raw keys stored; pending no TTL.
const registry=globalThis as typeof globalThis&{eduverseFacilityMoveFenceV1?:Map<string,Fence>};
const fences=registry.eduverseFacilityMoveFenceV1??=new Map<string,Fence>();
type Room={school:string;category:string;facility:string};
const sourceKey=(token:string,s:Room,reservation:string)=>createHash('sha256')
  .update(JSON.stringify([binding(token),s.school,s.category,s.facility,'cancel',reservation])).digest('hex');
const targetKey=(token:string,s:Room,t:Pick<FacilityMoveInterval,'startsAt'|'endsAt'>)=>createHash('sha256')
  .update(JSON.stringify([binding(token),s.school,s.category,s.facility,'book',Date.parse(t.startsAt),Date.parse(t.endsAt)])).digest('hex');
const pair=(token:string,s:FacilityMoveScope,t:FacilityMoveInterval)=>[sourceKey(token,s,s.reservation),targetKey(token,s,t)];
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

export function facilityMoveEpochs(token:string,scope:FacilityMoveScope,target:FacilityMoveInterval):[string,string]|null{
  const keys=pair(token,scope,target),a=state(keys[0]),b=state(keys[1]);
  return a&&b&&keys[0]!==keys[1]&&a.pending===null&&b.pending===null?[a.epoch,b.epoch]:null;
}
export function facilityMoveSourceBlocked(token:string,scope:FacilityMoveScope){
  sweep();const current=fences.get(sourceKey(token,scope,scope.reservation));return current?current.pending!==null:fences.size>=8192;
}
type Attempt={selection:FacilityMoveSelection;epochs?:[string,string];attemptId?:string};
export function claimFacilityMove(token:string,value:Attempt){
  return value.selection.kind==='review'&&!!value.epochs&&!!value.attemptId&&
    claimKeys(pair(token,value.selection.scope,value.selection.review.target),value.epochs,value.attemptId);
}
export function finishFacilityMove(token:string,value:Attempt){
  return value.selection.kind==='review'&&!!value.attemptId&&finishKeys(pair(token,value.selection.scope,value.selection.review.target),value.attemptId);
}
export function claimLegacyFacilityAction(token:string,school:string,change:{kind:'cancel';category:string;facility:string;reservation:string}|
  {kind:'book';category:string;facility:string;startsAt:string;endsAt:string}){
  const scope={school,category:change.category,facility:change.facility};
  const k=change.kind==='cancel'?sourceKey(token,scope,change.reservation):targetKey(token,scope,change);
  return legacy([k]);
}
export function finishLegacyFacilityAction(claim:{keys:string[];owner:string}){finishKeys(claim.keys,claim.owner);}
