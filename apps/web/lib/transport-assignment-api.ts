import 'server-only';
import {z} from 'zod';
import {ApiError,response} from './api';
import {readPrivateHostelTransferJson as readPrivateAssignmentJson} from './hostel-transfer-wire';
import {transportId} from './transport-staff-contracts';
import {
  ASSIGNMENT_ROUTE_PAGE,assignmentCapabilitySchema,assignmentRouteSchema,assignmentStopOptions,staffAssignmentSchema,
  transportEligibilitySchema,type AssignmentSelection,
} from './transport-assignment-contracts';

const base=(school:string)=>'/api/v1/schools/'+transportId.parse(school)+'/transport';
const learner=(school:string,student:string)=>base(school)+'/students/'+transportId.parse(student);
const assignment=(school:string,student:string)=>learner(school,student)+'/assignment';
export async function staffAssignmentCapability(token:string,school:string){
  return assignmentCapabilitySchema.parse(await(await response(base(school)+'/assignment-capabilities',token)).json());
}
export async function transportStudentEligibility(token:string,school:string,student:string){
  return transportEligibilitySchema.parse(await(await response(learner(school,student)+'/assignment-options',token)).json());
}
export async function assignmentRouteOptions(token:string,school:string,after?:string){
  const query=new URLSearchParams({limit:String(ASSIGNMENT_ROUTE_PAGE+1),...(after?{after:transportId.parse(after)}:{})});
  const rows=z.array(assignmentRouteSchema).max(ASSIGNMENT_ROUTE_PAGE+1)
    .parse(await(await response(base(school)+'/assignment-route-options?'+query,token)).json());
  if(rows.some((row,i)=>row.id<=(i?rows[i-1].id:after??'')))throw new Error('Unexpected published assignment route order');
  return rows;
}
export async function assignmentStops(token:string,school:string,route:string){
  return assignmentStopOptions.parse(await(await response(base(school)+'/assignment-route-options/'+transportId.parse(route)+'/stops',token)).json());
}
export async function currentTransportAssignment(token:string,school:string,student:string){
  try{
    const row=staffAssignmentSchema.parse(await(await response(assignment(school,student),token)).json());
    if(!row.active)throw new Error('Current assignment is not active');
    return row;
  }catch(error){
    if(error instanceof ApiError&&error.status===404)return null;
    throw error;
  }
}
export class UnverifiedCurrentTransportAssignment extends Error {
  constructor(){super('The exact current transport assignment could not be verified');}
}

// The rendered staff workflow requires a complete private snapshot. Leave the
// existing action adapter and its idempotent native replay behavior unchanged.
export async function readCurrentTransportAssignment(token:string,school:string,student:string){
  let reply:Response;
  try{
    reply=await response(assignment(school,student),token);
  }catch(error){
    if(error instanceof ApiError&&error.status===404)return null;
    throw error;
  }
  try{
    const row=staffAssignmentSchema.parse(await readPrivateAssignmentJson(reply,200,4096));
    if(row.active)return row;
  }catch{
    throw new UnverifiedCurrentTransportAssignment();
  }
  throw new UnverifiedCurrentTransportAssignment();
}
export async function createTransportAssignment(token:string,school:string,student:string,selection:AssignmentSelection){
  const result=await response(assignment(school,student),token,selection,'POST');
  const media=result.headers.get('content-type')?.split(';',1)[0]?.trim().toLowerCase();
  if(result.status!==201||result.headers.has('content-range')||media!=='application/json'){
    void result.body?.cancel().catch(()=>{});
    throw new Error('Exact assignment not confirmed');
  }
  const row=staffAssignmentSchema.parse(await result.json());
  if(!row.active||row.routeId!==selection.routeId||row.stopId!==selection.stopId)
    throw new Error('Exact assignment not confirmed');
  return row;
}
export async function revokeTransportAssignment(token:string,school:string,student:string,id:string){
  const result=await response(assignment(school,student)+'/'+transportId.parse(id)+'/revoke',token,undefined,'PUT');
  const row=staffAssignmentSchema.parse(await result.json());
  if(result.status!==200||row.active||row.id!==id)throw new Error('Exact assignment revoke not confirmed');
  return row;
}
