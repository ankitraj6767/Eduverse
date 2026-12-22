import 'server-only';
import {decodeJwt} from 'jose';
import {memberships} from './api';
import {moduleSettings,readModuleWire} from './school-modules';
import {reviewedModulePath,reviewedModuleReceiptPath,verifyReviewedModuleReview,verifyReviewedModuleReceipt,
  type ReviewedModuleScope,type ReviewedModuleReview} from './reviewed-module-change-contracts';

export function moduleReviewActor(token:string){
  const sub=decodeJwt(token).sub;
  if(typeof sub!=='string'||!sub)return null;
  return sub;
}
export async function currentReviewedModuleManager(token:string,school:string){
  const rows=(await memberships(token,{requireCompleteResponse:true})).filter(x=>x.id===school);
  return rows.length===1&&rows[0].permissions.includes('schools.modules.manage')&&moduleReviewActor(token)!==null?rows[0]:null;
}
export async function knownModuleSetting(token:string,scope:ReviewedModuleScope){
  const rows=(await moduleSettings(token,scope.school,{requireCompleteResponse:true})).filter(m=>m.key===scope.module);
  return rows.length===1?rows[0]:null;
}
async function exactResponse(path:string,token:string,body?:unknown){
  const base=new URL(process.env.EDUVERSE_API_ORIGIN??'http://localhost:8080');
  if(!['https:','http:'].includes(base.protocol))throw Error('Invalid API origin');
  return fetch(new URL(path,base.origin),{method:body?'POST':'GET',headers:{Accept:'application/json',Authorization:'Bearer '+token,
    ...(body?{'Content-Type':'application/json'}:{})},cache:'no-store',redirect:'error',signal:AbortSignal.timeout(8000),
    body:body?JSON.stringify(body):undefined});
}
export async function readReviewedModule(token:string,scope:ReviewedModuleScope,actor:string){
  return verifyReviewedModuleReview(await readModuleWire(await exactResponse(reviewedModulePath(scope),token),[200],true,true),scope,actor);
}
export async function readReviewedModuleReceipt(token:string,scope:ReviewedModuleScope,r:ReviewedModuleReview){
  const response=await exactResponse(reviewedModuleReceiptPath(scope,r),token);
  // The native missing receipt is a 404 with no guaranteed JSON body.
  // Accept only a bounded complete no-store response under the current
  // exact scope; a subsequent fresh review and permission proof precede POST.
  if(response.status===404){await readModuleWire(response,[404],false,true);return null;}
  return verifyReviewedModuleReceipt(await readModuleWire(response,[200],true,true),r);
}
export async function submitReviewedModule(token:string,scope:ReviewedModuleScope,r:ReviewedModuleReview){
  const response=await exactResponse(reviewedModulePath(scope),token,{operationId:r.operationId,beforeEnabled:r.beforeEnabled,
    beforeRevision:r.beforeRevision,enabled:r.targetEnabled});
  if(![200,201].includes(response.status)){void response.body?.cancel().catch(()=>{});return {status:response.status,body:null};}
  return {status:response.status,body:await readModuleWire(response,[200,201],true,true).catch(()=>null)};
}
