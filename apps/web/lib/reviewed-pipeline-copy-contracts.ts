import {createHash} from 'node:crypto';
import {z} from 'zod';
import {validatePipeline} from './admission-builder-contracts.ts';
const id=z.string().regex(/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/)
  .refine(v=>v!=='00000000-0000-0000-0000-000000000000');
const label=z.string().min(1).max(100).refine(v=>v===v.trim()&&!/[\u0000-\u001f\u007f-\u009f\ud800-\udfff]/u.test(v));
const stage=z.string().regex(/^[a-z][a-z0-9-]{0,23}$/);
const instant=z.iso.datetime({offset:true}).refine(v=>Number.isFinite(Date.parse(v)));
const fingerprint=z.string().regex(/^[a-f0-9]{64}$/);
const ticket=z.string().min(80).max(40_000).regex(/^[A-Za-z0-9_-]+\.\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/);
export const pipelineCopyScope=z.strictObject({school:id,source:id});
export const exactPipelineCopyGraph=z.strictObject({id,label,createdAt:instant,
  stages:z.array(z.strictObject({key:stage,label,entryPoint:z.boolean(),outcome:z.enum(['OPEN','ADMITTED','REJECTED','WITHDRAWN'])})).min(2).max(24),
  transitions:z.array(z.strictObject({fromStage:stage,toStage:stage})).min(1).max(96)})
  .refine(p=>'draft' in validatePipeline({label:p.label,stages:p.stages,transitions:p.transitions}));
export const pipelineCopyReview=z.strictObject({source:exactPipelineCopyGraph,newLabel:label,sourceFingerprint:fingerprint,operationId:id})
  .refine(v=>v.source.label!==v.newLabel);
