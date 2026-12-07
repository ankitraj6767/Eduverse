import 'server-only';
import {z} from 'zod';
import {response} from './api';
import {staffSurveyApiPath} from './staff-survey-capability-api';
import {staffSurveyId} from './staff-survey-capability-contracts';
import {STAFF_SURVEY_PAGE,staffSurveyDefinition,staffSurveyDraft,staffSurveyEdit,staffSurveyReceipt,staffSurveyResults,staffSurveyScope,
  staffSurveySummary,staffSurveyTransition,type SurveyDraft,type SurveyEdit,type SurveyScope,type SurveyTransition} from './staff-survey-admin-contracts';

const exact=(raw:SurveyScope)=>{const {school,survey}=staffSurveyScope.parse(raw);return staffSurveyApiPath(school)+'/'+survey;};
export async function listStaffSurveyDefinitions(token:string,school:string,after?:string){
  const query=new URLSearchParams({limit:String(STAFF_SURVEY_PAGE+1),...(after?{after:staffSurveyId.parse(after)}:{})});
  const rows=z.array(staffSurveySummary).max(STAFF_SURVEY_PAGE+1)
    .parse(await(await response(staffSurveyApiPath(school)+'?'+query,token)).json());
  if(rows.some((row,i)=>row.id<=(i?rows[i-1].id:after??'')))throw Error('Unexpected survey page order');
  return rows;
}
export async function readStaffSurveyDefinition(token:string,scope:SurveyScope){
  const row=staffSurveyDefinition.parse(await(await response(exact(scope),token)).json());
  if(row.id!==scope.survey)throw Error('Unexpected exact survey definition');
  return row;
}
export async function readStaffSurveyResults(token:string,scope:SurveyScope){
  const res=await response(exact(scope)+'/results',token);
  const media=res.headers.get('content-type')?.split(';',1)[0]?.trim().toLowerCase();
  if(res.status!==200||res.headers.has('content-range')||media!=='application/json'){
    void res.body?.cancel().catch(()=>{});
    return null;
  }
  let body:unknown;
  try{
    body=await res.json();
  }catch{
    return null; // An unreadable exact response cannot substantiate a complete result.
  }
  const row=staffSurveyResults.safeParse(body);
  return row.success&&row.data.id===scope.survey?row.data:null;
}
export async function createStaffSurveyDraft(token:string,school:string,draft:SurveyDraft){
  const res=await response(staffSurveyApiPath(school),token,staffSurveyDraft.parse(draft),'POST');
  const receipt=staffSurveyReceipt.parse(await res.json());
  if(res.status!==201||receipt.state!=='DRAFT'||receipt.revision!==0)throw Error('Exact survey draft was not confirmed');
  return receipt;
}
export async function replaceStaffSurveyDraft(token:string,scope:SurveyScope,edit:SurveyEdit){
  const res=await response(exact(scope),token,staffSurveyEdit.parse(edit),'PUT');
  const receipt=staffSurveyReceipt.parse(await res.json());
  if(res.status!==200||receipt.id!==scope.survey||receipt.state!=='DRAFT'||receipt.revision!==edit.expectedRevision+1)
    throw Error('Exact survey edit was not confirmed');
  return receipt;
}
export async function moveStaffSurveyState(token:string,scope:SurveyScope,update:SurveyTransition){
  const res=await response(exact(scope)+'/state',token,staffSurveyTransition.parse(update),'PUT');
  const receipt=staffSurveyReceipt.parse(await res.json());
  if(res.status!==200||receipt.id!==scope.survey||receipt.state!==update.state||receipt.revision!==update.expectedRevision+1)
    throw Error('Exact survey transition was not confirmed');
  return receipt;
}
