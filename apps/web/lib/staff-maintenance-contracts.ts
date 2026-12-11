import {z} from 'zod';

export const MAINTENANCE_READ='facilities.maintenance.read',MAINTENANCE_MANAGE='facilities.maintenance.manage';
export const MAINTENANCE_STAFF_GRANTS=[MAINTENANCE_READ,MAINTENANCE_MANAGE] as const;
export const MAINTENANCE_PAGE=20;
export const maintenanceId=z.uuid().transform(value=>value.toLowerCase());
export const maintenanceState=z.enum(['OPEN','TRIAGED','IN_PROGRESS','RESOLVED','DECLINED','CANCELLED']);
export const maintenanceTarget=z.enum(['TRIAGED','IN_PROGRESS','RESOLVED','DECLINED']);
export const maintenanceKind=z.enum(['LIGHTING','PLUMBING','HVAC','EQUIPMENT','FURNISHINGS','SURFACE','OTHER']);
export const MAINTENANCE_KIND_LABELS={LIGHTING:'Lighting',PLUMBING:'Plumbing',HVAC:'Heating and ventilation',EQUIPMENT:'Equipment',
  FURNISHINGS:'Furnishings',SURFACE:'Surfaces',OTHER:'Other physical issue'} as const;
export const MAINTENANCE_STATE_LABELS={OPEN:'Open',TRIAGED:'Triaged',IN_PROGRESS:'In progress',RESOLVED:'Resolved',DECLINED:'Declined',CANCELLED:'Cancelled'} as const;
const revision=z.number().int().min(0).max(3);
export const maintenanceReviewedRevision=z.string().regex(/^[0-3]$/).transform(Number).pipe(revision);
export const staffMaintenanceCapability=z.strictObject({canReport:z.boolean(),canRead:z.boolean(),canManage:z.boolean()});
export function maintenanceMatchesRevision(state:z.output<typeof maintenanceState>,revision:number){
  return state==='OPEN'?revision===0:state==='TRIAGED'||state==='CANCELLED'?revision===1:
    state==='IN_PROGRESS'?revision===2:state==='RESOLVED'?revision===3:revision===1||revision===2;
}
const receiptShape={id:maintenanceId,state:maintenanceState,revision};
export const staffMaintenanceReceipt=z.strictObject(receiptShape).refine(row=>maintenanceMatchesRevision(row.state,row.revision));
export const staffMaintenanceRequest=z.strictObject({...receiptShape,kind:maintenanceKind,
  summary:z.string().min(1).max(120).regex(/^[^\p{Cc}\u2028\u2029]+$/u),
  reportedAt:z.iso.datetime({offset:true}),changedAt:z.iso.datetime({offset:true}),
}).refine(row=>maintenanceMatchesRevision(row.state,row.revision));
export const staffMaintenanceScope=z.strictObject({school:maintenanceId,category:maintenanceId,facility:maintenanceId});
export const staffMaintenanceHomeQuery=z.strictObject({category:maintenanceId.optional(),facility:maintenanceId.optional()})
  .refine(input=>!!input.category===!!input.facility);
export const staffMaintenanceQueueQuery=z.strictObject({after:maintenanceId.optional(),view:z.literal('closed').optional()});
export const staffMaintenanceInput=z.strictObject({state:maintenanceTarget,expectedRevision:revision.max(2)});
export type MaintenanceState=z.output<typeof maintenanceState>;
export type MaintenanceTarget=z.output<typeof maintenanceTarget>;
export type StaffMaintenanceCapability=z.output<typeof staffMaintenanceCapability>;
export type StaffMaintenanceReceipt=z.output<typeof staffMaintenanceReceipt>;
export type StaffMaintenanceRequest=z.output<typeof staffMaintenanceRequest>;
export type StaffMaintenanceScope=z.output<typeof staffMaintenanceScope>;
export const maintenanceStaffGrants=(permissions:readonly string[],capability:StaffMaintenanceCapability)=>({
  canRead:capability.canRead&&permissions.includes(MAINTENANCE_READ),canManage:capability.canManage&&permissions.includes(MAINTENANCE_MANAGE),
});
export function isTerminalMaintenanceState(state:MaintenanceState){
  return state==='RESOLVED'||state==='DECLINED'||state==='CANCELLED';
}
export function nextMaintenanceStates(state:MaintenanceState):readonly MaintenanceTarget[]{
  return state==='OPEN'?['TRIAGED','DECLINED']:state==='TRIAGED'?['IN_PROGRESS','DECLINED']:state==='IN_PROGRESS'?['RESOLVED']:[];
}
export function sameMaintenanceReview(left:StaffMaintenanceRequest,right:StaffMaintenanceRequest){
  return left.id===right.id&&left.state===right.state&&left.revision===right.revision&&left.kind===right.kind&&left.summary===right.summary&&
    Date.parse(left.reportedAt)===Date.parse(right.reportedAt)&&Date.parse(left.changedAt)===Date.parse(right.changedAt);
}
export const staffMaintenanceHome=(school:string)=>'/workspace/'+maintenanceId.parse(school)+'/facility-maintenance';
export function staffMaintenancePath(raw:StaffMaintenanceScope,item?:string,after?:string){
  const {school,category,facility}=staffMaintenanceScope.parse(raw);
  if(item&&after)throw new Error('Exact maintenance request cannot carry a page cursor');
  return staffMaintenanceHome(school)+'/'+category+'/'+facility+(item?'/'+maintenanceId.parse(item):'')+
    (after?'?'+new URLSearchParams({after:maintenanceId.parse(after)}):'');
}

export function closedMaintenanceQueuePath(scope:StaffMaintenanceScope,after?:string){
  const base=staffMaintenancePath(scope,undefined,after);
  return base+(after?'&':'?')+'view=closed';
}

// A queue cursor locates an already-authorized list page; it is never a record lookup input.
export function maintenanceQueueReturnAfter(request:string,rawAfter:unknown){
  const after=maintenanceId.safeParse(rawAfter);
  return after.success&&after.data<maintenanceId.parse(request)?after.data:undefined;
}
export function exactMaintenanceReviewPath(scope:StaffMaintenanceScope,request:string,rawAfter?:unknown,closed=false){
  const base=staffMaintenancePath(scope,request);
  const after=maintenanceQueueReturnAfter(request,rawAfter);
  const query=new URLSearchParams({...(closed?{queueView:'closed'}:{}),...(after?{queueAfter:after}:{})});
  return query.size?base+'?'+query:base;
}
