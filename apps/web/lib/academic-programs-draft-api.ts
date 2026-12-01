import 'server-only';
import {academicProgramsDraft} from './academic-programs-draft-contracts';
import {response} from './api';
import {schoolIdSchema} from './contracts';

// Ceiling for the bounded native fixed projection including JSON framing and
// worst-case Unicode escaping. This is a receive limit, not a draft input limit.
const maxBytes=48*1024;
const invalid=()=>new Error('Invalid Academic Programs draft response');

export async function readAcademicProgramsDraft(token:string,schoolId:string){
  const school=schoolIdSchema.parse(schoolId);
  const result=await response('/api/v1/schools/'+school+'/website/pages/academic-programs/draft',token);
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
      if(bytes>maxBytes)throw invalid();
      text+=decoder.decode(value,{stream:true});
    }
    const parsed=academicProgramsDraft.safeParse(JSON.parse(text+decoder.decode()));
    if(!parsed.success)throw invalid();
    return parsed.data;
  }catch{throw invalid();}
  finally{await reader.cancel().catch(()=>{});reader.releaseLock();}
}
