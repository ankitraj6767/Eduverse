import 'server-only';
import {createHash} from 'node:crypto';
import {decodeJwt,EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {ApiError,memberships,response} from './api';
import {sessionToken} from './auth';
import {termWeekdays} from './curriculum-contracts';
import {loadPlacementPreviewCatalogue,placementPreviewScope,placementPreviewId,type PlacementPreviewScope,type PlacementPreviewCatalogue} from './manual-timetable-placement-preview';
const id=placementPreviewId,scope=placementPreviewScope;
const nonce=z.uuid({version:'v4'}).refine(v=>id.safeParse(v).success);
const clock=z.string().regex(/^([01][0-9]|2[0-3]):[0-5][0-9](?![\s\S])/);
const room=z.string().min(1).max(100).refine(v=>v.trim()===v&&!/[\uFFFD\p{Cc}\p{Cs}]/u.test(v)).nullable();
const proposal=z.strictObject({subjectId:id,weekday:z.number().int().min(1).max(7),startsAt:clock,endsAt:clock,room,teacherSubject:z.null()})
 .refine(v=>v.startsAt<v.endsAt);
type Proposal=z.output<typeof proposal>;
const fingerprint=z.string().regex(/^[a-f0-9]{64}(?![\s\S])/);
const review=scope.extend({termStartsOn:z.iso.date(),termEndsOn:z.iso.date(),subjectId:id,weekday:z.number().int().min(1).max(7),
 startsAt:clock,endsAt:clock,room,teacherSelected:z.literal(false),operationId:nonce,expectedFingerprint:fingerprint,observation:z.enum(['CLASH','NO_RECORDED_CLASH'])});
type Review=z.output<typeof review>;
const receipt=scope.extend({operationId:nonce,periodId:id});
const label=z.string().min(1).max(160).refine(v=>!!v.trim()&&!/[\p{Cc}\p{Cs}]/u.test(v));
const period=z.strictObject({id,subjectId:id,subjectCode:z.string().regex(/^[A-Z0-9][A-Z0-9_-]{0,23}(?![\s\S])/),
 subjectLabel:label,weekday:z.number().int().min(1).max(7),startsAt:clock,endsAt:clock,room});
const reviewedState=z.strictObject({kind:z.literal('reviewed'),scope,proposal,review});
const initialState=z.strictObject({kind:z.literal('initial'),scope,catalogueDigest:fingerprint});
const state=z.discriminatedUnion('kind',[initialState,reviewedState]);
type State=z.output<typeof state>;
const issuer='eduverse-web',audience='eduverse-reviewed-manual-schedule-v1',ttl=480;
const tick=z.number().int().nonnegative().max(Number.MAX_SAFE_INTEGER);
const claims=z.strictObject({iss:z.literal(issuer),aud:z.literal(audience),iat:tick,exp:tick,binding:fingerprint,state});
const ticket=z.string().max(3500).regex(/^[A-Za-z0-9_-]+\.\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+(?![\s\S])/);
const digest=(v:string)=>createHash('sha256').update(v).digest('hex');
const sort=<T extends {id:string}>(v:T[])=>[...v].sort((a,b)=>a.id<b.id?-1:a.id>b.id?1:0);
const catalogueDigest=(v:PlacementPreviewCatalogue)=>digest(JSON.stringify({...v,subjects:sort(v.subjects)}));
const sameScope=(x:PlacementPreviewScope,v:PlacementPreviewScope)=>x.schoolId===v.schoolId&&x.yearId===v.yearId&&x.classId===v.classId&&x.termId===v.termId;
const sameProposal=(x:Proposal,v:Review)=>x.subjectId===v.subjectId&&x.weekday===v.weekday&&x.startsAt===v.startsAt&&x.endsAt===v.endsAt&&x.room===v.room&&!v.teacherSelected;
const actor=(token:string)=>{
 const sub=decodeJwt(token).sub;if(typeof sub!=='string'||!sub.trim()||sub.length>255||/[\p{Cc}\p{Cs}]/u.test(sub))throw invalid();return sub;
};
function framed(domain:string,subject:string,x:PlacementPreviewScope,op:string,values:(string|null)[]=[]){
 const hash=createHash('sha256');
 for(const value of [domain,subject,x.schoolId,x.yearId,x.classId,x.termId,op,...values]){
  const bytes=value===null?null:Buffer.from(value,'utf8'),length=Buffer.alloc(4);length.writeInt32BE(bytes?.length??-1);hash.update(length);if(bytes)hash.update(bytes);
 }
 return hash.digest();
}
const minutes=(v:string)=>String(Number(v.slice(0,2))*60+Number(v.slice(3)));
export function schedulingFingerprint(subject:string,x:PlacementPreviewScope,v:Review){
 return framed('eduverse:manual-timetable-review-v1',subject,x,v.operationId,[v.termStartsOn,v.termEndsOn,v.subjectId,String(v.weekday),minutes(v.startsAt),minutes(v.endsAt),null,v.room,v.room?.toLowerCase()??null]).toString('hex');
}
export function schedulingPeriodId(subject:string,x:PlacementPreviewScope,op:string){
 const hash=framed('eduverse:manual-timetable-period-v1',subject,x,op);hash[6]=(hash[6]&15)|128;hash[8]=(hash[8]&63)|128;
 const hex=hash.subarray(0,16).toString('hex');return [hex.slice(0,8),hex.slice(8,12),hex.slice(12,16),hex.slice(16,20),hex.slice(20,32)].join('-');
}
const root=(x:PlacementPreviewScope)=>'/api/v1/schools/'+x.schoolId+'/academic-years/'+x.yearId+'/classes/'+x.classId+'/terms/'+x.termId+'/timetable';
const reviewedPath=(x:PlacementPreviewScope)=>root(x)+'/reviewed-placement';
const invalid=()=>Error('Unverified reviewed schedule');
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
async function wire(reply:Response,max:number,expected:readonly number[]=[200]){
 const h=reply.headers,cache=(h.get('cache-control')??'').split(',').map(v=>v.trim().toLowerCase()),length=h.get('content-length'),
  age=h.get('age'),coding=h.get('content-encoding')?.trim().toLowerCase();
 if(!expected.includes(reply.status)||reply.redirected||h.has('content-range')||!cache.includes('no-store')||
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
async function manager(token:string,x:PlacementPreviewScope){
 await same(token);const rows=await memberships(token,{requireCompleteResponse:true});await same(token);
 if(rows.some(v=>!id.safeParse(v.id).success)||new Set(rows.map(v=>v.id)).size!==rows.length||
 !['academics.read','academics.manage'].every(p=>rows.find(v=>v.id===x.schoolId)?.permissions.includes(p)))throw new ApiError(403);
}
async function seal(key:Uint8Array,token:string,value:State){
 const now=Math.floor(Date.now()/1000);
 return ticket.parse(await new EncryptJWT({binding:digest(token),state:state.parse(value)}).setProtectedHeader({alg:'dir',enc:'A256GCM'})
  .setIssuer(issuer).setAudience(audience).setIssuedAt(now).setExpirationTime(now+ttl).encrypt(key));
}
export const sealInitialSchedule=(key:Uint8Array,token:string,x:PlacementPreviewScope,c:PlacementPreviewCatalogue)=>seal(key,token,{kind:'initial',scope:x,catalogueDigest:catalogueDigest(c)});
export async function openReviewedSchedule(key:Uint8Array,token:string,x:PlacementPreviewScope,raw:unknown){
 if(!ticket.safeParse(raw).success||!scope.safeParse(x).success)return null;
 try{
  const {payload,protectedHeader}=await jwtDecrypt(ticket.parse(raw),key,{issuer,audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],requiredClaims:['iss','aud','iat','exp'],maxTokenAge:ttl});
  const p=claims.safeParse(payload),now=Math.floor(Date.now()/1000);
  if(Object.keys(protectedHeader).sort().join(',')!=='alg,enc'||protectedHeader.alg!=='dir'||protectedHeader.enc!=='A256GCM'||!p.success||
    p.data.iat>now||p.data.exp<=now||p.data.exp<=p.data.iat||p.data.exp-p.data.iat>ttl||p.data.binding!==digest(token)||!sameScope(x,p.data.state.scope))return null;
  return p.data.state;
 }catch{return null;}
}
export function parseReviewedSchedule(form:FormData){
 if(['subjectId','weekday','startsAt','endsAt','room','confirmed'].some(k=>form.getAll(k).length!==1)||form.get('confirmed')!=='yes'||form.has('teacherSubject'))return null;
 const weekday=form.get('weekday'),rawRoom=form.get('room');
 if(typeof weekday!=='string'||! /^[1-7](?![\s\S])/.test(weekday)||typeof rawRoom!=='string'||rawRoom.length>100||/[\uFFFD\p{Cc}\p{Cs}]/u.test(rawRoom))return null;
 const parsed=proposal.safeParse({subjectId:form.get('subjectId'),weekday:Number(weekday),startsAt:form.get('startsAt'),endsAt:form.get('endsAt'),room:rawRoom.trim()||null,teacherSubject:null});
 return parsed.success?parsed.data:null;
}
export async function reviewManualSchedule(key:Uint8Array,token:string,x:PlacementPreviewScope,p:Proposal,initial:State){
 if(initial.kind!=='initial'||!sameScope(x,initial.scope))throw invalid();proposal.parse(p);
 const {catalogue}=await loadPlacementPreviewCatalogue(token,x);
 if(catalogueDigest(catalogue)!==initial.catalogueDigest||!catalogue.subjects.some(v=>v.id===p.subjectId)||!termWeekdays(catalogue.term).some(v=>v.value===p.weekday))throw invalid();
 await same(token);
 const v=review.parse(await wire(await response(reviewedPath(x)+'/review',token,p,'POST'),8192));
 await manager(token,x);
 if(!sameScope(x,v)||!sameProposal(p,v)||v.termStartsOn!==catalogue.term.startsOn||v.termEndsOn!==catalogue.term.endsOn||
   v.expectedFingerprint!==schedulingFingerprint(actor(token),x,v))throw invalid();
 const subject=catalogue.subjects.find(s=>s.id===p.subjectId)!;
 const raw=await seal(key,token,{kind:'reviewed',scope:x,proposal:p,review:v});
 return {ticket:raw,observation:v.observation,subject:subject.code+' · '+subject.label,weekday:p.weekday,startsAt:p.startsAt,endsAt:p.endsAt,room:p.room};
}
function validReviewed(token:string,x:PlacementPreviewScope,v:State){
 if(v.kind!=='reviewed'||!sameScope(x,v.scope)||!sameScope(x,v.review)||!sameProposal(v.proposal,v.review)||v.review.observation!=='NO_RECORDED_CLASH'||
 v.review.expectedFingerprint!==schedulingFingerprint(actor(token),x,v.review))throw invalid();
 return v;
}
function exactReceipt(token:string,x:PlacementPreviewScope,v:Review,raw:unknown){
 const r=receipt.parse(raw);
 if(!sameScope(x,r)||r.operationId!==v.operationId||r.periodId!==schedulingPeriodId(actor(token),x,v.operationId))throw invalid();
 return r;
}
async function verifyRecorded(token:string,x:PlacementPreviewScope,v:Extract<State,{kind:'reviewed'}>){
 await manager(token,x);
 const r=exactReceipt(token,x,v.review,await wire(await response(reviewedPath(x)+'/receipts/'+v.review.operationId,token),4096));
 await manager(token,x);
 const rows=z.array(period).max(500).parse(await wire(await response(root(x),token),512*1024));
 if(new Set(rows.map(p=>p.id)).size!==rows.length)throw invalid();
 await manager(token,x);
 const match=rows.find(p=>p.id===r.periodId),p=v.proposal;
 if(!match||match.subjectId!==p.subjectId||match.weekday!==p.weekday||match.startsAt!==p.startsAt||match.endsAt!==p.endsAt||match.room!==p.room)
  throw invalid(); // Missing from a capped list proves no absence or retry permission.
 return true;
}
// Best-effort process-local suppression for the lifetime of this private review.
// Native exact-operation idempotency remains the cross-process persistence boundary.
// Never release an attempt based on a failed/unknown response; expire only after
// the longest possible original sealed-review lifetime. Capacity fails closed.
const attemptedConfirmations=new Map<string,number>();
function claimConfirmation(token:string,x:PlacementPreviewScope,operation:string){
 const now=Math.floor(Date.now()/1000);
 for(const [k,expiry] of attemptedConfirmations)if(expiry<now)attemptedConfirmations.delete(k);
 const k=digest(JSON.stringify([digest(token),x.schoolId,x.yearId,x.classId,x.termId,operation]));
 if(attemptedConfirmations.has(k)||attemptedConfirmations.size>=4096)throw invalid();
 attemptedConfirmations.set(k,now+ttl);
}
export async function confirmManualSchedule(token:string,x:PlacementPreviewScope,raw:State){
 const v=validReviewed(token,x,raw),{catalogue}=await loadPlacementPreviewCatalogue(token,x);
 if(v.review.termStartsOn!==catalogue.term.startsOn||v.review.termEndsOn!==catalogue.term.endsOn||!catalogue.subjects.some(s=>s.id===v.proposal.subjectId))throw invalid();
 await manager(token,x);
 claimConfirmation(token,x,v.review.operationId);
 const r=await wire(await response(reviewedPath(x)+'/confirm',token,{...v.proposal,operationId:v.review.operationId,expectedFingerprint:v.review.expectedFingerprint},'POST'),4096,[200,201]);
 exactReceipt(token,x,v.review,r);return verifyRecorded(token,x,v);
}
export async function recoverManualSchedule(token:string,x:PlacementPreviewScope,raw:State){
 return verifyRecorded(token,x,validReviewed(token,x,raw));
}
