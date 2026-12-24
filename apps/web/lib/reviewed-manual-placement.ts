import 'server-only';
import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {ApiError,memberships,response} from './api';
import {sessionToken} from './auth';
const id=z.string().length(36).regex(/^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/).refine(v=>v!=='00000000-0000-0000-0000-000000000000');
export const reviewedPlacementScope=z.strictObject({schoolId:id,studentId:id});
type Scope=z.output<typeof reviewedPlacementScope>;
const text=(max:number)=>z.string().min(1).max(max).refine(v=>v.trim().length>0&&!/[\u0000\uFFFD\p{Cs}]/u.test(v));
const date=z.iso.date().refine(v=>v.length===10&&v>='1900-01-01'&&v<='9999-12-31');
const tick=z.number().int().nonnegative().max(Number.MAX_SAFE_INTEGER);
const learner=z.strictObject({id,studentNumber:text(40),displayName:text(160),revision:tick});
const year=z.strictObject({id,label:text(100),startsOn:date,endsOn:date}).refine(v=>v.startsOn<=v.endsOn);
const klass=z.strictObject({id,yearId:id,label:text(100),section:text(80)});
const yearRows=z.array(year).max(200).refine(a=>new Set(a.map(v=>v.id)).size===a.length);
const classRows=z.array(klass).max(400).refine(a=>new Set(a.map(v=>v.id)).size===a.length);
const selection=z.strictObject({yearId:id,classId:id});
const nativeReview=z.strictObject({schoolId:id,studentId:id,yearId:id,yearLabel:text(100),startsOn:date,endsOn:date,classId:id,classLabel:text(100),section:text(80),
 observation:z.enum(['ABSENT_AT_REVIEW','SAME_CLASS_RECORDED'])}).refine(x=>x.startsOn<=x.endsOn);
const receipt=z.strictObject({studentId:id,yearId:id,classId:id});
const state=z.discriminatedUnion('kind',[
 z.strictObject({kind:z.literal('initial'),scope:reviewedPlacementScope,learner}),
 z.strictObject({kind:z.literal('reviewed'),scope:reviewedPlacementScope,learner,review:nativeReview}),
]);
type State=z.output<typeof state>;
type Initial=Extract<State,{kind:'initial'}>;
type Reviewed=Extract<State,{kind:'reviewed'}>;
export type PlacementYear=z.output<typeof year>;
export type PlacementClass=z.output<typeof klass>;
const hex=z.string().length(64).regex(/^[a-f0-9]{64}$/);
const ticket=z.string().max(6000).regex(/^[A-Za-z0-9_-]+\.\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+(?![\s\S])/);
const issuer='eduverse-web',audience='eduverse-reviewed-manual-placement-v1',ttl=480;
const claims=z.strictObject({iss:z.literal(issuer),aud:z.literal(audience),iat:tick,exp:tick,binding:hex,state});
const digest=(v:unknown)=>createHash('sha256').update(JSON.stringify(v)).digest('hex');
const invalid=()=>Error('Unverified reviewed manual placement');
const apiRoot=(x:Scope)=>'/api/v1/schools/'+x.schoolId;
const yearsPath=(x:Scope)=>apiRoot(x)+'/academic-years';
const placementPath=(x:Scope,yearId:string)=>yearsPath(x)+'/'+yearId+'/students/'+x.studentId+'/placement';
const sameScope=(a:Scope,b:Scope)=>a.schoolId===b.schoolId&&a.studentId===b.studentId;
const sameLearner=(a:z.output<typeof learner>,b:z.output<typeof learner>)=>a.id===b.id&&a.studentNumber===b.studentNumber&&a.displayName===b.displayName&&a.revision===b.revision;
const sameReview=(a:z.output<typeof nativeReview>,b:z.output<typeof nativeReview>)=>Object.keys(a).every(k=>a[k as keyof typeof a]===b[k as keyof typeof b]);
const directives=new Set(['no-store','no-cache','private','must-revalidate','max-age=0']);
const encodings=new Set(['identity','gzip','br','deflate']);
function parseWire(raw:string):unknown{
 const objects:Set<string>[]=[],property=/\s*:/y;let depth=0;
 for(const token of raw.matchAll(/"(?:[^"\\]|\\.)*"|[{}\[\]]|-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?/gs)){
  if(token[0]==='{'||token[0]==='['){if(++depth>3)throw invalid();if(token[0]==='{')objects.push(new Set());continue;}
  if(token[0]==='}'||token[0]===']'){if(--depth<0)throw invalid();if(token[0]==='}')objects.pop();continue;}
  if(token[0][0]!=='"'){
   if(!/^(?:0|[1-9][0-9]*)$/.test(token[0])||!Number.isSafeInteger(Number(token[0])))throw invalid();
   continue;
  }
  property.lastIndex=token.index+token[0].length;
  if(property.test(raw)){const name:string=JSON.parse(token[0]),set=objects.at(-1);if(!set||set.has(name))throw invalid();set.add(name);}
 }
 return JSON.parse(raw);
}
async function wire(reply:Response,max:number,expected=200,privateResponse=true){
 const h=reply.headers,cache=(h.get('cache-control')??'').split(',').map(value=>value.trim().toLowerCase()),
  mime=h.get('content-type')??'',age=h.get('age'),length=h.get('content-length'),coding=h.get('content-encoding')?.trim().toLowerCase();
 if(reply.status!==expected||reply.redirected||h.has('content-range')||(privateResponse&&(!cache.includes('no-store')||!cache.every(value=>directives.has(value))||new Set(cache).size!==cache.length))||(age!==null&&age!=='0')||
  (coding!==undefined&&!encodings.has(coding))||(length!==null&&(!/^(?:0|[1-9][0-9]{0,6})$/.test(length)||Number(length)>max))||
  !/^application\/json(?:[ \t]*;[ \t]*charset[ \t]*=[ \t]*(?:utf-8|"utf-8"))?$/i.test(mime)){
  void reply.body?.cancel().catch(()=>{});throw invalid();
 }
 const reader=reply.body?.getReader();if(!reader)throw invalid();
 try{
  let bytes=0,raw='';const decoder=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true});
  for(;;){const {done,value}=await reader.read();if(done)break;bytes+=value.byteLength;if(bytes>max)throw invalid();raw+=decoder.decode(value,{stream:true});}
  if((!coding||coding==='identity')&&length!==null&&Number(length)!==bytes)throw invalid();
  return parseWire(raw+decoder.decode());
 }finally{await reader.cancel().catch(()=>{});reader.releaseLock();}
}

