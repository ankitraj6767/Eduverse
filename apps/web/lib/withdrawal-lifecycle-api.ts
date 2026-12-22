import 'server-only';
import {z} from 'zod';
import {response} from './api';
import {membershipSchema} from './contracts';
import {hasWithdrawalGrant,withdrawalApiPath,withdrawalIntent,withdrawalReview,withdrawalReceipt,withdrawalId,withdrawalRevision,
  sameWithdrawalScope,exactWithdrawalRecovery,type WithdrawalScope,type WithdrawalMode,type WithdrawalChange} from './withdrawal-lifecycle-contracts';

import {invalid,privateHeaders,readWithdrawalPrivateJson,verifyWithdrawalMissing,proveWithdrawalAvailability} from './withdrawal-lifecycle-wire';

export async function withdrawalMembership(token:string,scope:WithdrawalScope,mode:WithdrawalMode){
  const schools=z.array(membershipSchema).max(200).parse(await readWithdrawalPrivateJson(
    await response('/api/v1/me/schools',token),[200],65536));
  if(new Set(schools.map(s=>s.id)).size!==schools.length)throw invalid();
  const school=schools.find(s=>s.id===scope.schoolId);
  return school&&hasWithdrawalGrant(school.permissions,mode)?school:null;
}
export async function withdrawalAvailable(token:string,scope:WithdrawalScope,mode:WithdrawalMode){
  try{
    return await proveWithdrawalAvailability(
      ()=>withdrawalMembership(token,scope,mode),
      async()=>{
        const res=await response(withdrawalApiPath(scope)+(mode==='author'?'/draft-availability':'/review-availability'),token);
        privateHeaders(res,[204]);
        if(res.body!==null||res.headers.has('content-range')||
          (res.headers.has('content-length')&&res.headers.get('content-length')!=='0'))throw invalid();
      });
  }catch{return false;}
}
export async function withdrawalCurrent(token:string,scope:WithdrawalScope){
  // The generic API wrapper intentionally throws before exposing headers on
  // 404; this exact private recovery endpoint must verify them itself.
  const base=new URL(process.env.EDUVERSE_API_ORIGIN??'http://localhost:8080');
  if(!['https:','http:'].includes(base.protocol))throw invalid();
  const raw=await fetch(new URL(withdrawalApiPath(scope)+'/current',base.origin),{
    method:'GET',headers:{Accept:'application/json',Authorization:'Bearer '+token,'Cache-Control':'no-store'},
    redirect:'error',cache:'no-store',signal:AbortSignal.timeout(8_000),
  });
  if(raw.status===404){verifyWithdrawalMissing(raw);return null;}
  const value=withdrawalIntent.parse(await readWithdrawalPrivateJson(raw));
  if(!sameWithdrawalScope(scope,value))throw invalid();
  return value;
}
export async function withdrawalExactReview(token:string,scope:WithdrawalScope,intentId:string){
  const raw=await response(withdrawalApiPath(scope)+'/'+withdrawalId.parse(intentId)+'/review',token);
  const review=withdrawalReview.parse(await readWithdrawalPrivateJson(raw));
  if(!sameWithdrawalScope(scope,review.intent)||review.intent.intentId!==intentId)throw invalid();
  return review;
}
export async function withdrawalKnownReceipt(token:string,scope:WithdrawalScope,intentId:string,revision:number){
  const raw=await response(withdrawalApiPath(scope)+'/'+withdrawalId.parse(intentId)+'/approval/'+withdrawalRevision.parse(revision),token);
  const value=withdrawalReceipt.parse(await readWithdrawalPrivateJson(raw));
  if(!sameWithdrawalScope(scope,value.intent)||value.intent.intentId!==intentId||value.intent.revision!==revision)throw invalid();
  return value;
}
export async function withdrawalRecover(token:string,scope:WithdrawalScope,change:WithdrawalChange){
  if(change.kind!=='approval')return exactWithdrawalRecovery(scope,change,await withdrawalCurrent(token,scope));
  const intent=change.review.intent;
  return exactWithdrawalRecovery(scope,change,await withdrawalKnownReceipt(token,scope,intent.intentId,intent.revision));
}
export async function withdrawalSend(token:string,scope:WithdrawalScope,change:WithdrawalChange){
  const base=withdrawalApiPath(scope);
  if(change.kind==='approval'){
    const {intent,fingerprint}=change.review;
    const raw=await response(base+'/'+intent.intentId+'/approval',token,
      {expectedRevision:intent.revision,fingerprint,confirmed:true},'POST');
    const value=withdrawalReceipt.parse(await readWithdrawalPrivateJson(raw,[201,200]));
    if(!exactWithdrawalRecovery(scope,change,value))throw invalid();
    return value;
  }
  const path=change.kind==='draft'?base:base+'/'+change.prior.intentId+'/revisions';
  const body=change.kind==='draft'?{effectiveOn:change.effectiveOn}:
    {expectedRevision:change.prior.revision,effectiveOn:change.effectiveOn};
  const value=withdrawalIntent.parse(await readWithdrawalPrivateJson(await response(path,token,body,'POST'),[201]));
  if(!exactWithdrawalRecovery(scope,change,value))throw invalid();
  return value;
}
