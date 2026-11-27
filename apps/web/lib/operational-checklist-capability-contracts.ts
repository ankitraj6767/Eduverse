import {z} from 'zod';
import {calendarDay} from './calendar-event-contracts.ts';

export const CHECKLIST_READ='operational_checklists.read';
export const CHECKLIST_CONFIGURE='operational_checklists.configure';
export const CHECKLIST_COMPLETE='operational_checklists.complete';
export const CHECKLIST_CLOSE='operational_checklists.close';
export const CHECKLIST_GRANTS=[CHECKLIST_READ,CHECKLIST_CONFIGURE,CHECKLIST_COMPLETE,CHECKLIST_CLOSE];
export const operationalChecklistSchool=z.uuid().transform(id=>id.toLowerCase());
export const operationalChecklistCapabilities=z.object({
  canRead:z.boolean(),canConfigure:z.boolean(),canComplete:z.boolean(),canClose:z.boolean(),schoolToday:calendarDay,
});
export type OperationalChecklistCapabilities=z.output<typeof operationalChecklistCapabilities>;
export function operationalChecklistGrants(permissions:string[],caps:OperationalChecklistCapabilities){
  return {canRead:caps.canRead&&permissions.includes(CHECKLIST_READ),canConfigure:caps.canConfigure&&permissions.includes(CHECKLIST_CONFIGURE),
    canComplete:caps.canComplete&&permissions.includes(CHECKLIST_COMPLETE),canClose:caps.canClose&&permissions.includes(CHECKLIST_CLOSE)};
}
export type OperationalChecklistGrants=ReturnType<typeof operationalChecklistGrants>;
