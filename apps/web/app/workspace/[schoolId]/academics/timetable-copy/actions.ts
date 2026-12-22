'use server';
import {headers} from 'next/headers';
import {appOrigin,key,sessionToken} from '../../../../../lib/auth';
import {currentCopyManager,readCopyReview,submitCopyReview} from '../../../../../lib/reviewed-timetable-copy-api';
import {openCopyReview} from '../../../../../lib/reviewed-timetable-copy-ticket';
import {runReviewedCopy,type CopyOutcome} from '../../../../../lib/reviewed-timetable-copy-contracts';

export async function confirmTimetableCopy(school:string,ticket:string,form:FormData):Promise<CopyOutcome>{
  try{
    if((await headers()).get('origin')!==appOrigin()||form.getAll('confirm').length!==1||form.get('confirm')!=='copy')
      return {kind:'stale'};
    const token=await sessionToken();
    if(!token)return {kind:'unavailable'};
    const input=await openCopyReview(key(),token,school,ticket);
    if(!input)return {kind:'stale'};
    return await runReviewedCopy(input,()=>readCopyReview(token,input.scope),()=>submitCopyReview(token,input.scope,input.review),
      async()=>!!await currentCopyManager(token,input.scope.school));
  }catch{return {kind:'uncertain'};}
}
