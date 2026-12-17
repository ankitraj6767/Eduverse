import {z} from 'zod';

export const STAFF_FOLLOWUPS_OWN='staff_followups.own';
export const FOLLOWUPS_PAGE=30;
export const followUpsSchool=z.uuid(),followUpId=z.uuid();
export const followUpsDate=z.iso.date().refine((value)=>value>='1900-01-01'&&value<='9999-12-31');
const timezone=z.string().min(1).max(64).regex(/^[A-Za-z][A-Za-z0-9_+-]*(?:\/[A-Za-z0-9_+-]+)*$/);
export const followUpKind=z.enum(['CHECK_SHARED_EQUIPMENT','PREPARE_SHARED_MATERIALS','REVIEW_ROOM_SETUP','REVIEW_SUPPLY_LEVEL','CHECK_RESOURCE_RETURN']);
export const followUpPriority=z.enum(['NORMAL','HIGH']);
export const followUpState=z.enum(['OPEN','COMPLETED','DISMISSED']);
export const followUpTerminal=z.enum(['COMPLETED','DISMISSED']);
export const followUpLabels:Record<z.output<typeof followUpKind>,string>={
  CHECK_SHARED_EQUIPMENT:'Check shared equipment',PREPARE_SHARED_MATERIALS:'Prepare shared materials',
  REVIEW_ROOM_SETUP:'Review room setup',REVIEW_SUPPLY_LEVEL:'Review supply level',CHECK_RESOURCE_RETURN:'Check resource return',
};
export const followUpPriorityLabels={NORMAL:'Normal',HIGH:'High'} as const;
export const followUpStateLabels={OPEN:'Open',COMPLETED:'Marked complete',DISMISSED:'Dismissed'} as const;
function plusDates(value:string,n:number){
  const date=new Date(value+'T00:00:00Z');
  if(!Number.isFinite(date.getTime()))return null;
  date.setUTCDate(date.getUTCDate()+n);
  return date.toISOString().slice(0,10);
}
export const followUpCapability=z.strictObject({schoolToday:followUpsDate,timezone,latestDueOn:followUpsDate})
  .refine(({schoolToday,latestDueOn})=>plusDates(schoolToday,90)===latestDueOn);
export const followUpRow=z.strictObject({id:followUpId,kind:followUpKind,priority:followUpPriority,dueOn:followUpsDate,timezone,
  state:followUpState,revision:z.union([z.literal(1),z.literal(2)]),
}).refine(({state,revision})=>revision===(state==='OPEN'?1:2));
export const followUpPage=z.array(followUpRow).max(FOLLOWUPS_PAGE+1);
export const followUpChoice=z.strictObject({kind:followUpKind,priority:followUpPriority,dueOn:followUpsDate});
export const followUpCreate=followUpChoice.extend({operationId:followUpId,expectedSchoolDay:followUpsDate,expectedTimezone:timezone});
export const followUpTransition=z.strictObject({expectedRevision:z.literal(1),state:followUpTerminal});
export const followUpReceipt=z.strictObject({id:followUpId,state:followUpTerminal,revision:z.literal(2)});
export const followUpCursor=z.strictObject({afterDueOn:followUpsDate,afterId:followUpId});
const followUpDueBasis=z.strictObject({schoolToday:followUpsDate,timezone});
const followUpListOrigin=z.strictObject({state:followUpState,after:followUpCursor.optional(),due:followUpDueBasis.optional()});
export const followUpSelection=z.discriminatedUnion('screen',[
  followUpListOrigin.extend({screen:z.literal('list')}),
  z.strictObject({screen:z.literal('new')}),
  z.strictObject({screen:z.literal('detail'),id:followUpId,fromList:followUpListOrigin.optional()}),
  z.strictObject({screen:z.literal('create-review'),operationId:followUpId,capability:followUpCapability}),
  z.strictObject({screen:z.literal('transition-review'),id:followUpId,change:followUpTransition}),
]);
export const followUpQuery=z.strictObject({selection:z.string().min(30).max(1700).optional()});
export type FollowUpListOrigin=z.output<typeof followUpListOrigin>;
export type FollowUpSelection=z.output<typeof followUpSelection>;
export type FollowUpChoice=z.output<typeof followUpChoice>;
export type FollowUpCapability=z.output<typeof followUpCapability>;
export type FollowUpRow=z.output<typeof followUpRow>;
export type FollowUpCreate=z.output<typeof followUpCreate>;
export type FollowUpTransition=z.output<typeof followUpTransition>;
export type FollowUpTerminal=z.output<typeof followUpTerminal>;
export type FollowUpState=z.output<typeof followUpState>;
export type FollowUpCursor=z.output<typeof followUpCursor>;

export function ownFollowUpsPath(school:string,selection?:string){
  const path='/workspace/'+followUpsSchool.parse(school)+'/my-operational-follow-ups';
  return selection?path+'?'+new URLSearchParams({selection}):path;
}
export function permittedFollowUpDueOn(value:string,capability:FollowUpCapability){
  return followUpsDate.safeParse(value).success&&value>=capability.schoolToday&&value<=capability.latestDueOn;
}
export function sameFollowUpClock(visible:FollowUpCapability,current:FollowUpCapability){
  return visible.schoolToday===current.schoolToday&&visible.timezone===current.timezone&&visible.latestDueOn===current.latestDueOn;
}
export function exactFollowUpPage(records:readonly FollowUpRow[],state:FollowUpState,after?:FollowUpCursor){
  let prev=after?after.afterDueOn+'|'+after.afterId:'';
  for(const row of records) {
    const key=row.dueOn+'|'+row.id;
    if(row.state!==state||key<=prev)return false;
    prev=key;
  }
  return new Set(records.map(({id})=>id)).size===records.length;
}

export function currentFollowUpListOrigin(origin:FollowUpListOrigin,capability:FollowUpCapability):FollowUpListOrigin|null{
  if(!origin.due)return origin;
  if(origin.state!=='OPEN'||(origin.after&&origin.after.afterDueOn>origin.due.schoolToday))return null;
  const due={schoolToday:capability.schoolToday,timezone:capability.timezone};
  if(origin.due.schoolToday===due.schoolToday&&origin.due.timezone===due.timezone)return origin;
  // A changed school date or timezone starts a new due view, never an old cursor.
  return {state:'OPEN',due};
}
export function selectFollowUpPage(rows:readonly FollowUpRow[],origin:FollowUpListOrigin){
  // Native exclusive cursor is in dueOn/id order. Once a future row is seen,
  // there are no more due rows; do not sign a Next link for a future sentinel.
  const cutoff=origin.due?.schoolToday;
  const visible=cutoff?rows.filter(row=>row.dueOn<=cutoff):rows;
  const items=visible.slice(0,FOLLOWUPS_PAGE);
  const tail=items.at(-1);
  const after=visible.length>FOLLOWUPS_PAGE&&tail?{afterDueOn:tail.dueOn,afterId:tail.id}:undefined;
  return {items,after};
}
