import 'server-only';
import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {ApiError,memberships} from './api';
import {sessionToken} from './auth';

export const RELEASE_ASSIGNED_REPORT='reports.cards.publish';
export const releaseReviewerId=z.uuid().refine(v=>v.length===36&&v===v.toLowerCase()&&v!=='00000000-0000-0000-0000-000000000000');
const id=releaseReviewerId;
const paired=z.string().length(73).refine(v=>v[36]==='~'&&id.safeParse(v.slice(0,36)).success&&id.safeParse(v.slice(37)).success);
const cohort=z.strictObject({schoolId:id,yearId:id,termId:id,classId:id});
const learner=cohort.extend({studentId:id});
const number=z.number().int().nonnegative().max(Number.MAX_SAFE_INTEGER);
const version=number.min(1);
const exact=learner.extend({cardId:id,currentDraftVersion:version,reviewRevision:number.max(Number.MAX_SAFE_INTEGER-1)});
const status=exact.extend({approvedVersion:version.nullable(),releasedVersion:version.nullable()}).refine(v=>
 (v.approvedVersion===null||v.approvedVersion<=v.currentDraftVersion)&&(v.releasedVersion===null||v.approvedVersion!==null&&v.releasedVersion<=v.approvedVersion)&&
 (v.reviewRevision>0||v.approvedVersion===null&&v.releasedVersion===null));
const release=exact.extend({intent:z.literal('RELEASE'),observedState:z.enum(['MATCHES_RECORDED_STATE','DOES_NOT_MATCH_RECORDED_STATE'])});
const cursor={cohortsAfter:paired.optional(),learnersAfter:id.optional()};
const state=z.discriminatedUnion('step',[
 z.strictObject({step:z.literal('cohorts'),schoolId:id,cohortsAfter:paired}),
 z.strictObject({step:z.literal('learners'),cohort,...cursor}),
 z.strictObject({step:z.literal('status'),learner,...cursor}),
 z.strictObject({step:z.literal('release'),exact,...cursor}),
]);
export type ReleaseReviewerState=z.output<typeof state>;
type Cohort=z.output<typeof cohort>;
type Learner=z.output<typeof learner>;
type Exact=z.output<typeof exact>;
const issuer='eduverse-web',audience='eduverse-assigned-release-observation-v1',ttl=480;
const digest=(v:string)=>createHash('sha256').update(v).digest('hex');
const ticket=z.string().max(1500).regex(/^[A-Za-z0-9_-]+\.\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+(?![\s\S])/);
const claims=z.strictObject({iss:z.literal(issuer),aud:z.literal(audience),iat:number,exp:number,binding:z.string().regex(/^[a-f0-9]{64}(?![\s\S])/),state});
const schoolOf=(s:ReleaseReviewerState)=>s.step==='cohorts'?s.schoolId:s.step==='learners'?s.cohort.schoolId:s.step==='status'?s.learner.schoolId:s.exact.schoolId;
export async function sealReleaseReviewer(key:Uint8Array,token:string,x:ReleaseReviewerState){
 const now=Math.floor(Date.now()/1000);
 return ticket.parse(await new EncryptJWT({binding:digest(token),state:state.parse(x)}).setProtectedHeader({alg:'dir',enc:'A256GCM'})
  .setIssuer(issuer).setAudience(audience).setIssuedAt(now).setExpirationTime(now+ttl).encrypt(key));
}
export async function openReleaseReviewer(key:Uint8Array,token:string,school:string,raw:unknown){
 if(!id.safeParse(school).success||!ticket.safeParse(raw).success)return null;
 try{
  const {payload,protectedHeader}=await jwtDecrypt(ticket.parse(raw),key,{issuer,audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],requiredClaims:['iss','aud','iat','exp'],maxTokenAge:ttl});
  const p=claims.safeParse(payload),now=Math.floor(Date.now()/1000);
  if(Object.keys(protectedHeader).sort().join(',')!=='alg,enc'||protectedHeader.alg!=='dir'||protectedHeader.enc!=='A256GCM'||!p.success||
   p.data.iat>now||p.data.exp<=now||p.data.exp<=p.data.iat||p.data.exp-p.data.iat>ttl||p.data.binding!==digest(token)||schoolOf(p.data.state)!==school)return null;
  return p.data.state;
 }catch{return null;}
}
export const releaseReviewerPath=(school:string)=>'/workspace/'+id.parse(school)+'/assigned-report-release-checks';
export const releaseReviewerHref=(school:string,raw:string)=>releaseReviewerPath(school)+'?'+new URLSearchParams({selected:ticket.parse(raw)});
const display=z.string().min(1).max(160).refine(v=>!!v.trim()&&!/[\p{Cc}\p{Cs}\u061c\u200e\u200f\u202a-\u202e\u2066-\u2069]/u.test(v));
const cohortRow=cohort.extend({cursor:paired,yearLabel:display,termLabel:display,classLabel:display,section:z.union([z.literal(''),display])})
 .refine(v=>v.cursor===v.termId+'~'+v.classId);
