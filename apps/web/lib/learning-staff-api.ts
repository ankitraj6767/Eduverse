import 'server-only';
import {z} from 'zod';
import {response} from './api';
import {
  LEARNING_PAGE, learningCapabilitySchema, learningCourseSchema, learningDetailSchema, learningLessonSchema, learningOptionsSchema, learningScope,
  type LearningCourse,type LearningScope,type appendLearningInput,type createLearningInput,type editLearningDraftInput,type publishLearningInput,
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
export async function transitionStaffCourse(token:string,scope:LearningScope,before:LearningCourse,input:z.output<typeof publishLearningInput>) {
  const result=await response(item(scope,before.id)+'/publication',token,input,'PUT');
  const media=result.headers.get('Content-Type');
  if(result.status!==200||result.headers.has('Content-Range')||!media||media.includes(',')||
    media.split(';',1)[0].trim().toLowerCase()!=='application/json') {
    void result.body?.cancel().catch(()=>{});
    throw new Error('Publication not confirmed');
  }
  const value=learningCourseSchema.parse(await result.json());
  // Native publication changes state/revision only; the subject label is a live joined display field.
  if(value.id!==before.id||value.state!==input.state||value.revision!==input.expectedRevision+1||
    value.subjectId!==before.subjectId||value.title!==before.title||value.summary!==before.summary)
    throw new Error('Publication not confirmed');
  return value;
}

export async function reviseStaffDraft(token:string,scope:LearningScope,course:string,subject:string,input:z.output<typeof editLearningDraftInput>) {
  const res=await response(item(scope,course)+'/draft',token,input,'PUT');
  const saved=learningCourseSchema.parse(await res.json());
  if(res.status!==200||saved.id!==course||saved.subjectId!==subject||saved.state!=='DRAFT'||
      saved.revision!==input.expectedRevision+1||saved.title!==input.title||saved.summary!==input.summary)
    throw new Error('Draft edit not confirmed');
  return saved;
}
export async function reviseStaffLesson(token:string,scope:LearningScope,course:string,lesson:string,position:number,input:z.output<typeof appendLearningInput>) {
  const res=await response(item(scope,course)+'/lessons/'+z.uuid().parse(lesson),token,input,'PUT');
  const saved=learningLessonSchema.parse(await res.json());
  if(res.status!==200||saved.id!==lesson||saved.position!==position||saved.title!==input.title||saved.body!==input.body)
    throw new Error('Lesson edit not confirmed');
  return saved;
}
