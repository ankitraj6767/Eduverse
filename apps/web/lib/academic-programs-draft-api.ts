import 'server-only';
import {academicProgramsDraft,academicProgramsExpectedRevision,academicProgramsReceipt,type AcademicProgramsContent} from './academic-programs-draft-contracts';
import {response} from './api';
import {schoolIdSchema} from './contracts';

// Ceiling for the bounded native fixed projection including JSON framing and
// worst-case Unicode escaping. This is a receive limit, not a draft input limit.
const maxBytes=48*1024;
const path=(schoolId:string)=>'/api/v1/schools/'+schoolIdSchema.parse(schoolId)+'/website/pages/academic-programs/draft';
const invalid=()=>new Error('Invalid Academic Programs draft response');

export async function readPrivateProgramsBody(result:Response,limit:number):Promise<string>{
  const reader=result.body?.getReader();
  if(!reader)throw invalid();
  try{
    if(result.status!==200||result.headers.has('content-range')||
      !result.headers.get('cache-control')?.split(',').some(item=>item.trim().toLowerCase()==='no-store')||
      result.headers.get('content-type')?.split(';')[0].trim().toLowerCase()!=='application/json')throw invalid();
    const decoder=new TextDecoder('utf-8',{fatal:true});
    let bytes=0,text='';
    for(;;){
      const {done,value}=await reader.read();
      if(done)break;
      bytes+=value.byteLength;
      if(bytes>limit)throw invalid();
      text+=decoder.decode(value,{stream:true});
    }
    return text+decoder.decode();
  }catch{throw invalid();}
  finally{await reader.cancel().catch(()=>{});reader.releaseLock();}
}

function parseJson(text:string):unknown{
  try{return JSON.parse(text) as unknown;}catch{throw invalid();}
}

export async function readAcademicProgramsDraft(token:string,schoolId:string){
  const wire=await readPrivateProgramsBody(await response(path(schoolId),token),maxBytes);
  const parsed=academicProgramsDraft.safeParse(parseJson(wire));
  if(!parsed.success)throw invalid();
  return parsed.data;
}

export async function appendAcademicProgramsDraft(token:string,schoolId:string,expected:number,content:AcademicProgramsContent){
  const expectedRevision=academicProgramsExpectedRevision.parse(expected);
  const body={expectedRevision,title:content.title,blocks:content.blocks};
  const wire=await readPrivateProgramsBody(await response(path(schoolId),token,body,'PUT'),256);
  // This wire document contains exactly one integer field. Do not let
  // JSON.parse collapse duplicate properties into a credible receipt.
  if(!/^\s*\{\s*"revision"\s*:\s*[1-9][0-9]{0,15}\s*\}\s*$/.test(wire))throw invalid();
  const parsed=academicProgramsReceipt.safeParse(parseJson(wire));
  if(!parsed.success||parsed.data.revision!==expectedRevision+1)throw invalid();
  return parsed.data;
}
