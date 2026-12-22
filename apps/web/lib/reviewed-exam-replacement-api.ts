import 'server-only';
import {decodeJwt} from 'jose';
import {memberships} from './api';
import {readExamReplacementPrivateWire as complete} from './reviewed-exam-replacement-wire';
import {replacementPath,replacementInput,verifyReplacementReview,verifyReplacementReceipt,
  type ReplacementScope,type ReplacementTarget,type ReplacementReview,type KnownReplacement} from './reviewed-exam-replacement-contracts';
export function examReplacementEnabled(){return process.env.EDUVERSE_REVIEWED_EXAM_DRAFT_REPLACEMENT_ENABLED==='true';}
export function examReplacementActor(token:string){
  const sub=decodeJwt(token).sub;
  return typeof sub==='string'&&sub.length<=255&&sub.trim().length>0&&!/[\p{Cc}\p{Cs}]/u.test(sub)?sub:null;
}
export async function currentExamManager(token:string,school:string){
  if(!examReplacementEnabled()||!examReplacementActor(token))return null;
  const rows=(await memberships(token,{requireCompleteResponse:true})).filter(row=>row.id===school);
  return rows.length===1&&rows[0].permissions.includes('exams.manage')?rows[0]:null;
}
async function exactResponse(path:string,token:string,body?:unknown){
  const base=new URL(process.env.EDUVERSE_API_ORIGIN??'http://localhost:8080');
  if(!['http:','https:'].includes(base.protocol))throw Error('Invalid API origin');
  return fetch(new URL(path,base.origin),{method:body?'POST':'GET',headers:{Accept:'application/json',Authorization:'Bearer '+token,
    ...(body?{'Content-Type':'application/json'}:{})},cache:'no-store',redirect:'error',signal:AbortSignal.timeout(8000),
    body:body?JSON.stringify(body):undefined});
}
export async function readExamReplacementReview(token:string,scope:ReplacementScope,actor:string,target:ReplacementTarget){
  const reply=await exactResponse(replacementPath(scope)+'/replacement-review',token,{targetDay:target.examOn,startsAt:target.startsAt,endsAt:target.endsAt});
  return verifyReplacementReview(await complete(reply,[200],true),scope,actor,target);
}
export async function readExamReplacementReceipt(token:string,known:KnownReplacement,actor:string,review?:ReplacementReview){
  const input=replacementInput(known),{operationId,...query}=input;
  const reply=await exactResponse(replacementPath(known.scope)+'/replacement-receipt/'+operationId+'?'+new URLSearchParams(query),token);
  if(reply.status===404){await complete(reply,[404],false);return null;}
  return verifyReplacementReceipt(await complete(reply,[200],true),known,actor,review);
}
export async function submitExamReplacement(token:string,known:KnownReplacement){
  const reply=await exactResponse(replacementPath(known.scope)+'/reviewed-replacement',token,replacementInput(known));
  if(![200,201].includes(reply.status)){void reply.body?.cancel().catch(()=>{});return {status:reply.status,body:null};}
  return {status:reply.status,body:await complete(reply,[200,201],true).catch(()=>null)};
}
