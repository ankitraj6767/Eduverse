import {createHash} from 'node:crypto';
import {z} from 'zod';

const id=z.string().length(36).regex(/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/)
  .refine(v=>v!=='00000000-0000-0000-0000-000000000000');
const ticket=z.string().min(80).max(14000).regex(/^[A-Za-z0-9_-]+\.\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/);
const fp=z.string().length(64).regex(/^[a-f0-9]{64}$/);
const label=z.string().min(1).max(120).refine(v=>v===v.trim()&&!/[\p{Cc}\p{Cs}\p{Cf}\p{Zl}\p{Zp}]/u.test(v));
const instant=z.iso.datetime({offset:true}).refine(v=>v===v.trim()&&Number.isFinite(Date.parse(v)));
const local=z.string().length(5).regex(/^(?:[01][0-9]|2[0-3]):[0-5][0-9]$/);
const zone=z.string().min(1).max(64).regex(/^[A-Za-z0-9_+./:-]+$/);
const basic=z.strictObject({id,label,facilitatorLabel:label,startsAt:instant,endsAt:instant,timezone:zone});
const validDuration=(a:string,b:string)=>{const elapsed=Date.parse(b)-Date.parse(a);return elapsed>=10*60_000&&elapsed<=60*60_000;};
export const moveBasic=basic.refine(v=>validDuration(v.startsAt,v.endsAt));
export type MoveBasic=z.output<typeof moveBasic>;
const toZone=(z:string)=>z==='UT'?'UTC':z.replace(/^(?:UTC|GMT|UT)(?=[+-][0-9]{2}:[0-9]{2}$)/,'');
function localParts(instant:string,timezone:string){
  const parts=new Intl.DateTimeFormat('en-CA',{timeZone:toZone(timezone),year:'numeric',month:'2-digit',day:'2-digit',
    hour:'2-digit',minute:'2-digit',hourCycle:'h23'}).formatToParts(new Date(instant));
  const read=(kind:string)=>parts.find(p=>p.type===kind)?.value;
  return {day:[read('year'),read('month'),read('day')].join('-'),time:read('hour')+':'+read('minute')};
}
export const moveSlot=basic.extend({serviceOn:z.iso.date(),localStart:local,localEnd:local})
  .refine(v=>{
    try{
      const start=localParts(v.startsAt,v.timezone),end=localParts(v.endsAt,v.timezone);
      return validDuration(v.startsAt,v.endsAt)&&start.day===v.serviceOn&&end.day===v.serviceOn&&
        start.time===v.localStart&&end.time===v.localEnd;
    }catch{return false;}
  });
export type MoveSlot=z.output<typeof moveSlot>;
export const moveSlots=z.array(moveSlot).max(25).refine(rows=>rows.every((r,i)=>i===0||rows[i-1].id<r.id));
export const moveScope=z.strictObject({school:id,child:id,booking:id,childAfter:id.optional(),slotsAfter:id.optional(),ownAfter:id.optional()});
export type MoveScope=z.output<typeof moveScope>;
export const moveReceipt=z.strictObject({originalBookingId:id,destinationBookingId:id,source:moveSlot,target:moveSlot,destinationCancelled:z.boolean()});
export type MoveReceipt=z.output<typeof moveReceipt>;
export const moveReview=z.strictObject({originalBookingId:id,source:moveSlot,target:moveSlot,fingerprint:fp,recordedReceipt:moveReceipt.nullable()});
export type MoveReview=z.output<typeof moveReview>;
export const moveChoice=z.strictObject({kind:z.literal('choice'),scope:moveScope,source:moveBasic,target:moveSlot});
export const moveEpoch=z.strictObject({source:z.string().length(32).regex(/^[0-9a-f]{32}$/),
  target:z.string().length(32).regex(/^[0-9a-f]{32}$/)});
