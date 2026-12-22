'use server';
import {headers} from 'next/headers';
import {appOrigin,key,sessionToken} from '../../../../lib/auth';
import {staffIntakeScope,staffIntakeInput,staffIntakeNonce,matchesStaffIntakeAvailability,runStaffIntake,
  type StaffIntakeScope,type StaffIntakeResult} from '../../../../lib/reviewed-staff-intake-contracts';
import {currentStaffIntakeAuthority,readStaffIntakeAvailability,readStaffIntakeReview,submitStaffIntake,readStaffIntakeReceipt}
  from '../../../../lib/reviewed-staff-intake-api';
import {sealStaffIntakeReview,openStaffIntakeReview} from '../../../../lib/reviewed-staff-intake-ticket';

export type StaffIntakeReviewResult={kind:'idle'|'invalid'|'unavailable'}|
  {kind:'reviewed';ticket:string;reference:string;applicantName:string;operationId:string};
const validOrigin=async()=>(await headers()).get('origin')===appOrigin();
const current=async(token:string,scope:StaffIntakeScope)=>
  await sessionToken()===token&&await currentStaffIntakeAuthority(token,scope.school)&&await sessionToken()===token;
const available=async(token:string,scope:StaffIntakeScope)=>
  matchesStaffIntakeAvailability(scope,await readStaffIntakeAvailability(token,scope.school,scope.pipelineId));

export async function reviewStaffIntake(raw:unknown,form:FormData):Promise<StaffIntakeReviewResult>{
  const scope=staffIntakeScope.safeParse(raw),fields=['reference','applicantName'] as const;
  if(!await validOrigin()||!scope.success||fields.some(name=>form.getAll(name).length!==1))return {kind:'invalid'};
  const input=staffIntakeInput.safeParse(Object.fromEntries(fields.map(name=>[name,form.get(name)])));
  if(!input.success)return {kind:'invalid'};
  try{
    const token=await sessionToken();
    if(!token||!await current(token,scope.data)||!await available(token,scope.data)||!await current(token,scope.data))return {kind:'unavailable'};
    const review=await readStaffIntakeReview(token,scope.data,input.data);
    if(!await current(token,scope.data)||!await available(token,scope.data)||!await current(token,scope.data))return {kind:'unavailable'};
    const ticket=await sealStaffIntakeReview(key(),token,{scope:scope.data,review});
    // The private display echoes only the entered values for confirmation.
    // The fingerprint and other proof fields stay inside the encrypted ticket.
    return {kind:'reviewed',ticket,reference:review.reference,applicantName:review.applicantName,operationId:review.operationId};
  }catch{return {kind:'unavailable'};}
}
export async function confirmStaffIntake(raw:unknown,ticket:string,form:FormData):Promise<StaffIntakeResult>{
  const scope=staffIntakeScope.safeParse(raw);
  if(!await validOrigin()||!scope.success||form.getAll('confirmed').length!==1||form.get('confirmed')!=='yes')return {kind:'invalid'};
  try{
    const token=await sessionToken();
    if(!token||!await current(token,scope.data))return {kind:'unavailable'};
    const reviewed=await openStaffIntakeReview(key(),token,scope.data,ticket);
    if(!reviewed)return {kind:'unavailable'};
    return await runStaffIntake(reviewed,()=>current(token,scope.data),()=>readStaffIntakeAvailability(token,scope.data.school,scope.data.pipelineId),
      ()=>submitStaffIntake(token,scope.data,reviewed.review),()=>readStaffIntakeReceipt(token,scope.data,reviewed.review.operationId));
  }catch{return {kind:'unavailable'};}
}
export async function checkStaffIntakeReceipt(raw:unknown,form:FormData):Promise<StaffIntakeResult>{
  const scope=staffIntakeScope.safeParse(raw),nonce=staffIntakeNonce.safeParse(form.get('operationId'));
  if(!await validOrigin()||!scope.success||!nonce.success||form.getAll('operationId').length!==1)return {kind:'invalid'};
  try{
    const token=await sessionToken();
    if(!token||!await current(token,scope.data)||!await available(token,scope.data)||!await current(token,scope.data))return {kind:'unavailable'};
    const receipt=await readStaffIntakeReceipt(token,scope.data,nonce.data);
    return await current(token,scope.data)&&await available(token,scope.data)&&await current(token,scope.data)?
      {kind:'recorded',receipt}:{kind:'uncertain'};
  }catch{return {kind:'uncertain'};}
}
