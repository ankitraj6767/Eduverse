import {z} from 'zod';

export const LEARNING_READ='learning.courses.read';
export const LEARNING_MANAGE='learning.courses.manage';
export const LEARNING_PAGE=24;
export const MAX_LESSONS=200;
export const learningId=z.uuid().transform((value)=>value.toLowerCase());
const revision=z.number().int().min(0).max(Number.MAX_SAFE_INTEGER);
const revisionInput=z.string().regex(/^(0|[1-9]\d{0,15})$/).transform(Number).pipe(revision.max(Number.MAX_SAFE_INTEGER-1));
const title=z.string().trim().min(1).max(140).regex(/^[^\p{Cc}]+$/u);
const plain=(limit:number)=>z.string().trim().min(1).max(limit).refine((value)=>!/[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f-\u009f]/u.test(value));
const state=z.enum(['DRAFT','PUBLISHED','ARCHIVED']);
export const learningScope=z.strictObject({schoolId:learningId,yearId:learningId,classId:learningId});
export type LearningScope=z.output<typeof learningScope>;
export const learningPickerQuery=z.strictObject({year:learningId.optional(),class:learningId.optional(),after:learningId.optional()})
  .refine(({year,class:cls,after})=>(!cls||!!year)&&(!after||!!cls));
export const learningDetailQuery=z.strictObject({year:learningId,class:learningId});
export const learningCourseSchema=z.object({id:learningId,subjectId:learningId,subjectLabel:z.string().min(1).max(100),
  title,summary:plain(1200),state,revision});
export const learningLessonSchema=z.object({id:learningId,position:z.number().int().min(1).max(MAX_LESSONS),title,body:plain(18000)});
export const learningDetailSchema=z.object({course:learningCourseSchema,lessons:z.array(learningLessonSchema).max(MAX_LESSONS)})
  .refine(({lessons})=>lessons.every((lesson,index)=>lesson.position===index+1)&&new Set(lessons.map(({id})=>id)).size===lessons.length);
export const learningOptionsSchema=z.object({canManage:z.boolean(), subjects:z.array(z.object({
  id:learningId,code:z.string().min(1).max(40),label:z.string().min(1).max(100),
})).max(400), classLabel:z.string().min(1).max(100), section:z.string().min(1).max(80),
  yearLabel:z.string().min(1).max(100)})
  .refine(({subjects})=>new Set(subjects.map(({id})=>id)).size===subjects.length);
export const learningCapabilitySchema=z.object({canRead:z.boolean(),canManage:z.boolean()}).refine((value)=>!value.canManage||value.canRead);
export const createLearningInput=z.strictObject({subjectId:learningId,title,summary:plain(1200)});
export const editLearningDraftInput=z.strictObject({title,summary:plain(1200),expectedRevision:revisionInput});
export const appendLearningInput=z.strictObject({title,body:plain(18000),expectedRevision:revisionInput});
export const publishLearningInput=z.strictObject({state:z.enum(['PUBLISHED','ARCHIVED']),expectedRevision:revisionInput});
export type LearningCourse=z.output<typeof learningCourseSchema>;
export type LearningOptions=z.output<typeof learningOptionsSchema>;
export type LearningDetail=z.output<typeof learningDetailSchema>;

export function allowedLearningTransition({course,lessons}:LearningDetail) {
  return course.state==='DRAFT'&&lessons.length?'PUBLISHED':course.state==='PUBLISHED'?'ARCHIVED':null;
}
export function classLearningBase(school:string) {return '/workspace/'+school+'/learning-courses';}
export function classLearningHref(scope:LearningScope,after?:string,course?:string) {
  return classLearningBase(scope.schoolId)+(course?'/'+course:'')+'?'+new URLSearchParams({
    year:scope.yearId,class:scope.classId,...(after?{[course?'fromAfter':'after']:after}:{}),
  });
}
