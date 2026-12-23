import 'server-only';
import {createHmac} from 'node:crypto';
import {z} from 'zod';
import {memberships,response} from './api';
import {key,sessionToken} from './auth';

const MAX=4096;
const invalid=()=>Error('Unverified school accent context');
export const accentSchoolId=z.uuid().refine(s=>s===s.toLowerCase()&&s!=='00000000-0000-0000-0000-000000000000');
const slug=z.string().max(63).regex(/^[a-z0-9]+(?:-[a-z0-9]+)*$/);
export const accentColor=z.string().regex(/^#[0-9A-Fa-f]{6}$/);
export const accentContext=z.strictObject({
 schoolId:accentSchoolId,slug,displayName:z.string().max(160),brandColor:accentColor,
 timezone:z.string().max(64),locale:z.string().max(35),publicEnabled:z.boolean(),
 brandRevision:z.number().int().min(0).max(Number.MAX_SAFE_INTEGER)
});
export type AccentContext=z.infer<typeof accentContext>;
export function sameAccent(a:AccentContext,b:AccentContext){
 return a.schoolId===b.schoolId&&a.slug===b.slug&&a.displayName===b.displayName&&
 a.brandColor===b.brandColor&&a.timezone===b.timezone&&a.locale===b.locale&&
 a.publicEnabled===b.publicEnabled&&a.brandRevision===b.brandRevision;
}
export function accentSessionProof(token:string){
 return createHmac('sha256',key()).update('reviewed-school-accent-v1\0').update(token).digest('hex');
}
const cacheDirectives=new Set(['no-store','private','no-cache','must-revalidate','max-age=0']);
const encodings=new Set(['identity','gzip','br','deflate']);
export async function exactAccentReply(reply:Response,schoolId:string){
 const h=reply.headers,cache=(h.get('cache-control')??'').split(',').map(v=>v.trim().toLowerCase());
 const length=h.get('content-length'),age=h.get('age'),coding=h.get('content-encoding')?.trim().toLowerCase();
 if(reply.status!==200||reply.redirected||h.has('content-range')||!cache.includes('no-store')||
 !cache.every(v=>cacheDirectives.has(v))||new Set(cache).size!==cache.length||(age!==null&&age!=='0')||
 (coding!==undefined&&!encodings.has(coding))||(length!==null&&(!/^(?:0|[1-9][0-9]{0,4})$/.test(length)||Number(length)>MAX))||
 !/^application\/json(?:[ \t]*;[ \t]*charset[ \t]*=[ \t]*(?:utf-8|"utf-8"))?$/i.test(h.get('content-type')??'')){
  void reply.body?.cancel().catch(()=>{});throw invalid();
 }
 const reader=reply.body?.getReader();if(!reader)throw invalid();
 try{
  let size=0,raw='';const decoder=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true});
  for(;;){const {done,value}=await reader.read();if(done)break;size+=value.byteLength;if(size>MAX)throw invalid();raw+=decoder.decode(value,{stream:true});}
  if((!coding||coding==='identity')&&length!==null&&Number(length)!==size)throw invalid();
  raw+=decoder.decode();
  // The contract is a flat object of eight scalars; lexically reject duplicate
  // (including escaped) property names and non-integral revision spellings.
  const seen=new Set<string>(),property=/\s*:/y;let depth=0;
  for(const item of raw.matchAll(/"(?:[^"\\]|\\.)*"|[{}\[\]]|-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?/gs)){
   const v=item[0];if(v==='{'&&++depth===1)continue;
   if(v==='}'){if(--depth!==0)throw invalid();continue;}
   if(v==='{'||v==='['||v===']'||depth!==1)throw invalid();
   if(v[0]==='"'){property.lastIndex=item.index+v.length;if(property.test(raw)){const name:string=JSON.parse(v);if(seen.has(name))throw invalid();seen.add(name);}}
   else if(!/^(?:0|[1-9][0-9]*)$/.test(v)||!Number.isSafeInteger(Number(v)))throw invalid();
  }
  if(depth!==0||seen.size!==8)throw invalid();
  const parsed=accentContext.parse(JSON.parse(raw));if(parsed.schoolId!==schoolId)throw invalid();
  return parsed;
 }finally{await reader.cancel().catch(()=>{});reader.releaseLock();}
}
const path=(id:string)=>'/api/v1/schools/'+accentSchoolId.parse(id)+'/branding/accent';
async function currentManager(token:string,schoolId:string){
 if(await sessionToken()!==token)return null;
 const schools=await memberships(token,{requireCompleteResponse:true});
 if(await sessionToken()!==token||schools.some(s=>!accentSchoolId.safeParse(s.id).success)||
 new Set(schools.map(s=>s.id.toLowerCase())).size!==schools.length)return null;
 const school=schools.find(s=>s.id===schoolId);
 return school?.permissions.includes('schools.brand.configure')?school:null;
}
export async function readReviewedAccent(token:string,schoolId:string){
 const before=await currentManager(token,schoolId);if(!before)throw invalid();
 const result=await exactAccentReply(await response(path(schoolId),token),schoolId);
 const after=await currentManager(token,schoolId);
 if(!after||before.slug!==result.slug||after.slug!==result.slug||await sessionToken()!==token)throw invalid();
 return result;
}
export async function putReviewedAccent(token:string,before:AccentContext,target:string){
 const body={expectedSlug:before.slug,expectedColor:before.brandColor,expectedRevision:before.brandRevision,
  expectedPublicEnabled:before.publicEnabled,brandColor:target};
 return exactAccentReply(await response(path(before.schoolId),token,body,'PUT'),before.schoolId);
}

 // Process-local replay protection only. The native exact CAS is authoritative
 // across processes/devices and restarts. Keep pending claims without expiry;
 // after dispatch, the same session/school/revision stays spent for 20 minutes,
 // covering the current Web session's 15-minute maximum. No eviction of live
 // entries, no raw bearer or school identifiers retained, fail closed at cap.
type AccentFence={pending:boolean;until:number;owner:symbol};
const registry=globalThis as typeof globalThis&{eduverseReviewedAccentFenceV1?:Map<string,AccentFence>};
const fences=registry.eduverseReviewedAccentFenceV1??=new Map<string,AccentFence>();
const fenceTtl=20*60_000;
function fenceKey(token:string,before:AccentContext){
 return createHmac('sha256',key()).update('reviewed-accent-dispatch-v1\0')
 .update(JSON.stringify([token,before.schoolId,before.brandRevision])).digest('hex');
}
export function claimAccentDispatch(token:string,before:AccentContext){
 const now=Date.now();
 for(const [k,v] of fences)if(!v.pending&&v.until<=now)fences.delete(k);
 const id=fenceKey(token,before);if(fences.has(id)||fences.size>=8192)return null;
 const owner=Symbol();fences.set(id,{pending:true,until:0,owner});return {id,owner};
}
export function finishAccentDispatch(claim:{id:string;owner:symbol}){
 const entry=fences.get(claim.id);if(entry?.owner===claim.owner){
  entry.pending=false;entry.until=Date.now()+fenceTtl;
 }
}
