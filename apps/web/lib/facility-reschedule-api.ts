import 'server-only';
import {ApiError,response} from './api';
import {z} from 'zod';
import {membershipSchema} from './contracts';
import {facilityCaps} from './facility-contracts';
import {exactFacilityMoveEndpoint,verifyFacilityMoveReceipt,verifyFacilityMoveReview,
  type FacilityMoveInterval,type FacilityMoveReview,type FacilityMoveScope} from './facility-reschedule-contracts';

const privateCache=new Set(['no-store','private','no-cache','max-age=0','must-revalidate']);
async function completePrivate(r:Response,allowed:number[],max=8192){
  const cache=r.headers.get('cache-control')?.split(',').map(v=>v.trim().toLowerCase())??[];
  const unique=new Set(cache),age=r.headers.get('age'),encoding=r.headers.get('content-encoding'),length=r.headers.get('content-length');
  const fail=()=>Error('Unverified exact private response');
  if(!allowed.includes(r.status)||r.redirected||r.headers.has('content-range')||!unique.has('no-store')||
    unique.size!==cache.length||cache.some(v=>!privateCache.has(v))||(age!==null&&age!=='0')||
    (encoding!==null&&encoding.trim().toLowerCase()!=='identity')||
    (length!==null&&(!/^\d{1,6}$/.test(length)||Number(length)>max))){
    void r.body?.cancel().catch(()=>{});throw fail();
  }
  const reader=r.body?.getReader(),buffer=new Uint8Array(max);let size=0;
  try{
    if(reader)for(;;){const {done,value}=await reader.read();if(done)break;
      if(value.byteLength>max-size)throw fail();buffer.set(value,size);size+=value.byteLength;}
    if(length!==null&&Number(length)!==size)throw fail();
    // The exact native 404 means no historical proof, not a current-state or
    // ownership claim. Never expose, parse or trust its error payload.
    if(r.status===404)return null;
    if(!reader||!/^application\/json(?:\s*;\s*charset\s*=\s*(?:utf-8|"utf-8"))?$/i.test(r.headers.get('content-type')?.trim()??''))throw fail();
    const raw=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true}).decode(buffer.subarray(0,size));
    const parsed:unknown=JSON.parse(raw),objects:Set<string>[]=[],property=/\s*:/y;
    for(const match of raw.matchAll(/"(?:[^"\\]|\\.)*"|[{}]/gs)){
      if(match[0]==='{'){objects.push(new Set());continue;}
      if(match[0]==='}'){objects.pop();continue;}
      property.lastIndex=match.index+match[0].length;
      if(!property.test(raw))continue;
      const name:string=JSON.parse(match[0]),fields=objects.at(-1);
      if(!fields||fields.has(name))throw fail();fields.add(name);
    }
    return parsed;
  }finally{if(reader){await reader.cancel().catch(()=>{});reader.releaseLock();}}
}
async function rawReceipt(path:string,token:string){
  // Same fixed server origin and bearer fetch as the existing API helper,
  // except preserve the raw 404 envelope for fail-closed negative evidence.
  const base=new URL(process.env.EDUVERSE_API_ORIGIN??'http://localhost:8080');
  if(!['https:','http:'].includes(base.protocol))throw Error('Invalid API origin');
  return fetch(new URL(path,base.origin),{method:'GET',headers:{Accept:'application/json',Authorization:'Bearer '+token},
    redirect:'error',cache:'no-store',signal:AbortSignal.timeout(8000)});
}
async function currentMembership(token:string,school:string){
  const rows=z.array(membershipSchema.strict()).max(200).parse(await completePrivate(await response('/api/v1/me/schools',token),[200],65536));
  if(new Set(rows.map(r=>r.id)).size!==rows.length||rows.some(r=>new Set(r.permissions).size!==r.permissions.length))throw Error('Unverified memberships');
  return rows.find(r=>r.id===school)??null;
}
export async function currentFacilityMoveBooker(token:string,scope:FacilityMoveScope){
  const before=await currentMembership(token,scope.school);
  if(!before||!before.permissions.includes('facilities.reservations.book'))return null;
  const caps=facilityCaps.strict().parse(await completePrivate(await response('/api/v1/schools/'+scope.school+'/facilities/capabilities',token),[200]));
  const after=await currentMembership(token,scope.school);
  return caps.canBook&&after&&after.permissions.includes('facilities.reservations.book')?{school:after,caps}:null;
}
export async function readFacilityMoveReview(token:string,scope:FacilityMoveScope,source:FacilityMoveInterval,target:FacilityMoveInterval){
  const query=new URLSearchParams({startsAt:target.startsAt,endsAt:target.endsAt});
  const r=await response(exactFacilityMoveEndpoint(scope)+'/reschedule-review?'+query,token);
  return verifyFacilityMoveReview(await completePrivate(r,[200]),scope,source,target);
}
export async function readFacilityMoveReceipt(token:string,scope:FacilityMoveScope,review:FacilityMoveReview){
  const query=new URLSearchParams({startsAt:review.target.startsAt,endsAt:review.target.endsAt,
    timezone:review.target.timezone,expectedFingerprint:review.fingerprint});
  const r=await rawReceipt(exactFacilityMoveEndpoint(scope)+'/reschedule-receipt?'+query,token);
  const value=await completePrivate(r,[200,404]);
  return r.status===404?null:verifyFacilityMoveReceipt(value,review,200);
}
export async function submitFacilityMove(token:string,scope:FacilityMoveScope,review:FacilityMoveReview){
  let r:Response;
  try{r=await response(exactFacilityMoveEndpoint(scope)+'/reschedule',token,{startsAt:review.target.startsAt,endsAt:review.target.endsAt,
    timezone:review.target.timezone,expectedFingerprint:review.fingerprint},'POST');}
  catch(cause){if(cause instanceof ApiError)return {status:cause.status,body:null};throw cause;}
  return {status:r.status,body:await completePrivate(r,[200,201]).catch(()=>null)};
}
