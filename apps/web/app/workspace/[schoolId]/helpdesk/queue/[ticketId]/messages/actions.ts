'use server';
import {randomUUID} from 'node:crypto';
import {revalidatePath} from 'next/cache';
import {headers} from 'next/headers';
import {ApiError} from '../../../../../../../lib/api';
import {appOrigin,key} from '../../../../../../../lib/auth';
import {exactStaffHelpdeskTicket} from '../../../../../../../lib/staff-helpdesk-api';
import {openStaffHelpdeskMessage,sealStaffHelpdeskMessage} from '../../../../../../../lib/staff-helpdesk-message-review';
import {appendStaffHelpdeskNote} from '../../../../../../../lib/staff-helpdesk-messages-api';
import {mayPostStaffNote,staffNoteBody,staffNotePath,staffNoteScope} from '../../../../../../../lib/staff-helpdesk-messages-contracts';
import {staffHelpdeskAccess} from '../../../access';

type Failure={kind:'error';message:string};
export type StaffNoteReview={kind:'idle'}|Failure|{kind:'review';body:string;sealed:string};
export type StaffNoteSend={kind:'idle'}|Failure|{kind:'saved'|'uncertain';message:string}|{kind:'retry';message:string;sealed:string};
const denied:Failure={kind:'error',message:'Only the assigned staff account can add a note while this exact ticket is in progress.'};
const uncertain:StaffNoteSend={kind:'uncertain',message:'The save result could not be confirmed. Reload the exact history and check whether your note is there before starting another.'};
const sameOrigin=async()=>(await headers()).get('origin')===appOrigin();
function expectedFailure(cause:unknown):Failure|null{
  if(cause instanceof ApiError){
    if(cause.status===401)return {kind:'error',message:'Sign in again before adding a follow-up note.'};
    if(cause.status===403||cause.status===404)return denied;
    if(cause.status===409)return {kind:'error',message:'This ticket has closed or changed, or its note limit was reached. Reload its history.'};
    if(cause.status>=400&&cause.status<500&&cause.status!==408)return {kind:'error',message:'This request was not accepted. Check the exact ticket and review again.'};
  }
  return null;
}
export async function reviewStaffHelpdeskNote(rawScope:unknown,form:FormData):Promise<StaffNoteReview>{
  if(!await sameOrigin())return denied;
  const scope=staffNoteScope.safeParse(rawScope),body=staffNoteBody.safeParse(form.get('body'));
  if(!scope.success||!body.success)return {kind:'error',message:'Enter a private plain-text note of 1–2,400 characters.'};
  const access=await staffHelpdeskAccess(scope.data.school,'canRead');
  if(!access.grants.canManage)return denied;
  try{
    const row=await exactStaffHelpdeskTicket(access.token,access.school.id,scope.data.ticket);
    if(!mayPostStaffNote(row,access.grants.canManage))return denied;
    const sealed=await sealStaffHelpdeskMessage(key(),access.token,scope.data,{operationId:randomUUID(),body:body.data});
    return {kind:'review',body:body.data,sealed};
  }catch(cause){return expectedFailure(cause)??{kind:'error',message:'Could not prepare this note for review. Nothing was posted.'};}
}
export async function sendReviewedStaffHelpdeskNote(rawScope:unknown,form:FormData):Promise<StaffNoteSend>{
  if(!await sameOrigin()||form.get('confirmed')!=='yes')return {kind:'error',message:'Confirm the exact reviewed note before posting.'};
  const scope=staffNoteScope.safeParse(rawScope),sealed=form.get('sealed');
  if(!scope.success||typeof sealed!=='string')return denied;
  const access=await staffHelpdeskAccess(scope.data.school,'canRead');
  if(!access.grants.canManage)return denied;
  const review=await openStaffHelpdeskMessage(key(),access.token,scope.data,sealed);
  if(!review)return {kind:'error',message:'This review has expired or belongs to a different session. Reload the exact ticket first.'};
  try{
    const row=await exactStaffHelpdeskTicket(access.token,access.school.id,scope.data.ticket);
    if(!mayPostStaffNote(row,access.grants.canManage))return review.attempt===1?uncertain:denied;
  }catch(cause){
    if(review.attempt===1)return uncertain;
    return expectedFailure(cause)??{kind:'error',message:'The exact ticket could not be rechecked. Nothing was posted.'};
  }
  try{
    await appendStaffHelpdeskNote(access.token,scope.data,review.selection);
  }catch(cause){
    if(review.attempt===1)return uncertain;
    const known=expectedFailure(cause);
    if(known)return known;
    // A response can be lost after a commit. Offer one explicit exact replay,
    // carrying the same operation ID and unchanged reviewed text.
    try{
      return {kind:'retry',sealed:await sealStaffHelpdeskMessage(key(),access.token,scope.data,review.selection,1),
        message:'The save result could not be confirmed. Retry this exact note once or check the history. Do not create a duplicate.'};
    }catch{return uncertain;}
  }
  revalidatePath(staffNotePath(scope.data));
  return {kind:'saved',message:'Follow-up note posted privately in Eduverse. No external message was sent.'};
}
