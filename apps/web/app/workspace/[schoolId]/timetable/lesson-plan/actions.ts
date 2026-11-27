'use server';

import {headers} from 'next/headers';
import {ApiError,memberships} from '../../../../../lib/api';
import {appOrigin,key,sessionToken} from '../../../../../lib/auth';
import {draftExactLessonPlan,getExactLessonPlan,getLessonPlanContext} from '../../../../../lib/dated-lesson-plan-api';
import {canDiscoverLessonPlan,lessonPlanInput,lessonSchool,matchesLessonClock} from '../../../../../lib/dated-lesson-plan-contracts';
import {openLessonSelection} from '../../../../../lib/dated-lesson-plan-ticket';

export type LessonSaveResult={kind:'saved'|'invalid'|'reload'|'uncertain';message:string};

export async function saveReviewedLessonPlan(rawSchool:unknown,ticket:string,rawBody:unknown,confirmed:boolean):Promise<LessonSaveResult>{
  const unavailable:LessonSaveResult={kind:'reload',message:'This exact period or review is unavailable for the current school. No change was sent.'};
  const stale:LessonSaveResult={kind:'reload',message:'The saved revision, school day, timezone or date eligibility changed. Reload this exact plan and review again.'};
  if((await headers()).get('origin')!==appOrigin()||confirmed!==true)return unavailable;
  const school=lessonSchool.safeParse(rawSchool),body=lessonPlanInput.safeParse(rawBody);
  if(!school.success)return unavailable;
  if(!body.success)return {kind:'invalid',message:'Use 1–240 plain-text characters per field, with one to eight activities and no links, personal details, or markup.'};
  let dispatched=false;
  try{
    const token=await sessionToken();
    if(!token)return unavailable;
    const exact=await openLessonSelection(key(),token,school.data,ticket);
    if(exact?.kind!=='review')return unavailable;
    const member=(await memberships(token)).find((entry)=>entry.id===school.data);
    if(!member||!canDiscoverLessonPlan(member.permissions))return unavailable;
    const context=await getLessonPlanContext(token,exact.scope);
    if(context.closed)return {kind:'reload',message:'The school calendar now closes this period. No draft was sent.'};
    if(!context.canDraft)return stale;
    const current=await getExactLessonPlan(token,exact.scope);
    if(!matchesLessonClock(exact.clock,context,current?.revision??0))return stale;
    dispatched=true;
    const result=await draftExactLessonPlan(token,exact.scope,exact.clock,body.data);
    return {kind:'saved',message:'Draft revision '+result.revision+' saved for this dated period. Reload to see the current plan.'};
  }catch(cause){
    if(cause instanceof ApiError){
      if(cause.status===409)return stale;
      if(cause.status===423)return {kind:'reload',message:'The school calendar closes this period. No draft was saved.'};
      if(cause.status===400)return {kind:'reload',message:'This date, school-local time or draft text is not eligible. Reload this exact plan to review.'};
      if([401,403,404].includes(cause.status))return {...unavailable,message:'This exact period or review is no longer available. Reload before continuing.'};
    }
    return dispatched?{kind:'uncertain',message:'We couldn’t confirm this draft. Reload this exact plan before taking another action; nothing was retried.'}:unavailable;
  }
}
