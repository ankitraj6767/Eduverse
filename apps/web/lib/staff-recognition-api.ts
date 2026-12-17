import 'server-only';
import {z} from 'zod';
import {response} from './api';
import {approvedSportsKeyset,IncompleteApprovedSports} from './staff-approved-sports';
import {hasBareNoStore} from './private-response-cache';
import {RECOGNITION_PAGE,recognitionActionFlags,recognitionDraftContext,recognitionDraftInput,recognitionId,recognitionReceipt,recognitionScope,
  recognitionStateInput,staffRecognitionCapability,staffRecognitionRow,type RecognitionDraft,type RecognitionScope,type RecognitionUpdate}
  from './staff-recognition-contracts';

const schoolApi=(school:string)=>'/api/v1/schools/'+recognitionId.parse(school);
function exact(raw:RecognitionScope,record?:string){
  const {schoolId,studentId}=recognitionScope.parse(raw);
  return schoolApi(schoolId)+'/students/'+studentId+'/recognition'+(record?'/'+recognitionId.parse(record):'');
}
export async function getStaffRecognitionCapability(token:string,school:string){
  return staffRecognitionCapability.parse(await(await response(schoolApi(school)+'/recognition/capabilities',token)).json());
}
export async function readRecognitionDraftContext(token:string,scope:RecognitionScope){
  return recognitionDraftContext.parse(await(await response(exact(scope)+'/draft-context',token)).json());
}
export class IncompleteRecognitionActions extends Error {}
export async function readRecognitionActions(token:string,scope:RecognitionScope,record:string){
  const result=await response(exact(scope,record)+'/actions',token);
  if(result.status!==200||result.headers.has('content-range')){
    void result.body?.cancel().catch(()=>{});
    throw new IncompleteRecognitionActions();
  }
  const raw:unknown=await result.json().catch(()=>{throw new IncompleteRecognitionActions();});
  const actions=recognitionActionFlags.safeParse(raw);
  if(!actions.success)throw new IncompleteRecognitionActions();
  return actions.data;
}
export async function readRecognitionList(token:string,scope:RecognitionScope,after?:string){
  const query=new URLSearchParams({limit:String(RECOGNITION_PAGE+1),...(after?{after:recognitionId.parse(after)}:{})});
  const rows=z.array(staffRecognitionRow).max(RECOGNITION_PAGE+1).parse(await(await response(exact(scope)+'?'+query,token)).json());
  if(rows.some((row,i)=>row.id<=(i?rows[i-1].id:after??'')))throw Error('Unexpected recognition list order');
  return rows;
}
export async function readApprovedSports(token:string,scope:RecognitionScope,after?:string){
  const query=new URLSearchParams({view:'approved-sports',limit:String(RECOGNITION_PAGE+1),...(after?{after:recognitionId.parse(after)}:{})});
  const result=await response(exact(scope)+'?'+query,token);
  const mediaType=result.headers.get('content-type')?.trim()??'';
  if(result.status!==200||result.headers.has('content-range')||
    !/^application\/json(?:[ \t]*;[ \t]*charset[ \t]*=[ \t]*(?:utf-8|"utf-8"))?$/i.test(mediaType)||
    !hasBareNoStore(result.headers.get('cache-control'))){
    void result.body?.cancel().catch(()=>{});
    throw new IncompleteApprovedSports();
  }
  const raw:unknown=await result.json().catch(()=>{throw new IncompleteApprovedSports();});
  const parsed=z.array(staffRecognitionRow).max(RECOGNITION_PAGE+1).safeParse(raw);
  if(!parsed.success)throw new IncompleteApprovedSports();
  return approvedSportsKeyset(parsed.data,RECOGNITION_PAGE,after);
}
export class IncompleteRecognitionDetail extends Error {}
export async function readExactRecognition(token:string,scope:RecognitionScope,record:string){
  const result=await response(exact(scope,record),token);
  const mediaType=result.headers.get('content-type')?.split(';',1)[0]?.trim().toLowerCase();
  if(result.status!==200||result.headers.has('content-range')||mediaType!=='application/json'){
    void result.body?.cancel().catch(()=>{});
    throw new IncompleteRecognitionDetail();
  }
  let raw:unknown;
  try{raw=await result.json();}
  catch(cause:unknown){
    if(cause instanceof SyntaxError)throw new IncompleteRecognitionDetail();
    throw cause;
  }
  const row=staffRecognitionRow.parse(raw);
  if(row.id!==record)throw Error('Unexpected recognition record');
  return row;
}
export async function draftRecognition(token:string,scope:RecognitionScope,draft:RecognitionDraft){
  const res=await response(exact(scope),token,recognitionDraftInput.parse(draft),'POST');
  const receipt=recognitionReceipt.parse(await res.json());
  if(res.status!==201||receipt.state!=='DRAFT'||receipt.revision!==0)throw Error('Recognition draft was not confirmed');
  return receipt;
}
export async function advanceRecognition(token:string,scope:RecognitionScope,record:string,raw:RecognitionUpdate){
  const body=recognitionStateInput.parse(raw);
  const res=await response(exact(scope,record)+'/state',token,body,'PUT');
  const receipt=recognitionReceipt.parse(await res.json());
  if(res.status!==200||receipt.id!==record||receipt.state!==body.state||receipt.revision!==body.expectedRevision+1)
    throw Error('Recognition change was not confirmed');
  return receipt;
}
