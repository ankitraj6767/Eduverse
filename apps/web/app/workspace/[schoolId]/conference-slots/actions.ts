'use server';
import {revalidatePath} from 'next/cache';
import {headers} from 'next/headers';
import {ApiError} from '../../../../lib/api';
import {appOrigin} from '../../../../lib/auth';
import {schoolIdSchema} from '../../../../lib/contracts';
import {changeExactConferenceSlot,planOwnConferenceSlot,staffConferenceSlots} from '../../../../lib/staff-conference-api';
import {CONFERENCE_PAGE,conferenceOperationAllowed,conferencePath,conferencePlanForm,conferencePlanForSchool,
  sameConferenceSlot,staffConferenceScope,staffConferenceSlot,type StaffConferenceOperation,type StaffConferenceScope} from '../../../../lib/staff-conference-contracts';
import {exactConferenceClass,staffConferenceAccess} from './access';

export type ConferenceSave={kind:'idle'|'saved'|'error'|'stale';message?:string};
const denied:ConferenceSave={kind:'error',message:'This exact class conference action is unavailable.'};
const stale:ConferenceSave={kind:'stale',message:'The slot or reservation changed, or the slot is no longer upcoming. Reload the exact class before trying again.'};
const invalid:ConferenceSave={kind:'error',message:'Review the school-local date, UTC offset and 10–60-minute time window for this academic year.'};
const confirm=async(form:FormData)=>(await headers()).get('origin')===appOrigin()&&form.get('confirmed')==='yes';
const refresh=(scope:StaffConferenceScope)=>revalidatePath(conferencePath(scope.school));
function failed(error:unknown,planning=false):ConferenceSave{
  if(error instanceof ApiError){
    if(error.status===401)return {kind:'error',message:'Sign in again before changing a conference slot.'};
    if(error.status===403||error.status===404)return denied;
    if(error.status===400)return invalid;
    if(error.status===409)return planning?{kind:'stale',message:'The requested time may overlap another slot. Reload the class and review before trying again.'}:stale;
  }
  return {kind:'stale',message:'The change was not confirmed. Reload the exact class before trying again.'};
}
export async function planReviewedConference(raw:unknown,reviewedZone:string,form:FormData):Promise<ConferenceSave>{
  if(!await confirm(form))return {kind:'error',message:'Confirm the exact class, time, and facilitator display name.'};
  const scope=staffConferenceScope.safeParse(raw);
  const fields=Object.fromEntries(['label','facilitatorLabel','day','start','end','startOffset','endOffset'].map(field=>[field,form.get(field)]));
  const input=conferencePlanForm.safeParse(fields);
  if(!scope.success||!input.success)return invalid;
  const access=await staffConferenceAccess(scope.data.school);
  const exact=await exactConferenceClass(access,scope.data);
  if(!exact.canSelfPlan||access.timezone!==reviewedZone)return denied;
  const plan=conferencePlanForSchool(input.data,access.timezone,exact);
  if(!plan)return invalid;
  try{
    await planOwnConferenceSlot(access.token,scope.data,plan,access.timezone);
    refresh(scope.data);
    return {kind:'saved',message:'Your slot was planned in Eduverse. No invitation or notification was sent.'};
  }catch(error){return failed(error,true);}
}
export async function changeReviewedConference(raw:unknown,operation:StaffConferenceOperation,rawSlot:unknown,rawAfter:string|undefined,form:FormData):Promise<ConferenceSave>{
  if(!await confirm(form))return {kind:'error',message:'Confirm the selected action for this exact conference slot.'};
  const scope=staffConferenceScope.safeParse(raw),slot=staffConferenceSlot.safeParse(rawSlot),after=schoolIdSchema.optional().safeParse(rawAfter);
  if(!scope.success||!slot.success||!after.success||(operation!=='cancel'&&operation!=='release-reservation'))return denied;
  const access=await staffConferenceAccess(scope.data.school);
  await exactConferenceClass(access,scope.data);
  if(operation==='release-reservation'&&!access.canManageReservations)return denied;
  try{
    const rows=await staffConferenceSlots(access.token,scope.data,after.data);
    const exact=rows.slice(0,CONFERENCE_PAGE).find(row=>row.id===slot.data.id);
    if(!exact||!sameConferenceSlot(exact,slot.data)||!conferenceOperationAllowed(exact,operation,access.canManageReservations))return stale;
    const changed=await changeExactConferenceSlot(access.token,scope.data,exact.id,exact.revision,operation);
    refresh(scope.data);
    if(!sameConferenceSlot(changed,{...exact,revision:exact.revision+1,reserved:false,state:operation==='cancel'?'CANCELLED':'OPEN'}))
      return {kind:'stale',message:'The change was recorded, but the slot details changed. Reload this class to verify.'};
    return {kind:'saved',message:operation==='cancel'?'This exact unreserved slot was cancelled. No notification was sent.':
      'The exact reservation was released. The slot may be booked again. No notification was sent.'};
  }catch(error){return failed(error);}
}