async function same(token:string){if(await sessionToken()!==token)throw new ApiError(403);}
export const placementGrants=['students.read','academics.read','academics.manage'] as const;
async function currentSchool(token:string,x:Scope){
 reviewedPlacementScope.parse(x);await same(token);
 const rows=await memberships(token,{requireCompleteResponse:true});await same(token);
 if(rows.some(v=>!id.safeParse(v.id).success)||new Set(rows.map(v=>v.id)).size!==rows.length)throw new ApiError(403);
 const school=rows.find(v=>v.id===x.schoolId);
 if(!school||!placementGrants.every(g=>school.permissions.includes(g)))throw new ApiError(403);return school;
}
export async function currentPlacementStudent(token:string,x:Scope,retained?:z.output<typeof learner>){
 await currentSchool(token,x);await same(token);
 const student=learner.parse(await wire(await response(apiRoot(x)+'/students/'+x.studentId,token),8192));
 if(student.id!==x.studentId||retained&&!sameLearner(student,retained))throw invalid();
 const school=await currentSchool(token,x);return {school,student};
}
async function seal(key:Uint8Array,token:string,value:State){
 const now=Math.floor(Date.now()/1000);
 return ticket.parse(await new EncryptJWT({binding:digest(token),state:state.parse(value)}).setProtectedHeader({alg:'dir',enc:'A256GCM'})
  .setIssuer(issuer).setAudience(audience).setIssuedAt(now).setExpirationTime(now+ttl).encrypt(key));
}
export const sealInitialPlacement=(key:Uint8Array,token:string,x:Scope,student:z.output<typeof learner>)=>seal(key,token,{kind:'initial',scope:x,learner:student});
export async function openPlacement(key:Uint8Array,token:string,x:Scope,raw:unknown){
 if(!ticket.safeParse(raw).success||!reviewedPlacementScope.safeParse(x).success)return null;
 try{
  const {payload,protectedHeader}=await jwtDecrypt(ticket.parse(raw),key,{issuer,audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],requiredClaims:['iss','aud','iat','exp'],maxTokenAge:ttl});
  const p=claims.parse(payload),now=Math.floor(Date.now()/1000);
  if(Object.keys(protectedHeader).sort().join(',')!=='alg,enc'||protectedHeader.alg!=='dir'||protectedHeader.enc!=='A256GCM'||
   p.iat>now||p.exp<=now||p.exp<=p.iat||p.exp-p.iat>ttl||p.binding!==digest(token)||!sameScope(p.state.scope,x)||p.state.learner.id!==x.studentId||
   p.state.kind==='reviewed'&&(p.state.review.schoolId!==x.schoolId||p.state.review.studentId!==x.studentId))return null;
  return p.state;
 }catch{return null;}
}
function initial(x:Scope,v:State):Initial{if(v.kind!=='initial'||!sameScope(x,v.scope))throw invalid();return v;}
function reviewed(x:Scope,v:State):Reviewed{if(v.kind!=='reviewed'||!sameScope(x,v.scope))throw invalid();return v;}
async function years(token:string,x:Scope){
 await same(token);const rows=yearRows.parse(await wire(await response(yearsPath(x),token),131072));
 await currentSchool(token,x);return rows;
}
async function classes(token:string,x:Scope,yearId:string){
 await same(token);const rows=classRows.parse(await wire(await response(yearsPath(x)+'/'+yearId+'/classes',token),262144));
 if(rows.some(c=>c.yearId!==yearId))throw invalid();
 await currentSchool(token,x);return rows;
}
export async function loadPlacementYears(token:string,x:Scope,raw:State){
 const v=initial(x,raw);await currentPlacementStudent(token,x,v.learner);
 const rows=await years(token,x);await currentPlacementStudent(token,x,v.learner);return rows;
}
export async function loadPlacementClasses(token:string,x:Scope,raw:State,yearId:unknown){
 const v=initial(x,raw),selected=id.parse(yearId);await currentPlacementStudent(token,x,v.learner);
 const y=(await years(token,x)).find(row=>row.id===selected);if(!y)throw invalid();
 const rows=await classes(token,x,selected);await currentPlacementStudent(token,x,v.learner);return {year:y,classes:rows};
}
export function parsePlacementSelection(form:FormData){
 if(['yearId','classId','confirmed'].some(k=>form.getAll(k).length!==1)||form.get('confirmed')!=='yes')return null;
 const p=selection.safeParse({yearId:form.get('yearId'),classId:form.get('classId')});return p.success?p.data:null;
}
async function reviewNative(token:string,x:Scope,v:State,p:z.output<typeof selection>){
 await currentPlacementStudent(token,x,v.learner);
 const y=(await years(token,x)).find(row=>row.id===p.yearId);if(!y)throw invalid();
 const c=(await classes(token,x,p.yearId)).find(row=>row.id===p.classId);if(!c)throw invalid();
 await same(token);
 const r=nativeReview.parse(await wire(await response(placementPath(x,p.yearId)+'/review',token,{classId:p.classId},'POST'),8192));
 if(r.schoolId!==x.schoolId||r.studentId!==x.studentId||r.yearId!==p.yearId||r.classId!==p.classId||r.yearLabel!==y.label||r.startsOn!==y.startsOn||r.endsOn!==y.endsOn||r.classLabel!==c.label||r.section!==c.section)throw invalid();
 await currentPlacementStudent(token,x,v.learner);return r;
}
export async function reviewPlacement(key:Uint8Array,token:string,x:Scope,p:z.output<typeof selection>,raw:State){
 const v=initial(x,raw),r=await reviewNative(token,x,v,selection.parse(p));
 const sealed=await seal(key,token,{kind:'reviewed',scope:x,learner:v.learner,review:r});await same(token);
 // IDs are bound inside the sealed ticket; only labels and dates are displayed.
 return {ticket:sealed,yearLabel:r.yearLabel,startsOn:r.startsOn,endsOn:r.endsOn,classLabel:r.classLabel,section:r.section,observation:r.observation,canConfirm:r.observation==='ABSENT_AT_REVIEW'&&!attempts.has(fenceKey(x,r.yearId))&&attempts.size<4096};
}
// Process-local no-resend defense across page/action module evaluations, alternate classes and bearer rotation.
// Bound the registry; never evict a possibly dispatched scope. Native placement conflict/uniqueness remains final.
// This is not an across-replica/restart exactly-once guarantee.
const registry=globalThis as typeof globalThis&{eduverseManualPlacementFenceV1?:Set<string>};
const attempts=registry.eduverseManualPlacementFenceV1??=new Set<string>();
const fenceKey=(x:Scope,yearId:string)=>digest([x.schoolId,x.studentId,yearId]);
function claim(x:Scope,yearId:string){
 const k=fenceKey(x,yearId);if(attempts.has(k)||attempts.size>=4096)throw invalid();attempts.add(k);
}
function checkedReceipt(x:Scope,v:Reviewed,raw:unknown){
 const saved=receipt.parse(raw);
 if(saved.studentId!==x.studentId||saved.yearId!==v.review.yearId||saved.classId!==v.review.classId)throw invalid();
 return saved;
}
export async function observePlacement(token:string,x:Scope,raw:State){
 const v=reviewed(x,raw);await currentPlacementStudent(token,x,v.learner);await same(token);
 // Native exact read-only POST retains selected class outside URL. It never writes or confirms a cause.
 const result=checkedReceipt(x,v,await wire(await response(placementPath(x,v.review.yearId)+'/recorded-observation',token,{classId:v.review.classId},'POST'),8192));
 await currentPlacementStudent(token,x,v.learner);return result;
}
export async function confirmPlacement(token:string,x:Scope,raw:State){
 const v=reviewed(x,raw);
 if(v.review.observation!=='ABSENT_AT_REVIEW')throw invalid();
 const current=await reviewNative(token,x,v,{yearId:v.review.yearId,classId:v.review.classId});
 if(current.observation==='SAME_CLASS_RECORDED'){
  if(!sameReview({...current,observation:'ABSENT_AT_REVIEW'},v.review))throw invalid();
  return observePlacement(token,x,v);
 }
 if(!sameReview(current,v.review))throw invalid();
 await same(token);claim(x,v.review.yearId);
 checkedReceipt(x,v,await wire(await response(placementPath(x,v.review.yearId),token,{classId:v.review.classId},'PUT'),8192));
 return observePlacement(token,x,v);
}