export type MoveEpoch=z.output<typeof moveEpoch>;
export const moveReviewed=z.strictObject({kind:z.literal('review'),scope:moveScope,review:moveReview,
  epochs:moveEpoch,attemptId:z.string().length(32).regex(/^[0-9a-f]{32}$/)});
export type MoveReviewed=z.output<typeof moveReviewed>;
export const moveTicket=z.discriminatedUnion('kind',[moveChoice,moveReviewed]);
export type MoveTicket=z.output<typeof moveTicket>;
export const moveQuery=z.strictObject({selection:ticket,choice:ticket.optional(),check:z.literal('1').optional()})
  .refine(v=>!v.check||!!v.choice);
export const moveConfirmation=z.strictObject({school:id,ticket,confirmed:z.literal(true)});
export function moveUrl(school:string,selection:string,choice?:string,check=false){
  return '/workspace/'+id.parse(school)+'/my-conferences/reschedule?'+new URLSearchParams({selection,...(choice?{choice}:{}),...(check?{check:'1'}:{})});
}
export function moveApiPath(scope:MoveScope,target:string){
  const s=moveScope.parse(scope);
  return '/api/v1/schools/'+s.school+'/my-conferences/children/'+s.child+'/reservations/'+s.booking+'/reschedule/'+id.parse(target);
}
export function sameScope(a:MoveScope,b:MoveScope){return a.school===b.school&&a.child===b.child&&a.booking===b.booking&&
  a.childAfter===b.childAfter&&a.slotsAfter===b.slotsAfter&&a.ownAfter===b.ownAfter;}
export function sameMoveCoordinates(a:MoveBasic,b:MoveBasic){
  return a.label===b.label&&a.facilitatorLabel===b.facilitatorLabel&&a.startsAt===b.startsAt&&a.endsAt===b.endsAt&&a.timezone===b.timezone;
}
export function sameMoveSlot(a:MoveSlot,b:MoveSlot){
  return a.id===b.id&&sameMoveCoordinates(a,b)&&a.serviceOn===b.serviceOn&&a.localStart===b.localStart&&a.localEnd===b.localEnd;
}
export function sameMoveBasis(a:MoveReview,b:MoveReview){
  return a.originalBookingId===b.originalBookingId&&a.fingerprint===b.fingerprint&&sameMoveSlot(a.source,b.source)&&sameMoveSlot(a.target,b.target);
}
export function moveDestinationId(fingerprint:string){
  const d=createHash('sha256').update('eduverse-conference-rescheduled-id-v1:'+fp.parse(fingerprint),'ascii').digest();
  d[6]=(d[6]&15)|128;d[8]=(d[8]&63)|128;const h=d.subarray(0,16).toString('hex');
  return [h.slice(0,8),h.slice(8,12),h.slice(12,16),h.slice(16,20),h.slice(20)].join('-');
}
export function exactMoveReceipt(raw:unknown,review:MoveReview,status?:number){
  const receipt=moveReceipt.parse(raw);
  if((status!==undefined&&![200,201].includes(status))||(status===201&&receipt.destinationCancelled)||
    receipt.originalBookingId!==review.originalBookingId||receipt.destinationBookingId===receipt.originalBookingId||
    receipt.destinationBookingId!==moveDestinationId(review.fingerprint)||
    !sameMoveSlot(receipt.source,review.source)||!sameMoveSlot(receipt.target,review.target))throw Error('Unverified conference reschedule receipt');
  return receipt;
}
export function exactMoveReview(raw:unknown,scope:MoveScope,target:string){
  const r=moveReview.parse(raw);
  if(r.originalBookingId!==scope.booking||r.target.id!==target||r.source.id===r.target.id)throw Error('Wrong conference review scope');
  if(r.recordedReceipt)exactMoveReceipt(r.recordedReceipt,r);
  return r;
}
export type MoveOutcome={kind:'verified';destinationCancelled:boolean;observed:boolean}|{kind:'uncertain'|'stale'|'unavailable'};
export async function runConferenceMove(review:MoveReview,read:()=>Promise<MoveReview>,post:()=>Promise<{status:number;body:unknown}>,
  authorized:()=>Promise<boolean>,claim:()=>boolean,finish:()=>void):Promise<MoveOutcome>{
  if(review.recordedReceipt)return {kind:'stale'};
  let before:MoveReview;
  try{if(!await authorized())return {kind:'unavailable'};before=await read();}
  catch{return {kind:'unavailable'};}
  if(!sameMoveBasis(review,before))return {kind:'stale'};
  let invalidResponse=false,observed=!!before.recordedReceipt;
  if(!before.recordedReceipt){
    try{if(!await authorized())return {kind:'unavailable'};}catch{return {kind:'unavailable'};}
    if(!claim())return {kind:'uncertain'};
    try{
      const result=await post();
      if(result.status===200)observed=true;
      try{exactMoveReceipt(result.body,review,result.status);}catch{invalidResponse=true;}
    }catch{observed=true;/* Lost response: never submit again; only read exact recorded evidence. */}
  }
  try{
    if(!await authorized())return {kind:'uncertain'};
    const after=await read();
    if(!invalidResponse&&sameMoveBasis(review,after)&&after.recordedReceipt&&await authorized()){
      const receipt=exactMoveReceipt(after.recordedReceipt,review);
      finish();
      return {kind:'verified',destinationCancelled:receipt.destinationCancelled,observed};
    }
  }catch{/* No historical proof. */}
  return {kind:'uncertain'};
}

