import {z} from 'zod';
const id=z.string().regex(/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/).refine(v=>v!=='00000000-0000-0000-0000-000000000000');
const revision=z.number().int().min(0).max(Number.MAX_SAFE_INTEGER-1);
const revisionText=z.string().regex(/^(0|[1-9][0-9]{0,15})$/).transform(Number).pipe(revision);
const token=z.string().min(80).max(2500).regex(/^[A-Za-z0-9_-]+\.\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/);
export const ownClaimScope=z.strictObject({school:id,ticket:id});
export type OwnClaimScope=z.output<typeof ownClaimScope>;
export const ownClaimReview=ownClaimScope.extend({revision});
export type OwnClaimReview=z.output<typeof ownClaimReview>;
export const nativeOwnClaimReview=z.strictObject({ticketId:id,reviewedRevision:revision});
export type NativeOwnClaimReview=z.output<typeof nativeOwnClaimReview>;
export const ownClaimReceipt=z.strictObject({ticketId:id,reviewedRevision:revision,recordedOpenRevision:z.number().int().min(1).max(Number.MAX_SAFE_INTEGER)});
export type OwnClaimReceipt=z.output<typeof ownClaimReceipt>;
export const ownClaimQuery=z.union([z.strictObject({revision:revisionText}),z.strictObject({review:token,check:z.literal('1')})]);
export const ownClaimConfirmation=z.strictObject({school:id,ticket:id,review:token,confirmed:z.literal(true)});
export function canOpenOwnClaim(permissions:readonly string[]){return permissions.includes('helpdesk.queue.read')&&permissions.includes('helpdesk.queue.manage');}
export function exactOwnClaimEndpoint(raw:OwnClaimScope){
  const s=ownClaimScope.parse({school:raw.school,ticket:raw.ticket});
  return '/api/v1/schools/'+s.school+'/helpdesk/queue/'+s.ticket+'/own-claim-release';
}
export function ownClaimReleasePath(raw:OwnClaimScope,query:{revision:number}|{review:string;check:'1'}){
  const s=ownClaimScope.parse(raw);
  return '/workspace/'+s.school+'/helpdesk/queue/'+s.ticket+'/release-own-claim?'+new URLSearchParams(
    'revision' in query?{revision:String(revision.parse(query.revision))}:{review:token.parse(query.review),check:query.check});
}
export function verifyOwnClaimReview(raw:unknown,expected:OwnClaimReview){
  const r=nativeOwnClaimReview.parse(raw);
  if(r.ticketId!==expected.ticket||r.reviewedRevision!==expected.revision)throw Error('Unverified own claim review');
  return r;
}
export function verifyOwnClaimReceipt(raw:unknown,expected:OwnClaimReview,status?:number){
  const r=ownClaimReceipt.parse(raw);
  if((status!==undefined&&![200,201].includes(status))||r.ticketId!==expected.ticket||r.reviewedRevision!==expected.revision||
    r.recordedOpenRevision!==expected.revision+1)throw Error('Unverified recorded claim release');
  return r;
}
export type OwnClaimOutcome={kind:'verified';recordedOpenRevision:number}|{kind:'uncertain'|'stale'|'unavailable'};
export async function runOwnClaimRelease(review:OwnClaimReview,readReview:()=>Promise<unknown>,readReceipt:()=>Promise<unknown|null>,
  post:()=>Promise<{status:number;body:unknown}>,authorized:()=>Promise<boolean>,claim:()=>boolean=()=>true,finish:()=>void=()=>{}):Promise<OwnClaimOutcome>{
  try{
    if(!await authorized())return {kind:'unavailable'};
    // Recovery is separate from writing. A known exact historical receipt
    // cannot justify a second release of a newer assignment.
    const prior=await readReceipt();
    if(prior!==null){
      const r=verifyOwnClaimReceipt(prior,review);
      if(!await authorized())return {kind:'uncertain'};finish();return {kind:'verified',recordedOpenRevision:r.recordedOpenRevision};
    }
    try{verifyOwnClaimReview(await readReview(),review);}
    catch{return {kind:'stale'};}
    if(!await authorized()||!claim())return {kind:'unavailable'};
  }catch{return {kind:'unavailable'};}
  let invalidResponse=false;
  try{
    const response=await post();
    try{verifyOwnClaimReceipt(response.body,review,response.status);}
    catch{invalidResponse=true;}
  }catch{/* Lost response: exact read-only proof or neutral, never another POST. */}
  try{
    if(!await authorized())return {kind:'uncertain'};
    const raw=await readReceipt();
    if(!invalidResponse&&raw!==null&&await authorized()){
      const r=verifyOwnClaimReceipt(raw,review); finish();return {kind:'verified',recordedOpenRevision:r.recordedOpenRevision};
    }
  }catch{/* No verified recorded release. */}
  return {kind:'uncertain'};
}
