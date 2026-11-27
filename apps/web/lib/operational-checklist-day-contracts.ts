import {z} from 'zod';

export const operationalChecklistKind=z.enum(['OPENING','CLOSING','FACILITY_READINESS','SUPPLIES_REVIEW']);
export const operationalChecklistCode=z.enum(['SHARED_AREAS_READY','CLASSROOM_LAYOUT_READY','LEARNING_SUPPLIES_READY','EQUIPMENT_STORED',
  'SUPPLY_COUNT_REVIEWED','PRINT_MATERIALS_READY','ROOM_BOOKINGS_REVIEWED','MATERIALS_RETURNED','LOST_PROPERTY_STORED',
  'WORKSPACE_TIDIED','SHARED_RESOURCES_RESET','NEXT_DAY_SETUP_READY']);
export type OperationalChecklistKind=z.output<typeof operationalChecklistKind>;
export type OperationalChecklistCode=z.output<typeof operationalChecklistCode>;

export const checklistKindLabels:Record<OperationalChecklistKind,string>={
  OPENING:'Opening',CLOSING:'Closing',FACILITY_READINESS:'Facility readiness',SUPPLIES_REVIEW:'Supplies review',
};
export const checklistCodeLabels:Record<OperationalChecklistCode,string>={
  SHARED_AREAS_READY:'Shared areas ready',CLASSROOM_LAYOUT_READY:'Classroom layout ready',
  LEARNING_SUPPLIES_READY:'Learning supplies ready',EQUIPMENT_STORED:'Equipment stored',SUPPLY_COUNT_REVIEWED:'Supply count reviewed',
  PRINT_MATERIALS_READY:'Print materials ready',ROOM_BOOKINGS_REVIEWED:'Room bookings reviewed',MATERIALS_RETURNED:'Materials returned',
  LOST_PROPERTY_STORED:'Lost property stored',WORKSPACE_TIDIED:'Workspace tidied',SHARED_RESOURCES_RESET:'Shared resources reset',
  NEXT_DAY_SETUP_READY:'Next day setup ready',
};

export const operationalChecklistRevision=z.number().int().min(1).max(Number.MAX_SAFE_INTEGER-1);
export const operationalChecklistDate=z.iso.date();
const unique=(values:readonly string[])=>new Set(values).size===values.length;
export const operationalChecklistCodes=z.array(operationalChecklistCode).min(1).max(12).refine(unique);
export const operationalChecklistTemplate=z.strictObject({
  id:z.uuid(),kind:operationalChecklistKind,revision:operationalChecklistRevision,version:operationalChecklistRevision,
  state:z.enum(['ACTIVE','RETIRED']),itemCodes:operationalChecklistCodes,
});
export const operationalChecklistTemplates=z.array(operationalChecklistTemplate).max(4)
  .refine((rows)=>unique(rows.map(({kind})=>kind))&&unique(rows.map(({id})=>id)));
export const operationalChecklistDay=z.strictObject({
  id:z.uuid(),kind:operationalChecklistKind,day:operationalChecklistDate,templateVersion:operationalChecklistRevision,
  state:z.enum(['OPEN','CLOSED']),revision:operationalChecklistRevision,
  items:z.array(z.strictObject({code:operationalChecklistCode,checked:z.boolean()})).min(1).max(12)
    .refine((items)=>unique(items.map(({code})=>code))),
}).refine((day)=>day.state!=='CLOSED'||day.items.every(({checked})=>checked));
export const operationalChecklistReceipt=z.strictObject({
  id:z.uuid(),revision:operationalChecklistRevision,state:z.enum(['ACTIVE','RETIRED','OPEN','CLOSED']),
});
export const operationalChecklistPath=z.strictObject({school:z.uuid(),kind:operationalChecklistKind,day:operationalChecklistDate});
export const operationalChecklistDayChoice=operationalChecklistPath.omit({school:true});
export const operationalChecklistState=z.enum(['CHECKED','UNCHECKED']);
export const checklistDaySelection=z.discriminatedUnion('operation',[
  z.strictObject({operation:z.literal('start'),revision:operationalChecklistRevision}),
  z.strictObject({operation:z.literal('item'),id:z.uuid(),code:operationalChecklistCode,
    state:operationalChecklistState,revision:operationalChecklistRevision}),
]);
export type OperationalChecklistDay=z.output<typeof operationalChecklistDay>;
export type OperationalChecklistTemplate=z.output<typeof operationalChecklistTemplate>;
export type OperationalChecklistState=z.output<typeof operationalChecklistState>;
export type OperationalChecklistPath=z.output<typeof operationalChecklistPath>;
export type ChecklistDaySelection=z.output<typeof checklistDaySelection>;

export function checklistRoot(school:string) {
  return '/workspace/'+operationalChecklistPath.shape.school.parse(school)+'/operational-checklists';
}
export function checklistDayPath(school:string,kind:OperationalChecklistKind,day:string) {
  const valid=operationalChecklistPath.parse({school,kind,day});
  return checklistRoot(valid.school)+'/'+valid.kind+'/'+valid.day;
}
