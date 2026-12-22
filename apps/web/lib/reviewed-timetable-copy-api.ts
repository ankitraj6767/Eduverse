import 'server-only';
import {ApiError,memberships,response} from './api';
import {canCopyTimetable,copyApiPath,copyTerms,exactCopyReview,type CopyClass,type CopyScope,type CopyReview} from './reviewed-timetable-copy-contracts';

export async function currentCopyManager(token:string,school:string){
  const rows=(await memberships(token,{requireCompleteResponse:true})).filter(row=>row.id===school);
  return rows.length===1&&canCopyTimetable(rows[0].permissions)?rows[0]:null;
}
async function json(res:Response,allowed:number[],privateResponse=true){
  const media=res.headers.get('content-type')?.split(';',1)[0].trim().toLowerCase();
  const noStore=res.headers.get('cache-control')?.split(',').some(value=>value.trim().toLowerCase()==='no-store');
  if(!allowed.includes(res.status)||res.headers.has('content-range')||media!=='application/json'||(privateResponse&&!noStore)){
    void res.body?.cancel().catch(()=>{});throw Error('Incomplete timetable copy response');
  }
  return res.json() as Promise<unknown>;
}
export async function listCopyTerms(token:string,scope:CopyClass){
  const result=await response('/api/v1/schools/'+scope.school+'/academic-years/'+scope.year+'/terms',token);
  return copyTerms.parse(await json(result,[200],false));
}
export async function readCopyReview(token:string,scope:CopyScope){
  const result=await response(copyApiPath(scope)+'?'+new URLSearchParams({sourceTerm:scope.source}),token);
  return exactCopyReview(await json(result,[200]),scope);
}
export async function submitCopyReview(token:string,scope:CopyScope,review:CopyReview){
  let result:Response;
  try{result=await response(copyApiPath(scope),token,{sourceTermId:scope.source,
    periodIds:review.sourcePeriods.map(row=>row.id),expectedFingerprint:review.fingerprint},'POST');}
  catch(cause){if(cause instanceof ApiError)return {status:cause.status,body:null};throw cause;}
  // A received but malformed response is not a valid receipt. Keep this
  // distinct from a lost response so the orchestration cannot announce it.
  return {status:result.status,body:await json(result,[200,201]).catch(()=>null)};
}
