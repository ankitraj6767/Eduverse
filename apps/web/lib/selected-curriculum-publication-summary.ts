import 'server-only';
import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {ApiError,memberships,response} from './api';
import {sessionToken} from './auth';

export const selectedPublicationId=z.uuid().refine(v=>v.length===36&&v===v.toLowerCase()&&v!=='00000000-0000-0000-0000-000000000000');
const id=selectedPublicationId;
const scope=z.strictObject({schoolId:id,yearId:id,termId:id,classId:id});
const selection=scope.extend({subjectIds:z.array(id).min(1).max(50).refine(v=>new Set(v).size===v.length)});
export type SelectedPublicationScope=z.output<typeof scope>;
export type SelectedPublicationChoice=z.output<typeof selection>;
const label=z.string().min(1).max(160).refine(v=>!!v.trim()&&!/[\p{Cc}\p{Cs}]/u.test(v));
const dates={startsOn:z.iso.date(),endsOn:z.iso.date()};
const year=z.strictObject({id,label,...dates}).refine(v=>v.startsOn<=v.endsOn);
const term=year;
const cls=z.strictObject({id,yearId:id,label,section:label.max(80)});
const subject=z.strictObject({id,code:z.string().min(1).max(24).regex(/^[A-Z0-9][A-Z0-9_-]{0,23}(?![\s\S])/),label});
const unique=<T extends {id:string}>(rows:T[])=>new Set(rows.map(v=>v.id)).size===rows.length;
const years=z.array(year).max(200).refine(unique);
const classes=z.array(cls).max(400).refine(unique);
const terms=z.array(term).max(100).refine(unique);
const subjects=z.array(subject).max(400).refine(unique);
const catalogue=z.strictObject({year,classes,terms,subjects}).refine(v=>v.terms.every(t=>t.startsOn>=v.year.startsOn&&t.endsOn<=v.year.endsOn));
export type SelectedPublicationCatalogue=z.output<typeof catalogue>;
const caps=z.strictObject({canRead:z.boolean(),canDraft:z.boolean(),canPublish:z.boolean()});
const result=scope.extend({subjects:z.array(z.strictObject({subjectId:id,publishedObjectiveCount:z.number().int().min(1).max(12).nullable()})).min(1).max(50)});
const issuer='eduverse-web',audience='eduverse-curriculum-selected-publications-v1',ttl=480;
const digest=(value:string)=>createHash('sha256').update(value).digest('hex');
const time=z.number().int().nonnegative().max(Number.MAX_SAFE_INTEGER);
const hex=z.string().length(64).regex(/^[0-9a-f]{64}$/);
const basis=z.strictObject({schoolId:id,yearId:id,catalogueDigest:hex});
const claims=z.strictObject({iss:z.literal(issuer),aud:z.literal(audience),iat:time,exp:time,binding:hex,basis});
const ticket=z.string().max(1500).regex(/^[A-Za-z0-9_-]+\.\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+(?![\s\S])/);
const sorted=<T extends {id:string}>(v:T[])=>[...v].sort((a,b)=>a.id<b.id?-1:a.id>b.id?1:0);
function catalogueDigest(v:SelectedPublicationCatalogue){
 return digest(JSON.stringify({...v,classes:sorted(v.classes),terms:sorted(v.terms),subjects:sorted(v.subjects)}));
}
export function hasPublicationSummaryGrants(permissions:readonly string[]){
 return permissions.includes('academics.read')&&permissions.includes('curriculum_objectives.read');
}
export function selectedPublicationPagePath(school:string,yearId?:string){
 const path='/workspace/'+id.parse(school)+'/curriculum-objectives/selected-publication-summary';
 return yearId===undefined?path:path+'?'+new URLSearchParams({yearId:id.parse(yearId)});
}
const root=(school:string)=>'/api/v1/schools/'+id.parse(school);
const yearPath=(school:string,yearId:string)=>root(school)+'/academic-years/'+id.parse(yearId);
const summaryPath=(x:SelectedPublicationChoice)=>yearPath(x.schoolId,x.yearId)+'/terms/'+x.termId+'/classes/'+x.classId+'/curriculum-objectives/selected-publication-summary';
const invalid=()=>Error('Unverified selected curriculum publication observation');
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
export async function currentPublicationSummaryReader(token:string,school:string){
 if(!id.safeParse(school).success)return null;
 await same(token);
 const rows=await memberships(token,{requireCompleteResponse:true});
 await same(token);
 if(rows.some(v=>!id.safeParse(v.id).success)||new Set(rows.map(v=>v.id)).size!==rows.length)return null;
 const exact=rows.find(v=>v.id===school);
 if(!exact||!hasPublicationSummaryGrants(exact.permissions))return null;
 const capability=caps.parse(await wire(await response(root(school)+'/curriculum-objectives/capabilities',token),4096));
 await same(token);
 return capability.canRead?exact:null;
}
async function requireReader(token:string,school:string){
 const reader=await currentPublicationSummaryReader(token,school);
 if(!reader)throw new ApiError(403);
 return reader;
}
async function readYears(token:string,school:string){
 await same(token);return years.parse(await wire(await response(root(school)+'/academic-years',token),512*1024));
}
export async function loadPublicationSummaryCatalogue(token:string,school:string,yearId?:string){
 await requireReader(token,school);
 const available=await readYears(token,school),selected=yearId===undefined?undefined:available.find(v=>v.id===yearId);
 if(yearId!==undefined&&(!id.safeParse(yearId).success||!selected))throw new ApiError(404);
 let data:SelectedPublicationCatalogue|null=null;
 if(selected){
  await same(token);
  const path=yearPath(school,selected.id);
  const [c,t,s]=await Promise.all([
   response(path+'/classes',token).then(r=>wire(r,512*1024)).then(v=>classes.parse(v)),
   response(path+'/terms',token).then(r=>wire(r,512*1024)).then(v=>terms.parse(v)),
   response(path+'/subjects',token).then(r=>wire(r,512*1024)).then(v=>subjects.parse(v)),
  ]);
  if(c.some(v=>v.yearId!==selected.id))throw invalid();
  data=catalogue.parse({year:selected,classes:c,terms:t,subjects:s});
 }
 const reader=await requireReader(token,school);
 await same(token);
 return {reader,years:available,data};
}
export async function sealPublicationSummaryCatalogue(key:Uint8Array,token:string,school:string,data:SelectedPublicationCatalogue){
 const checked=basis.parse({schoolId:school,yearId:data.year.id,catalogueDigest:catalogueDigest(catalogue.parse(data))});
 const now=Math.floor(Date.now()/1000);
 return ticket.parse(await new EncryptJWT({binding:digest(token),basis:checked})
  .setProtectedHeader({alg:'dir',enc:'A256GCM'}).setIssuer(issuer).setAudience(audience).setIssuedAt(now).setExpirationTime(now+ttl).encrypt(key));
}
export async function openPublicationSummaryCatalogue(key:Uint8Array,token:string,school:string,raw:unknown){
 if(!id.safeParse(school).success||!ticket.safeParse(raw).success)return null;
 try{
  const {payload,protectedHeader}=await jwtDecrypt(ticket.parse(raw),key,{issuer,audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],
   requiredClaims:['iss','aud','iat','exp'],maxTokenAge:ttl});
  const p=claims.safeParse(payload),now=Math.floor(Date.now()/1000);
  if(Object.keys(protectedHeader).sort().join(',')!=='alg,enc'||protectedHeader.alg!=='dir'||protectedHeader.enc!=='A256GCM'||
   !p.success||p.data.iat>now||p.data.exp<=now||p.data.exp<=p.data.iat||p.data.exp-p.data.iat>ttl||
   p.data.binding!==digest(token)||p.data.basis.schoolId!==school)return null;
  return p.data.basis;
 }catch{return null;}
}
export function parsePublicationSummaryChoice(schoolId:string,yearId:string,form:FormData){
 if(form.getAll('termId').length!==1||form.getAll('classId').length!==1||form.getAll('confirmed').length!==1||form.get('confirmed')!=='yes')return null;
 const parsed=selection.safeParse({schoolId,yearId,termId:form.get('termId'),classId:form.get('classId'),subjectIds:form.getAll('subjectId')});
 return parsed.success?parsed.data:null;
}
export type SelectedPublicationSummaryRow={subjectId:string;code:string;label:string;publishedObjectiveCount:number|null};
export async function observePublicationSummary(token:string,raw:SelectedPublicationChoice,expected:unknown){
 const x=selection.parse(raw),review=basis.parse(expected);
 if(review.schoolId!==x.schoolId||review.yearId!==x.yearId)throw invalid();
 const loaded=await loadPublicationSummaryCatalogue(token,x.schoolId,x.yearId),d=loaded.data;
 if(!d||catalogueDigest(d)!==review.catalogueDigest||!d.terms.some(v=>v.id===x.termId)||
   !d.classes.some(v=>v.id===x.classId)||x.subjectIds.some(k=>!d.subjects.some(v=>v.id===k)))throw invalid();
 // The native POST is a read-only exact complete selection, never a publish or write.
 await same(token);
 const rawResult=await wire(await response(summaryPath(x),token,{subjectIds:x.subjectIds},'POST'),16384);
 const parsed=result.parse(rawResult),actualIds=parsed.subjects.map(v=>v.subjectId);
 if(parsed.schoolId!==x.schoolId||parsed.yearId!==x.yearId||parsed.classId!==x.classId||parsed.termId!==x.termId||
   JSON.stringify(actualIds)!==JSON.stringify([...x.subjectIds].sort()))throw invalid();
 await requireReader(token,x.schoolId);await same(token);
 return parsed.subjects.map(v=>{
  const item=d.subjects.find(s=>s.id===v.subjectId)!;
  return {subjectId:v.subjectId,code:item.code,label:item.label,publishedObjectiveCount:v.publishedObjectiveCount};
 });
}
