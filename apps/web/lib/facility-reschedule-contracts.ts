import {createHash} from 'node:crypto';
import {z} from 'zod';
const id=z.string().regex(/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/).refine(v=>v!=='00000000-0000-0000-0000-000000000000');
const ticket=z.string().min(80).max(7000).regex(/^[A-Za-z0-9_-]+\.\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/);
const instant=z.iso.datetime({offset:true}).refine(v=>Number.isFinite(Date.parse(v)));
const proposedInstant=instant.refine(v=>/^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:00(?:Z|[+-][0-9]{2}:[0-9]{2})$/.test(v));
const zone=z.string().regex(/^[A-Za-z0-9_+./:-]{1,64}$/);
const fingerprint=z.string().regex(/^[0-9a-f]{64}$/);
export const facilityMoveScope=z.strictObject({school:id,category:id,facility:id,reservation:id});
export type FacilityMoveScope=z.output<typeof facilityMoveScope>;
export const facilityMoveInterval=z.strictObject({startsAt:instant,endsAt:instant,timezone:zone})
  .refine(v=>Date.parse(v.startsAt)<Date.parse(v.endsAt));
export type FacilityMoveInterval=z.output<typeof facilityMoveInterval>;
const proposedInterval=z.strictObject({startsAt:proposedInstant,endsAt:proposedInstant,timezone:zone})
  .refine(v=>Date.parse(v.startsAt)<Date.parse(v.endsAt));
export const facilityMoveReview=z.strictObject({originalReservationId:id,reviewedOriginalRevision:z.literal(0),
  source:facilityMoveInterval,target:proposedInterval,fingerprint});
export type FacilityMoveReview=z.output<typeof facilityMoveReview>;
export const facilityMoveReceipt=z.strictObject({originalReservationId:id,destinationReservationId:id,
  source:facilityMoveInterval,target:proposedInterval,destinationCancelled:z.boolean()});
export type FacilityMoveReceipt=z.output<typeof facilityMoveReceipt>;
const sourceSelection=z.strictObject({kind:z.literal('source'),scope:facilityMoveScope,source:facilityMoveInterval});
const reviewedSelection=z.strictObject({kind:z.literal('review'),scope:facilityMoveScope,review:facilityMoveReview});
export const facilityMoveSelection=z.discriminatedUnion('kind',[sourceSelection,reviewedSelection]);
export type FacilityMoveSelection=z.output<typeof facilityMoveSelection>;
export const facilityMoveQuery=z.strictObject({selection:ticket,check:z.literal('1').optional()});
export const facilityMovePrepare=z.strictObject({school:id,selection:ticket,startsAt:proposedInstant,endsAt:proposedInstant,timezone:zone});
export const facilityMoveConfirm=z.strictObject({school:id,selection:ticket,confirmed:z.literal(true)});
export function facilityMovePath(school:string,selection:string,check=false){
  return '/workspace/'+id.parse(school)+'/facilities/reschedule?'+new URLSearchParams({selection:ticket.parse(selection),...(check?{check:'1'}:{})});
}
export function exactFacilityMoveEndpoint(scope:FacilityMoveScope){
  const s=facilityMoveScope.parse(scope);
  return '/api/v1/schools/'+s.school+'/facilities/categories/'+s.category+'/items/'+s.facility+'/reservations/'+s.reservation;
}
// Preserve original text clocks; normalise only semantically identical UTC
// suffixes. Never format an old/recorded interval in today's school timezone.
const normalized=(s:string)=>s.endsWith('Z')?s.slice(0,-1)+'+00:00':s;
export function sameFacilityMoveInterval(a:FacilityMoveInterval,b:FacilityMoveInterval){
  return normalized(a.startsAt)===normalized(b.startsAt)&&normalized(a.endsAt)===normalized(b.endsAt)&&a.timezone===b.timezone;
}
export function sameFacilityMoveReview(a:FacilityMoveReview,b:FacilityMoveReview){
  return a.originalReservationId===b.originalReservationId&&a.reviewedOriginalRevision===b.reviewedOriginalRevision&&
    a.fingerprint===b.fingerprint&&sameFacilityMoveInterval(a.source,b.source)&&sameFacilityMoveInterval(a.target,b.target);
}
export function verifyFacilityMoveReview(raw:unknown,scope:FacilityMoveScope,source:FacilityMoveInterval,target:FacilityMoveInterval){
  const r=facilityMoveReview.parse(raw);
  if(r.originalReservationId!==scope.reservation||!sameFacilityMoveInterval(r.source,source)||!sameFacilityMoveInterval(r.target,target))
    throw Error('Unverified facility reschedule scope or reviewed interval');
  return r;
}
export function facilityMoveDestinationId(fp:string){
  const d=createHash('sha256').update('eduverse-facility-move-reservation-v1:'+fingerprint.parse(fp),'ascii').digest();
  d[6]=(d[6]&15)|128;d[8]=(d[8]&63)|128;const h=d.subarray(0,16).toString('hex');
  return [h.slice(0,8),h.slice(8,12),h.slice(12,16),h.slice(16,20),h.slice(20)].join('-');
}
export function verifyFacilityMoveReceipt(raw:unknown,review:FacilityMoveReview,status?:number){
  const r=facilityMoveReceipt.parse(raw);
  if((status!==undefined&&![200,201].includes(status))||(status===201&&r.destinationCancelled)||
    r.originalReservationId!==review.originalReservationId||r.destinationReservationId!==facilityMoveDestinationId(review.fingerprint)||
    !sameFacilityMoveInterval(r.source,review.source)||!sameFacilityMoveInterval(r.target,review.target))
    throw Error('Unverified recorded room reservation replacement');
  return r;
}
export type FacilityMoveOutcome={kind:'verified';destinationCancelled:boolean}|{kind:'uncertain'|'stale'|'unavailable'};
export async function runFacilityMove(review:FacilityMoveReview,readReview:()=>Promise<FacilityMoveReview>,readReceipt:()=>Promise<unknown|null>,
  post:()=>Promise<{status:number;body:unknown}>,authorized:()=>Promise<boolean>,claim:()=>boolean=()=>true,finish:()=>void=()=>{}):Promise<FacilityMoveOutcome>{
  try{
    if(!await authorized())return {kind:'unavailable'};
    const prior=await readReceipt();
    if(prior!==null){
      const exact=verifyFacilityMoveReceipt(prior,review);
      if(!await authorized())return {kind:'uncertain'};finish();return {kind:'verified',destinationCancelled:exact.destinationCancelled};
    }
    try{if(!sameFacilityMoveReview(review,await readReview()))return {kind:'stale'};}
    catch{return {kind:'stale'};}
    if(!await authorized()||!claim())return {kind:'unavailable'};
  }catch{return {kind:'unavailable'};}
  let invalidResponse=false;
  try{
    const result=await post();
    try{verifyFacilityMoveReceipt(result.body,review,result.status);}catch{invalidResponse=true;}
  }catch{/* Lost response: exact receipt GET only, no second write. */}
  try{
    if(!await authorized())return {kind:'uncertain'};
    const raw=await readReceipt();
    if(!invalidResponse&&raw!==null&&await authorized()){
      const r=verifyFacilityMoveReceipt(raw,review);finish();return {kind:'verified',destinationCancelled:r.destinationCancelled};
    }
  }catch{/* Remain neutral. */}
  return {kind:'uncertain'};
}
