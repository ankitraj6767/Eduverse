import 'server-only';
import {z} from 'zod';
import {ApiError,response} from './api';
import {membershipSchema} from './contracts';
import {CHILD_PAGE_SIZE,childSchema} from './guardian-contracts';
import {exactMoveReview,moveApiPath,moveSlots,readMovePrivateJson,type MoveScope,type MoveReview} from './conference-reschedule-contracts';

async function currentSchool(token:string,scope:MoveScope){
  const rows=z.array(membershipSchema.strict()).max(200).parse(await readMovePrivateJson(
    await response('/api/v1/me/schools',token),[200],65536));
  if(new Set(rows.map(row=>row.id)).size!==rows.length)throw Error('Unverified conference guardian membership');
  return rows.find(row=>row.id===scope.school)??null;
}
async function enabled(token:string,scope:MoveScope){
  return z.strictObject({enabled:z.boolean()}).parse(await readMovePrivateJson(
    await response('/api/v1/schools/'+scope.school+'/my-conferences/capabilities',token),[200],1024)).enabled;
}
async function linkedOnPage(token:string,scope:MoveScope){
  const query=new URLSearchParams({limit:String(CHILD_PAGE_SIZE+1),...(scope.childAfter?{after:scope.childAfter}:{})});
  const rows=z.array(childSchema.strict()).max(CHILD_PAGE_SIZE+1).parse(await readMovePrivateJson(
    await response('/api/v1/schools/'+scope.school+'/my-children?'+query,token),[200],32768));
  let previous=scope.childAfter;
  for(const row of rows){
    if(row.studentId.length!==36||row.studentId!==row.studentId.toLowerCase()||
      (previous!==undefined&&row.studentId<=previous))throw Error('Wrong linked conference page');
    previous=row.studentId;
  }
  const linked=rows.slice(0,CHILD_PAGE_SIZE).filter(row=>row.studentId===scope.child);
  return linked.length===1?linked[0]:null;
}
export async function currentConferenceGuardian(token:string,scope:MoveScope){
  if(!await currentSchool(token,scope)||!await enabled(token,scope)||!await linkedOnPage(token,scope))return null;
  const school=await currentSchool(token,scope);
  if(!school||!await enabled(token,scope))return null;
  const child=await linkedOnPage(token,scope);
  return child?{school,child}:null;
}
export async function availableMoveSlots(token:string,scope:MoveScope){
  const query=new URLSearchParams({limit:'25',...(scope.slotsAfter?{after:scope.slotsAfter}:{})});
  const r=await response('/api/v1/schools/'+scope.school+'/my-conferences/children/'+scope.child+'/slots?'+query,token);
  const rows=moveSlots.parse(await readMovePrivateJson(r,[200],32768));
  const after=scope.slotsAfter;
  if(after&&rows.some(row=>row.id<=after))throw Error('Wrong available page');
  return rows;
}
export async function readConferenceMove(token:string,scope:MoveScope,target:string){
  const r=await response(moveApiPath(scope,target),token);
  return exactMoveReview(await readMovePrivateJson(r),scope,target);
}
export async function submitConferenceMove(token:string,scope:MoveScope,review:MoveReview){
  let r:Response;
  try{r=await response(moveApiPath(scope,review.target.id),token,{expectedFingerprint:review.fingerprint},'POST');}
  catch(cause){if(cause instanceof ApiError)return {status:cause.status,body:null};throw cause;}
  const body=await readMovePrivateJson(r,[200,201]).catch(()=>null);
  return {status:r.status,body};
}