export const pipelineCopyReceipt=z.strictObject({sourcePipelineId:id,sourceFingerprint:fingerprint,operationId:id,pipeline:exactPipelineCopyGraph});
export const pipelineCopyPrepare=z.strictObject({scope:pipelineCopyScope,label});
export const pipelineCopySelection=z.strictObject({scope:pipelineCopyScope,review:pipelineCopyReview});
export const pipelineCopyConfirm=z.strictObject({school:id,source:id,selection:ticket,confirmed:z.literal(true)});
export const pipelineCopyCheck=z.strictObject({school:id,source:id,selection:ticket});
export const pipelineCopyManualCheck=z.strictObject({scope:pipelineCopyScope,label,operation:id});
export type PipelineCopyScope=z.output<typeof pipelineCopyScope>;
export type PipelineCopyGraph=z.output<typeof exactPipelineCopyGraph>;
export type PipelineCopyReview=z.output<typeof pipelineCopyReview>;
export type PipelineCopyReceipt=z.output<typeof pipelineCopyReceipt>;
export type PipelineCopySelection=z.output<typeof pipelineCopySelection>;
export type PipelineCopyOutcome={kind:'recorded';receipt:PipelineCopyReceipt}|{kind:'uncertain'|'stale'|'unavailable'};
export function pipelineCopyPath(scope:PipelineCopyScope){
  const s=pipelineCopyScope.parse(scope);
  return '/api/v1/schools/'+s.school+'/admission-pipelines/'+s.source;
}
function field(value:string){
  const b=Buffer.from(value,'utf8'),n=Buffer.alloc(4);n.writeInt32BE(b.length);return Buffer.concat([n,b]);
}
function count(value:number){const b=Buffer.alloc(4);b.writeInt32BE(value);return b;}
function assertActor(actor:string){
  if(!actor||[...actor].some(c=>c==='\u0000'||(c.length===1&&/[\ud800-\udfff]/.test(c))))throw Error('Invalid authenticated actor');
}
// Java Instant.toString() uses a UTC clock and a fractional precision of
// zero or groups of 3, 6 or 9 digits. Never round PG microseconds to JS ms.
export function canonicalPipelineInstant(raw:string){
  const match=/^(\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2})(?:\.(\d{1,9}))?(Z|[+-]\d{2}:\d{2})$/.exec(raw);
  if(!match)throw Error('Invalid precise pipeline instant');
  const ms=Date.parse(match[1]+match[3]);if(!Number.isFinite(ms))throw Error('Invalid precise pipeline instant');
  let fraction=(match[2]??'').padEnd(9,'0');
  while(fraction.endsWith('000'))fraction=fraction.slice(0,-3);
  return new Date(ms).toISOString().slice(0,19)+(fraction?'.'+fraction:'')+'Z';
}
export function pipelineSourceFingerprint(actor:string,scope:PipelineCopyScope,source:PipelineCopyGraph){
  assertActor(actor);const s=pipelineCopyScope.parse(scope),p=exactPipelineCopyGraph.parse(source);
  if(p.id!==s.source)throw Error('Wrong pipeline source');
  const h=createHash('sha256');
  for(const f of ['eduverse-admission-pipeline-copy-source-v1',actor,s.school,p.id,p.label,canonicalPipelineInstant(p.createdAt)])h.update(field(f));
  h.update(count(p.stages.length));
  for(const row of p.stages){
    h.update(field(row.key)).update(field(row.label)).update(Buffer.from([row.entryPoint?1:0])).update(field(row.outcome));
  }
  h.update(count(p.transitions.length));
  for(const edge of p.transitions)h.update(field(edge.fromStage)).update(field(edge.toStage));
  return h.digest('hex');
}
function pipelineId(kind:string,actor:string,scope:PipelineCopyScope,a:string,b:string){
  assertActor(actor);const s=pipelineCopyScope.parse(scope),h=createHash('sha256');
  for(const f of [kind,actor,s.school,s.source,a,b])h.update(field(f));
  const d=h.digest();d[6]=(d[6]&15)|128;d[8]=(d[8]&63)|128;const hex=d.subarray(0,16).toString('hex');
  return [hex.slice(0,8),hex.slice(8,12),hex.slice(12,16),hex.slice(16,20),hex.slice(20)].join('-');
}
export function pipelineCopyOperation(actor:string,scope:PipelineCopyScope,fp:string,newLabel:string){
  return pipelineId('eduverse-admission-pipeline-copy-operation-v1',actor,scope,fingerprint.parse(fp),label.parse(newLabel));
}
export function pipelineCopyDestination(actor:string,scope:PipelineCopyScope,operation:string){
  return pipelineId('eduverse-admission-pipeline-copy-destination-v1',actor,scope,id.parse(operation),'');
}
const same=(a:unknown,b:unknown)=>JSON.stringify(a)===JSON.stringify(b);
export function samePipelineGraph(a:PipelineCopyGraph,b:PipelineCopyGraph){
  return a.id===b.id&&a.label===b.label&&canonicalPipelineInstant(a.createdAt)===canonicalPipelineInstant(b.createdAt)&&
    same(a.stages,b.stages)&&same(a.transitions,b.transitions);
}
export function verifyPipelineCopyReview(raw:unknown,scope:PipelineCopyScope,actor:string,expected:PipelineCopyGraph,target:string){
  const r=pipelineCopyReview.parse(raw),fp=pipelineSourceFingerprint(actor,scope,r.source);
  if(!samePipelineGraph(expected,r.source)||r.sourceFingerprint!==fp||r.newLabel!==target||
    r.operationId!==pipelineCopyOperation(actor,scope,fp,target))throw Error('Unverified exact pipeline copy review');
  return r;
}
export function samePipelineCopyReview(a:PipelineCopyReview,b:PipelineCopyReview){
  return samePipelineGraph(a.source,b.source)&&a.newLabel===b.newLabel&&a.operationId===b.operationId&&a.sourceFingerprint===b.sourceFingerprint;
}
export function verifyPipelineCopyReceipt(raw:unknown,scope:PipelineCopyScope,actor:string,review:PipelineCopyReview){
  const r=pipelineCopyReceipt.parse(raw);
  if(r.sourcePipelineId!==scope.source||r.sourceFingerprint!==review.sourceFingerprint||r.operationId!==review.operationId||
    r.pipeline.id!==pipelineCopyDestination(actor,scope,review.operationId)||r.pipeline.id===scope.source||r.pipeline.label!==review.newLabel||
    !same(r.pipeline.stages,review.source.stages)||!same(r.pipeline.transitions,review.source.transitions))throw Error('Unverified recorded immutable pipeline copy');
  return r;
}
export async function runPipelineCopy(selection:PipelineCopySelection,actor:string,readReview:()=>Promise<PipelineCopyReview>,
    readReceipt:()=>Promise<unknown|null>,post:()=>Promise<{status:number;body:unknown}>,authorized:()=>Promise<boolean>):Promise<PipelineCopyOutcome>{
  const {review,scope}=selection;
  try{
    if(!await authorized())return {kind:'unavailable'};
    const old=await readReceipt();
    if(old!==null){
      const receipt=verifyPipelineCopyReceipt(old,scope,actor,review);
      return await authorized()?{kind:'recorded',receipt}:{kind:'unavailable'};
    }
    if(!samePipelineCopyReview(review,await readReview()))return {kind:'stale'};
    if(!await authorized())return {kind:'unavailable'};
    let invalid=false;
    try{
      const result=await post();
      if(![200,201].includes(result.status))invalid=true;
      else try{verifyPipelineCopyReceipt(result.body,scope,actor,review);}catch{invalid=true;}
    }catch{/* uncertain response, only independent GET may establish the record */}
    const after=await readReceipt();
    if(after===null||invalid||!await authorized())return {kind:'uncertain'};
    return {kind:'recorded',receipt:verifyPipelineCopyReceipt(after,scope,actor,review)};
  }catch{return {kind:'uncertain'};}
}
