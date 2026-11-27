'use server';
import {headers} from 'next/headers';
import {ApiError} from '../../../../lib/api';
import {appOrigin} from '../../../../lib/auth';
import {explainRolloverLearner} from '../../../../lib/academic-rollover-api';
import {rolloverId,rolloverScope,rolloverSnapshot,type RolloverReason} from '../../../../lib/academic-rollover-contracts';
import {academicRolloverAccess} from './access';

export type RolloverDiagnostic={kind:'idle'|'invalid'|'stale'|'shown';message?:string;reason?:RolloverReason};
export async function runRolloverDiagnostic(rawScope:unknown,rawSnapshot:unknown,_prior:RolloverDiagnostic,form:FormData):Promise<RolloverDiagnostic>{
  if((await headers()).get('origin')!==appOrigin()||form.get('confirmed')!=='yes')
    return {kind:'invalid',message:'Confirm that you want to check this one known learner against the displayed preview.'};
  const scope=rolloverScope.safeParse(rawScope),snapshot=rolloverSnapshot.safeParse(rawSnapshot),student=rolloverId.safeParse(form.get('learner'));
  if(!scope.success||!snapshot.success||!student.success)return {kind:'invalid',message:'Enter one known learner UUID and a current class preview.'};
  const {token}=await academicRolloverAccess(scope.data.school);
  try{
    const reason=await explainRolloverLearner(token,scope.data,student.data,snapshot.data);
    return {kind:'shown',reason};
  }catch(cause){
    if(cause instanceof ApiError){
      if(cause.status===409||cause.status===422)return {kind:'stale',message:'The reviewed cohort preview changed or is no longer available. Refresh the aggregate preview before checking one learner again.'};
      if(cause.status===401)return {kind:'invalid',message:'Sign in again before checking an exact learner.'};
      if(cause.status===403||cause.status===404)return {kind:'invalid',message:'No exact diagnostic is available for the known learner in this source and target scope.'};
    }
    return {kind:'invalid',message:'The exact diagnostic could not be checked. No student or enrollment record was changed.'};
  }
}
