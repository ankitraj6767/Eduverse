import 'server-only';
import { z } from 'zod';
import { response } from './api';
import { MY_STAFF_SURVEY_PAGE,mySurveyBallot,mySurveyInvitation,mySurveyReceipt,orderedMySurveys,type MySurveyReview } from './my-staff-survey-contracts';
const root=(school:string)=>'/api/v1/schools/'+z.uuid().parse(school)+'/my-staff-surveys';
const exact=(school:string,survey:string)=>root(school)+'/'+z.uuid().parse(survey);
export async function getMySurveyInvitations(token:string,school:string,after?:string){
  const search=new URLSearchParams({limit:String(MY_STAFF_SURVEY_PAGE+1),...(after?{after:z.uuid().parse(after)}:{})});
  const list=z.array(mySurveyInvitation).max(MY_STAFF_SURVEY_PAGE+1).parse(await(await response(root(school)+'?'+search,token)).json());
  if(!orderedMySurveys(list,after))throw new Error('Unexpected invitation page');
  return list;
}
export async function readMySurveyBallot(token:string,school:string,survey:string){
  const res=await response(exact(school,survey),token);
  if(res.status!==200||res.headers.has('content-range')){
    void res.body?.cancel().catch(()=>{});
    throw new Error('Incomplete exact survey ballot');
  }
  const ballot=mySurveyBallot.parse(await res.json());
  if(ballot.id!==survey)throw new Error('Unexpected exact ballot');
  const contentType=res.headers.get('content-type');
  const privateClosed=ballot.state==='CLOSED'&&res.headers.get('cache-control')?.trim().toLowerCase()==='no-store'&&
    !!contentType&&!contentType.includes(',')&&contentType.split(';',1)[0].trim().toLowerCase()==='application/json';
  return {ballot,privateClosed};
}
export async function getMySurveyBallot(token:string,school:string,survey:string){
  return (await readMySurveyBallot(token,school,survey)).ballot;
}
export async function submitMySurvey(token:string,school:string,review:MySurveyReview){
  const res=await response(exact(school,review.survey)+'/responses',token,{operationId:review.operation,picks:review.picks},'POST');
  if(![200,201].includes(res.status))throw new Error('Unexpected survey receipt');
  return mySurveyReceipt.parse(await res.json()).submitted;
}
