'use server';

import {randomUUID} from 'node:crypto';
import {headers} from 'next/headers';
import {ApiError} from '../../../../../../lib/api';
import {loadBatchPage,proveAttendanceBatch} from '../../../../../../lib/attendance-batch-api';
import {attendanceBatchContext,attendanceBatchInput,eligibleForBatch} from '../../../../../../lib/attendance-batch-contracts';
import {appOrigin,key} from '../../../../../../lib/auth';
import {requireReviewedAttendance,saveReviewedAttendance,verifyReviewedAttendance} from '../../../../../../lib/reviewed-attendance-api';
import {reviewedAttendanceSession} from '../../../../../../lib/reviewed-attendance-session';
import {openReviewedAttendance,sealReviewedAttendance} from '../../../../../../lib/reviewed-attendance-ticket';

export type ReviewedPreparation = {kind:'review'; ticket:string} | {kind:'stop'; message:string};
export type ReviewedOutcome = {kind:'confirmed';count:number;historical:boolean} |
  {kind:'stop'|'uncertain'; message:string};
export type ReviewedVerification = {kind:'confirmed';count:number;historical:true} | {kind:'uncertain';message:string};

export async function prepareReviewedAttendance(untrustedScope:unknown,untrustedBody:unknown):Promise<ReviewedPreparation> {
  const rejected:ReviewedPreparation={kind:'stop',message:'This class day is unavailable for receipt-enabled attendance. Reload before preparing a new review.'};
  if((await headers()).get('origin')!==appOrigin())return rejected;
  const scope=attendanceBatchContext.safeParse(untrustedScope);
  const body=attendanceBatchInput.safeParse(untrustedBody);
  if(!scope.success||!body.success)return {kind:'stop',message:'Choose 1 to 50 eligible changes for this class day.'};
  try {
    const session=await reviewedAttendanceSession();
    if(!session)return rejected;
    await proveAttendanceBatch(session.token,scope.data);
    await requireReviewedAttendance(session.token,scope.data);
    const {caps,rows}=await loadBatchPage(session.token,scope.data);
    if(caps.closed)return {kind:'stop',message:'Attendance is closed for this day. No changes were sent.'};
    const requested=new Map(body.data.marks.map((mark)=>[mark.studentId,mark]));
    const marks=rows.flatMap((row)=>{
      const selected=requested.get(row.studentId);
      return selected&&eligibleForBatch(row,caps)&&selected.status!==row.status&&selected.expectedRevision===(row.revision??0)
        ? [selected] : [];
    });
    if(marks.length!==requested.size)return {kind:'stop',message:'At least one reviewed row changed or is no longer eligible. Reload current marks before preparing a new review.'};
    return {kind:'review',ticket:await sealReviewedAttendance(key(),session.binding,{
      context:scope.data,input:{operationId:randomUUID(),marks},
    })};
  } catch {return rejected;}
}

async function authorizedAttempt(ticket:string) {
  if((await headers()).get('origin')!==appOrigin())return null;
  const session=await reviewedAttendanceSession();
  if(!session)return null;
  const attempt=await openReviewedAttendance(key(),session.binding,ticket);
  if(!attempt)return null;
  await proveAttendanceBatch(session.token,attempt.context);
  await requireReviewedAttendance(session.token,attempt.context);
  return {attempt,token:session.token};
}

export async function submitReviewedAttendance(ticket:string,confirmed:boolean):Promise<ReviewedOutcome> {
  if(confirmed!==true)return {kind:'stop',message:'Confirm this exact review before saving.'};
  let started=false;
  try {
    const request=await authorizedAttempt(ticket);
    if(!request)return {kind:'stop',message:'The review is no longer available in this session. No changes were sent.'};
    started=true;
    const {receipt,observedEarlier}=await saveReviewedAttendance(request.token,request.attempt.context,request.attempt.input);
    return {kind:'confirmed',count:receipt.appliedCount,historical:observedEarlier};
  } catch(cause) {
    if(!started)return {kind:'stop',message:'Receipt-enabled attendance is not currently available for this review. No changes were sent.'};
    if(cause instanceof ApiError) {
      if(cause.status===409)return {kind:'stop',message:'The review conflicts with a newer change or a prior request. Reload current marks before preparing a new review.'};
      if(cause.status===422)return {kind:'stop',message:'This school requires approval to change previously marked attendance. The reviewed save was declined.'};
      if(cause.status===423)return {kind:'stop',message:'Attendance marking is closed for this day. The reviewed save was declined.'};
      if([400,401,403,404].includes(cause.status))return {kind:'stop',message:'This review was declined. Reload before preparing a new review.'};
    }
    return {kind:'uncertain',message:'We couldn’t confirm whether this batch saved. Check this exact batch before taking any further action.'};
  }
}

export async function checkReviewedAttendance(ticket:string):Promise<ReviewedVerification> {
  const unavailable:ReviewedVerification={kind:'uncertain',message:'We couldn’t verify this batch in the current session or scope. Its outcome is still unconfirmed. No changes were sent by this check.'};
  try {
    const request=await authorizedAttempt(ticket);
    if(!request)return unavailable;
    const receipt=await verifyReviewedAttendance(request.token,request.attempt.context,request.attempt.input);
    return receipt ? {kind:'confirmed',count:receipt.appliedCount,historical:true} : {kind:'uncertain',
      message:'No matching receipt was observed. The original save may still finish. Nothing was resent.'};
  } catch {return unavailable;}
}
