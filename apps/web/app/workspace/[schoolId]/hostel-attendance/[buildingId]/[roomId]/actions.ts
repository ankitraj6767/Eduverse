'use server';
import {revalidatePath} from 'next/cache';
import {headers} from 'next/headers';
import {z} from 'zod';
import {ApiError} from '../../../../../../lib/api';
import {appOrigin,key,sessionToken} from '../../../../../../lib/auth';
import {exactRoomRollCall,recordRoomRollCall,readOwnRoomRollCallOperation} from '../../../../../../lib/hostel-attendance-api';
import {allowedRollCallDay,exactUnmarkedBed,hostelAttendanceReceipt,hostelMarkInstruction,hostelRollCallBed,rollCallId,roomRollCallPath,roomRollCallScope}
  from '../../../../../../lib/hostel-attendance-contracts';
import {exactRoomRollCallAccess} from './access';
import {openOwnHostelOperation,sealOwnHostelOperation} from '../../../../../../lib/staff-hostel-operation-ticket';

export type RollCallSave={kind:'idle'|'saved'|'stale'|'uncertain'|'error';message?:string;receipt?:z.output<typeof hostelAttendanceReceipt>;verification?:string};
export type RollCallVerification={kind:'idle'|'verified'|'unverified';receipt?:z.output<typeof hostelAttendanceReceipt>};
const unverified:RollCallVerification={kind:'unverified'};
const stale:RollCallSave={kind:'stale',message:'The school day, current allocation or recorded status changed. Verify the exact room before trying again.'};
const uncertain:RollCallSave={kind:'uncertain',message:'The mark could not be confirmed. You can verify the original operation without sending another mark. No automatic retry was made.'};
const denied:RollCallSave={kind:'error',message:'This exact room and allocation are not available for this action.'};
const guidedTarget=z.strictObject({...hostelRollCallBed.pick({allocationId:true,bedCode:true}).shape,after:rollCallId.optional()});

export async function markReviewedRoomAttendance(rawScope:unknown,rawGuided:unknown,operationId:string,expectedDay:string,form:FormData):Promise<RollCallSave>{
  if((await headers()).get('origin')!==appOrigin()||form.get('confirmed')!=='yes')
    return {kind:'error',message:'Review and confirm this exact allocation, date and attendance status.'};
  const scope=roomRollCallScope.safeParse(rawScope),guided=guidedTarget.nullable().safeParse(rawGuided);
  const mark=hostelMarkInstruction.safeParse({operationId,expectedDay,status:form.get('status')});
  if(!scope.success||!guided.success||!mark.success)return denied;
  const allocation=rollCallId.safeParse(guided.data?.allocationId??form.get('allocationId'));
  if(!allocation.success)return {kind:'error',message:'Enter the known exact allocation UUID.'};
  const access=await exactRoomRollCallAccess(scope.data,'canManage');
  if(access.grants.canRead!==!!guided.data)return denied;
  if(access.caps.schoolToday!==mark.data.expectedDay)return stale;
  try{
    if(guided.data){
      const rows=await exactRoomRollCall(access.token,scope.data,guided.data.after);
      if(!exactUnmarkedBed(rows,guided.data))return stale;
    }
  }catch(cause){
    if(cause instanceof ApiError&&(cause.status===403||cause.status===404))return denied;
    return {kind:'error',message:'The exact roster could not be rechecked. No mark was submitted.'};
  }
  let verification:string;
  try{verification=await sealOwnHostelOperation(key(),access.token,scope.data,allocation.data,mark.data);}
  catch{return {kind:'error',message:'The exact review could not be prepared. No mark was submitted.'};}
  try{
    const receipt=await recordRoomRollCall(access.token,scope.data,allocation.data,mark.data);
    if(access.grants.canRead)revalidatePath(roomRollCallPath(scope.data));
    return {kind:'saved',receipt,message:'This exact school-day mark was recorded. No notification was sent.'};
  }catch(cause){
    if(cause instanceof ApiError){
      if(cause.status===401)return {kind:'error',message:'Sign in again before recording attendance.'};
      if(cause.status===403||cause.status===404)return denied;
      if(cause.status===409)return stale;
      if(cause.status===400)return {kind:'error',message:'Check the exact allocation and the reviewed school date.'};
    }
    return {...uncertain,verification};
  }
}

export async function verifyReviewedRoomAttendance(rawScope:unknown,rawVerification:unknown):Promise<RollCallVerification>{
  if((await headers()).get('origin')!==appOrigin())return unverified;
  const scope=roomRollCallScope.safeParse(rawScope);
  if(!scope.success||typeof rawVerification!=='string')return unverified;
  try{
    const token=await sessionToken();
    if(!token)return unverified;
    const exact=await openOwnHostelOperation(key(),token,scope.data,rawVerification);
    if(!exact)return unverified;
    const access=await exactRoomRollCallAccess(scope.data,'canManage');
    if(access.token!==token||!allowedRollCallDay(exact.original.expectedDay,access.caps))return unverified;
    const receipt=await readOwnRoomRollCallOperation(access.token,scope.data,exact.allocation,exact.original);
    if(!receipt||await sessionToken()!==token)return unverified;
    return {kind:'verified',receipt};
  }catch{return unverified;}
}
