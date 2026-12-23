import {z} from 'zod';
const id=z.string().length(36).regex(/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/).refine(s=>s!=='00000000-0000-0000-0000-000000000000');
const day=z.iso.date().refine(s=>s.length===10&&s>='0001-01-01');
export const summaryScope=z.strictObject({schoolId:id,yearId:id,classId:id});
export type SummaryScope=z.output<typeof summaryScope>;
export const summaryWindow=z.strictObject({from:day,to:day}).refine(w=>w.from<=w.to&&Date.parse(w.to)-Date.parse(w.from)<=30*86_400_000);
export type SummaryWindow=z.output<typeof summaryWindow>;
const count=z.number().int().min(0).max(Number.MAX_SAFE_INTEGER);
const row=z.strictObject({day,recordedCount:count.min(1),presentCount:count,absentCount:count,lateCount:count,excusedCount:count})
 .refine(r=>BigInt(r.recordedCount)===BigInt(r.presentCount)+BigInt(r.absentCount)+BigInt(r.lateCount)+BigInt(r.excusedCount));
export const recordedSummary=z.strictObject({...summaryScope.shape,from:day,to:day,days:z.array(row).max(31)})
 .refine(v=>summaryWindow.safeParse({from:v.from,to:v.to}).success&&v.days.every((r,i)=>r.day>=v.from&&r.day<=v.to&&(!i||v.days[i-1].day<r.day)));
export type RecordedSummary=z.output<typeof recordedSummary>;
export function exactRecordedSummary(scope:SummaryScope,window:SummaryWindow,value:RecordedSummary){
 return value.schoolId===scope.schoolId&&value.yearId===scope.yearId&&value.classId===scope.classId&&value.from===window.from&&value.to===window.to;
}
export function summaryTotals(value:RecordedSummary){
 const result={recordedCount:0n,presentCount:0n,absentCount:0n,lateCount:0n,excusedCount:0n};
 for(const row of value.days)for(const key of Object.keys(result) as (keyof typeof result)[])result[key]+=BigInt(row[key]);
 return result;
}
export function summaryPagePath(raw:SummaryScope){
 const s=summaryScope.parse(raw);return '/workspace/'+s.schoolId+'/attendance-summary/'+s.yearId+'/'+s.classId;
}
export function summaryApiPath(raw:SummaryScope,rawWindow:SummaryWindow){
 const s=summaryScope.parse(raw),w=summaryWindow.parse(rawWindow);
 return '/api/v1/schools/'+s.schoolId+'/academic-years/'+s.yearId+'/classes/'+s.classId+'/attendance-summary?'+new URLSearchParams(w);
}
