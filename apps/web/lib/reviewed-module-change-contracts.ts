import {createHash} from 'node:crypto';
import {z} from 'zod';
const id=z.string().regex(/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/)
  .refine(v=>v!=='00000000-0000-0000-0000-000000000000');
const module=z.string().regex(/^[a-z][a-z0-9_-]{0,39}$/);
const revision=z.number().int().min(0).max(Number.MAX_SAFE_INTEGER-1);
const ticket=z.string().min(80).max(5000).regex(/^[A-Za-z0-9_-]+\.\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/);
export const reviewedModuleScope=z.strictObject({school:id,module});
export const reviewedModuleQuery=z.strictObject({module});
export const reviewedModuleReview=z.strictObject({module,beforeEnabled:z.boolean(),beforeRevision:revision,targetEnabled:z.boolean(),operationId:id})
  .refine(v=>v.beforeEnabled!==v.targetEnabled);
export const reviewedModuleReceipt=z.strictObject({module,operationId:id,beforeEnabled:z.boolean(),beforeRevision:revision,
  recordedEnabled:z.boolean(),recordedRevision:z.number().int().min(1).max(Number.MAX_SAFE_INTEGER)})
  .refine(v=>v.recordedEnabled!==v.beforeEnabled&&v.recordedRevision===v.beforeRevision+1);
export const reviewedModuleSelection=z.strictObject({scope:reviewedModuleScope,review:reviewedModuleReview,epoch:id});
export const reviewedModuleConfirm=z.strictObject({school:id,module,selection:ticket,confirmed:z.literal(true)});
export const reviewedModuleCheck=z.strictObject({school:id,module,selection:ticket});
export const reviewedModuleManualCheck=z.strictObject({scope:reviewedModuleScope,review:reviewedModuleReview})
  .refine(x=>x.scope.module===x.review.module);
export type ReviewedModuleScope=z.output<typeof reviewedModuleScope>;
export type ReviewedModuleReview=z.output<typeof reviewedModuleReview>;
export type ReviewedModuleReceipt=z.output<typeof reviewedModuleReceipt>;
export type ReviewedModuleSelection=z.output<typeof reviewedModuleSelection>;
export type ReviewedModuleOutcome={kind:'recorded';receipt:ReviewedModuleReceipt}|{kind:'stale'|'unavailable'|'uncertain'};
export function reviewedModulePath(scope:ReviewedModuleScope){
  const s=reviewedModuleScope.parse(scope);
  return '/api/v1/schools/'+s.school+'/modules/'+s.module+'/reviewed-change';
}
export function moduleOperationId(actor:string,scope:ReviewedModuleScope,rev:number,before:boolean,target:boolean){
  const s=reviewedModuleScope.parse(scope);revision.parse(rev);
  if(!actor||[...actor].some(c=>c==='\u0000'||(c.length===1&&/[\ud800-\udfff]/.test(c))))throw Error('Invalid authenticated actor');
  const raw=Buffer.from(actor,'utf8'),length=Buffer.alloc(4);length.writeInt32BE(raw.length);
  const d=createHash('sha256').update('eduverse-reviewed-module-operation-v1:'+s.school+':'+s.module+':'+rev+':'+before+':'+target+':','ascii')
    .update(length).update(raw).digest();
  d[6]=(d[6]&15)|128;d[8]=(d[8]&63)|128;const h=d.subarray(0,16).toString('hex');
  return [h.slice(0,8),h.slice(8,12),h.slice(12,16),h.slice(16,20),h.slice(20)].join('-');
}
export function verifyReviewedModuleReview(raw:unknown,scope:ReviewedModuleScope,actor:string){
  const r=reviewedModuleReview.parse(raw);
  if(r.module!==scope.module||r.operationId!==moduleOperationId(actor,scope,r.beforeRevision,r.beforeEnabled,r.targetEnabled))
    throw Error('Unverified reviewed module state');
  return r;
}
export function sameReviewedModuleReview(a:ReviewedModuleReview,b:ReviewedModuleReview){
  return a.module===b.module&&a.operationId===b.operationId&&a.beforeEnabled===b.beforeEnabled&&a.beforeRevision===b.beforeRevision&&a.targetEnabled===b.targetEnabled;
}
export function reviewedModuleReceiptPath(scope:ReviewedModuleScope,r:ReviewedModuleReview){
  const s=reviewedModuleReview.parse(r);
  if(s.module!==scope.module)throw Error('Invalid receipt scope');
  return reviewedModulePath(scope)+'/receipt/'+s.operationId+'/'+s.beforeRevision+'/'+s.beforeEnabled+'/'+s.targetEnabled;
}
export function verifyReviewedModuleReceipt(raw:unknown,r:ReviewedModuleReview){
  const x=reviewedModuleReceipt.parse(raw);
  if(x.module!==r.module||x.operationId!==r.operationId||x.beforeEnabled!==r.beforeEnabled||
    x.beforeRevision!==r.beforeRevision||x.recordedEnabled!==r.targetEnabled||x.recordedRevision!==r.beforeRevision+1)
    throw Error('Unverified historical module transition');
  return x;
}
export async function runReviewedModule(review:ReviewedModuleReview,readReview:()=>Promise<ReviewedModuleReview>,
  readReceipt:()=>Promise<unknown|null>,post:()=>Promise<{status:number;body:unknown}>,authorized:()=>Promise<boolean>,
  begin:()=>boolean):Promise<ReviewedModuleOutcome>{
  try{
    if(!await authorized())return {kind:'unavailable'};
    const old=await readReceipt();
    if(old!==null){
      const receipt=verifyReviewedModuleReceipt(old,review);
      return await authorized()?{kind:'recorded',receipt}:{kind:'unavailable'};
    }
    const fresh=await readReview();
    if(!sameReviewedModuleReview(fresh,review))return {kind:'stale'};
    if(!await authorized()||!begin())return {kind:'unavailable'};
    let invalidReceipt=false;
    try{
      const result=await post();
      if(![200,201].includes(result.status))invalidReceipt=true;
      else try{verifyReviewedModuleReceipt(result.body,review);}catch{invalidReceipt=true;}
    }catch{/* lost reply: separate immutable proof only */}
    const after=await readReceipt();
    if(after===null||invalidReceipt||!await authorized())return {kind:'uncertain'};
    const receipt=verifyReviewedModuleReceipt(after,review);
    return {kind:'recorded',receipt};
  }catch{return {kind:'uncertain'};}
}
