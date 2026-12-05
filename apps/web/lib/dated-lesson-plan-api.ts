import 'server-only';

import {ApiError,response} from './api';
import {lessonClock,lessonContext,lessonDatedScope,lessonPlan,lessonPlanInput,lessonReceipt,
  type LessonClock,type LessonDatedScope,type LessonPlanInput} from './dated-lesson-plan-contracts';

const base=(raw:LessonDatedScope)=>{
  const {school,year,cls,term,period,lessonOn}=lessonDatedScope.parse(raw);
  return '/api/v1/schools/'+school+'/academic-years/'+year+'/classes/'+cls+'/terms/'+term+'/timetable/'+period+'/lesson-plans/'+lessonOn;
};
export class UnverifiedDatedLessonRead extends Error {
  constructor(){super('Unverified exact dated lesson response');}
}
async function readWholeDatedLesson(result:Response) {
  if(result.status!==200||result.headers.has('Content-Range')||
    result.headers.get('Content-Type')?.split(';',1)[0]?.trim().toLowerCase()!=='application/json'){
    void result.body?.cancel().catch(()=>{});
    throw new UnverifiedDatedLessonRead();
  }
  return result.json();
}

export async function getLessonPlanContext(token:string,scope:LessonDatedScope) {
  const value=lessonContext.parse(await readWholeDatedLesson(await response(base(scope)+'/context',token)));
  if(value.lessonOn!==scope.lessonOn)throw Error('Unexpected exact lesson date.');
  return value;
}
export async function getExactLessonPlan(token:string,scope:LessonDatedScope) {
  try{
    const value=lessonPlan.parse(await readWholeDatedLesson(await response(base(scope),token)));
    if(value.lessonOn!==scope.lessonOn)throw Error('Unexpected dated lesson plan.');
    return value;
  }catch(cause){if(cause instanceof ApiError&&cause.status===404)return null;throw cause;}
}
export async function draftExactLessonPlan(token:string,scope:LessonDatedScope,clock:LessonClock,text:LessonPlanInput) {
  const body={...lessonClock.parse(clock),...lessonPlanInput.parse(text)};
  const res=await response(base(scope),token,body,'PUT');
  const value=lessonReceipt.parse(await res.json());
  if(res.status!==200||value.revision!==clock.expectedRevision+1)throw Error('Unconfirmed dated lesson plan revision.');
  return value;
}
