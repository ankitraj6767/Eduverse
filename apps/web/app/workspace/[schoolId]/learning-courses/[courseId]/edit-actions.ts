'use server';

import {revalidatePath} from 'next/cache';
import {headers} from 'next/headers';
import {ApiError} from '../../../../../lib/api';
import {appOrigin} from '../../../../../lib/auth';
import {reviseStaffDraft,reviseStaffLesson,staffLearningDetail} from '../../../../../lib/learning-staff-api';
import {appendLearningInput,classLearningBase,editLearningDraftInput,learningId,learningScope,type LearningScope} from '../../../../../lib/learning-staff-contracts';
import {scopedLearningAccess} from '../access';
import type {CourseSave} from '../actions';

const stale:CourseSave={kind:'stale',message:'This draft changed or is no longer editable. Your unsaved text is still here. Review the latest version before making another edit.'};
const denied:CourseSave={kind:'error',message:'Editing is not available for this exact course and class.'};
async function allowedOrigin(){return (await headers()).get('origin')===appOrigin();}
function problem(error:unknown):CourseSave{
  if(error instanceof ApiError){
    if(error.status===409)return stale;
    if(error.status===401)return {kind:'error',message:'Sign in again before saving this draft.'};
    if(error.status===403||error.status===404)return denied;
    if(error.status===400)return {kind:'error',message:'Check the plain-text fields and try again.'};
  }
  return {kind:'stale',message:'The edit could not be confirmed. Your unsaved text is still here. Review the latest draft before trying again.'};
}
function refresh(scope:LearningScope,course:string){
  revalidatePath(classLearningBase(scope.schoolId));
  revalidatePath(classLearningBase(scope.schoolId)+'/'+course);
}
export async function editCourseDraft(rawScope:unknown,rawCourse:string,form:FormData):Promise<CourseSave>{
  if(!await allowedOrigin())return denied;
  const scope=learningScope.safeParse(rawScope),id=learningId.safeParse(rawCourse);
  const input=editLearningDraftInput.safeParse({title:form.get('title'),summary:form.get('summary'),expectedRevision:form.get('expectedRevision')});
  if(!scope.success||!id.success||!input.success)return {kind:'error',message:'Enter a plain-text title and summary for this draft.'};
  const access=await scopedLearningAccess(scope.data,true);
  try {
    const {course}=await staffLearningDetail(access.token,scope.data,id.data);
    if(course.state!=='DRAFT'||course.revision!==input.data.expectedRevision)return stale;
    if(course.title===input.data.title&&course.summary===input.data.summary)return {kind:'error',message:'There are no changes to save.'};
    await reviseStaffDraft(access.token,scope.data,course.id,course.subjectId,input.data);
    refresh(scope.data,course.id);
    return {kind:'success',message:'Course title and summary saved in the private draft.'};
  }catch(error){return problem(error);}
}
export async function editCourseLesson(rawScope:unknown,rawCourse:string,rawLesson:string,form:FormData):Promise<CourseSave>{
  if(!await allowedOrigin())return denied;
  const scope=learningScope.safeParse(rawScope),id=learningId.safeParse(rawCourse),lessonId=learningId.safeParse(rawLesson);
  const input=appendLearningInput.safeParse({title:form.get('title'),body:form.get('body'),expectedRevision:form.get('expectedRevision')});
  if(!scope.success||!id.success||!lessonId.success||!input.success)return {kind:'error',message:'Enter a plain-text title and lesson body.'};
  const access=await scopedLearningAccess(scope.data,true);
  try {
    const {course,lessons}=await staffLearningDetail(access.token,scope.data,id.data);
    if(course.state!=='DRAFT'||course.revision!==input.data.expectedRevision)return stale;
    const selected=lessons.find(({id})=>id===lessonId.data);
    if(!selected)return denied;
    if(selected.title===input.data.title&&selected.body===input.data.body)return {kind:'error',message:'There are no changes to save.'};
    await reviseStaffLesson(access.token,scope.data,course.id,selected.id,selected.position,input.data);
    refresh(scope.data,course.id);
    return {kind:'success',message:'Lesson '+selected.position+' updated. Lesson order did not change.'};
  }catch(error){return problem(error);}
}