/** Strict private reschedule transport only; no changes to existing API wrappers. */
export async function readMovePrivateJson(result:Response,allowed:readonly number[]=[200],max=8192):Promise<unknown>{
  const cache=result.headers.get('cache-control')?.split(',').map(v=>v.trim().toLowerCase())??[];
  const distinct=new Set(cache),allowedCache=new Set(['no-store','private','no-cache','max-age=0','must-revalidate']);
  const age=result.headers.get('age'),length=result.headers.get('content-length');
  const media=result.headers.get('content-type')?.trim()??'';
  const encoding=result.headers.get('content-encoding')?.trim().toLowerCase(),identity=!encoding||encoding==='identity';
  const reject=()=>{throw Error('Incomplete private conference reschedule response');};
  if(!allowed.includes(result.status)||result.redirected||result.headers.has('content-range')||
    !distinct.has('no-store')||distinct.size!==cache.length||cache.some(v=>!allowedCache.has(v))||
    (age!==null&&age!=='0')||!/^application\/json(?:\s*;\s*charset\s*=\s*(?:utf-8|"utf-8"))?$/i.test(media)||
    (length!==null&&(!/^\d{1,6}$/.test(length)||Number(length)>max))||!result.body){
    void result.body?.cancel().catch(()=>{});return reject();
  }
  const reader=result.body.getReader(),bytes=new Uint8Array(max);
  let offset=0;
  try{
    for(;;){
      const {done,value}=await reader.read();
      if(done)break;
      if(value.byteLength>max-offset)return reject();
      bytes.set(value,offset);offset+=value.byteLength;
    }
    if(identity&&length!==null&&offset!==Number(length))return reject();
    const raw=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true}).decode(bytes.subarray(0,offset));
    const parsed:unknown=JSON.parse(raw);
    const objects:Set<string>[]=[],property=/\s*:/y;
    for(const token of raw.matchAll(/"(?:[^"\\]|\\.)*"|[{}]/gs)){
      if(token[0]==='{'){objects.push(new Set());continue;}
      if(token[0]==='}'){objects.pop();continue;}
      property.lastIndex=token.index+token[0].length;
      if(!property.test(raw))continue;
      const name:string=JSON.parse(token[0]),known=objects.at(-1);
      if(!known||known.has(name))return reject();
      known.add(name);
    }
    return parsed;
  }finally{void reader.cancel().catch(()=>{});reader.releaseLock();}
}
