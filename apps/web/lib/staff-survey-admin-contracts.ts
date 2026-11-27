import {z} from 'zod';
import {staffSurveyId,staffSurveyPolicy} from './staff-survey-capability-contracts.ts';

const plain=(max:number)=>z.string().max(max).refine(value=>!/[\p{Cc}\p{Cf}\p{Zl}\p{Zp}]/u.test(value))
  .transform(value=>value.trim()).pipe(z.string().min(1));
const title=plain(120),prompt=plain(200),choice=plain(80);
export const staffSurveyState=z.enum(['DRAFT','OPEN','CLOSED']);
const target=z.enum(['OPEN','CLOSED']);
const revision=z.number().int().min(0).max(Number.MAX_SAFE_INTEGER);
export const STAFF_SURVEY_PAGE=20;
export const staffSurveyStateLabel={DRAFT:'Draft',OPEN:'Open',CLOSED:'Closed'};
const question=z.object({prompt,choices:z.array(choice).min(2).max(5)
  .refine(choices=>new Set(choices.map(value=>value.toLowerCase())).size===choices.length)});
const questions=z.array(question).min(1).max(8);
export const staffSurveyDraft=z.object({title,questions});
export const staffSurveyReceipt=z.object({id:staffSurveyId,state:staffSurveyState,revision});
export const staffSurveySummary=staffSurveyReceipt.extend({title});
export const staffSurveyDefinition=staffSurveySummary.extend({questions});
export const staffSurveyScope=z.object({school:staffSurveyId,survey:staffSurveyId});
export const staffSurveyEdit=staffSurveyDraft.extend({expectedRevision:revision.max(Number.MAX_SAFE_INTEGER-1)});
export const staffSurveyTransition=z.object({state:target,expectedRevision:revision.max(Number.MAX_SAFE_INTEGER-1)});

const countCell=z.object({choiceIndex:z.number().int().min(0).max(4),label:choice,count:z.number().int().min(0).max(Number.MAX_SAFE_INTEGER)});
const histogram=z.array(countCell).min(2).max(5).refine(cells=>
  cells.every((cell,index)=>cell.choiceIndex===index&&(cell.count===0||cell.count>=5))&&cells.filter(cell=>cell.count>0).length>=2);
const questionResult=z.discriminatedUnion('status',[
  z.object({status:z.literal('SUPPRESSED'),questionIndex:z.number().int().min(0).max(7),prompt,counts:z.null()}),
  z.object({status:z.literal('AVAILABLE'),questionIndex:z.number().int().min(0).max(7),prompt,counts:histogram}),
]);
export const staffSurveyResults=z.object({
  id:staffSurveyId,title,privacyNotice:staffSurveyPolicy,questions:z.array(questionResult).min(1).max(8)
    .refine(rows=>rows.every((row,index)=>row.questionIndex===index)),
});

export type SurveyDraft=z.output<typeof staffSurveyDraft>;
export type SurveyDefinition=z.output<typeof staffSurveyDefinition>;
export type SurveyScope=z.output<typeof staffSurveyScope>;
export type SurveyReceipt=z.output<typeof staffSurveyReceipt>;
export type SurveyState=z.output<typeof staffSurveyState>;
export type SurveyEdit=z.output<typeof staffSurveyEdit>;
export type SurveyTransition=z.output<typeof staffSurveyTransition>;
export function surveyChangeTarget(state:SurveyState){
  return state==='DRAFT'?'OPEN':state==='OPEN'?'CLOSED':null;
}
export function sameSurveyContent(a:SurveyDraft,b:SurveyDraft){
  return a.title===b.title&&a.questions.length===b.questions.length&&a.questions.every((q,i)=>
    q.prompt===b.questions[i].prompt&&q.choices.length===b.questions[i].choices.length&&
    q.choices.every((choice,j)=>choice===b.questions[i].choices[j]));
}
export function sameSurveyReview(a:SurveyDefinition,b:SurveyDefinition){
  return a.id===b.id&&a.revision===b.revision&&a.state===b.state&&sameSurveyContent(a,b);
}
export function staffSurveyHome(school:string){return '/workspace/'+staffSurveyId.parse(school)+'/staff-surveys';}
export function staffSurveyAuthorPath(school:string,survey:string){return staffSurveyHome(school)+'/'+staffSurveyId.parse(survey);}
export function staffSurveyResultsPath(school:string,survey:string){return staffSurveyHome(school)+'/results/'+staffSurveyId.parse(survey);}
