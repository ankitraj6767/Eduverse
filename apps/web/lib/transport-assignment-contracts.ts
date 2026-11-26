import {z} from 'zod';
import {TRANSPORT_STOP_LIMIT,transportId,transportStop} from './transport-staff-contracts.ts';

export const TRANSPORT_ASSIGNMENT_MANAGE='transport.assignments.manage';
export const ASSIGNMENT_ROUTE_PAGE=20;
export const assignmentCapabilitySchema=z.object({canManage:z.boolean()});
export const transportEligibilitySchema=z.object({eligible:z.boolean()});
const time=z.string().regex(/^(?:[01]\d|2[0-3]):[0-5]\d$/);
const label=z.string().trim().min(1).max(120).regex(/^[^\p{Cc}]+$/u);
export const assignmentRouteSchema=z.object({id:transportId,code:z.string().regex(/^[A-Z0-9][A-Z0-9_-]{0,29}$/),label});
export const assignmentStopOptions=z.array(transportStop).max(TRANSPORT_STOP_LIMIT)
  .refine((rows)=>rows.every((row,i)=>row.position===i+1)&&new Set(rows.map(({id})=>id)).size===rows.length);
export const staffAssignmentSchema=z.object({id:transportId,routeId:transportId,stopId:transportId,routeLabel:label,stopLabel:label,
  pickup:time.nullable(),dropOff:time.nullable(),timezone:z.string().min(1).max(80).regex(/^[A-Za-z0-9_+.\/:-]+$/),
  assignedOn:z.iso.date(),active:z.boolean(),
}).refine(({pickup,dropOff})=>!!pickup||!!dropOff);
export const staffAssignmentQuery=z.strictObject({after:transportId.optional(),route:transportId.optional()});
export const assignmentSelection=z.strictObject({routeId:transportId,stopId:transportId});
export type AssignmentRoute=z.output<typeof assignmentRouteSchema>;
export type StaffAssignment=z.output<typeof staffAssignmentSchema>;
export type AssignmentSelection=z.output<typeof assignmentSelection>;

export function staffAssignmentPath(school:string,student:string,query?:z.output<typeof staffAssignmentQuery>){
  const path='/workspace/'+school+'/students/'+student+'/transport';
  const filters=new URLSearchParams({...(query?.after?{after:query.after}:{}),...(query?.route?{route:query.route}:{})});
  return filters.size?path+'?'+filters:path;
}
