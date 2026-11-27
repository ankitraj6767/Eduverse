import {z} from 'zod';

export const HOSTEL_ATTENDANCE_READ='hostel.attendance.read',HOSTEL_ATTENDANCE_MANAGE='hostel.attendance.manage';
export const HOSTEL_ATTENDANCE_GRANTS=[HOSTEL_ATTENDANCE_READ,HOSTEL_ATTENDANCE_MANAGE] as const;
export const HOSTEL_ATTENDANCE_PAGE=20,HOSTEL_ATTENDANCE_DAYS_BACK=30;
export const rollCallId=z.uuid().transform(value=>value.toLowerCase());
export const rollCallDay=z.iso.date().refine(value=>value>='1900-01-01');
const timezone=z.string().min(1).max(80).regex(/^[A-Za-z0-9_+./:-]+$/).refine(value=>{
  try{new Intl.DateTimeFormat('en',{timeZone:value});return true;}catch{return false;}
});
function earliestFor(day:string){
  const value=new Date(day+'T00:00:00Z');value.setUTCDate(value.getUTCDate()-HOSTEL_ATTENDANCE_DAYS_BACK);
  return value.toISOString().slice(0,10);
}
export const rollCallCapability=z.strictObject({canRead:z.boolean(),canManage:z.boolean(),schoolToday:rollCallDay,earliestDay:rollCallDay,timezone})
  .refine(value=>(value.canRead||value.canManage)&&rollCallDay.safeParse(value.schoolToday).success&&value.earliestDay===earliestFor(value.schoolToday));
export const roomRollCallScope=z.strictObject({school:rollCallId,building:rollCallId,room:rollCallId});
export const hostelMarkStatus=z.enum(['PRESENT','ABSENT']);
export const hostelRollCallStatus=z.enum(['UNMARKED','PRESENT','ABSENT','MARKED_ELSEWHERE']);
const bedCode=z.string().regex(/^[A-Z0-9][A-Z0-9_-]{0,31}$/);
export const hostelRollCallBed=z.strictObject({allocationId:rollCallId,bedCode,status:hostelRollCallStatus});
export const hostelAttendanceMark=z.strictObject({id:rollCallId,allocationId:rollCallId,bedCode,attendanceDay:rollCallDay,
  status:hostelMarkStatus,recordedAt:z.iso.datetime({offset:true})});
export const hostelAttendanceReceipt=z.strictObject({id:rollCallId,attendanceDay:rollCallDay});
export const hostelMarkInstruction=z.strictObject({status:hostelMarkStatus,operationId:rollCallId,expectedDay:rollCallDay});
export const roomRollCallQuery=z.strictObject({mode:z.literal('history').optional(),day:rollCallDay.optional(),
  after:rollCallId.optional()}).refine(value=>!value.day||value.mode==='history');
export type RoomRollCallScope=z.output<typeof roomRollCallScope>;
export type RollCallCapability=z.output<typeof rollCallCapability>;
export type HostelRollCallBed=z.output<typeof hostelRollCallBed>;
export type HostelMarkInstruction=z.output<typeof hostelMarkInstruction>;
export const HOSTEL_ATTENDANCE_LABELS={UNMARKED:'Not marked',PRESENT:'Present',ABSENT:'Absent',MARKED_ELSEWHERE:'Already marked on a prior allocation'} as const;
export function rollCallGrants(permissions:readonly string[],caps:RollCallCapability){
  return {canRead:permissions.includes(HOSTEL_ATTENDANCE_READ)&&caps.canRead,canManage:permissions.includes(HOSTEL_ATTENDANCE_MANAGE)&&caps.canManage};
}
export function allowedRollCallDay(day:string,caps:Pick<RollCallCapability,'earliestDay'|'schoolToday'>){
  return rollCallDay.safeParse(day).success&&day>=caps.earliestDay&&day<=caps.schoolToday;
}
export function roomRollCallPath(raw:RoomRollCallScope,filter?:z.input<typeof roomRollCallQuery>){
  const {school,building,room}=roomRollCallScope.parse(raw),{mode,day,after}=roomRollCallQuery.parse(filter??{});
  const base='/workspace/'+school+'/hostel-attendance/'+building+'/'+room;
  const query=new URLSearchParams({...(mode?{mode}:{}),...(day?{day}:{}),...(after?{after}:{})});
  return query.size?base+'?'+query:base;
}
export function exactUnmarkedBed(rows:HostelRollCallBed[],expected:Pick<HostelRollCallBed,'allocationId'|'bedCode'>){
  return rows.slice(0,HOSTEL_ATTENDANCE_PAGE).find(row=>row.allocationId===expected.allocationId&&row.bedCode===expected.bedCode&&row.status==='UNMARKED');
}
