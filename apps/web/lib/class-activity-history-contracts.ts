import {z} from 'zod';
import {activityCategory} from './class-activity-contracts.ts';

const id=z.string().length(36).regex(/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/).refine(s=>s!=='00000000-0000-0000-0000-000000000000');
const day=z.iso.date().refine(s=>s.length===10&&s>='1900-01-01'&&s<='9999-12-31');
export const historyScope=z.strictObject({schoolId:id,yearId:id,classId:id});
export type HistoryScope=z.output<typeof historyScope>;
export const historyWindow=z.strictObject({from:day,to:day}).refine(w=>w.from<=w.to&&Date.parse(w.to)-Date.parse(w.from)<=30*86_400_000);
export type HistoryWindow=z.output<typeof historyWindow>;
const recordedDay=z.strictObject({day,categories:z.array(activityCategory).min(1).max(6).refine(rows=>rows.every((key,i)=>!i||rows[i-1]<key))});
export const recordedActivityHistory=z.strictObject({...historyScope.shape,...historyWindow.shape,
 timezone:z.string().min(1).max(64).regex(/^[A-Za-z][A-Za-z0-9_+-]*(?:\/[A-Za-z0-9_+-]+)*$/).refine(s=>!/[\r\n]/.test(s)),
 days:z.array(recordedDay).max(31)
}).refine(v=>historyWindow.safeParse({from:v.from,to:v.to}).success&&v.days.every((r,i)=>r.day>=v.from&&r.day<=v.to&&(!i||v.days[i-1].day<r.day)));
export type RecordedActivityHistory=z.output<typeof recordedActivityHistory>;
export function exactHistory(scope:HistoryScope,window:HistoryWindow,value:RecordedActivityHistory){
 return value.schoolId===scope.schoolId&&value.yearId===scope.yearId&&value.classId===scope.classId&&value.from===window.from&&value.to===window.to;
}
export function historyPagePath(raw:HistoryScope){
 const s=historyScope.parse(raw);return '/workspace/'+s.schoolId+'/my-classes/activity-history/'+s.yearId+'/'+s.classId;
}
export function historyApiPath(raw:HistoryScope,rawWindow:HistoryWindow){
 const s=historyScope.parse(raw),w=historyWindow.parse(rawWindow);
 return '/api/v1/schools/'+s.schoolId+'/academic-years/'+s.yearId+'/classes/'+s.classId+'/activity-history?'+new URLSearchParams(w);
}
