import 'server-only';
import {z} from 'zod';
import {response} from './api';
import {
  LEARNING_PAGE, learningCapabilitySchema, learningCourseSchema, learningDetailSchema, learningLessonSchema, learningOptionsSchema, learningScope,
  type LearningScope,type appendLearningInput,type createLearningInput,type publishLearningInput,
} from './learning-staff-contracts';

function root(raw:LearningScope) {
  const {schoolId,yearId,classId}=learningScope.parse(raw);
  return '/api/v1/schools/'+schoolId+'/academic-years/'+yearId+'/classes/'+classId;
}
const list=(scope:LearningScope)=>root(scope)+'/learning-courses';
const item=(scope:LearningScope,course:string)=>list(scope)+'/'+z.uuid().parse(course);
export async function schoolLearningCapability(token:string,school:string) {
  return learningCapabilitySchema.parse(await (await response('/api/v1/schools/'+z.uuid().parse(school)+'/learning-capabilities',token)).json());
}
export async function staffLearningOptions(token:string,scope:LearningScope) {
  return learningOptionsSchema.parse(await (await response(root(scope)+'/learning-options',token)).json());
}
export async function staffLearningCourses(token:string,scope:LearningScope,after?:string) {
  const query=new URLSearchParams({limit:String(LEARNING_PAGE+1),...(after?{after:z.uuid().parse(after)}:{})});
  const rows=z.array(learningCourseSchema).max(LEARNING_PAGE+1).parse(await (await response(list(scope)+'?'+query,token)).json());
  if (rows.some((row,i)=>row.id<=(i?rows[i-1].id:after??''))) throw new Error('Unexpected staff course order');
  return rows;
}
export async function staffLearningDetail(token:string,scope:LearningScope,course:string) {
  const data=learningDetailSchema.parse(await (await response(item(scope,course),token)).json());
  if (data.course.id!==course) throw new Error('Unexpected course');
  return data;
}
export async function createStaffCourse(token:string,scope:LearningScope,input:z.output<typeof createLearningInput>) {
  const result=await response(list(scope),token,input,'POST');
  const value=learningCourseSchema.parse(await result.json());
  if(result.status!==201||value.state!=='DRAFT'||value.revision!==0||value.title!==input.title||
    value.summary!==input.summary||value.subjectId!==input.subjectId) throw new Error('Draft creation not confirmed');
  return value;
}
export async function appendStaffLesson(token:string,scope:LearningScope,course:string,input:z.output<typeof appendLearningInput>,position:number) {
  const result=await response(item(scope,course)+'/lessons',token,input,'POST');
  const value=learningLessonSchema.parse(await result.json());
  if(result.status!==201||value.position!==position||value.title!==input.title||value.body!==input.body)
    throw new Error('Lesson append not confirmed');
  return value;
}
export async function transitionStaffCourse(token:string,scope:LearningScope,course:string,input:z.output<typeof publishLearningInput>) {
  const value=learningCourseSchema.parse(await (await response(item(scope,course)+'/publication',token,input,'PUT')).json());
  if(value.id!==course||value.state!==input.state||value.revision!==input.expectedRevision+1) throw new Error('Publication not confirmed');
  return value;
}
