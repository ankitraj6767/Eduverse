'use server';
import {revalidatePath} from 'next/cache';
import {headers} from 'next/headers';
import {ApiError} from '../../../../lib/api';
import {appOrigin,key,sessionToken} from '../../../../lib/auth';
import {claimLegacyHelpdeskAction,ownClaimBlocked,finishLegacyHelpdeskAction} from '../../../../lib/helpdesk-own-claim-release-ticket';
import {helpdeskClaimPath,sealHelpdeskClaimCheck} from '../../../../lib/helpdesk-claim-review';
import {helpdeskResolutionPath,sealHelpdeskResolutionCheck} from '../../../../lib/helpdesk-resolution-review';
import {actOnStaffHelpdeskTicket,editStaffHelpdeskCategory,exactStaffHelpdeskTicket,listStaffHelpdeskCategories,openStaffHelpdeskCategory,readHelpdeskClaimTicket}
  from '../../../../lib/staff-helpdesk-api';
import {HELPDESK_PAGE,allowedHelpdeskOperation,helpdeskOperation,helpdeskRevision,newStaffCategory,saveStaffCategory,
  staffHelpdeskId,staffHelpdeskPath,staffHelpdeskResolution,type HelpdeskReceipt}
  from '../../../../lib/staff-helpdesk-contracts';
import {staffHelpdeskAccess} from './access';

