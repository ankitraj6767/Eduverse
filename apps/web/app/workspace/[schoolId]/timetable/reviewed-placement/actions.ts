'use server';
import {headers} from 'next/headers';
import {appOrigin,key,sessionToken} from '../../../../../lib/auth';
import {placementPreviewScope,type PlacementPreviewScope} from '../../../../../lib/manual-timetable-placement-preview';
import {openReviewedSchedule,parseReviewedSchedule,reviewManualSchedule,confirmManualSchedule,recoverManualSchedule} from '../../../../../lib/reviewed-manual-schedule';
export type ReviewedScheduleResult=
 | {kind:'idle'|'unavailable'|'unconfirmed'|'recorded'}
 | {kind:'reviewed';ticket:string;observation:'CLASH'|'NO_RECORDED_CLASH';subject:string;weekday:number;startsAt:string;endsAt:string;room:string|null};
export async function reviewSchedule(scope:PlacementPreviewScope,ticket:string,form:FormData):Promise<ReviewedScheduleResult>{
 try{
  if((await headers()).get('origin')!==appOrigin()||!placementPreviewScope.safeParse(scope).success)return {kind:'unavailable'};
  const token=await sessionToken();if(!token)return {kind:'unavailable'};
  const p=parseReviewedSchedule(form);if(!p)return {kind:'unavailable'};
  const initial=await openReviewedSchedule(key(),token,scope,ticket);if(!initial||initial.kind!=='initial')return {kind:'unavailable'};
  const result=await reviewManualSchedule(key(),token,scope,p,initial);
  return await sessionToken()===token?{kind:'reviewed',...result}:{kind:'unavailable'};
 }catch{return {kind:'unavailable'};}
}
export async function confirmSchedule(scope:PlacementPreviewScope,ticket:string,form:FormData):Promise<ReviewedScheduleResult>{
 try{
  if((await headers()).get('origin')!==appOrigin()||!placementPreviewScope.safeParse(scope).success||
    form.getAll('confirmed').length!==1||form.get('confirmed')!=='yes')return {kind:'unconfirmed'};
  const token=await sessionToken();if(!token)return {kind:'unconfirmed'};
  const reviewed=await openReviewedSchedule(key(),token,scope,ticket);if(!reviewed||reviewed.kind!=='reviewed')return {kind:'unconfirmed'};
  await confirmManualSchedule(token,scope,reviewed);return await sessionToken()===token?{kind:'recorded'}:{kind:'unconfirmed'};
 }catch{return {kind:'unconfirmed'};}
}
export async function checkSchedule(scope:PlacementPreviewScope,ticket:string):Promise<ReviewedScheduleResult>{
 try{
  if((await headers()).get('origin')!==appOrigin()||!placementPreviewScope.safeParse(scope).success)return {kind:'unconfirmed'};
  const token=await sessionToken();if(!token)return {kind:'unconfirmed'};
  const reviewed=await openReviewedSchedule(key(),token,scope,ticket);if(!reviewed||reviewed.kind!=='reviewed')return {kind:'unconfirmed'};
  await recoverManualSchedule(token,scope,reviewed);return await sessionToken()===token?{kind:'recorded'}:{kind:'unconfirmed'};
 }catch{return {kind:'unconfirmed'};}
}
