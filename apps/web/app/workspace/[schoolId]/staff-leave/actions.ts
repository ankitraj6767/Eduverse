'use server';
import {revalidatePath} from 'next/cache';
import {headers} from 'next/headers';
import {ApiError} from '../../../../lib/api';
import {appOrigin} from '../../../../lib/auth';
import {createStaffLeaveAdminCategory,decideStaffLeaveReview,exactStaffLeaveReview,listStaffLeaveAdminCategories,saveStaffLeaveAdminCategory,UnconfirmedStaffLeaveDecision}
  from '../../../../lib/staff-leave-admin-api';
import {LEAVE_ADMIN_PAGE,canDecideStaffLeave,createStaffLeaveCategory,editStaffLeaveCategory,leaveAdminDecision,leaveAdminId,
  sameStaffLeaveSnapshot,staffLeaveAdminPath,staffLeaveReviewItem} from '../../../../lib/staff-leave-admin-contracts';
import {staffLeaveAdminAccess} from './access';

export type LeaveAdminSave={kind:'idle'|'saved'|'error'|'stale'|'uncertain';message?:string};
const stale:LeaveAdminSave={kind:'stale',message:'The exact record or revision changed. Reload and review before trying again.'};
const denied:LeaveAdminSave={kind:'error',message:'This exact leave action is not available to your account.'};
const confirmed=async(form:FormData)=>(await headers()).get('origin')===appOrigin()&&form.get('confirmed')==='yes';
function failure(cause:unknown,creating=false):LeaveAdminSave{
  if(cause instanceof ApiError){
    if(cause.status===401)return {kind:'error',message:'Sign in again before making a change.'};
    if(cause.status===403||cause.status===404)return denied;
    if(cause.status===400)return {kind:'error',message:'Check the reviewed values and try again.'};
    if(cause.status===409)return creating?{kind:'stale',message:'This category code may already be used. Reload and verify before trying again.'}:stale;
  }
  return {kind:'stale',message:'The change was not confirmed. Check the exact record before trying again.'};
}
export async function createReviewedLeaveCategory(school:string,form:FormData):Promise<LeaveAdminSave>{
  if(!await confirmed(form))return {kind:'error',message:'Review and confirm the exact category.'};
  const row=createStaffLeaveCategory.safeParse({code:form.get('code'),label:form.get('label')});
  if(!row.success)return {kind:'error',message:'Enter a valid category code and label.'};
  const access=await staffLeaveAdminAccess(school,'canConfigure');
  try{
    await createStaffLeaveAdminCategory(access.token,access.school.id,row.data);
    revalidatePath(staffLeaveAdminPath(access.school.id,'categories'));
    return {kind:'saved',message:'Enabled leave category created.'};
  }catch(cause){return failure(cause,true);}
}
export async function saveReviewedLeaveCategory(school:string,rawId:string,rawAfter:string|undefined,form:FormData):Promise<LeaveAdminSave>{
  if(!await confirmed(form))return {kind:'error',message:'Review and confirm changes to this exact category.'};
  const id=leaveAdminId.safeParse(rawId),after=leaveAdminId.optional().safeParse(rawAfter),row=editStaffLeaveCategory.safeParse({
    label:form.get('label'),enabled:form.get('enabled'),expectedRevision:form.get('expectedRevision'),
  });
  if(!id.success||!after.success||!row.success)return denied;
  const access=await staffLeaveAdminAccess(school,'canConfigure');
  try{
    const rows=await listStaffLeaveAdminCategories(access.token,access.school.id,after.data);
    const exact=rows.slice(0,LEAVE_ADMIN_PAGE).find(value=>value.id===id.data);
    if(!exact||exact.revision!==row.data.expectedRevision)return stale;
    await saveStaffLeaveAdminCategory(access.token,access.school.id,exact,row.data);
    revalidatePath(staffLeaveAdminPath(access.school.id,'categories'));
    return {kind:'saved',message:'Exact leave category updated. Its code and existing requests did not change.'};
  }catch(cause){return failure(cause);}
}
export async function decideReviewedStaffLeave(school:string,reviewed:unknown,form:FormData):Promise<LeaveAdminSave>{
  if(!await confirmed(form))return {kind:'error',message:'Review and confirm the exact request and decision.'};
  const before=staffLeaveReviewItem.safeParse(reviewed),decision=leaveAdminDecision.safeParse(form.get('decision'));
  if(!before.success||!decision.success||!canDecideStaffLeave(before.data))return denied;
  const access=await staffLeaveAdminAccess(school,'canReview');
  try{
    const current=await exactStaffLeaveReview(access.token,access.school.id,before.data.id);
    if(!canDecideStaffLeave(current)||current.revision!==before.data.revision||!sameStaffLeaveSnapshot(current,before.data))return stale;
    await decideStaffLeaveReview(access.token,access.school.id,current,decision.data);
    revalidatePath(staffLeaveAdminPath(access.school.id,'review',current.id));
    revalidatePath(staffLeaveAdminPath(access.school.id,'review'));
    return {kind:'saved',message:decision.data==='APPROVE'?'Exact leave request approved in Eduverse. No notice was sent.':
      'Exact leave request rejected in Eduverse. No notice was sent.'};
  }catch(cause){
    if(cause instanceof UnconfirmedStaffLeaveDecision)return {kind:'uncertain',message:'The decision was not confirmed. Check the exact recorded state without resending.'};
    return failure(cause);
  }
}
