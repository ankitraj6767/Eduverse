import {z} from 'zod';
import {schoolIdSchema} from './contracts.ts';

export const HOSTEL_ALLOCATE='hostel.allocations.manage',HOSTEL_BED_PAGE=20;
const label=z.string().min(1).max(120).regex(/^[^\p{Cc}]+$/u);
export const hostelAllocationCapability=z.strictObject({canManage:z.boolean()});
export const hostelAllocationEligibility=z.strictObject({eligible:z.boolean()});
export const hostelBedSelection=z.strictObject({buildingId:schoolIdSchema,roomId:schoolIdSchema,bedId:schoolIdSchema});
export const hostelAvailableBed=z.strictObject({...hostelBedSelection.shape,buildingLabel:label,roomLabel:label,
  bedCode:z.string().regex(/^[A-Z0-9][A-Z0-9_-]{0,31}$/)});
export const hostelStaffAllocation=z.strictObject({...hostelAvailableBed.shape,id:schoolIdSchema,
  allocatedOn:z.iso.date(),releasedOn:z.iso.date().nullable(),active:z.boolean(),
}).refine(row=>row.active?row.releasedOn===null:row.releasedOn!==null&&row.releasedOn>=row.allocatedOn);
export const hostelStaffAllocationQuery=z.strictObject({after:schoolIdSchema.optional(),bed:schoolIdSchema.optional()});
export const hostelReviewedStudent=z.strictObject({displayName:z.string().min(1).max(160),
  studentNumber:z.string().min(1).max(40),revision:z.number().int().nonnegative().max(Number.MAX_SAFE_INTEGER)});
export type HostelAvailableBed=z.output<typeof hostelAvailableBed>;
export type HostelStaffAllocation=z.output<typeof hostelStaffAllocation>;
export type HostelBedSelection=z.output<typeof hostelBedSelection>;
export type HostelReviewedStudent=z.output<typeof hostelReviewedStudent>;
export const matchesHostelBed=(left:HostelAvailableBed,right:HostelAvailableBed)=>
  left.buildingId===right.buildingId&&left.roomId===right.roomId&&left.bedId===right.bedId&&
  left.buildingLabel===right.buildingLabel&&left.roomLabel===right.roomLabel&&left.bedCode===right.bedCode;
export const matchesReviewedStudent=(left:HostelReviewedStudent,right:HostelReviewedStudent)=>
  left.displayName===right.displayName&&left.studentNumber===right.studentNumber&&left.revision===right.revision;
export function staffHostelAllocationPath(school:string,student:string,raw?:z.input<typeof hostelStaffAllocationQuery>){
  const path='/workspace/'+schoolIdSchema.parse(school)+'/students/'+schoolIdSchema.parse(student)+'/hostel';
  const query=hostelStaffAllocationQuery.parse(raw??{});
  const params=new URLSearchParams({...(query.after?{after:query.after}:{}),...(query.bed?{bed:query.bed}:{})});
  return params.size?path+'?'+params:path;
}

export const hostelAllocationCheckQuery=z.discriminatedUnion('operation',[
  z.strictObject({operation:z.literal('allocate'),...hostelBedSelection.shape}),
  z.strictObject({operation:z.literal('release'),allocationId:schoolIdSchema}),
]);
export type HostelAllocationCheck=z.output<typeof hostelAllocationCheckQuery>;
export function hostelAllocationCheckPath(school:string,student:string,selection:HostelAllocationCheck){
  const query=hostelAllocationCheckQuery.parse(selection);
  return staffHostelAllocationPath(school,student)+'/allocation-check?'+new URLSearchParams(query);
}
export function currentHostelAllocationState(selection:HostelAllocationCheck,current:HostelStaffAllocation|null){
  if(!current)return 'none';
  if(selection.operation==='release')return current.id===selection.allocationId?'reviewed-active':'different-active';
  return current.buildingId===selection.buildingId&&current.roomId===selection.roomId&&current.bedId===selection.bedId
    ?'reviewed-bed-active':'different-active';
}