export type HelpdeskSave={kind:'idle'|'saved'|'error'|'stale';message?:string;receipt?:HelpdeskReceipt;resolutionCheck?:string;claimCheck?:string};
const stale:HelpdeskSave={kind:'stale',message:'The exact record or revision changed. Verify the current details before trying again.'};
const denied:HelpdeskSave={kind:'error',message:'This exact helpdesk action is unavailable to your account.'};
const confirmed=async(form:FormData)=>(await headers()).get('origin')===appOrigin()&&form.get('confirmed')==='yes';
function failed(error:unknown,creatingCategory=false):HelpdeskSave{
  if(error instanceof ApiError){
    if(error.status===401)return {kind:'error',message:'Sign in again before making a helpdesk change.'};
    if(error.status===403||error.status===404)return denied;
    if(error.status===409)return creatingCategory?{kind:'stale',message:'This category code may already exist. Reload and verify before trying again.'}:stale;
    if(error.status===400)return {kind:'error',message:'Check the reviewed values and try again.'};
  }
  return {kind:'stale',message:'The change was not confirmed. Verify the exact record before trying again.'};
}
export async function createReviewedCategory(school:string,form:FormData):Promise<HelpdeskSave>{
  if(!await confirmed(form))return {kind:'error',message:'Review and confirm the category code and label.'};
  const body=newStaffCategory.safeParse({code:form.get('code'),label:form.get('label')});
  if(!body.success)return {kind:'error',message:'Enter a valid category code and label.'};
  const access=await staffHelpdeskAccess(school,'canConfigure');
  try{
    await openStaffHelpdeskCategory(access.token,access.school.id,body.data);
    revalidatePath(staffHelpdeskPath(access.school.id,'categories'));
    return {kind:'saved',message:'Enabled helpdesk category created.'};
  }catch(error){return failed(error,true);}
}
export async function saveReviewedCategory(school:string,rawId:string,rawAfter:string|undefined,form:FormData):Promise<HelpdeskSave>{
  if(!await confirmed(form))return {kind:'error',message:'Review and confirm the exact category changes.'};
  const id=staffHelpdeskId.safeParse(rawId),after=staffHelpdeskId.optional().safeParse(rawAfter);
  const body=saveStaffCategory.safeParse({label:form.get('label'),enabled:form.get('enabled'),expectedRevision:form.get('expectedRevision')});
  if(!id.success||!after.success||!body.success)return denied;
  const access=await staffHelpdeskAccess(school,'canConfigure');
  try{
    const rows=await listStaffHelpdeskCategories(access.token,access.school.id,after.data);
    const current=rows.slice(0,HELPDESK_PAGE).find(row=>row.id===id.data);
    if(!current||current.revision!==body.data.expectedRevision)return stale;
    await editStaffHelpdeskCategory(access.token,access.school.id,current,body.data);
    revalidatePath(staffHelpdeskPath(access.school.id,'categories'));
    return {kind:'saved',message:'Exact category updated; its code and existing tickets did not change.'};
  }catch(error){return failed(error);}
}
export async function performReviewedHelpdeskAction(school:string,guided:{id:string;operation:string;revision:number}|null,form:FormData):Promise<HelpdeskSave>{
  if(!await confirmed(form))return {kind:'error',message:'Confirm the exact ticket, revision and action before continuing.'};
  const id=staffHelpdeskId.safeParse(guided?.id??form.get('ticketId'));
  const action=helpdeskOperation.safeParse(guided?.operation??form.get('operation'));
  const revision=helpdeskRevision.safeParse(guided?String(guided.revision):form.get('expectedRevision'));
  if(!id.success||!action.success||!revision.success)return {kind:'error',message:'Enter an exact ticket UUID and reviewed nonnegative revision.'};
  const note=action.data==='resolution'?staffHelpdeskResolution.safeParse(form.get('resolution')):null;
  if(note&&!note.success)return {kind:'error',message:'Enter a private plain-text resolution of 1–2,400 characters.'};
  const {school:current,token,grants}=await staffHelpdeskAccess(school,'canManage');
  if(guided&&!grants.canRead)return denied;
  let writeStarted=false;
  let claim:ReturnType<typeof claimLegacyHelpdeskAction>=null;
  const scope={school:current.id,ticket:id.data};
  try{
    if(ownClaimBlocked(token,scope))return {kind:'stale',message:'An exact claim release is unresolved. Check its recorded release before another action.'};
    if(guided){
      const row=action.data==='claim'?await readHelpdeskClaimTicket(token,current.id,id.data):
        await exactStaffHelpdeskTicket(token,current.id,id.data);
      if(row.revision!==revision.data||allowedHelpdeskOperation(row)!==action.data||
         action.data==='claim'&&(row.assignedToMe||row.closedAt!==null||row.resolution!==null))return stale;
    }
    if(await sessionToken()!==token)return denied;
    claim=claimLegacyHelpdeskAction(token,scope);
    if(!claim)return {kind:'stale',message:'An exact ticket action is unresolved. Check its record before another action.'};
    writeStarted=true;
    const receipt=await actOnStaffHelpdeskTicket(token,current.id,id.data,action.data,revision.data,note?.data);
    if(guided){
      revalidatePath(staffHelpdeskPath(current.id,'queue'));
      revalidatePath(staffHelpdeskPath(current.id,'queue',id.data));
    }
    return {kind:'saved',receipt,message:action.data==='claim'?'Ticket claimed by your account. No message was sent.':
      'Ticket resolved with an in-app note. No external message was sent.'};
  }catch(error){
    const result=failed(error);
    const possiblyCommitted=!(error instanceof ApiError)||[500,502,503,504].includes(error.status);
    if(writeStarted&&guided&&action.data==='claim'&&possiblyCommitted){
      const scope={school:current.id,ticket:id.data};
      try{
        const review=await sealHelpdeskClaimCheck(key(),token,scope,revision.data);
        return {...result,claimCheck:helpdeskClaimPath(scope,review)};
      }catch{/* The ordinary exact reload remains available when a check cannot be prepared. */}
    }
    if(writeStarted&&guided&&action.data==='resolution'&&note?.success&&possiblyCommitted){
      const scope={school:current.id,ticket:id.data};
      try{
        const review=await sealHelpdeskResolutionCheck(key(),token,scope,revision.data,note.data);
        return {...result,resolutionCheck:helpdeskResolutionPath(scope,review)};
      }catch{/* The ordinary exact reload remains available when a check cannot be prepared. */}
    }
    return result;
  }finally{if(claim)finishLegacyHelpdeskAction(claim);}
}
