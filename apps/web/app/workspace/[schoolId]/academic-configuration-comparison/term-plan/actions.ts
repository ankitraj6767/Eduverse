'use server';
import {headers} from 'next/headers';
import {appOrigin,key,sessionToken} from '../../../../../lib/auth';
import {catalogueCopyScope,catalogueCopyRecovery,termPlan,validatesExplicitPlan,planFromReview,recoveryFor,runCatalogueCopy,
  type CatalogueCopyResult,type CatalogueCopyScope,type CatalogueCopyReview}
  from '../../../../../lib/academic-term-catalogue-plan-contracts';
import {currentCatalogueCopyAuthority,readTermOptions,readCatalogueCopyReview,submitCatalogueCopy,readCatalogueCopyReceipt}
  from '../../../../../lib/academic-term-catalogue-plan-api';
import {openCatalogueCopy,sealCatalogueCopy} from '../../../../../lib/academic-term-catalogue-plan-ticket';
const validOrigin=async()=>(await headers()).get('origin')===appOrigin();
async function current(token:string,scope:CatalogueCopyScope){
  return await sessionToken()===token&&await currentCatalogueCopyAuthority(token,scope.school)&&await sessionToken()===token;
}
export type TermPlanReviewResult={kind:'idle'|'invalid'|'unavailable'}|{kind:'reviewed';review:CatalogueCopyReview;ticket:string};
export async function reviewTermPlan(raw:unknown,form:FormData):Promise<TermPlanReviewResult>{
  const scope=catalogueCopyScope.safeParse(raw);
  if(!await validOrigin()||!scope.success)return {kind:'invalid'};
  try{
    const token=await sessionToken();
    if(!token||!await current(token,scope.data))return {kind:'unavailable'};
    const options=await readTermOptions(token,scope.data);
    const names=new Set(options.terms.flatMap(t=>['start-'+t.id,'end-'+t.id]));
    if([...form.keys()].some(n=>!names.has(n)&&!n.startsWith('$ACTION_'))||
      [...names].some(n=>form.getAll(n).length!==1))return {kind:'invalid'};
    const plan=termPlan.safeParse({terms:options.terms.map(t=>({sourceTermId:t.id,startsOn:form.get('start-'+t.id),endsOn:form.get('end-'+t.id)}))});
    if(!plan.success||!validatesExplicitPlan(options,plan.data))return {kind:'invalid'};
    if(!await current(token,scope.data))return {kind:'unavailable'};
    const review=await readCatalogueCopyReview(token,scope.data,plan.data,options);
    if(!await current(token,scope.data))return {kind:'unavailable'};
    const ticket=await sealCatalogueCopy(key(),token,{scope:scope.data,review});
    if(await sessionToken()!==token)return {kind:'unavailable'};
    return {kind:'reviewed',review,ticket};
  }catch{return {kind:'unavailable'};}
}
export async function confirmTermCatalogue(raw:unknown,ticket:string,form:FormData):Promise<CatalogueCopyResult>{
  const scope=catalogueCopyScope.safeParse(raw);
  if(!await validOrigin()||!scope.success||form.getAll('confirmed').length!==1||form.get('confirmed')!=='yes')return {kind:'invalid'};
  try{
    const token=await sessionToken();
    if(!token||!await current(token,scope.data))return {kind:'unavailable'};
    const reviewed=await openCatalogueCopy(key(),token,scope.data,ticket);
    if(!reviewed)return {kind:'unavailable'};
    return await runCatalogueCopy(reviewed,()=>current(token,scope.data),
      async()=>readCatalogueCopyReview(token,scope.data,planFromReview(reviewed.review),await readTermOptions(token,scope.data)),
      ()=>submitCatalogueCopy(token,scope.data,reviewed.review),
      ()=>readCatalogueCopyReceipt(token,scope.data,recoveryFor(reviewed.review),reviewed.review));
  }catch{return {kind:'unavailable'};}
}
export async function checkTermCatalogueTicket(raw:unknown,ticket:string):Promise<CatalogueCopyResult>{
  const scope=catalogueCopyScope.safeParse(raw);
  if(!await validOrigin()||!scope.success)return {kind:'invalid'};
  try{
    const token=await sessionToken();
    if(!token||!await current(token,scope.data))return {kind:'unavailable'};
    const reviewed=await openCatalogueCopy(key(),token,scope.data,ticket);
    if(!reviewed)return {kind:'unavailable'};
    const receipt=await readCatalogueCopyReceipt(token,scope.data,recoveryFor(reviewed.review),reviewed.review);
    return await current(token,scope.data)?{kind:'recorded',receipt}:{kind:'uncertain'};
  }catch{return {kind:'uncertain'};}
}
export async function checkKnownTermCatalogue(raw:unknown,form:FormData):Promise<CatalogueCopyResult>{
  const scope=catalogueCopyScope.safeParse(raw);
  const fields=['reviewedSchoolDay','reviewedTimezone','expectedFingerprint','operationId'] as const;
  if(!await validOrigin()||!scope.success||fields.some(name=>form.getAll(name).length!==1))return {kind:'invalid'};
  const recovery=catalogueCopyRecovery.safeParse(Object.fromEntries(fields.map(name=>[name,form.get(name)])));
  if(!recovery.success)return {kind:'invalid'};
  try{
    const token=await sessionToken();
    if(!token||!await current(token,scope.data))return {kind:'unavailable'};
    const receipt=await readCatalogueCopyReceipt(token,scope.data,recovery.data);
    return await current(token,scope.data)?{kind:'recorded',receipt}:{kind:'uncertain'};
  }catch{return {kind:'uncertain'};}
}
