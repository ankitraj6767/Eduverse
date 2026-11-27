import {z} from 'zod';
import {calendarDay} from './calendar-event-contracts.ts';
import {operationalChecklistSchool} from './operational-checklist-capability-contracts.ts';
import {operationalChecklistCode,operationalChecklistDay,operationalChecklistKind,operationalChecklistRevision,operationalChecklistTemplate}
  from './operational-checklist-day-contracts.ts';

export const checklistAdminTemplateScope=z.object({school:operationalChecklistSchool,kind:operationalChecklistKind});
export const checklistAdminDayScope=checklistAdminTemplateScope.extend({day:calendarDay});
const maxRevision=Number.MAX_SAFE_INTEGER-2;
const expected=z.number().int().min(0).max(maxRevision);
const nextable=z.number().int().min(1).max(maxRevision);
export const checklistAdminKnownRevision=z.string().max(16).regex(/^(0|[1-9]\d*)$/).transform(Number).pipe(expected);
export const checklistAdminCodes=z.array(operationalChecklistCode).min(1).max(12)
  .refine(codes=>new Set(codes).size===codes.length);
export const checklistAdminConfiguration=z.object({expectedRevision:expected,itemCodes:checklistAdminCodes});
export const checklistAdminRevision=z.object({expectedRevision:nextable});
export type ChecklistAdminTemplateScope=z.output<typeof checklistAdminTemplateScope>;
export type ChecklistAdminDayScope=z.output<typeof checklistAdminDayScope>;
export type ChecklistAdminConfiguration=z.output<typeof checklistAdminConfiguration>;
export type ChecklistAdminRevision=z.output<typeof checklistAdminRevision>;
export type ChecklistAdminViewDay=z.output<typeof operationalChecklistDay>;
export type ChecklistAdminViewTemplate=z.output<typeof operationalChecklistTemplate>;
export type ChecklistAdminKind=z.output<typeof operationalChecklistKind>;
export type ChecklistAdminCode=z.output<typeof operationalChecklistCode>;

export function checklistAdminPath(school:string,exact?:{kind:ChecklistAdminKind;day:string}){
  return '/workspace/'+operationalChecklistSchool.parse(school)+'/operational-checklist-admin'+
    (exact?'/'+operationalChecklistKind.parse(exact.kind)+'/'+calendarDay.parse(exact.day):'');
}
export function checklistDailyPath(school:string,exact:{kind:ChecklistAdminKind;day:string}){
  return '/workspace/'+operationalChecklistSchool.parse(school)+'/operational-checklists/'+operationalChecklistKind.parse(exact.kind)+'/'+calendarDay.parse(exact.day);
}
export function sameChecklistCodes(a:ChecklistAdminCode[],b:ChecklistAdminCode[]){
  return a.length===b.length&&a.every((code,i)=>code===b[i]);
}
export function sameChecklistTemplate(a:ChecklistAdminViewTemplate,b:ChecklistAdminViewTemplate){
  return a.id===b.id&&a.kind===b.kind&&a.revision===b.revision&&a.version===b.version&&a.state===b.state&&sameChecklistCodes(a.itemCodes,b.itemCodes);
}
export function sameChecklistDay(a:ChecklistAdminViewDay,b:ChecklistAdminViewDay){
  return a.id===b.id&&a.kind===b.kind&&a.day===b.day&&a.templateVersion===b.templateVersion&&a.state===b.state&&a.revision===b.revision&&
    a.items.length===b.items.length&&a.items.every((item,i)=>item.code===b.items[i].code&&item.checked===b.items[i].checked);
}
export function isClosableChecklistDay(day:ChecklistAdminViewDay,schoolToday:string){
  return day.day===schoolToday&&day.state==='OPEN'&&nextable.safeParse(day.revision).success&&
    operationalChecklistRevision.safeParse(day.templateVersion).success&&day.items.length>0&&day.items.every(row=>row.checked);
}
