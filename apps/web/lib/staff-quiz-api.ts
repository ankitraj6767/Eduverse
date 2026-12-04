import 'server-only';
import {z} from 'zod';
import {response} from './api';
import {learningId} from './learning-staff-contracts';
import {STAFF_QUIZ_PAGE,quizCourseContext,sameQuizQuestion,staffQuizCourseScope,staffQuizPaper,staffQuizSummary,
  type newStaffQuizQuestion,type StaffQuizCourseScope,type StaffQuizPaper,type StaffQuizSummary} from './staff-quiz-contracts';

const root=(raw:StaffQuizCourseScope)=>{
  const {schoolId,yearId,classId,courseId}=staffQuizCourseScope.parse(raw);
  return '/api/v1/schools/'+schoolId+'/academic-years/'+yearId+'/classes/'+classId+'/learning-courses/'+courseId+'/quizzes';
};
const item=(scope:StaffQuizCourseScope,id:string)=>root(scope)+'/'+learningId.parse(id);
export async function staffQuizCourseContext(token:string,scope:StaffQuizCourseScope){
  return quizCourseContext.parse(await(await response(root(scope)+'/capabilities',token)).json());
}
export async function listStaffQuizzes(token:string,scope:StaffQuizCourseScope,after?:string){
  const query=new URLSearchParams({limit:String(STAFF_QUIZ_PAGE+1),...(after?{after:learningId.parse(after)}:{})});
  const list=z.array(staffQuizSummary).max(STAFF_QUIZ_PAGE+1)
    .parse(await(await response(root(scope)+'?'+query,token)).json());
  if(list.some((row,i)=>row.id<=(i?list[i-1].id:after??'')))throw new Error('Unexpected staff quiz page order');
  return list;
}
export async function exactStaffQuiz(token:string,scope:StaffQuizCourseScope,id:string){
  const result=staffQuizPaper.parse(await(await response(item(scope,id),token)).json());
  if(result.quiz.id!==id)throw new Error('Unexpected staff quiz identity');
  return result;
}
export async function exactStaffQuizPreview(token:string,scope:StaffQuizCourseScope,id:string){
  const reply=await response(item(scope,id),token);
  const mime=reply.headers.get('content-type')?.split(';')[0]?.trim().toLowerCase();
  if(reply.status!==200||reply.headers.has('content-range')||mime!=='application/json'){
    void reply.body?.cancel().catch(()=>{});
    return null;
  }
  const body:unknown=await reply.json().catch((cause:unknown)=>{
    if(cause instanceof SyntaxError)return null;
    throw cause;
  });
  const paper=staffQuizPaper.safeParse(body);
  if(!paper.success||paper.data.quiz.id!==id)return null;
  return {quiz:paper.data.quiz,questions:paper.data.questions.map(({position,prompt,choices})=>({position,prompt,choices}))};
}
export async function createStaffQuiz(token:string,scope:StaffQuizCourseScope,title:string){
  const result=await response(root(scope),token,{title},'POST');
  const row=staffQuizSummary.parse(await result.json());
  if(result.status!==201||row.state!=='DRAFT'||row.revision!==0||row.title!==title)throw new Error('Quiz draft not confirmed');
  return row;
}
export async function appendStaffQuizQuestion(token:string,scope:StaffQuizCourseScope,prior:StaffQuizPaper,input:z.output<typeof newStaffQuizQuestion>){
  const result=await response(item(scope,prior.quiz.id)+'/questions',token,input,'POST');
  const paper=staffQuizPaper.parse(await result.json());
  const last=paper.questions.at(-1);
  if(result.status!==201||paper.quiz.id!==prior.quiz.id||paper.quiz.title!==prior.quiz.title||
    paper.quiz.revision!==input.expectedRevision+1||paper.quiz.state!=='DRAFT'||paper.questions.length!==prior.questions.length+1||
    !last||last.prompt!==input.prompt||last.correctIndex!==input.correctIndex||last.choices.length!==input.choices.length||
    !last.choices.every((value,index)=>value===input.choices[index])||
    !prior.questions.every((question,index)=>sameQuizQuestion(question,paper.questions[index])))
    throw new Error('Quiz question append not confirmed');
  return paper;
}
export async function publishStaffQuiz(token:string,scope:StaffQuizCourseScope,prior:StaffQuizSummary){
  const result=await response(item(scope,prior.id)+'/publication',token,{expectedRevision:prior.revision},'PUT');
  const row=staffQuizSummary.parse(await result.json());
  if(result.status!==200||row.id!==prior.id||row.title!==prior.title||row.state!=='PUBLISHED'||row.revision!==prior.revision+1)
    throw new Error('Exact quiz publication not confirmed');
  return row;
}