const learnerRow=z.strictObject({studentId:id,displayName:display});
const root=(school:string)=>'/api/v1/schools/'+id.parse(school);
const cohortsPath=(school:string)=>root(school)+'/assigned-report-review-cohorts';
const statusPath=(x:Learner)=>root(x.schoolId)+'/academic-years/'+x.yearId+'/terms/'+x.termId+'/classes/'+x.classId+'/students/'+x.studentId+'/report-review-status';
const pageCount=15,limit=16;
const query=(after?:string)=>'?'+new URLSearchParams({limit:String(limit),...(after?{after}:{})});
function selectedPage<T>(rows:T[],key:(v:T)=>string,after?:string){
 let prior=after??'';for(const row of rows){const value=key(row);if(value<=prior)throw invalid();prior=value;}
 return {rows:rows.slice(0,pageCount),next:rows.length>pageCount?key(rows[pageCount-1]):null};
}
function agrees<T extends object>(x:T,v:object){return Object.entries(x).every(([k,value])=>(v as Record<string,unknown>)[k]===value);}
const invalid=()=>Error('Unverified assigned report release observation');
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
export async function currentReleaseReviewer(token:string,school:string){
 await same(token);const rows=await memberships(token,{requireCompleteResponse:true});await same(token);
 if(rows.some(v=>!id.safeParse(v.id).success)||new Set(rows.map(v=>v.id)).size!==rows.length)throw new ApiError(403);
 const reader=rows.find(v=>v.id===school);
 if(!reader||!reader.permissions.includes(RELEASE_ASSIGNED_REPORT))throw new ApiError(403);
 return reader;
}
async function get(token:string,school:string,path:string,headers:Record<string,string>={}){
 await currentReleaseReviewer(token,school);await same(token);
 const base=new URL(process.env.EDUVERSE_API_ORIGIN??'http://localhost:8080');
 if(!['https:','http:'].includes(base.protocol))throw invalid();
 const res=await fetch(new URL(path,base.origin),{method:'GET',headers:{Accept:'application/json',Authorization:'Bearer '+token,...headers},
  redirect:'error',cache:'no-store',signal:AbortSignal.timeout(8000)});
 if(!res.ok){void res.body?.cancel().catch(()=>{});throw new ApiError(res.status);}
 const body=await wire(res,128*1024);
 await currentReleaseReviewer(token,school);return body;
}
export async function releaseReviewerCohorts(token:string,school:string,after?:string){
 if(after!==undefined)paired.parse(after);
 const rows=z.array(cohortRow).max(limit).parse(await get(token,school,cohortsPath(school)+query(after)));
 if(rows.some(v=>v.schoolId!==school))throw invalid();
 return selectedPage(rows,v=>v.cursor,after);
}
export async function releaseReviewerLearners(token:string,raw:Cohort,after?:string){
 const x=cohort.parse(raw);if(after!==undefined)id.parse(after);
 const parsed=cohort.extend({learners:z.array(learnerRow).max(limit)}).parse(await get(token,x.schoolId,
  cohortsPath(x.schoolId)+'/'+x.yearId+'/terms/'+x.termId+'/classes/'+x.classId+'/existing-report-learners'+query(after)));
 if(!agrees(x,parsed))throw invalid();return selectedPage(parsed.learners,v=>v.studentId,after);
}
export async function releaseReviewerStatus(token:string,raw:Learner){
 const x=learner.parse(raw),v=status.parse(await get(token,x.schoolId,statusPath(x)));
 if(!agrees(x,v))throw invalid();
 const {approvedVersion,releasedVersion,...selection}=v;
 return {selection:exact.parse(selection),approvedVersion,releasedVersion};
}
export async function observeReleaseReviewer(token:string,raw:Exact){
 const x=exact.parse(raw),v=release.parse(await get(token,x.schoolId,statusPath(x)+'/preflight',{
  'X-Eduverse-Report-Review-Intent':'RELEASE','X-Eduverse-Report-Card':x.cardId,
  'X-Eduverse-Report-Version':String(x.currentDraftVersion),'X-Eduverse-Review-Revision':String(x.reviewRevision)}));
 if(!agrees(x,v))throw invalid();return v.observedState;
}
