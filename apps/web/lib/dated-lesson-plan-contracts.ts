import {z} from 'zod';

export const LESSON_READ='lesson_plans.read';
export const LESSON_DRAFT='lesson_plans.draft';
export const LESSON_ASSIGNED='lesson_plans.assigned';
export function canDiscoverLessonPlan(permissions:string[]) {
  return permissions.includes(LESSON_ASSIGNED)||(permissions.includes('academics.read')&&
    [LESSON_READ,LESSON_DRAFT].some((grant)=>permissions.includes(grant)));
}
export const lessonSchool=z.uuid();
export const lessonDate=z.iso.date().refine((date)=>date>='1900-01-01'&&date<='9999-12-31');
const timezone=z.string().min(1).max(64).regex(/^[A-Za-z][A-Za-z0-9_+-]*(?:\/[A-Za-z0-9_+-]+)*$/);
const hhmm=z.string().regex(/^(?:[01]\d|2[0-3]):[0-5]\d$/);
const label=z.string().min(1).max(160);
const revision=z.number().int().min(1).max(Number.MAX_SAFE_INTEGER);
export const lessonPeriod=z.strictObject({school:lessonSchool,year:z.uuid(),cls:z.uuid(),term:z.uuid(),period:z.uuid()});
export const lessonDatedScope=lessonPeriod.extend({lessonOn:lessonDate});
export const lessonPeriodChoice=lessonPeriod.extend({
  startsOn:lessonDate,endsOn:lessonDate,weekday:z.number().int().min(1).max(7),
}).refine(({startsOn,endsOn})=>startsOn<=endsOn);
export const lessonContext=z.strictObject({
  lessonOn:lessonDate,startsAt:hhmm,endsAt:hhmm,timezone,schoolToday:lessonDate,classLabel:label,subjectLabel:label,
  closed:z.boolean(),canDraft:z.boolean(),
}).refine((value)=>value.startsAt<value.endsAt&&(!value.closed||!value.canDraft));
export const lessonClock=z.strictObject({
  expectedRevision:z.number().int().min(0).max(Number.MAX_SAFE_INTEGER-1),expectedSchoolDay:lessonDate,expectedTimezone:timezone,
});

const invalidChars=/[\p{Cc}\p{Cf}\p{Zl}\p{Zp}\p{Cs}]/u;
const embeddedLinks=/<\/?\s*[\p{L}][^>]*>|<!--|(?:\b[a-z][a-z0-9+.-]*:\/\/|\b(?:mailto|tel|javascript|data):|\bwww\.|[\p{L}0-9._%+-]+@[\p{L}0-9.-]+|\b(?:[\p{L}0-9](?:[\p{L}0-9-]*[\p{L}0-9])?\.)+(?:[\p{L}]{2,24}|xn--[a-z0-9-]{1,59})\b)/iu;
const edgeSpaces=/^[ \u1680\u2000-\u2006\u2008-\u200A\u205F\u3000]+|[ \u1680\u2000-\u2006\u2008-\u200A\u205F\u3000]+$/gu;
const plain=z.string().max(1024).refine((text)=>!invalidChars.test(text))
  .transform((text)=>text.replace(edgeSpaces,'').normalize('NFC'))
  .refine((text)=>text.length>0&&[...text].length<=240&&!embeddedLinks.test(text),
    'Enter 1 to 240 plain-text characters without links, markup, or newlines.');
const planText={objective:plain,activities:z.array(plain).min(1).max(8),wrapUp:plain.nullable()};
export const lessonPlanInput=z.strictObject(planText);
export const lessonPlan=z.strictObject({snapshotId:z.uuid(),revision,lessonOn:lessonDate,plannedTimezone:timezone,...planText});
export const lessonReceipt=z.strictObject({snapshotId:z.uuid(),revision});
export const lessonSelection=z.discriminatedUnion('kind',[
  z.strictObject({kind:z.literal('period'),period:lessonPeriodChoice}),
  z.strictObject({kind:z.literal('review'),scope:lessonDatedScope,clock:lessonClock}),
]);
export const lessonDateQuery=z.strictObject({selection:z.string().min(30).max(2500),date:lessonDate.optional()});
export type LessonPeriodChoice=z.output<typeof lessonPeriodChoice>;
export type LessonDatedScope=z.output<typeof lessonDatedScope>;
export type LessonContext=z.output<typeof lessonContext>;
export type LessonClock=z.output<typeof lessonClock>;
export type LessonPlanInput=z.output<typeof lessonPlanInput>;
export type LessonSelection=z.output<typeof lessonSelection>;

export function dateIsInLessonPeriod(date:string,period:LessonPeriodChoice) {
  if(!lessonDate.safeParse(date).success||date<period.startsOn||date>period.endsOn)return false;
  const weekday=new Date(date+'T00:00:00Z').getUTCDay();
  return (weekday===0?7:weekday)===period.weekday;
}
export function lessonPlanPath(school:string,selection:string,date?:string) {
  return '/workspace/'+lessonSchool.parse(school)+'/timetable/lesson-plan?'+
    new URLSearchParams({selection,...(date?{date:lessonDate.parse(date)}:{})});
}
export function matchesLessonClock(review:LessonClock,current:LessonContext,observedRevision:number) {
  return current.canDraft&&!current.closed&&current.schoolToday===review.expectedSchoolDay&&current.timezone===review.expectedTimezone&&
    observedRevision===review.expectedRevision;
}
