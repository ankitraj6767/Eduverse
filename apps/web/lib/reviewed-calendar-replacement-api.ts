import 'server-only';
import {decodeJwt} from 'jose';
import {memberships} from './api';
import {readCalendarReplacementPrivateWire as complete} from './reviewed-calendar-replacement-wire';
import {replacementPath,replacementInput,replacementId,verifyReplacementReview,verifyReplacementReceipt,
  type ReplacementScope,type ReplacementTarget,type ReplacementReview,type KnownReplacement} from './reviewed-calendar-replacement-contracts';
export function calendarReplacementEnabled(){return process.env.EDUVERSE_REVIEWED_CALENDAR_DRAFT_REPLACEMENT_ENABLED==='true';}
export function calendarReplacementActor(token:string){
  const sub=decodeJwt(token).sub;
  return typeof sub==='string'&&sub.length<=255&&sub.trim().length>0&&!/[\p{Cc}\p{Cs}]/u.test(sub)?sub:null;
}
export async function currentCalendarManager(token:string,school:string){
  if(!calendarReplacementEnabled()||!calendarReplacementActor(token))return null;
  const rows=await memberships(token,{requireCompleteResponse:true});
  if(new Set(rows.map(row=>row.id)).size!==rows.length)return null;
  const exact=rows.find(row=>row.id===school);
  return exact?.permissions.includes('calendar.manage')?exact:null;
}
async function exactResponse(path:string,token:string,body?:unknown){
  if(!calendarReplacementEnabled())throw Error('Reviewed calendar replacement unavailable');
  const base=new URL(process.env.EDUVERSE_API_ORIGIN??'http://localhost:8080');
  if(!['http:','https:'].includes(base.protocol))throw Error('Invalid API origin');
  return fetch(new URL(path,base.origin),{method:body?'POST':'GET',headers:{Accept:'application/json',Authorization:'Bearer '+token,
    ...(body?{'Content-Type':'application/json'}:{})},cache:'no-store',redirect:'error',signal:AbortSignal.timeout(8000),
    body:body?JSON.stringify(body):undefined});
}
export async function readCalendarReplacementReview(token:string,scope:ReplacementScope,actor:string,target:ReplacementTarget){
  if(calendarReplacementActor(token)!==actor)throw Error('Unverified calendar actor');
  const reply=await exactResponse(replacementPath(scope)+'/replacement-review',token,{targetStartsOn:target.startsOn,targetEndsOn:target.endsOn});
  return verifyReplacementReview(await complete(reply,[200],true),scope,actor,target);
}
export async function readCalendarReplacementReceipt(token:string,known:KnownReplacement,actor:string,review?:ReplacementReview){
  if(calendarReplacementActor(token)!==actor||known.operationId!==replacementId('operation',actor,known.scope,known.fingerprint))throw Error('Unverified calendar receipt scope');
  const input=replacementInput(known),{operationId,...query}=input;
  const reply=await exactResponse(replacementPath(known.scope)+'/replacement-receipt/'+operationId+'?'+new URLSearchParams(query),token);
  if(reply.status===404){await complete(reply,[404],false);return null;}
  return verifyReplacementReceipt(await complete(reply,[200],true),known,actor,review);
}
export async function submitCalendarReplacement(token:string,known:KnownReplacement){
  const actor=calendarReplacementActor(token);
  if(!actor||known.operationId!==replacementId('operation',actor,known.scope,known.fingerprint))throw Error('Unverified calendar scope');
  const reply=await exactResponse(replacementPath(known.scope)+'/reviewed-replacement',token,replacementInput(known));
  if(![200,201].includes(reply.status)){void reply.body?.cancel().catch(()=>{});return {status:reply.status,body:null};}
  return {status:reply.status,body:await complete(reply,[200,201],true).catch(()=>null)};
}
