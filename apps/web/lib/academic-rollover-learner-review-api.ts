import 'server-only';
import {ApiError,response} from './api';
import {rolloverCapability} from './academic-rollover-contracts';
import {learnerReviewId,learnerReviewScope,reviewedLearnerProof,type LearnerReviewScope} from './academic-rollover-learner-review-contracts';

export class UnverifiedLearnerReview extends ApiError {
  constructor(){super(502);}
}

export async function privateReviewJson(result:Response,expectedStatus=200):Promise<unknown>{
  const fail=()=>new UnverifiedLearnerReview();
  const declared=result.headers.get('content-length'),age=result.headers.get('age');
  const encoding=result.headers.get('content-encoding');
  if(result.status!==expectedStatus||result.redirected||result.headers.has('content-range')||
    result.headers.get('cache-control')?.trim().toLowerCase()!=='no-store'||
    (age!==null&&age!=='0')||(encoding!==null&&encoding.trim().toLowerCase()!=='identity')||
    !/^application\/json(?:\s*;\s*charset\s*=\s*(?:utf-8|"utf-8"))?$/i.test(result.headers.get('content-type')?.trim()??'')||
    (declared!==null&&(!/^\d{1,4}$/.test(declared)||Number(declared)>4096))||!result.body){
    void result.body?.cancel().catch(()=>{});
    throw fail();
  }
  const reader=result.body.getReader(),bytes=new Uint8Array(4096);
  let offset=0;
  try{
    for(;;){
      const {done,value}=await reader.read();
      if(done)break;
      if(value.byteLength>bytes.length-offset)throw fail();
      bytes.set(value,offset);offset+=value.byteLength;
    }
    if(declared!==null&&offset!==Number(declared))throw fail();
    const raw=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true}).decode(bytes.subarray(0,offset));
    const parsed:unknown=JSON.parse(raw);
    const objects:Set<string>[]=[],property=/\s*:/y;
    for(const token of raw.matchAll(/"(?:[^"\\]|\\.)*"|[{}]/gs)){
      if(token[0]==='{'){objects.push(new Set());continue;}
      if(token[0]==='}'){objects.pop();continue;}
      property.lastIndex=token.index+token[0].length;
      if(!property.test(raw))continue;
      const field:string=JSON.parse(token[0]),known=objects.at(-1);
      if(!known||known.has(field))throw fail();
      known.add(field);
    }
    return parsed;
  }catch{throw fail();}
  finally{void reader.cancel().catch(()=>{});reader.releaseLock();}
}

export async function readReviewedLearnerCapability(token:string,school:string){
  const path='/api/v1/schools/'+learnerReviewId.parse(school)+'/academic-rollover/capabilities';
  const body=rolloverCapability.strict().safeParse(await privateReviewJson(await response(path,token)));
  if(!body.success)throw new UnverifiedLearnerReview();
  return body.data;
}

export async function readIndividualRolloverProof(token:string,raw:LearnerReviewScope,learner:string){
  const {school,sourceYearId,sourceClassId,targetYearId,targetClassId}=learnerReviewScope.parse(raw);
  const path='/api/v1/schools/'+school+'/academic-years/'+sourceYearId+'/classes/'+sourceClassId+
    '/rollover-review/students/'+learnerReviewId.parse(learner)+'?'+new URLSearchParams({targetYearId,targetClassId});
  const parsed=reviewedLearnerProof.safeParse(await privateReviewJson(await response(path,token)));
  if(!parsed.success)throw new UnverifiedLearnerReview();
  return parsed.data;
}
