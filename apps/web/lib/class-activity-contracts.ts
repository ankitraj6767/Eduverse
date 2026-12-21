import { z } from 'zod';
import { classAgendaDay } from './class-agenda-contracts.ts';

export const ACTIVITY_READ = 'class_activities.read';
export const ACTIVITY_RECORD = 'class_activities.record';
export const activityCategory = z.enum(['ART','GROUP_PLAY','MOVEMENT','MUSIC','OUTDOOR_PLAY','STORY_TIME']);
export const activityLabels: Record<z.output<typeof activityCategory>, string> = {
  ART:'Art', GROUP_PLAY:'Group play', MOVEMENT:'Movement', MUSIC:'Music', OUTDOOR_PLAY:'Outdoor play', STORY_TIME:'Story time',
};
export const activityScope = z.strictObject({schoolId:z.uuid(),yearId:z.uuid(),classId:z.uuid()});
export const activityDay = classAgendaDay;
export const activityDayResult = z.strictObject({
  day:activityDay, timezone:z.string().min(1).max(64).regex(/^[A-Za-z][A-Za-z0-9_+-]*(?:\/[A-Za-z0-9_+-]+)*$/),
  categories:z.array(activityCategory).max(6).refine((rows)=>rows.every((key,i)=>i===0||rows[i-1]<key)),
});
export type ActivityScope = z.output<typeof activityScope>;
export function activityDateInRange(raw:unknown,start:string,end:string) {
  const day=activityDay.safeParse(raw);
  return day.success && start<=day.data && day.data<=end ? day.data : null;
}
export function activityPath(raw:ActivityScope,day?:string) {
  const {schoolId,yearId,classId}=activityScope.parse(raw);
  return '/workspace/'+schoolId+'/my-classes/activity-log?'+new URLSearchParams({year:yearId,class:classId,
    ...(day ? {date:activityDay.parse(day)} : {})});
}
