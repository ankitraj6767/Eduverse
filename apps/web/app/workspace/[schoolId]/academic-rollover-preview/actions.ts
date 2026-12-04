'use server';
import {headers} from 'next/headers';
import {ApiError} from '../../../../lib/api';
import {appOrigin} from '../../../../lib/auth';
import {explainRolloverLearner,getRolloverPreview,IncompleteAcademicRolloverRead} from '../../../../lib/academic-rollover-api';
import {rolloverId,rolloverScope,rolloverSnapshot,type RolloverReason} from '../../../../lib/academic-rollover-contracts';
import {calendarDay} from '../../../../lib/calendar-event-contracts';
import {academicRolloverAccess} from './access';

async function actionRolloverAccess(school:string){
  return academicRolloverAccess(school).catch((cause:unknown)=>{
    if(cause instanceof IncompleteAcademicRolloverRead)return null;
    throw cause;
  });
}

export type RolloverDiagnostic={kind:'idle'|'invalid'|'stale'|'shown';message?:string;reason?:RolloverReason};
export async function runRolloverDiagnostic(rawScope:unknown,rawSnapshot:unknown,rawSchoolDay:unknown,_prior:RolloverDiagnostic,form:FormData):Promise<RolloverDiagnostic>{
  if((await headers()).get('origin')!==appOrigin()||form.get('confirmed')!=='yes')
    return {kind:'invalid',message:'Confirm that you want to check this one known learner against the displayed preview.'};
  const scope=rolloverScope.safeParse(rawScope),snapshot=rolloverSnapshot.safeParse(rawSnapshot),student=rolloverId.safeParse(form.get('learner'));
  const day=calendarDay.safeParse(rawSchoolDay);
  if(!scope.success||!snapshot.success||!student.success||!day.success)return {kind:'invalid',message:'Enter one known learner UUID and a current class preview.'};
  const access=await actionRolloverAccess(scope.data.school);
  if(!access)return {kind:'invalid',message:'The exact diagnostic could not be checked. No student or enrollment record was changed.'};
  try{
    const reason=await explainRolloverLearner(access.token,scope.data,student.data,snapshot.data,day.data);
    return {kind:'shown',reason};
  }catch(cause){
    if(cause instanceof ApiError){
      if(cause.status===409||cause.status===422)return {kind:'stale',message:'The reviewed cohort preview changed, the school date changed, or the preview is no longer available. Refresh the aggregate preview before checking one learner again.'};
      if(cause.status===401)return {kind:'invalid',message:'Sign in again before checking an exact learner.'};
      if(cause.status===403||cause.status===404)return {kind:'invalid',message:'No exact diagnostic is available for the known learner in this source and target scope.'};
    }
    return {kind:'invalid',message:'The exact diagnostic could not be checked. No student or enrollment record was changed.'};
  }
}

export type RolloverReview='idle'|'invalid'|'changed'|'unavailable'|'target-not-next'|'exceptions'|'no-pending'|'individual-review';
export async function checkRolloverReview(
  rawScope:unknown,rawSnapshot:unknown,rawSchoolDay:unknown,_prior:RolloverReview,form:FormData,
):Promise<RolloverReview>{
  const confirmed=form.getAll('confirmCohortReview');
  if((await headers()).get('origin')!==appOrigin()||confirmed.length!==1||confirmed[0]!=='yes')return 'invalid';
  const scope=rolloverScope.safeParse(rawScope),snapshot=rolloverSnapshot.safeParse(rawSnapshot),day=calendarDay.safeParse(rawSchoolDay);
  if(!scope.success||!snapshot.success||!day.success)return 'invalid';
  const access=await actionRolloverAccess(scope.data.school);
  if(!access)return 'unavailable';
  try{
    const fresh=await getRolloverPreview(access.token,scope.data);
    // School day is displayed independently; V74's snapshot excludes it.
    if(fresh.snapshot!==snapshot.data||fresh.schoolToday!==day.data)return 'changed';
    if(!fresh.targetIsNextYear)return 'target-not-next';
    const c=fresh.counts;
    if(c.otherPromotion>0||c.targetClassConflict>0)return 'exceptions';
    if(c.readyNewPlacement===0&&c.readyExistingTargetPlacement===0)return 'no-pending';
    return 'individual-review';
  }catch(cause){
    if(cause instanceof ApiError&&(cause.status===409||cause.status===422))return 'changed';
    return 'unavailable';
  }
}
