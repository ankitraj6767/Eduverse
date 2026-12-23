import {z} from 'zod';
const id=z.string().length(36).regex(/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/).refine(s=>s!=='00000000-0000-0000-0000-000000000000');
const day=z.iso.date().refine(s=>s.length===10&&s>='1900-01-01'&&s<='9999-12-31');
const clock=z.string().length(5).regex(/^([01][0-9]|2[0-3]):[0-5][0-9]$/);
export const teacherDayScope=z.strictObject({schoolId:id,yearId:id,classId:id,termId:id});
export type TeacherDayScope=z.output<typeof teacherDayScope>;
export const teacherDayQuery=z.strictObject({on:day});
const period=z.strictObject({id,subjectCode:z.string().min(1).max(24).regex(/^[A-Z0-9][A-Z0-9_-]{0,23}$/).refine(s=>!/[\r\n]/.test(s)),
 subjectLabel:z.string().min(1).max(120).refine(s=>s.trim().length>0),weekday:z.number().int().min(1).max(7),startsAt:clock,endsAt:clock
}).refine(p=>p.startsAt<p.endsAt);
export const teacherDayResult=z.strictObject({...teacherDayScope.shape,on:day,termStartsOn:day,termEndsOn:day,regularPeriods:z.array(period).max(500)})
 .refine(r=>{
  const weekday=new Date(r.on+'T00:00:00Z').getUTCDay()||7;
  const order=r.regularPeriods.map(p=>p.startsAt+p.endsAt+p.id);
  return r.termStartsOn<=r.on&&r.on<=r.termEndsOn&&new Set(r.regularPeriods.map(p=>p.id)).size===r.regularPeriods.length
   &&r.regularPeriods.every(p=>p.weekday===weekday)&&order.every((key,i)=>!i||order[i-1]<key);
 });
export type TeacherDayResult=z.output<typeof teacherDayResult>;
export function exactTeacherDay(scope:TeacherDayScope,on:string,result:TeacherDayResult,assignment:{startsOn:string;endsOn:string}){
 return result.schoolId===scope.schoolId&&result.yearId===scope.yearId&&result.classId===scope.classId&&result.termId===scope.termId&&result.on===on
  &&assignment.startsOn<=result.termStartsOn&&result.termEndsOn<=assignment.endsOn;
}
export function teacherDayPagePath(raw:TeacherDayScope){
 const s=teacherDayScope.parse(raw);return '/workspace/'+s.schoolId+'/my-regular-timetable/day/'+s.yearId+'/'+s.classId+'/'+s.termId;
}
export function teacherDayApiPath(raw:TeacherDayScope,rawDate:string){
 const s=teacherDayScope.parse(raw),{on}=teacherDayQuery.parse({on:rawDate});
 return '/api/v1/schools/'+s.schoolId+'/academic-years/'+s.yearId+'/classes/'+s.classId+'/terms/'+s.termId+'/my-regular-timetable/day?'+new URLSearchParams({on});
}
