import {z} from 'zod';
import {learningId,learningScope} from './learning-staff-contracts.ts';

export const QUIZZES_MANAGE='learning.quizzes.manage',STAFF_QUIZ_PAGE=20,MAX_QUIZ_QUESTIONS=50,MIN_QUIZ_CHOICES=2,MAX_QUIZ_CHOICES=6;
const plain=(max:number)=>z.string().max(max).regex(/^[^\p{Cc}\u2028\u2029]+$/u).transform(value=>value.trim()).pipe(z.string().min(1));
const quizTitle=plain(140),questionPrompt=plain(1000),answerChoice=plain(280);
const revision=z.number().int().nonnegative().max(Number.MAX_SAFE_INTEGER);
export const quizRevisionInput=z.string().regex(/^(0|[1-9]\d{0,15})$/).transform(Number).pipe(revision.max(Number.MAX_SAFE_INTEGER-1));
const correctIndex=z.number().int().min(0).max(MAX_QUIZ_CHOICES-1);
const choices=z.array(answerChoice).min(MIN_QUIZ_CHOICES).max(MAX_QUIZ_CHOICES)
  .refine(value=>new Set(value.map(choice=>choice.toLowerCase())).size===value.length);
export const quizCourseContext=z.strictObject({courseTitle:quizTitle,courseState:z.enum(['DRAFT','PUBLISHED']),
  classLabel:plain(100),section:plain(80),yearLabel:plain(100)});
export const staffQuizSummary=z.strictObject({id:learningId,title:quizTitle,state:z.enum(['DRAFT','PUBLISHED','ARCHIVED']),revision});
export const staffQuizQuestion=z.strictObject({id:learningId,position:z.number().int().min(1).max(MAX_QUIZ_QUESTIONS),
  prompt:questionPrompt,choices,correctIndex}).refine(item=>item.correctIndex<item.choices.length);
export const staffQuizPaper=z.strictObject({quiz:staffQuizSummary,questions:z.array(staffQuizQuestion).max(MAX_QUIZ_QUESTIONS)})
  .refine(({quiz,questions})=>questions.every(({position},index)=>position===index+1)&&
    new Set(questions.map(({id})=>id)).size===questions.length&&(quiz.state!=='PUBLISHED'||questions.length>0));
export const newStaffQuiz=z.strictObject({title:quizTitle});
export const newStaffQuizQuestion=z.strictObject({prompt:questionPrompt,choices,
  correctIndex:z.string().regex(/^[0-5]$/).transform(Number).pipe(correctIndex),expectedRevision:quizRevisionInput})
  .refine(item=>item.correctIndex<item.choices.length);
export const staffQuizCourseScope=learningScope.extend({courseId:learningId});
export const staffQuizFilter=z.strictObject({year:learningId,class:learningId,after:learningId.optional()});
export const staffQuizExactFilter=z.strictObject({year:learningId,class:learningId});
export type StaffQuizCourseScope=z.output<typeof staffQuizCourseScope>;
export type StaffQuizQuestion=z.output<typeof staffQuizQuestion>;
export type StaffQuizPaper=z.output<typeof staffQuizPaper>;
export type StaffQuizSummary=z.output<typeof staffQuizSummary>;
export function staffQuizPath(raw:StaffQuizCourseScope,quiz?:string,after?:string){
  const {schoolId,yearId,classId,courseId}=staffQuizCourseScope.parse(raw);
  if(quiz&&after)throw new Error('Exact quiz has no page cursor');
  return '/workspace/'+schoolId+'/learning-courses/'+courseId+'/quizzes'+(quiz?'/'+learningId.parse(quiz):'')+
    '?'+new URLSearchParams({year:yearId,class:classId,...(after?{after:learningId.parse(after)}:{})});
}

export function staffQuizPreviewPath(scope:StaffQuizCourseScope,quiz:string){
  const paper=staffQuizPath(scope,learningId.parse(quiz));
  return paper.replace('?', '/preview?');
}
export function canAppendQuiz(paper:StaffQuizPaper){
  return paper.quiz.state==='DRAFT'&&paper.quiz.revision<Number.MAX_SAFE_INTEGER&&paper.questions.length<MAX_QUIZ_QUESTIONS;
}
export function canPublishQuiz(paper:StaffQuizPaper){
  return paper.quiz.state==='DRAFT'&&paper.quiz.revision<Number.MAX_SAFE_INTEGER&&paper.questions.length>0;
}
export function sameQuizQuestion(a:StaffQuizQuestion,b:StaffQuizQuestion){
  return a.id===b.id&&a.position===b.position&&a.prompt===b.prompt&&a.correctIndex===b.correctIndex&&
    a.choices.length===b.choices.length&&a.choices.every((value,index)=>value===b.choices[index]);
}
