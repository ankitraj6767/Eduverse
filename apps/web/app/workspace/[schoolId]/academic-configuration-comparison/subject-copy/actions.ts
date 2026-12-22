'use server';
import {headers} from 'next/headers';
import {appOrigin,key,sessionToken} from '../../../../../lib/auth';
import {catalogueCopyScope,catalogueCopyRecovery,recoveryFor,runCatalogueCopy,type CatalogueCopyResult,type CatalogueCopyScope}
  from '../../../../../lib/academic-subject-catalogue-copy-contracts';
import {currentCatalogueCopyAuthority,readCatalogueCopyReview,submitCatalogueCopy,readCatalogueCopyReceipt}
  from '../../../../../lib/academic-subject-catalogue-copy-api';
import {openCatalogueCopy} from '../../../../../lib/academic-subject-catalogue-copy-ticket';

const validOrigin=async()=>(await headers()).get('origin')===appOrigin();
async function current(token:string,scope:CatalogueCopyScope){
  return await sessionToken()===token&&await currentCatalogueCopyAuthority(token,scope.school)&&await sessionToken()===token;
}
export async function confirmSubjectCatalogue(raw:unknown,ticket:string,form:FormData):Promise<CatalogueCopyResult>{
  const scope=catalogueCopyScope.safeParse(raw);
  if(!await validOrigin()||!scope.success||form.getAll('confirmed').length!==1||form.get('confirmed')!=='yes')return {kind:'invalid'};
  try{
    const token=await sessionToken();
    if(!token||!await current(token,scope.data))return {kind:'unavailable'};
    const reviewed=await openCatalogueCopy(key(),token,scope.data,ticket);
    if(!reviewed)return {kind:'unavailable'};
    return await runCatalogueCopy(reviewed,()=>current(token,scope.data),
      ()=>readCatalogueCopyReview(token,scope.data),()=>submitCatalogueCopy(token,scope.data,reviewed.review),
      ()=>readCatalogueCopyReceipt(token,scope.data,recoveryFor(reviewed.review),reviewed.review));
  }catch{return {kind:'unavailable'};}
}
export async function checkSubjectCatalogueTicket(raw:unknown,ticket:string):Promise<CatalogueCopyResult>{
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
export async function checkKnownSubjectCatalogue(raw:unknown,form:FormData):Promise<CatalogueCopyResult>{
  const scope=catalogueCopyScope.safeParse(raw);
  const fields=['reviewedSchoolDay','expectedFingerprint','operationId'] as const;
  if(!await validOrigin()||!scope.success||fields.some(name=>form.getAll(name).length!==1))return {kind:'invalid'};
  const recovery=catalogueCopyRecovery.safeParse(Object.fromEntries(fields.map(name=>[name,form.get(name)])));
  if(!recovery.success)return {kind:'invalid'};
  try{
    const token=await sessionToken();
    if(!token||!await current(token,scope.data))return {kind:'unavailable'};
    // A known exact operation is an opaque actor-bound native proof; this
    // is a GET-only recovery check, not permission to create a new copy.
    const receipt=await readCatalogueCopyReceipt(token,scope.data,recovery.data);
    return await current(token,scope.data)?{kind:'recorded',receipt}:{kind:'uncertain'};
  }catch{return {kind:'uncertain'};}
}
