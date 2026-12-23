import 'server-only';
import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {ApiError,memberships,response} from './api';
import {sessionToken} from './auth';
import {newPeriodSchema,termWeekdays} from './curriculum-contracts';

export const placementPreviewId=z.uuid().refine(v=>v.length===36&&v===v.toLowerCase()&&v!=='00000000-0000-0000-0000-000000000000');
const id=placementPreviewId;
export const placementPreviewScope=z.strictObject({schoolId:id,yearId:id,classId:id,termId:id});
export type PlacementPreviewScope=z.output<typeof placementPreviewScope>;
const label=z.string().min(1).max(160).refine(v=>!!v.trim()&&!/[\p{Cc}\p{Cs}]/u.test(v));
const term=z.strictObject({id,label,startsOn:z.iso.date(),endsOn:z.iso.date()}).refine(v=>v.startsOn<=v.endsOn);
const cls=z.strictObject({id,yearId:id,label,section:label.max(80)});
const subject=z.strictObject({id,code:z.string().regex(/^[A-Z0-9][A-Z0-9_-]{0,23}(?![\s\S])/),label});
const unique=<T extends {id:string}>(v:T[])=>new Set(v.map(x=>x.id)).size===v.length;
const result=placementPreviewScope.extend({observation:z.enum(['CLASH','NO_RECORDED_CLASH'])});
const data=z.strictObject({year:term,cls,term,subjects:z.array(subject).max(400).refine(unique)});
export type PlacementPreviewCatalogue=z.output<typeof data>;
const issuer='eduverse-web',audience='eduverse-manual-timetable-preview-v1',ttl=480;
const digest=(value:string)=>createHash('sha256').update(value).digest('hex');
const tick=z.number().int().nonnegative().max(Number.MAX_SAFE_INTEGER);
const hex=z.string().regex(/^[0-9a-f]{64}(?![\s\S])/);
const basis=placementPreviewScope.extend({catalogueDigest:hex});
const claims=z.strictObject({iss:z.literal(issuer),aud:z.literal(audience),iat:tick,exp:tick,binding:hex,basis});
const ticket=z.string().max(1500).regex(/^[A-Za-z0-9_-]+\.\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+(?![\s\S])/);
const catalogueDigest=(v:PlacementPreviewCatalogue)=>digest(JSON.stringify({...v,subjects:[...v.subjects].sort((a,b)=>a.id<b.id?-1:a.id>b.id?1:0)}));
export function placementPreviewPath(s:PlacementPreviewScope){
 const x=placementPreviewScope.parse(s);
 return '/workspace/'+x.schoolId+'/timetable/placement-preview?'+new URLSearchParams({year:x.yearId,class:x.classId,term:x.termId});
}
const root=(x:PlacementPreviewScope)=>'/api/v1/schools/'+x.schoolId+'/academic-years';
const yearPath=(x:PlacementPreviewScope)=>root(x)+'/'+x.yearId;
const classPath=(x:PlacementPreviewScope)=>yearPath(x)+'/classes/'+x.classId;
const nativePath=(x:PlacementPreviewScope)=>classPath(x)+'/terms/'+x.termId+'/timetable/placement-preview';
const invalid=()=>Error('Unverified manual placement preview');
const directives=new Set(['no-store','private','no-cache','must-revalidate','max-age=0']);
const encodings=new Set(['identity','gzip','br','deflate']);
function parse(raw:string):unknown{
 const objects:Set<string>[]=[],property=/\s*:/y;let depth=0;
 for(const token of raw.matchAll(/"(?:[^"\\]|\\.)*"|[{}\[\]]|-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?/gs)){
  if(token[0]==='{'||token[0]==='['){if(++depth>8)throw invalid();if(token[0]==='{')objects.push(new Set());continue;}
  if(token[0]==='}'||token[0]===']'){if(--depth<0)throw invalid();if(token[0]==='}')objects.pop();continue;}
  if(token[0][0]!=='"'){if(!/^(?:0|[1-9][0-9]*)$/.test(token[0])||!Number.isSafeInteger(Number(token[0])))throw invalid();continue;}
  property.lastIndex=token.index+token[0].length;
  if(property.test(raw)){const key:string=JSON.parse(token[0]),object=objects.at(-1);if(!object||object.has(key))throw invalid();object.add(key);}
 }
 return JSON.parse(raw);
}
async function wire(reply:Response,max:number){
 const h=reply.headers,cache=(h.get('cache-control')??'').split(',').map(v=>v.trim().toLowerCase()),length=h.get('content-length'),
  age=h.get('age'),coding=h.get('content-encoding')?.trim().toLowerCase();
 if(reply.status!==200||reply.redirected||h.has('content-range')||!cache.includes('no-store')||
   new Set(cache).size!==cache.length||!cache.every(v=>directives.has(v))||(age!==null&&age!=='0')||
   (coding!==undefined&&!encodings.has(coding))||
   (length!==null&&(!/^(?:0|[1-9][0-9]{0,6})$/.test(length)||Number(length)>max))||
   !/^application\/json(?:[ \t]*;[ \t]*charset[ \t]*=[ \t]*(?:utf-8|"utf-8"))?$/i.test(h.get('content-type')??'')){
  void reply.body?.cancel().catch(()=>{});throw invalid();
 }
 const reader=reply.body?.getReader();if(!reader)throw invalid();
 try{
  let raw='',bytes=0;const utf8=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true});
  for(;;){const part=await reader.read();if(part.done)break;bytes+=part.value.byteLength;if(bytes>max)throw invalid();raw+=utf8.decode(part.value,{stream:true});}
  if((!coding||coding==='identity')&&length!==null&&bytes!==Number(length))throw invalid();
  return parse(raw+utf8.decode());
 }finally{await reader.cancel().catch(()=>{});reader.releaseLock();}
}

