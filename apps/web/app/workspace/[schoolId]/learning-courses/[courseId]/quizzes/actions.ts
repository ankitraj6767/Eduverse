'use server';
import {revalidatePath} from 'next/cache';
import {headers} from 'next/headers';
import {ApiError} from '../../../../../../lib/api';
import {appOrigin} from '../../../../../../lib/auth';
import {learningId} from '../../../../../../lib/learning-staff-contracts';
import {appendStaffQuizQuestion,createStaffQuiz,exactStaffQuiz,publishStaffQuiz} from '../../../../../../lib/staff-quiz-api';
import {canAppendQuiz,canPublishQuiz,newStaffQuiz,newStaffQuizQuestion,quizCourseContext,quizRevisionInput,staffQuizCourseScope,staffQuizPath,type StaffQuizCourseScope}
  from '../../../../../../lib/staff-quiz-contracts';
import {exactQuizCourse} from './access';

export type QuizSave={kind:'idle'|'error'|'stale'|'saved';message?:string;quiz?:string};
const stale:QuizSave={kind:'stale',message:'The quiz or course changed. Reload the exact quiz and review again.'};
const denied:QuizSave={kind:'error',message:'This quiz action is unavailable for the selected course and class.'};
const checkOrigin=async()=>(await headers()).get('origin')===appOrigin();
function refresh(scope:StaffQuizCourseScope,quiz?:string){
  revalidatePath(staffQuizPath(scope).split('?')[0]);
  if(quiz)revalidatePath(staffQuizPath(scope,quiz).split('?')[0]);
}
function failed(cause:unknown):QuizSave{
  if(cause instanceof ApiError){
    if(cause.status===401)return {kind:'error',message:'Sign in again before changing a quiz.'};
    if(cause.status===403||cause.status===404)return denied;
    if(cause.status===409)return stale;
    if(cause.status===400)return {kind:'error',message:'Check the quiz title, question text, choices and selected correct answer.'};
  }
  return {kind:'stale',message:'The change was not confirmed. Reload this quiz workspace before trying again.'};
}
export async function createQuizDraft(rawScope:unknown,form:FormData):Promise<QuizSave>{
  if(!await checkOrigin())return denied;
  const scope=staffQuizCourseScope.safeParse(rawScope),input=newStaffQuiz.safeParse({title:form.get('title')});
  if(!scope.success||!input.success)return {kind:'error',message:'Enter a private quiz title (1–140 characters).'};
  const {token}=await exactQuizCourse(scope.data);
  try{
    const created=await createStaffQuiz(token,scope.data,input.data.title);
    refresh(scope.data);
    return {kind:'saved',message:'Private quiz draft created.',quiz:created.id};
  }catch(cause){return failed(cause);}
}
export async function appendQuizQuestion(rawScope:unknown,rawId:string,form:FormData):Promise<QuizSave>{
  if(!await checkOrigin())return denied;
  const scope=staffQuizCourseScope.safeParse(rawScope),id=learningId.safeParse(rawId);
  const input=newStaffQuizQuestion.safeParse({prompt:form.get('prompt'),choices:form.getAll('choice'),
    correctIndex:form.get('correctIndex'),expectedRevision:form.get('expectedRevision')});
  if(!scope.success||!id.success||!input.success)return {kind:'error',message:'Enter a question, 2–6 distinct choices, and exactly one correct answer.'};
  const {token}=await exactQuizCourse(scope.data);
  try{
    const paper=await exactStaffQuiz(token,scope.data,id.data);
    if(!canAppendQuiz(paper)||paper.quiz.revision!==input.data.expectedRevision)return stale;
    await appendStaffQuizQuestion(token,scope.data,paper,input.data);
    refresh(scope.data,id.data);
    return {kind:'saved',message:'Question appended to this private draft.'};
  }catch(cause){return failed(cause);}
}
export async function publishReviewedQuiz(rawScope:unknown,rawId:string,rawContext:unknown,form:FormData):Promise<QuizSave>{
  if(!await checkOrigin()||form.get('confirmed')!=='yes')return {kind:'error',message:'Confirm that you reviewed this exact quiz paper and answer key.'};
  const scope=staffQuizCourseScope.safeParse(rawScope),id=learningId.safeParse(rawId),review=quizCourseContext.safeParse(rawContext);
  const revision=quizRevisionInput.safeParse(form.get('expectedRevision'));
  if(!scope.success||!id.success||!review.success||!revision.success)return denied;
  const {token,context}=await exactQuizCourse(scope.data);
  if(context.classLabel!==review.data.classLabel||context.courseTitle!==review.data.courseTitle||context.courseState!==review.data.courseState||
    context.section!==review.data.section||context.yearLabel!==review.data.yearLabel)return stale;
  try{
    const paper=await exactStaffQuiz(token,scope.data,id.data);
    if(!canPublishQuiz(paper)||paper.quiz.revision!==revision.data)return stale;
    await publishStaffQuiz(token,scope.data,paper.quiz);
    refresh(scope.data,id.data);
    return {kind:'saved',message:'Quiz published and paper frozen. No notification was sent.'};
  }catch(cause){return failed(cause);}
}
