'use server';

import { randomUUID } from 'node:crypto';
import { headers } from 'next/headers';
import { ApiError,memberships } from '../../../../lib/api';
import { appOrigin,key,sessionToken } from '../../../../lib/auth';
import { getStaffSurveyCapabilities } from '../../../../lib/staff-survey-capability-api';
import { getMySurveyBallot,submitMySurvey } from '../../../../lib/my-staff-survey-api';
import { ballotContainsPicks,confirmMySurvey,mySurveyStatusRequest,mySurveyUrl,prepareMySurvey } from '../../../../lib/my-staff-survey-contracts';
import { openMySurvey,sealMySurvey,staffBallotDigest } from '../../../../lib/my-staff-survey-ticket';

type Failure={kind:'denied'|'error';message:string};
export type PreparedStaffBallot=Failure|{kind:'ready';selection:string;statusSelection:string;selected:{prompt:string;choice:string}[]};
export type StaffBallotOutcome=Failure|{kind:'saved';statusUrl:string};
export type StaffBallotStatus='recorded'|'open'|'closed'|'denied'|'unknown';
const deny=(message:string):Failure=>({kind:'denied',message});
const fail=(message:string):Failure=>({kind:'error',message});
const unavailable=()=>deny('This ballot or review is not available to the current staff account.');
const sameOrigin=async()=>(await headers()).get('origin')===appOrigin();
async function respondent(school:string){
  const token=await sessionToken();
  if(!token||!(await memberships(token)).some(({id})=>id===school))return null;
  return (await getStaffSurveyCapabilities(token,school)).canRespond?token:null;
}
function accessError(error:unknown){
  if(!(error instanceof ApiError))return null;
  if(error.status===401)return deny('Sign in again and reopen the staff survey.');
  if([403,404].includes(error.status))return unavailable();
  return null;
}
export async function prepareStaffBallot(raw:unknown):Promise<PreparedStaffBallot>{
  if(!await sameOrigin())return deny('This request is not permitted.');
  const input=prepareMySurvey.safeParse(raw);
  if(!input.success)return fail('Choose exactly one answer for every question.');
  const {school,selection,picks}=input.data;
  try{
    const token=await respondent(school);
    if(!token)return unavailable();
    const view=await openMySurvey(key(),token,school,selection);
    if(view?.kind!=='prepare')return unavailable();
    const paper=await getMySurveyBallot(token,school,view.survey);
    if(paper.state!=='OPEN'||paper.submitted||staffBallotDigest(paper)!==view.digest)
      return deny('The ballot is closed, already submitted, or no longer current. Reopen it to check its status.');
    if(!ballotContainsPicks(paper.questions,picks))return fail('Choose exactly one published choice per question.');
    const [reviewed,statusSelection]=await Promise.all([
      sealMySurvey(key(),token,school,{kind:'review',survey:paper.id,operation:randomUUID(),picks}),
      sealMySurvey(key(),token,school,{kind:'ballot',survey:paper.id}),
    ]);
    return {kind:'ready',selection:reviewed,statusSelection,selected:paper.questions.map(({prompt,choices},index)=>({prompt,choice:choices[picks[index]]}))};
  }catch(error){return accessError(error)??fail('The review could not be prepared. No answers were submitted.');}
}
export async function confirmStaffBallot(raw:unknown):Promise<StaffBallotOutcome>{
  if(!await sameOrigin())return deny('This request is not permitted.');
  const input=confirmMySurvey.safeParse(raw);
  if(!input.success)return deny('Review and explicitly confirm the confidential ballot.');
  const {school,selection}=input.data;
  try{
    const token=await respondent(school);
    if(!token)return unavailable();
    const review=await openMySurvey(key(),token,school,selection);
    if(review?.kind!=='review')return unavailable();
    // Do not requery answers or prerequisites that would block exact retries after closure.
    // The backend independently checks the current grant and same actor/survey/picks.
    await submitMySurvey(token,school,review);
    const statusUrl=mySurveyUrl(school,await sealMySurvey(key(),token,school,{kind:'ballot',survey:review.survey}));
    return {kind:'saved',statusUrl};
  }catch(error){
    const denied=accessError(error);
    if(denied)return denied;
    if(error instanceof ApiError&&[400,409].includes(error.status))
      return deny('This ballot could not be submitted. It may have closed or already been recorded. Check its status.');
    return fail('We could not verify the receipt. Check submission status or retry this same reviewed ballot.');
  }
}

export async function checkStaffBallotStatus(raw:unknown):Promise<StaffBallotStatus>{
  if(!await sameOrigin())return 'denied';
  const input=mySurveyStatusRequest.safeParse(raw);
  if(!input.success)return 'denied';
  const {school,selection}=input.data;
  try{
    const token=await respondent(school);
    if(!token)return 'denied';
    const view=await openMySurvey(key(),token,school,selection);
    if(view?.kind!=='ballot')return 'denied';
    const paper=await getMySurveyBallot(token,school,view.survey);
    // This says only whether the current account has a response. It does
    // not corroborate the original operation or reveal any choice.
    return paper.submitted?'recorded':paper.state==='CLOSED'?'closed':'open';
  }catch(error){return accessError(error)?'denied':'unknown';}
}
