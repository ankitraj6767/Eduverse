'use server';
import {revalidatePath} from 'next/cache';
import {headers} from 'next/headers';
import {ApiError} from '../../../../lib/api';
import {appOrigin} from '../../../../lib/auth';
import {appendStaffLesson,createStaffCourse,staffLearningDetail,transitionStaffCourse} from '../../../../lib/learning-staff-api';
import {
  allowedLearningTransition,appendLearningInput,classLearningBase,createLearningInput,learningId,learningScope,MAX_LESSONS,publishLearningInput,
} from '../../../../lib/learning-staff-contracts';
import {scopedLearningAccess} from './access';

export type CourseSave={kind:'idle'|'error'|'stale'|'success';message?:string;course?:string};
const stale:CourseSave={kind:'stale',message:'This course changed. Reload and review the current course before trying again.'};
const denied:CourseSave={kind:'error',message:'This change is not available for the selected school and class.'};
const origin=async()=> (await headers()).get('origin')===appOrigin();
function problem(error:unknown):CourseSave {
  if(error instanceof ApiError) {
    if(error.status===409)return stale;
    if(error.status===401)return {kind:'error',message:'Sign in again before changing a course.'};
    if(error.status===403||error.status===404)return denied;
    if(error.status===400)return {kind:'error',message:'Check the supplied plain-text course fields and try again.'};
  }
  return {kind:'stale',message:'The save could not be confirmed. Reload the current course list before trying again.'};
}
export async function draftLearningCourse(rawScope:unknown,form:FormData):Promise<CourseSave> {
  if(!await origin())return denied;
  const scope=learningScope.safeParse(rawScope);
  const input=createLearningInput.safeParse({subjectId:form.get('subject'),title:form.get('title'),summary:form.get('summary')});
  if(!scope.success||!input.success)return {kind:'error',message:'Choose a subject and enter a plain-text title and summary.'};
  const access=await scopedLearningAccess(scope.data,true);
  if(!access.options.subjects.some(({id})=>id===input.data.subjectId))return denied;
  try {
    const saved=await createStaffCourse(access.token,scope.data,input.data);
    revalidatePath(classLearningBase(scope.data.schoolId));
    return {kind:'success',message:'Private course draft created. It is not published.',course:saved.id};
  }catch(error){return problem(error);}
}
export async function appendCourseLesson(rawScope:unknown,rawId:string,form:FormData):Promise<CourseSave>{
  if(!await origin())return denied;
  const scope=learningScope.safeParse(rawScope);
  const id=learningId.safeParse(rawId);
  const input=appendLearningInput.safeParse({title:form.get('title'),body:form.get('body'),expectedRevision:form.get('expectedRevision')});
  if(!scope.success||!id.success||!input.success)return {kind:'error',message:'Enter a title and plain-text lesson body.'};
  const access=await scopedLearningAccess(scope.data,true);
  try {
    const detail=await staffLearningDetail(access.token,scope.data,id.data);
    if(detail.course.state!=='DRAFT'||detail.course.revision!==input.data.expectedRevision||detail.lessons.length>=MAX_LESSONS)return stale;
    const added=await appendStaffLesson(access.token,scope.data,id.data,input.data,detail.lessons.length+1);
    revalidatePath(classLearningBase(scope.data.schoolId));
    revalidatePath(classLearningBase(scope.data.schoolId)+'/'+id.data);
    return {kind:'success',message:'Lesson '+added.position+' added to this private draft.'};
  }catch(error){return problem(error);}
}
export async function changeCoursePublication(rawScope:unknown,rawId:string,form:FormData):Promise<CourseSave>{
  if(!await origin()||form.get('confirmed')!=='yes')return {...denied,message:'Review and explicitly confirm this exact course action.'};
  const scope=learningScope.safeParse(rawScope);
  const id=learningId.safeParse(rawId);
  const input=publishLearningInput.safeParse({state:form.get('state'),expectedRevision:form.get('expectedRevision')});
  if(!scope.success||!id.success||!input.success)return denied;
  const access=await scopedLearningAccess(scope.data,true);
  try {
    const detail=await staffLearningDetail(access.token,scope.data,id.data);
    if(detail.course.revision!==input.data.expectedRevision||allowedLearningTransition(detail)!==input.data.state)return stale;
    await transitionStaffCourse(access.token,scope.data,detail.course,input.data);
    revalidatePath(classLearningBase(scope.data.schoolId));
    revalidatePath(classLearningBase(scope.data.schoolId)+'/'+id.data);
    return {kind:'success',message:input.data.state==='PUBLISHED'?'Course published and lessons frozen.':'Course archived and removed from the linked learner and family view.'};
  }catch(error){return problem(error);}
}
