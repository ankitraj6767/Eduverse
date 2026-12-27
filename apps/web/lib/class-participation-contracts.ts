import {z} from 'zod';
import {activityScope,activityDay,activityCategory} from './class-activity-contracts.ts';
import {cursorSchema} from './contracts.ts';

export const PARTICIPATION_READ='class_activity_participation.read';
export function canReadParticipation(permissions:readonly string[]){
  return ['students.read','class_activities.read',PARTICIPATION_READ].every(p=>permissions.includes(p));
}
export const participationScope=z.strictObject({...activityScope.shape,day:activityDay,category:activityCategory});
export type ParticipationScope=z.output<typeof participationScope>;
export const participationQuery=z.strictObject({
  year:z.uuid(),class:z.uuid(),date:activityDay,category:activityCategory,
  after:cursorSchema.optional(),selection:z.string().min(1).max(1800).optional(),
});
export const participationStudent=z.strictObject({
  id:z.uuid(),studentNumber:cursorSchema.min(1),displayName:z.string().min(1).max(160),
});
export type ParticipationStudent=z.output<typeof participationStudent>;
export const rosterPageSize=24;
export function verifiedParticipationRoster(raw:unknown,after:string){
  const cursor=cursorSchema.parse(after);
  const rows=z.array(participationStudent).max(rosterPageSize+1).parse(raw);
  if(new Set(rows.map(v=>v.id.toLowerCase())).size!==rows.length||
    !rows.every((v,i)=>v.studentNumber>(rows[i-1]?.studentNumber??cursor)))throw new Error('Unverified participation roster');
  return rows;
}
export function schoolToday(timezone:string,now=new Date()){
  try{
    const parts=new Intl.DateTimeFormat('en',{timeZone:timezone,year:'numeric',month:'2-digit',day:'2-digit'}).formatToParts(now);
    const day=['year','month','day'].map(k=>parts.find(p=>p.type===k)?.value).join('-');
    return activityDay.parse(day);
  }catch{return null;}
}
export function participationPath(raw:ParticipationScope,after='',selection?:string){
  const s=participationScope.parse(raw);
  return '/workspace/'+s.schoolId+'/my-classes/activity-log/participation?'+new URLSearchParams({
    year:s.yearId,class:s.classId,date:s.day,category:s.category,
    ...(after?{after:cursorSchema.parse(after)}:{}),...(selection?{selection}:{}),
  });
}

export const PARTICIPATION_RECORD='class_activity_participation.record';
export function canRecordParticipation(permissions:readonly string[]){return canReadParticipation(permissions)&&permissions.includes(PARTICIPATION_RECORD);}
