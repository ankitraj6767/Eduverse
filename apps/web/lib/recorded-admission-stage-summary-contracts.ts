import {z} from 'zod';
const id=z.string().length(36).regex(/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/).refine(v=>v!=='00000000-0000-0000-0000-000000000000');
export const stageSummaryScope=z.strictObject({schoolId:id,pipelineId:id});
export type StageSummaryScope=z.output<typeof stageSummaryScope>;
const count=z.number().int().min(0).max(10000);
const stage=z.strictObject({
 stageKey:z.string().min(1).max(24).regex(/^[a-z][a-z0-9-]{0,23}(?![\s\S])/u),
 stageLabel:z.string().min(1).max(100).refine(v=>v.trim().length>0&&!v.includes('\0')&&!Array.from(v).some(ch=>ch.length===1&&/[\uD800-\uDFFF]/.test(ch))),
 outcome:z.enum(['OPEN','ADMITTED','REJECTED','WITHDRAWN']),recordedCaseCount:count,
});
export const stageSummaryResult=z.strictObject({schoolId:id,pipelineId:id,recordedCaseCount:count,stages:z.array(stage).min(2).max(24)})
 .refine(v=>new Set(v.stages.map(s=>s.stageKey)).size===v.stages.length&&v.stages.reduce((sum,s)=>sum+s.recordedCaseCount,0)===v.recordedCaseCount);
export type StageSummaryResult=z.output<typeof stageSummaryResult>;
export function exactStageSummary(scope:StageSummaryScope,result:StageSummaryResult){
 return result.schoolId===scope.schoolId&&result.pipelineId===scope.pipelineId;
}
export function stageSummaryApiPath(raw:StageSummaryScope){
 const scope=stageSummaryScope.parse(raw);
 return '/api/v1/schools/'+scope.schoolId+'/admission-pipelines/'+scope.pipelineId+'/recorded-stage-summary';
}
export function stageSummaryPipelinePath(raw:StageSummaryScope){
 const scope=stageSummaryScope.parse(raw);
 return '/workspace/'+scope.schoolId+'/admissions/pipelines/'+scope.pipelineId;
}
