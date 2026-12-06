import 'server-only';
import { z } from 'zod';
import { response } from './api';
import { MEMBER_RECOGNITION_PAGE,memberRecognitionCaps,memberRecognitionItem,orderedRecognitionPage,
  type RecognitionOwner } from './member-recognition-contracts';

const base=(school:string)=>'/api/v1/schools/'+z.uuid().parse(school)+'/my-recognition';
const exact=(school:string,owner:RecognitionOwner)=>base(school)+(owner.kind==='child'?'/children/'+z.uuid().parse(owner.child):'');
export async function getMemberRecognitionCaps(token:string,school:string){
  return memberRecognitionCaps.parse(await(await response(base(school)+'/capabilities',token)).json());
}
export async function getMemberRecognitionList(token:string,school:string,owner:RecognitionOwner,after?:string){
  const params=new URLSearchParams({limit:String(MEMBER_RECOGNITION_PAGE+1),...(after?{after:z.uuid().parse(after)}:{})});
  const rows=z.array(memberRecognitionItem).max(MEMBER_RECOGNITION_PAGE+1)
    .parse(await(await response(exact(school,owner)+'?'+params,token)).json());
  if(!orderedRecognitionPage(rows,after))throw new Error('Unexpected released recognition page');
  return rows;
}
export async function getMemberRecognitionDetail(token:string,school:string,owner:RecognitionOwner,record:string){
  const reply=await response(exact(school,owner)+'/'+z.uuid().parse(record),token);
  const mediaType=reply.headers.get('content-type')?.split(';',1)[0]?.trim().toLowerCase();
  if(reply.status!==200||mediaType!=='application/json'||reply.headers.has('content-range'))return null;
  let body:unknown;
  try{body=await reply.json();}
  catch(cause:unknown){
    if(cause instanceof SyntaxError)return null;
    throw cause;
  }
  const row=memberRecognitionItem.parse(body);
  if(row.id!==record)throw new Error('Unexpected released recognition record');
  return row;
}
