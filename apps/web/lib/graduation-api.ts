import 'server-only';

import {ApiError,response} from './api';
import {graduationActions,graduationCaps,graduationContext,graduationId,graduationPlacements,graduationReceipt,graduationRecord,graduationScope,
  graduationReviewedClock,graduationSource,type GraduationReviewedClock,type GraduationScope,type GraduationSource} from './graduation-contracts';

const schoolPath=(school:string)=>'/api/v1/schools/'+graduationId.parse(school);
function learnerPath(scope:GraduationScope) {
  const {schoolId,studentId}=graduationScope.parse(scope);
  return schoolPath(schoolId)+'/students/'+studentId;
}
const graduation=(scope:GraduationScope)=>learnerPath(scope)+'/graduation';
const record=(scope:GraduationScope,id:string)=>graduation(scope)+'/'+graduationId.parse(id);
export async function getGraduationCapabilities(token:string,school:string) {
  return graduationCaps.parse(await(await response(schoolPath(school)+'/graduation/capabilities',token)).json());
}
export async function getGraduationPlacements(token:string,scope:GraduationScope) {
  return graduationPlacements.parse(await(await response(learnerPath(scope)+'/placements',token)).json());
}
export async function getGraduationContext(token:string,scope:GraduationScope,source:GraduationSource) {
  const wanted=graduationSource.parse(source);
  const result=graduationContext.parse(await(await response(graduation(scope)+'/context?'+new URLSearchParams(wanted),token)).json());
  if(result.academicYearId!==wanted.academicYearId||result.classId!==wanted.classId)throw Error('Unexpected graduation source.');
  return result;
}
export class IncompleteCurrentGraduation extends Error {
  constructor(){super('The current graduation record could not be verified');}
}
export async function getCurrentGraduation(token:string,scope:GraduationScope) {
  try{
    const reply=await response(graduation(scope),token);
    const media=reply.headers.get('content-type')?.split(';',1)[0]?.trim().toLowerCase();
    if(reply.status!==200||reply.headers.has('content-range')||media!=='application/json'){
      void reply.body?.cancel().catch(()=>{});
      throw new IncompleteCurrentGraduation();
    }
    const result=graduationRecord.parse(await reply.json());
    if(result.state==='CANCELLED')throw Error('Unexpected current graduation state.');
    return result;
  }catch(cause){if(cause instanceof ApiError&&cause.status===404)return null;throw cause;}
}
export class IncompleteExactGraduation extends Error {
  constructor(){super('The exact dated graduation record could not be verified');}
}
async function completeExactGraduation(result:Response){
  if(result.status!==200||result.headers.has('content-range')){
    void result.body?.cancel().catch(()=>{});
    throw new IncompleteExactGraduation();
  }
  return result.json();
}
export async function getExactGraduation(token:string,scope:GraduationScope,id:string) {
  const result=graduationRecord.parse(await completeExactGraduation(await response(record(scope,id),token)));
  if(result.id!==id)throw Error('Unexpected graduation record.');
  return result;
}
export async function getGraduationActions(token:string,scope:GraduationScope,id:string) {
  return graduationActions.parse(await(await response(record(scope,id)+'/actions',token)).json());
}
export async function draftGraduation(token:string,scope:GraduationScope,source:GraduationSource,clock:GraduationReviewedClock) {
  const body={...graduationSource.parse(source),...graduationReviewedClock.parse(clock)};
  const res=await response(graduation(scope),token,body,'POST');
  const result=graduationReceipt.parse(await res.json());
  if(res.status!==201||result.state!=='DRAFT')throw Error('Unconfirmed graduation draft.');
  return result;
}
export async function changeGraduation(token:string,scope:GraduationScope,id:string,change:
  {operation:'release';expectedRevision:1;clock:GraduationReviewedClock}|{operation:'cancel';expectedRevision:1}) {
  const {operation,expectedRevision}=change;
  const body=operation==='release'?{expectedRevision,...graduationReviewedClock.parse(change.clock)}:{expectedRevision};
  const res=await response(record(scope,id)+'/'+operation,token,body,'POST');
  const result=graduationReceipt.parse(await completeExactGraduation(res));
  if(result.id!==id||result.state!==(operation==='release'?'RELEASED':'CANCELLED'))throw Error('Unconfirmed graduation change.');
  return result;
}
