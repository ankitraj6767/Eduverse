'use server';
import {headers} from 'next/headers';
import {ApiError} from '../../../../lib/api';
import {appOrigin} from '../../../../lib/auth';
import {createStaffSurveyDraft,moveStaffSurveyState,readStaffSurveyDefinition,replaceStaffSurveyDraft} from '../../../../lib/staff-survey-admin-api';
import {sameSurveyContent,sameSurveyReview,staffSurveyDefinition,staffSurveyDraft,staffSurveyScope,staffSurveyTransition,surveyChangeTarget,
  type SurveyReceipt} from '../../../../lib/staff-survey-admin-contracts';
import {staffSurveyId} from '../../../../lib/staff-survey-capability-contracts';
import {staffSurveyAdminAccess} from './access';

export type SurveySave={kind:'idle'|'invalid'|'stale'|'uncertain'|'saved';message?:string;receipt?:SurveyReceipt};
const invalid:SurveySave={kind:'invalid',message:'Check the reviewed survey, complete question choices, and confirmation.'};
const stale:SurveySave={kind:'stale',message:'This survey changed or its revision is no longer current. Reload and review the exact survey before trying again.'};
function actionError(cause:unknown,writing:boolean):SurveySave{
  if(cause instanceof ApiError){
    if(cause.status===401)return {kind:'invalid',message:'Sign in again before updating this survey.'};
    if(cause.status===403||cause.status===404)return {kind:'invalid',message:'This exact survey is not available to update.'};
    if(cause.status===409)return stale;
    if(cause.status===400)return invalid;
  }
  return writing?{kind:'uncertain',message:'The change was not confirmed. Check the exact survey or your draft list before trying again. No retry was made.'}:
    {kind:'invalid',message:'The exact survey could not be rechecked. Nothing was submitted.'};
}
async function reviewed(form:FormData){
  return (await headers()).get('origin')===appOrigin()&&form.get('confirmed')==='yes';
}
export async function saveSurveyDraft(rawSchool:unknown,rawPrior:unknown,rawDraft:unknown,form:FormData):Promise<SurveySave>{
  if(!await reviewed(form))return invalid;
  const school=staffSurveyId.safeParse(rawSchool),before=staffSurveyDefinition.nullable().safeParse(rawPrior),draft=staffSurveyDraft.safeParse(rawDraft);
  if(!school.success||!before.success||!draft.success)return invalid;
  const access=await staffSurveyAdminAccess(school.data,'canManage');
  const prior=before.data;
  if(prior&&(prior.state!=='DRAFT'||prior.revision>=Number.MAX_SAFE_INTEGER||sameSurveyContent(prior,draft.data)))return invalid;
  const scope=prior?{school:access.school.id,survey:prior.id}:null;
  if(prior&&scope){
    try{if(!sameSurveyReview(prior,await readStaffSurveyDefinition(access.token,scope)))return stale;}
    catch(cause){return actionError(cause,false);}
  }
  try{
    const receipt=prior&&scope?await replaceStaffSurveyDraft(access.token,scope,{...draft.data,expectedRevision:prior.revision}):
      await createStaffSurveyDraft(access.token,access.school.id,draft.data);
    return {kind:'saved',receipt,message:'Draft saved. It is not open for responses.'};
  }catch(cause){return actionError(cause,true);}
}
export async function changeReviewedSurveyState(rawScope:unknown,rawReview:unknown,form:FormData):Promise<SurveySave>{
  if(!await reviewed(form))return invalid;
  const scope=staffSurveyScope.safeParse(rawScope),before=staffSurveyDefinition.safeParse(rawReview);
  if(!scope.success||!before.success||scope.data.survey!==before.data.id)return invalid;
  const input=staffSurveyTransition.safeParse({state:form.get('target'),expectedRevision:before.data.revision});
  if(!input.success||surveyChangeTarget(before.data.state)!==input.data.state)return invalid;
  const access=await staffSurveyAdminAccess(scope.data.school,'canManage');
  try{if(!sameSurveyReview(before.data,await readStaffSurveyDefinition(access.token,scope.data)))return stale;}
  catch(cause){return actionError(cause,false);}
  try{
    const receipt=await moveStaffSurveyState(access.token,scope.data,input.data);
    return {kind:'saved',receipt,message:receipt.state==='OPEN'?'Survey published in the staff portal. No notice was sent.':
      'Survey closed permanently. Only authorized combined results can be read.'};
  }catch(cause){return actionError(cause,true);}
}
