import 'server-only';
import {decodeJwt} from 'jose';
import {memberships} from './api';
import {readPipelineCopyPrivateWire as complete} from './reviewed-pipeline-copy-wire';
import {pipelineCopyPath,exactPipelineCopyGraph,verifyPipelineCopyReview,verifyPipelineCopyReceipt,
  type PipelineCopyScope,type PipelineCopyGraph,type PipelineCopyReview} from './reviewed-pipeline-copy-contracts';
export function pipelineConfigurerActor(token:string){
  const sub=decodeJwt(token).sub;
  return typeof sub==='string'&&sub?sub:null;
}
export async function currentPipelineConfigurer(token:string,school:string){
  const rows=(await memberships(token,{requireCompleteResponse:true})).filter(row=>row.id===school);
  return rows.length===1&&rows[0].permissions.includes('admissions.configure')&&pipelineConfigurerActor(token)!==null?rows[0]:null;
}
async function exactResponse(path:string,token:string,body?:unknown){
  const base=new URL(process.env.EDUVERSE_API_ORIGIN??'http://localhost:8080');
  if(!['http:','https:'].includes(base.protocol))throw Error('Invalid API origin');
  return fetch(new URL(path,base.origin),{method:body?'POST':'GET',headers:{Accept:'application/json',Authorization:'Bearer '+token,
    ...(body?{'Content-Type':'application/json'}:{})},cache:'no-store',redirect:'error',signal:AbortSignal.timeout(8000),
    body:body?JSON.stringify(body):undefined});
}
export async function readExactPipelineSource(token:string,scope:PipelineCopyScope){
  const row=exactPipelineCopyGraph.parse(await complete(await exactResponse(pipelineCopyPath(scope),token),[200],true));
  if(row.id!==scope.source)throw Error('Unverified exact source pipeline');
  return row;
}
export async function readReviewedPipelineCopy(token:string,scope:PipelineCopyScope,actor:string,source:PipelineCopyGraph,label:string){
  const response=await exactResponse(pipelineCopyPath(scope)+'/copy-review',token,{label});
  return verifyPipelineCopyReview(await complete(response,[200],true),scope,actor,source,label);
}
export async function readPipelineCopyReceipt(token:string,scope:PipelineCopyScope,actor:string,review:PipelineCopyReview){
  const response=await exactResponse(pipelineCopyPath(scope)+'/copy-receipt/'+review.operationId,token);
  if(response.status===404){await complete(response,[404],false);return null;}
  return verifyPipelineCopyReceipt(await complete(response,[200],true),scope,actor,review);
}
export async function submitPipelineCopy(token:string,scope:PipelineCopyScope,review:PipelineCopyReview){
  const response=await exactResponse(pipelineCopyPath(scope)+'/reviewed-copy',token,{
    label:review.newLabel,expectedFingerprint:review.sourceFingerprint,operationId:review.operationId});
  if(![200,201].includes(response.status)){void response.body?.cancel().catch(()=>{});return {status:response.status,body:null};}
  return {status:response.status,body:await complete(response,[200,201],true).catch(()=>null)};
}
