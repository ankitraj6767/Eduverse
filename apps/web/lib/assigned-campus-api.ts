import 'server-only';
import {z} from 'zod';
import {response} from './api';
import {campusId,campusRow} from './campus-directory-contracts';

export const ASSIGNED_CAMPUS_READ='campus_access.assigned.read';
const assignmentId=campusId.refine(value=>value!=='00000000-0000-0000-0000-000000000000');
export const knownCampusReference=z.string().max(64).transform(value=>value.trim().toLowerCase()).pipe(assignmentId);
export const myCampusQuery=z.strictObject({campus:z.string().max(64).optional()});
const exactAssignedCampus=campusRow.pick({id:true,code:true,label:true});
// One ID, code and label fit even with escaped supplementary Unicode characters.
const MAX_ASSIGNED_CAMPUS_BYTES=2048;

export const assignedCampusPath=(school:string,campus?:string)=>'/workspace/'+assignmentId.parse(school)+'/my-campus-access'+
  (campus===undefined?'':'?'+new URLSearchParams({campus:assignmentId.parse(campus)}));

export class UnverifiedAssignedCampus extends Error {
  constructor(){super('Unverified exact assigned campus');}
}

export async function readAssignedCampus(token:string,school:string,campus:string){
  const id=assignmentId.parse(campus);
  const result=await response('/api/v1/schools/'+assignmentId.parse(school)+'/my-campus-access/'+id,token);
  const mime=result.headers.get('content-type')?.split(';',1)[0]?.trim().toLowerCase();
  const noStore=result.headers.get('cache-control')?.split(',').some(part=>part.trim().toLowerCase()==='no-store');
  if(result.status!==200||result.headers.has('content-range')||mime!=='application/json'||!noStore){
    void result.body?.cancel().catch(()=>{});
    throw new UnverifiedAssignedCampus();
  }
  const reader=result.body?.getReader();
  if(!reader)throw new UnverifiedAssignedCampus();
  try{
    const decoder=new TextDecoder('utf-8',{fatal:true});
    let length=0,text='';
    for(;;){
      const {done,value}=await reader.read();
      if(done)break;
      length+=value.byteLength;
      if(length>MAX_ASSIGNED_CAMPUS_BYTES)throw new UnverifiedAssignedCampus();
      text+=decoder.decode(value,{stream:true});
    }
    const parsed=exactAssignedCampus.safeParse(JSON.parse(text+decoder.decode()) as unknown);
    if(!parsed.success||parsed.data.id!==id)throw new UnverifiedAssignedCampus();
    return parsed.data;
  }finally{
    void reader.cancel().catch(()=>{});
    reader.releaseLock();
  }
}
