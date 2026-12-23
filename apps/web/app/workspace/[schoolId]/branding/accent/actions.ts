'use server';
import {headers} from 'next/headers';
import {createHmac,timingSafeEqual} from 'node:crypto';
import {appOrigin,key,sessionToken} from '../../../../../lib/auth';
import {accentColor,accentContext,accentSessionProof,claimAccentDispatch,finishAccentDispatch,putReviewedAccent,readReviewedAccent,sameAccent,type AccentContext} from '../../../../../lib/reviewed-school-accent';

export type AccentState={kind:'idle'|'reviewed'|'unavailable'|'unconfirmed'|'saved';target?:string;reviewProof?:string;message?:string};
const closed:AccentState={kind:'unavailable',message:'Current school accent authority or review is unavailable. Reload the exact school to review again.'};
const unknown:AccentState={kind:'unconfirmed',message:'We could not confirm this change. Do not repeat it automatically. Reload to observe current settings; a later matching color is not proof of this attempt.'};
function proof(token:string,before:AccentContext,target:string){
 return createHmac('sha256',key()).update('reviewed-school-accent-confirm-v1\0').update(JSON.stringify([token,before.schoolId,before.slug,before.displayName,before.brandColor,before.timezone,before.locale,before.publicEnabled,before.brandRevision,target])).digest('hex');
}
function matches(a:unknown,b:string){
 return typeof a==='string'&&/^[a-f0-9]{64}$/.test(a)&&timingSafeEqual(Buffer.from(a,'hex'),Buffer.from(b,'hex'));
}

export async function changeReviewedAccent(initial:AccentContext,sessionProof:string,previous:AccentState,form:FormData):Promise<AccentState>{
 if(previous.kind==='saved'||previous.kind==='unconfirmed'||previous.kind==='unavailable')return closed;
 const parsed=accentContext.safeParse(initial);if(!parsed.success||parsed.data.brandRevision===Number.MAX_SAFE_INTEGER)return closed;
 const before=parsed.data;
 const target=accentColor.safeParse(form.get('target')),operation=form.get('operation');
 if((await headers()).get('origin')!==appOrigin()||!target.success||target.data.toLowerCase()===before.brandColor.toLowerCase()||
 form.getAll('target').length!==1||form.getAll('operation').length!==1||
 (operation!=='review'&&operation!=='confirm'))return {kind:'idle',message:'Select one different six-digit color.'};
 const token=await sessionToken();if(!token||!matches(sessionProof,accentSessionProof(token)))return closed;
 if(operation==='confirm'&&(previous.kind!=='reviewed'||previous.target!==target.data||
 !matches(previous.reviewProof,proof(token,before,target.data))||form.getAll('confirmed').length!==1||form.get('confirmed')!=='yes'))return closed;
 // Both review and confirm re-read exact native context, granting scope and
 // session before any dispatch. Never normalize the other branding fields.
 try{
  const fresh=await readReviewedAccent(token,before.schoolId);
  if(!sameAccent(fresh,before)||await sessionToken()!==token)return closed;
 }catch{return closed;}
 if(operation==='review')return {kind:'reviewed',target:target.data,reviewProof:proof(token,before,target.data)};
 const expected={...before,brandColor:target.data,brandRevision:before.brandRevision+1};
 // No await between the current-session preflight and process-local claim.
 const claim=claimAccentDispatch(token,before);if(!claim)return unknown;
 try{
  const receipt=await putReviewedAccent(token,before,target.data);
  if(!sameAccent(receipt,expected)||await sessionToken()!==token)return unknown;
  const readback=await readReviewedAccent(token,before.schoolId);
  if(!sameAccent(readback,expected)||await sessionToken()!==token)return unknown;
  return {kind:'saved',target:target.data,message:'Exact school accent change confirmed. Other branding settings and publication status are unchanged.'};
 }catch{return unknown;}finally{finishAccentDispatch(claim);}
}
