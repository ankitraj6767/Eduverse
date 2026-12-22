import 'server-only';
import {decodeJwt} from 'jose';
import {memberships} from './api';
import {sessionToken} from './auth';
import {customPublicSchoolSlug} from './custom-public-page-contracts';
import {privatePath,verifyDraft,verifyPublication,verifyReview,verifyReceipt,type Scope,type Mode,type Action,type Known,type DraftReview} from './custom-page-private-contracts';
import {boundedDraftBody,readPrivatePageJson} from './custom-page-private-wire';
export function privatePagesEnabled(){return process.env.EDUVERSE_CUSTOM_PUBLIC_PAGES_ENABLED==='true';}
export function privatePageActor(token:string){
  const s=decodeJwt(token).sub;
  return typeof s==='string'&&s.length<=255&&s.trim().length>0&&!/[\p{Cc}\p{Cs}]/u.test(s)?s:null;
}
export async function currentPageMember(token:string,scope:Scope,mode:Mode){
  if(!privatePagesEnabled()||token!==await sessionToken()||!privatePageActor(token))return null;
  const rows=(await memberships(token,{requireCompleteResponse:true})).filter(row=>row.id===scope.school);
  if(rows.length!==1||!customPublicSchoolSlug.safeParse(rows[0].slug).success||token!==await sessionToken())return null;
  return rows[0].permissions.includes(mode==='draft'?'website.custom-pages.draft':'website.custom-pages.publish')?rows[0]:null;
}
async function exact(path:string,token:string,body?:string){
  const base=new URL(process.env.EDUVERSE_API_ORIGIN??'http://localhost:8080');
  if(!['http:','https:'].includes(base.protocol))throw Error('Invalid API origin');
  return fetch(new URL(path,base.origin),{method:body===undefined?'GET':'PUT',headers:{Accept:'application/json',Authorization:'Bearer '+token,
    ...(body===undefined?{}:{'Content-Type':'application/json'})},body,cache:'no-store',redirect:'error',signal:AbortSignal.timeout(8000)});
}
export async function readDraft(token:string,scope:Scope){return verifyDraft(await readPrivatePageJson(await exact(privatePath(scope)+'/draft',token),[200]),scope);}
export async function saveDraft(token:string,review:DraftReview){
  return readPrivatePageJson(await exact(privatePath(review.scope)+'/draft',token,boundedDraftBody(review.expectedRevision,review.document)),[200]);
}
export async function readPublication(token:string,scope:Scope){return verifyPublication(await readPrivatePageJson(await exact(privatePath(scope)+'/publication',token),[200]),scope);}
export async function readReview(token:string,scope:Scope,actor:string,action:Action){
  return verifyReview(await readPrivatePageJson(await exact(privatePath(scope)+'/publication/review/'+action.toLowerCase(),token),[200]),scope,actor,action);
}
export async function readHistoricalReceipt(token:string,known:Known,actor:string){
  const q=new URLSearchParams({action:known.action.toLowerCase(),expectedPublicationRevision:String(known.expectedPublicationRevision),expectedDraftRevision:String(known.expectedDraftRevision)});
  const reply=await exact(privatePath(known.scope)+'/publication/receipts/'+known.eventId+'?'+q,token);
  if(reply.status===404){await readPrivatePageJson(reply,[404],false);return null;}
  return verifyReceipt(await readPrivatePageJson(reply,[200]),known,actor);
}
export async function changePublication(token:string,known:Known){
  return readPrivatePageJson(await exact(privatePath(known.scope)+'/publication/'+known.action.toLowerCase()+'/'+known.eventId,token,
    JSON.stringify({expectedPublicationRevision:known.expectedPublicationRevision,expectedDraftRevision:known.expectedDraftRevision})),[200,201]);
}
