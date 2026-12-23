'use server';
import {headers} from 'next/headers';
import {ApiError} from '../../../../../lib/api';
import {appOrigin,key,sessionToken} from '../../../../../lib/auth';
import {lessonPlanInput,matchesLessonClock} from '../../../../../lib/dated-lesson-plan-contracts';
import {openOriginalLesson} from '../../../../../lib/original-lesson-ticket';
import {currentOriginalLessonAuthority,getOriginalContext,getOriginalDraft,putOriginalDraft} from '../../../../../lib/original-lesson-api';
import type {LessonSaveResult} from '../../timetable/lesson-plan/actions';

export async function saveOriginalReviewedLesson(rawSchool:unknown,ticket:string,rawBody:unknown,confirmed:boolean):Promise<LessonSaveResult>{
 const unavailable:LessonSaveResult={kind:'reload',message:'This exact original assignment or review is unavailable. Reload before continuing.'};
 const unknown:LessonSaveResult={kind:'uncertain',message:'The exact draft could not be confirmed. Reload this original assignment before deciding what to do next. No request was retried.'};
 const stale:LessonSaveResult={kind:'reload',message:'The reviewed revision, date or authorization changed. Reload this exact original assignment.'};
 if((await headers()).get('origin')!==appOrigin()||confirmed!==true||typeof rawSchool!=='string')return unavailable;
 const body=lessonPlanInput.safeParse(rawBody);
 if(!body.success)return {kind:'invalid',message:'Use 1–240 plain-text characters per field, one to eight activities, no links or markup.'};
 let sent=false;
 try{
  const token=await sessionToken();if(!token)return unavailable;
  const proof=await openOriginalLesson(key(),token,rawSchool,ticket);
  if(proof?.kind!=='review')return unavailable;
  const {scope,clock,prior}=proof;
  const auth=()=>currentOriginalLessonAuthority(token,scope);
  const initial=await auth();
  if(!initial||scope.lessonOn<initial.assignment.startsOn||scope.lessonOn>initial.assignment.endsOn)return unavailable;
  const before=await getOriginalContext(token,scope),current=await getOriginalDraft(token,scope),fresh=await getOriginalContext(token,scope),authority=await auth();
  if(!authority||await sessionToken()!==token)return unavailable;
  if(authority.assignment.startsOn!==initial.assignment.startsOn||authority.assignment.endsOn!==initial.assignment.endsOn||
    JSON.stringify(before)!==JSON.stringify(fresh)||!matchesLessonClock(clock,fresh,current?.revision??0)||(current?.snapshotId??null)!==prior)return stale;
  sent=true;
  const receipt=await putOriginalDraft(token,scope,clock,body.data);
  if(!await auth()||await sessionToken()!==token)return unknown;
  const context=await getOriginalContext(token,scope),saved=await getOriginalDraft(token,scope),after=await auth();
  if(!after||await sessionToken()!==token||!saved||context.lessonOn!==scope.lessonOn||
    saved.snapshotId!==receipt.snapshotId||saved.revision!==receipt.revision||saved.plannedTimezone!==clock.expectedTimezone||
    saved.objective!==body.data.objective||saved.wrapUp!==body.data.wrapUp||JSON.stringify(saved.activities)!==JSON.stringify(body.data.activities)||
    after.assignment.startsOn!==initial.assignment.startsOn||after.assignment.endsOn!==initial.assignment.endsOn)return unknown;
  return {kind:'saved',message:'Draft revision '+receipt.revision+' saved and verified for this original assigned period. Reload to see the current plan.'};
 }catch(error){
  if(sent)return unknown;
  if(error instanceof ApiError&&[400,409,423].includes(error.status))return stale;
  return unavailable;
 }
}
