import { z } from 'zod';

const id=z.uuid().refine((value)=>value===value.toLowerCase());
const plain=(limit:number)=>z.string().max(limit).regex(/^[^\p{Cc}\p{Cf}\p{Zl}\p{Zp}]+$/u).trim().min(1);
const opaque=z.string().min(80).max(3500).regex(/^[A-Za-z0-9_-]+\.\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/);
const digest=z.string().regex(/^[a-f0-9]{64}$/);
export const MY_STAFF_SURVEY_PAGE=24;
const question=z.object({prompt:plain(200),choices:z.array(plain(80)).min(2).max(5)})
  .refine(({choices})=>new Set(choices.map((value)=>value.toLowerCase())).size===choices.length);
export const mySurveyInvitation=z.object({id,title:plain(120)});
export const mySurveyBallot=z.object({
  id,title:plain(120),state:z.enum(['OPEN','CLOSED']),submitted:z.boolean(),questions:z.array(question).max(8),privacyNotice:plain(300),
}).refine(({state,questions})=>state==='OPEN'?questions.length>=1:questions.length===0);
export const mySurveyPicks=z.array(z.number().int().min(0).max(4)).min(1).max(8);
export const mySurveyChoice=z.discriminatedUnion('kind',[
  z.object({kind:z.literal('list'),after:id.optional()}),
  z.object({kind:z.literal('ballot'),survey:id}),
  z.object({kind:z.literal('prepare'),survey:id,digest}),
  z.object({kind:z.literal('review'),survey:id,operation:id,picks:mySurveyPicks}),
]);
export const mySurveyQuery=z.strictObject({selection:opaque.optional()});
export const prepareMySurvey=z.strictObject({school:id,selection:opaque,picks:mySurveyPicks});
export const confirmMySurvey=z.strictObject({school:id,selection:opaque,confirmed:z.literal(true)});
export const mySurveyStatusRequest=confirmMySurvey.omit({confirmed:true});
export const mySurveyReceipt=z.object({submitted:z.literal(true)});
export type MySurveyChoice=z.output<typeof mySurveyChoice>;
export type MySurveyBallot=z.output<typeof mySurveyBallot>;
export type MySurveyReview=Extract<MySurveyChoice,{kind:'review'}>;
export type MySurveyQuestion=z.output<typeof question>;
export function mySurveyUrl(school:string,selection?:string){
  const root='/workspace/'+school+'/my-staff-surveys';
  return selection?root+'?'+new URLSearchParams({selection}):root;
}
export function orderedMySurveys(rows:{id:string}[],after?:string){
  return rows.every(({id})=>{
    if(after&&id<=after)return false;
    after=id;
    return true;
  });
}
export function ballotContainsPicks(questions:MySurveyQuestion[],picks:number[]){
  return mySurveyPicks.safeParse(picks).success&&picks.length===questions.length&&
    picks.every((value,index)=>value<questions[index].choices.length);
}
