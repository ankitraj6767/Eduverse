import {createHash} from 'node:crypto';
import {z} from 'zod';

const id=z.string().regex(/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/)
  .refine(v=>v!=='00000000-0000-0000-0000-000000000000');
const instant=z.iso.datetime({offset:true}).refine(v=>v.length<=40&&Number.isFinite(Date.parse(v)));
const email=z.string().max(254).refine(v=>!/[\u0000-\u001f\u007f-\u009f\ud800-\udfff]/u.test(v)).pipe(z.email());
const ticket=z.string().min(80).max(5000).regex(/^[A-Za-z0-9_-]+\.\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/);
export const ownerRotationScope=z.strictObject({school:id,prior:id});
export const ownerRotationPrepare=z.strictObject({school:id,prior:id,email});
export const ownerRotationReview=z.strictObject({priorInvitationId:id,expiresAt:instant,state:z.enum(['PENDING','EXPIRED'])});
export const ownerRotationReceipt=z.strictObject({priorInvitationId:id,operationId:id,replacementInvitationId:id,expiresAt:instant,
  replacementState:z.enum(['PENDING','EXPIRED','RETIRED','CLAIMED'])});
const ownerRotationIssued=z.strictObject({id,expiresAt:instant,token:z.string().regex(/^[A-Za-z0-9_-]{43}$/)});
export const ownerRotationRecovery=z.strictObject({school:id,prior:id,operation:id});
export const ownerRotationSelection=z.strictObject({scope:ownerRotationScope,review:ownerRotationReview,operation:id,email});
export const ownerRotationConfirm=z.strictObject({selection:ticket,confirmed:z.literal(true)});
export type OwnerRotationReview=z.output<typeof ownerRotationReview>;
export type OwnerRotationScope=z.output<typeof ownerRotationScope>;
export type OwnerRotationReceipt=z.output<typeof ownerRotationReceipt>;
export type OwnerRotationSelection=z.output<typeof ownerRotationSelection>;
export type OwnerRotationRecovery=z.output<typeof ownerRotationRecovery>;
export type OwnerRotationOutcome={kind:'issued';receipt:OwnerRotationReceipt;code:string}|{kind:'recorded';receipt:OwnerRotationReceipt}
  |{kind:'uncertain'|'stale'|'unavailable'};
export function ownerRotationEndpoint(scope:OwnerRotationScope){
  const p=ownerRotationScope.parse(scope);
  return '/api/v1/platform/schools/'+p.school+'/owner-invites/'+p.prior;
}
export function verifyOwnerRotationReview(raw:unknown,scope:OwnerRotationScope){
  const row=ownerRotationReview.parse(raw);
  if(row.priorInvitationId!==scope.prior)throw new Error('Unverified exact prior invitation');
  return row;
}
export function sameOwnerRotationReview(a:OwnerRotationReview,b:OwnerRotationReview){
  // Native stores microsecond precision; do not round to JS millisecond time.
  return a.priorInvitationId===b.priorInvitationId&&a.expiresAt===b.expiresAt&&a.state===b.state;
}
export function rotationDestinationId(actor:string,scope:OwnerRotationScope,operation:string){
  const s=ownerRotationScope.parse(scope);id.parse(operation);
  if(!actor||[...actor].some(c=>c==='\u0000'||(c.length===1&&/[\ud800-\udfff]/.test(c))))throw new Error('Invalid authenticated actor');
  const raw=Buffer.from(actor,'utf8'),length=Buffer.alloc(4);length.writeInt32BE(raw.length);
  const d=createHash('sha256').update('eduverse-owner-rotation-v1:destination:'+s.school+':'+s.prior+':'+operation+':','ascii')
    .update(length).update(raw).digest();
  d[6]=(d[6]&15)|128;d[8]=(d[8]&63)|128;const h=d.subarray(0,16).toString('hex');
  return [h.slice(0,8),h.slice(8,12),h.slice(12,16),h.slice(16,20),h.slice(20)].join('-');
}
export function verifyOwnerRotationReceipt(raw:unknown,scope:OwnerRotationScope,operation:string,actor:string){
  const r=ownerRotationReceipt.parse(raw);
  if(r.priorInvitationId!==scope.prior||r.operationId!==operation||r.replacementInvitationId!==rotationDestinationId(actor,scope,operation))
    throw new Error('Unverified recorded rotation');
  return r;
}
export async function runOwnerRotation(selection:OwnerRotationSelection,actor:string,readReview:()=>Promise<OwnerRotationReview>,
    readReceipt:()=>Promise<unknown|null>,post:()=>Promise<{status:number;body:unknown}>,authorized:()=>Promise<boolean>,claim:()=>boolean=()=>true,finish:()=>void=()=>{}):Promise<OwnerRotationOutcome>{
  try{
    if(!await authorized())return {kind:'unavailable'};
    const previous=await readReceipt();
    if(previous!==null){
      const receipt=verifyOwnerRotationReceipt(previous,selection.scope,selection.operation,actor);
      if(!await authorized())return {kind:'unavailable'};finish();return {kind:'recorded',receipt};
    }
    if(!sameOwnerRotationReview(selection.review,await readReview()))return {kind:'stale'};
    if(!await authorized()||!claim())return {kind:'unavailable'};
    // At most one submission. A thrown/invalid reply never triggers another POST.
    let result:{status:number;body:unknown}|undefined;
    try{result=await post();}catch{/* check the redacted independent receipt */}
    const after=await readReceipt();
    if(after===null||!await authorized())return {kind:'uncertain'};
    const receipt=verifyOwnerRotationReceipt(after,selection.scope,selection.operation,actor);
    finish();
    if(result?.status===201){
      const issued=ownerRotationIssued.safeParse(result.body);
      if(issued.success&&issued.data.id===receipt.replacementInvitationId&&issued.data.expiresAt===receipt.expiresAt&&receipt.replacementState==='PENDING'){
        return {kind:'issued',receipt,code:issued.data.token};
      }
    }
    return {kind:'recorded',receipt};
  }catch{return {kind:'uncertain'};}
}
