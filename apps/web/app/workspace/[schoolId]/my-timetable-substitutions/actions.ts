'use server';

import { headers } from 'next/headers';
import { ApiError,memberships } from '../../../../lib/api';
import { appOrigin,key,sessionToken } from '../../../../lib/auth';
import { getTeacherSubstitutionCapabilities } from '../../../../lib/teacher-substitution-capability-api';
import { getOwnCoverProfile,setOwnCoverProfile } from '../../../../lib/my-timetable-cover-api';
import { confirmCoverPreference,coverPreferenceMatches } from '../../../../lib/my-timetable-cover-contracts';
import { openOwnCover } from '../../../../lib/my-timetable-cover-ticket';

export type CoverPreferenceOutcome={kind:'denied';message:string}|{kind:'saved';enabled:boolean};
const deny=(message:string):CoverPreferenceOutcome=>({kind:'denied',message});
const unavailable=()=>deny('This cover preference review is no longer available for the current staff account.');
export async function applyOwnCoverPreference(raw:unknown):Promise<CoverPreferenceOutcome>{
  if((await headers()).get('origin')!==appOrigin())return deny('This request is not permitted.');
  const input=confirmCoverPreference.safeParse(raw);
  if(!input.success)return deny('Review and explicitly confirm the change to your own cover preference.');
  const {school,selection}=input.data;
  const token=await sessionToken();
  if(!token)return deny('Sign in again before continuing.');
  const chosen=await openOwnCover(key(),token,school,selection);
  if(chosen?.kind!=='confirm')return unavailable();
  try{
    if(!(await memberships(token)).some(({id})=>id===school)||
      !(await getTeacherSubstitutionCapabilities(token,school)).canCover)return unavailable();
    const current=await getOwnCoverProfile(token,school);
    if(!coverPreferenceMatches(current,chosen.expectedId,chosen.expectedEnabled))
      return deny('Your preference changed after this review. Reopen the current preference before applying another change.');
    // V73 accepts one exact state-setting PUT and rechecks the current grant under the school module lock.
    const enabled=await setOwnCoverProfile(token,school,chosen.desired,chosen.expectedId);
    return {kind:'saved',enabled};
  }catch(error){
    if(error instanceof ApiError){
      if(error.status===401)return deny('Sign in again before continuing.');
      if([403,404].includes(error.status))return unavailable();
    }
    // Do not auto-retry or assert the result of an unacknowledged change.
    return deny('We could not verify the change. Check your current preference before attempting it again.');
  }
}
