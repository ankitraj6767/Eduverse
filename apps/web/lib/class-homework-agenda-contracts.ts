import {z} from 'zod';
import {classAgendaDay,classAgendaRange,classAgendaScope,type ClassAgendaScope,type ClassAgendaRange} from './class-agenda-contracts.ts';
const id=z.uuid().refine(s=>s.length===36&&s===s.toLowerCase()&&s!=='00000000-0000-0000-0000-000000000000');
const zone=z.string().min(1).max(64).regex(/^[A-Za-z][A-Za-z0-9_+-]*(?:\/[A-Za-z0-9_+-]+)*$/).refine(s=>s.trim()===s);
const title=z.string().min(1).max(140).refine(s=>s.trim().length>0);
export const classHomeworkAgenda=z.strictObject({schoolId:id,yearId:id,classId:id,from:classAgendaDay,to:classAgendaDay,timezone:zone,
 items:z.array(z.strictObject({id,title,dueOn:classAgendaDay})).max(50),truncated:z.boolean()})
 .refine(s=>s.from<=s.to&&Date.parse(s.to)-Date.parse(s.from)<=30*86_400_000&&(!s.truncated||s.items.length===50)&&
   new Set(s.items.map(i=>i.id)).size===s.items.length&&s.items.every((i,n)=>i.dueOn>=s.from&&i.dueOn<=s.to&&
     (!n||s.items[n-1].dueOn<i.dueOn||s.items[n-1].dueOn===i.dueOn&&s.items[n-1].id<i.id)));
export type ClassHomeworkAgenda=z.output<typeof classHomeworkAgenda>;
export function mayReadHomeworkAgenda(grants:readonly string[]){
 return grants.includes('academics.read')&&['academics.assignments.read','academics.assignments.manage'].some(g=>grants.includes(g));
}
export function exactHomeworkAgenda(value:ClassHomeworkAgenda,scope:ClassAgendaScope,range:ClassAgendaRange,timezone?:string){
 return value.schoolId===scope.school&&value.yearId===scope.year&&value.classId===scope.cls&&value.from===range.from&&value.to===range.to&&
  (timezone===undefined||value.timezone===timezone);
}
export function homeworkAgendaPath(raw:ClassAgendaScope,rawRange:ClassAgendaRange){
 const s=classAgendaScope.parse(raw),r=classAgendaRange.parse(rawRange);
 if(![s.school,s.year,s.cls].every(v=>id.safeParse(v).success)||r.from>r.to||Date.parse(r.to)-Date.parse(r.from)>30*86_400_000)throw Error('Invalid exact homework agenda');
 return '/api/v1/schools/'+s.school+'/academic-years/'+s.year+'/classes/'+s.cls+'/agenda/homework?'+new URLSearchParams(r);
}
