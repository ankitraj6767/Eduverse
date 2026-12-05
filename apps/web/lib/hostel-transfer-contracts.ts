import {z} from 'zod';
import {schoolIdSchema} from './contracts.ts';
import {staffHostelAllocationPath,matchesHostelBed,type HostelAvailableBed,type HostelStaffAllocation} from './hostel-allocation-staff-contracts.ts';

export const hostelTransferQuery=z.strictObject({source:schoolIdSchema,after:schoolIdSchema.optional(),bed:schoolIdSchema.optional()});
export type HostelTransferQuery=z.output<typeof hostelTransferQuery>;

export const differentHostelRoom=(source:HostelStaffAllocation,destination:HostelAvailableBed)=>
  source.bedId!==destination.bedId&&(source.buildingId!==destination.buildingId||source.roomId!==destination.roomId);
export const sameActiveHostelAllocation=(left:HostelStaffAllocation,right:HostelStaffAllocation)=>
  left.active&&right.active&&left.id===right.id&&left.allocatedOn===right.allocatedOn&&matchesHostelBed(left,right);

export function hostelTransferPath(school:string,student:string,selection:HostelTransferQuery){
  const {source,after,bed}=hostelTransferQuery.parse(selection);
  return staffHostelAllocationPath(school,student)+'/transfer?'+new URLSearchParams({source,...(after?{after}:{}),...(bed?{bed}:{})});
}

export const hostelTransferCheckQuery=z.strictObject({
  source:schoolIdSchema,buildingId:schoolIdSchema,roomId:schoolIdSchema,bedId:schoolIdSchema,
});
export type HostelTransferCheckQuery=z.output<typeof hostelTransferCheckQuery>;
export function hostelTransferCheckPath(school:string,student:string,selection:HostelTransferCheckQuery){
  const query=hostelTransferCheckQuery.parse(selection);
  return staffHostelAllocationPath(school,student)+'/transfer/check?'+new URLSearchParams(query);
}
export function observedHostelTransferSource(selection:HostelTransferCheckQuery,current:HostelStaffAllocation|null){
  if(!current?.active)return 'unknown';
  if(current.id===selection.source)return 'source';
  return current.buildingId===selection.buildingId&&current.roomId===selection.roomId&&current.bedId===selection.bedId
    ?'destination':'different';
}
