import {same,verifyDraft,verifySaved,verifyReview,verifyReceipt,knownFromReview,type DraftReview,type DraftView,type Review,type Scope,type Receipt,type Outcome} from './custom-page-private-contracts.ts';
/** Native CAS is final. Drafts have no immutable receipt endpoint. */
export async function runDraft(review:DraftReview,fresh:()=>Promise<DraftView>,submit:()=>Promise<unknown>,authorized:()=>Promise<boolean>):Promise<Outcome>{
  try{
    if(!await authorized())return {kind:'unavailable'};
    const before=verifyDraft(await fresh(),review.scope);
    if(before.revision!==review.expectedRevision||same(before.document,review.document))return {kind:'stale'};
    if(!await authorized())return {kind:'unavailable'};
    const response=verifySaved(await submit(),review),saved=verifySaved(await fresh(),review);
    return same(response,saved)&&await authorized()?{kind:'saved',draft:saved}:{kind:'unknown'};
  }catch{return {kind:'unknown'};}
}
/** Historical receipts bind original issuer/action/revisions, not current public visibility. */
export async function runPublication(scope:Scope,review:Review,actor:string,fresh:()=>Promise<Review>,receipt:()=>Promise<Receipt|null>,
  submit:()=>Promise<unknown>,authorized:()=>Promise<boolean>):Promise<Outcome>{
  const known=knownFromReview(scope,review);
  try{
    if(!await authorized())return {kind:'unavailable'};
    const prior=await receipt();
    if(prior!==null)return await authorized()?{kind:'recorded',receipt:verifyReceipt(prior,known,actor)}:{kind:'unknown'};
    const current=verifyReview(await fresh(),scope,actor,review.action);
    if(!same(current,review))return {kind:'stale'};
    if(!await authorized())return {kind:'unavailable'};
    const response=verifyReceipt(await submit(),known,actor),saved=await receipt();
    return saved!==null&&same(response,verifyReceipt(saved,known,actor))&&await authorized()?{kind:'recorded',receipt:response}:{kind:'unknown'};
  }catch{return {kind:'unknown'};}
}