async function same(token:string){if(await sessionToken()!==token)throw new ApiError(403);}
async function current(token:string,school:string){
 await same(token);const rows=await memberships(token,{requireCompleteResponse:true});await same(token);
 if(rows.some(v=>!id.safeParse(v.id).success)||!unique(rows))throw new ApiError(403);
 const reader=rows.find(v=>v.id===school);
 if(!reader||!['academics.read','academics.manage'].every(p=>reader.permissions.includes(p)))throw new ApiError(403);
 return reader;
}
export async function loadPlacementPreviewCatalogue(token:string,raw:PlacementPreviewScope){
 const x=placementPreviewScope.parse(raw);await current(token,x.schoolId);
 const y=z.array(term).max(200).refine(unique).parse(await wire(await response(root(x),token),512*1024)).find(v=>v.id===x.yearId);
 if(!y)throw new ApiError(404);
 await same(token);
 const [classes,terms,subjects]=await Promise.all([
  response(yearPath(x)+'/classes',token).then(r=>wire(r,512*1024)).then(v=>z.array(cls).max(400).refine(unique).parse(v)),
  response(classPath(x)+'/timetable-terms',token).then(r=>wire(r,512*1024)).then(v=>z.array(term).max(100).refine(unique).parse(v)),
  response(yearPath(x)+'/subjects',token).then(r=>wire(r,512*1024)).then(v=>z.array(subject).max(400).refine(unique).parse(v)),
 ]);
 if(classes.some(v=>v.yearId!==x.yearId)||terms.some(v=>v.startsOn<y.startsOn||v.endsOn>y.endsOn))throw invalid();
 const c=classes.find(v=>v.id===x.classId),t=terms.find(v=>v.id===x.termId);if(!c||!t)throw new ApiError(404);
 const reader=await current(token,x.schoolId);return {reader,catalogue:data.parse({year:y,cls:c,term:t,subjects})};
}
export async function sealPlacementPreview(key:Uint8Array,token:string,x:PlacementPreviewScope,v:PlacementPreviewCatalogue){
 const now=Math.floor(Date.now()/1000),checked=basis.parse({...placementPreviewScope.parse(x),catalogueDigest:catalogueDigest(data.parse(v))});
 return ticket.parse(await new EncryptJWT({binding:digest(token),basis:checked}).setProtectedHeader({alg:'dir',enc:'A256GCM'})
  .setIssuer(issuer).setAudience(audience).setIssuedAt(now).setExpirationTime(now+ttl).encrypt(key));
}
export async function openPlacementPreview(key:Uint8Array,token:string,raw:unknown,x:PlacementPreviewScope){
 if(!ticket.safeParse(raw).success||!placementPreviewScope.safeParse(x).success)return null;
 try{
  const {payload,protectedHeader}=await jwtDecrypt(ticket.parse(raw),key,{issuer,audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],
   requiredClaims:['iss','aud','iat','exp'],maxTokenAge:ttl});
  const parsed=claims.safeParse(payload),now=Math.floor(Date.now()/1000);
  if(Object.keys(protectedHeader).sort().join(',')!=='alg,enc'||protectedHeader.alg!=='dir'||protectedHeader.enc!=='A256GCM'||!parsed.success)return null;
  const p=parsed.data;
  if(p.iat>now||p.exp<=now||p.exp<=p.iat||p.exp-p.iat>ttl||p.binding!==digest(token)||
   Object.entries(x).some(([k,v])=>p.basis[k as keyof PlacementPreviewScope]!==v))return null;
  return p.basis;
 }catch{return null;}
}
export function parsePlacementPreview(form:FormData){
 const keys=['subjectId','weekday','startsAt','endsAt','room','teacherSubject','confirmed'] as const;
 if(keys.some(k=>form.getAll(k).length!==1)||form.get('confirmed')!=='yes')return null;
 const fields=Object.fromEntries(keys.slice(0,-1).map(k=>[k,form.get(k)]));
 if(typeof fields.subjectId!=='string'||!id.safeParse(fields.subjectId).success||
    typeof fields.weekday!=='string'||!/[1-7](?![\s\S])/.test(fields.weekday)||fields.weekday.length!==1||
    [fields.startsAt,fields.endsAt].some(v=>typeof v!=='string'||v.length!==5)||
    [fields.teacherSubject,fields.room].some(v=>typeof v!=='string'||/[\uFFFD\p{Cc}\p{Cs}]/u.test(v)))return null;
 const parsed=newPeriodSchema.safeParse(fields);return parsed.success?parsed.data:null;
}
export async function observePlacementPreview(token:string,x:PlacementPreviewScope,raw:ReturnType<typeof parsePlacementPreview>,review:unknown){
 const proof=basis.parse(review);if(!raw||Object.entries(x).some(([k,v])=>proof[k as keyof PlacementPreviewScope]!==v))throw invalid();
 const loaded=await loadPlacementPreviewCatalogue(token,x),v=loaded.catalogue;
 if(catalogueDigest(v)!==proof.catalogueDigest||!v.subjects.some(s=>s.id===raw.subjectId)||!termWeekdays(v.term).some(d=>d.value===raw.weekday))throw invalid();
 await same(token);
 const observed=result.parse(await wire(await response(nativePath(x),token,raw,'POST'),4096));
 if(Object.entries(x).some(([k,v])=>observed[k as keyof PlacementPreviewScope]!==v))throw invalid();
 await current(token,x.schoolId);return observed.observation;
}
