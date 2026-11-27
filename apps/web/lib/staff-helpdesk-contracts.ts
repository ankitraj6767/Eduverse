import {z} from 'zod';

export const HELPDESK_READ='helpdesk.queue.read',HELPDESK_MANAGE='helpdesk.queue.manage',HELPDESK_CONFIGURE='helpdesk.categories.manage',HELPDESK_PAGE=20;
export const HELPDESK_GRANTS=[HELPDESK_READ,HELPDESK_MANAGE,HELPDESK_CONFIGURE] as const;
export const staffHelpdeskId=z.uuid().transform(value=>value.toLowerCase());
const nonnegativeRevision=z.number().int().nonnegative().max(Number.MAX_SAFE_INTEGER);
export const helpdeskRevision=z.string().regex(/^(0|[1-9]\d{0,15})$/).transform(Number).pipe(nonnegativeRevision.max(Number.MAX_SAFE_INTEGER-1));
const plain=(max:number,multiline=false)=>z.string().max(max)
  .transform(value=>multiline?value.replace(/\r\n/g,'\n'):value)
  .refine(value=>!(multiline?/[\u0000-\u0008\u000b-\u001f\u007f-\u009f]/u:/\p{Cc}/u).test(value))
  .transform(value=>value.trim()).pipe(z.string().min(1));
const categoryCode=z.string().regex(/^[A-Z0-9][A-Z0-9_-]{0,31}$/);
const editableCode=z.string().max(32).trim().regex(/^[A-Za-z0-9][A-Za-z0-9_-]{0,31}$/).transform(value=>value.toUpperCase());
const instant=z.iso.datetime({offset:true});
export const staffHelpdeskCaps=z.strictObject({canRead:z.boolean(),canManage:z.boolean(),canConfigure:z.boolean()});
export const helpdeskState=z.enum(['OPEN','IN_PROGRESS','RESOLVED','CANCELLED']);
export const HELPDESK_LABELS={OPEN:'Open',IN_PROGRESS:'In progress',RESOLVED:'Resolved',CANCELLED:'Cancelled'} as const;
export const staffHelpdeskCategory=z.strictObject({id:staffHelpdeskId,code:categoryCode,label:plain(120),enabled:z.boolean(),revision:nonnegativeRevision});
export const helpdeskReceipt=z.strictObject({id:staffHelpdeskId,state:helpdeskState,revision:nonnegativeRevision,assignedToMe:z.boolean()});
export const staffHelpdeskTicket=z.strictObject({...helpdeskReceipt.shape,categoryId:staffHelpdeskId,categoryLabel:plain(120),title:plain(160),
  body:plain(5000,true),resolution:plain(2400,true).nullable(),createdAt:instant,closedAt:instant.nullable(),
}).refine(row=>(row.state==='RESOLVED')===(row.resolution!==null)&&(row.state==='RESOLVED'||row.state==='CANCELLED')===(row.closedAt!==null));
export const newStaffCategory=z.strictObject({code:editableCode,label:plain(120)});
export const saveStaffCategory=z.strictObject({label:plain(120),enabled:z.enum(['enabled','disabled']).transform(value=>value==='enabled'),
  expectedRevision:helpdeskRevision});
export const staffHelpdeskResolution=plain(2400,true);
export const helpdeskOperation=z.enum(['claim','resolution']);
export const categoryQuery=z.strictObject({after:staffHelpdeskId.optional()});
export const helpdeskQueueQuery=z.strictObject({state:z.union([helpdeskState,z.literal('')]).optional(),after:staffHelpdeskId.optional()})
  .transform(({state,after})=>({...state?{state}:{},...after?{after}:{}}));
export type StaffHelpdeskCategory=z.output<typeof staffHelpdeskCategory>;
export type StaffHelpdeskTicket=z.output<typeof staffHelpdeskTicket>;
export type HelpdeskReceipt=z.output<typeof helpdeskReceipt>;
export type HelpdeskCaps=z.output<typeof staffHelpdeskCaps>;
export type HelpdeskOperation=z.output<typeof helpdeskOperation>;
export type HelpdeskQueueFilter=z.output<typeof helpdeskQueueQuery>;
export function helpdeskGrants(caps:HelpdeskCaps,permissions:readonly string[]):HelpdeskCaps{
  return {canRead:caps.canRead&&permissions.includes(HELPDESK_READ),canManage:caps.canManage&&permissions.includes(HELPDESK_MANAGE),
    canConfigure:caps.canConfigure&&permissions.includes(HELPDESK_CONFIGURE)};
}
export function staffHelpdeskPath(school:string,section?:'categories'|'queue',ticket?:string,filter?:HelpdeskQueueFilter){
  if(ticket&&(section!=='queue'||filter))throw new Error('Exact helpdesk path must not have filters');
  const path='/workspace/'+staffHelpdeskId.parse(school)+'/helpdesk'+(section?'/'+section:'')+(ticket?'/'+staffHelpdeskId.parse(ticket):'');
  const checked=helpdeskQueueQuery.parse(filter??{});
  if(checked.state&&section!=='queue')throw new Error('State filter belongs to helpdesk queue');
  const query=new URLSearchParams({...(checked.state?{state:checked.state}:{}),...(checked.after?{after:checked.after}:{})});
  return query.size?path+'?'+query:path;
}
export function allowedHelpdeskOperation(ticket:Pick<HelpdeskReceipt,'state'|'revision'|'assignedToMe'>){
  if(ticket.revision>=Number.MAX_SAFE_INTEGER)return null;
  return ticket.state==='OPEN'?'claim':ticket.state==='IN_PROGRESS'&&ticket.assignedToMe?'resolution':null;
}
