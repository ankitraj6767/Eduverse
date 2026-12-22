import {z} from 'zod';
import {withdrawalDay,withdrawalId,withdrawalRevision,withdrawalModeOf,sameWithdrawalIntent,sameWithdrawalReceipt,
  exactWithdrawalRecovery,changeScopeMatches,type WithdrawalScope,type WithdrawalChange,type WithdrawalIntent,type WithdrawalReceipt,type WithdrawalMode}
  from './withdrawal-lifecycle-contracts.ts';

type Evidence=WithdrawalIntent|WithdrawalReceipt;
type Review={intent:WithdrawalIntent;fingerprint:string};
type Claim={kind:'scope';scope:WithdrawalScope}|{kind:'confirm';scope:WithdrawalScope;change:WithdrawalChange};
export type WithdrawalContext={
  selected:Claim;available(mode:WithdrawalMode):Promise<boolean>;current():Promise<WithdrawalIntent|null>;
  review(id:string):Promise<Review>;present():Promise<boolean>;seal(change:WithdrawalChange):Promise<string>;
  claim(change:WithdrawalChange):boolean;finish():void;send(change:WithdrawalChange):Promise<Evidence>;recover(change:WithdrawalChange):Promise<unknown>;
};
export type WithdrawalAccess={sameOrigin():Promise<boolean>;open(selection:string):Promise<WithdrawalContext|null>};
const selection=z.string().min(80).max(5000);
const input=z.discriminatedUnion('kind',[
  z.strictObject({kind:z.literal('draft'),selection,effectiveOn:withdrawalDay}),
  z.strictObject({kind:z.literal('revision'),selection,effectiveOn:withdrawalDay,intentId:withdrawalId,revision:withdrawalRevision}),
  z.strictObject({kind:z.literal('approval'),selection,intentId:withdrawalId}),
]);
const confirmation=z.strictObject({selection,confirmed:z.literal(true)});
const recovery=z.strictObject({selection});
export type WithdrawalFailure={kind:'unavailable'|'uncertain';message:string};
export type WithdrawalPrepared={kind:'ready';selection:string;change:Omit<Extract<WithdrawalChange,{kind:'approval'}>,'review'>&{intent:WithdrawalIntent}|
  Exclude<WithdrawalChange,{kind:'approval'}>}|WithdrawalFailure;
export type WithdrawalOutcome={kind:'recorded';evidence:Evidence;recovered:boolean}|WithdrawalFailure;
const unavailable=():WithdrawalFailure=>({kind:'unavailable',message:'This exact withdrawal action is unavailable or has changed. No new evidence was verified.'});
const uncertain=():WithdrawalFailure=>({kind:'uncertain',message:'The result could not be verified. Do not submit again. Check only the recorded evidence for this exact review.'});
function exact(scope:WithdrawalScope,change:WithdrawalChange,actual:unknown){return exactWithdrawalRecovery(scope,change,actual);}
function equal(a:Evidence,b:Evidence){
  return 'approvalId' in a?'approvalId' in b&&sameWithdrawalReceipt(a,b):!('approvalId' in b)&&sameWithdrawalIntent(a,b);
}
export async function prepareWithdrawal(raw:unknown,access:WithdrawalAccess):Promise<WithdrawalPrepared>{
  try{
    if(!await access.sameOrigin())return unavailable();
    const parsed=input.safeParse(raw);if(!parsed.success)return unavailable();
    const request=parsed.data,context=await access.open(request.selection);
    if(!context||context.selected.kind!=='scope')return unavailable();
    const scope=context.selected.scope,mode=request.kind==='approval'?'reviewer':'author';
    if(!await context.available(mode))return unavailable();
    let change:WithdrawalChange;
    if(request.kind==='approval'){
      const review=await context.review(request.intentId);
      if(review.intent.intentId!==request.intentId)return unavailable();
      change={kind:'approval',review};
    }else{
      const current=await context.current();
      if(request.kind==='draft'){
        if(current!==null)return unavailable();
        change={kind:'draft',effectiveOn:request.effectiveOn};
      }else{
        if(!current||current.intentId!==request.intentId||current.revision!==request.revision||
          current.revision===Number.MAX_SAFE_INTEGER)return unavailable();
        change={kind:'revision',prior:current,effectiveOn:request.effectiveOn};
      }
    }
    if(!changeScopeMatches(scope,change)||!await context.available(mode)||!await context.present())return unavailable();
    const sealed=await context.seal(change);
    if(!await context.present())return unavailable();
    // The API fingerprint remains only in a sealed review, never a raw DOM value.
    return {kind:'ready',selection:sealed,change:change.kind==='approval'?{kind:'approval',intent:change.review.intent}:change};
  }catch{return unavailable();}
}
export async function confirmWithdrawal(raw:unknown,access:WithdrawalAccess):Promise<WithdrawalOutcome>{
  let attempted=false;
  try{
    if(!await access.sameOrigin())return unavailable();
    const parsed=confirmation.safeParse(raw);if(!parsed.success)return unavailable();
    const context=await access.open(parsed.data.selection);
    if(!context||context.selected.kind!=='confirm')return unavailable();
    const {scope,change}=context.selected,mode=withdrawalModeOf(change);
    if(!changeScopeMatches(scope,change)||!await context.available(mode))return unavailable();
    if(change.kind==='approval'){
      const current=await context.review(change.review.intent.intentId);
      if(current.fingerprint!==change.review.fingerprint||!sameWithdrawalIntent(current.intent,change.review.intent))return unavailable();
    }else{
      const current=await context.current();
      if(change.kind==='draft'?current!==null:!current||!sameWithdrawalIntent(current,change.prior))return unavailable();
    }
    if(!await context.available(mode)||!await context.present())return unavailable();
    if(!context.claim(change))return uncertain();
    attempted=true;
    const result=exact(scope,change,await context.send(change));
    if(!result||!await context.available(mode)||!await context.present())return uncertain();
    const recorded=exact(scope,change,await context.recover(change));
    if(!recorded||!equal(result,recorded)||!await context.available(mode)||!await context.present())return uncertain();
    context.finish();
    return {kind:'recorded',evidence:recorded,recovered:false};
  }catch{return attempted?uncertain():unavailable();}
}
export async function recoverWithdrawal(raw:unknown,access:WithdrawalAccess):Promise<WithdrawalOutcome>{
  try{
    if(!await access.sameOrigin())return unavailable();
    const parsed=recovery.safeParse(raw);if(!parsed.success)return unavailable();
    const context=await access.open(parsed.data.selection);
    if(!context||context.selected.kind!=='confirm')return unavailable();
    const {scope,change}=context.selected,mode=withdrawalModeOf(change);
    if(!changeScopeMatches(scope,change)||!await context.available(mode)||!await context.present())return unavailable();
    const recorded=exact(scope,change,await context.recover(change));
    if(!recorded||!await context.available(mode)||!await context.present())return uncertain();
    context.finish();
    return {kind:'recorded',evidence:recorded,recovered:true};
  }catch{return uncertain();}
}
