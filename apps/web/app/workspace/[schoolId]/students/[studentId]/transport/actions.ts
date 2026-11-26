'use server';
import {revalidatePath} from 'next/cache';
import {headers} from 'next/headers';
import {ApiError} from '../../../../../../lib/api';
import {appOrigin} from '../../../../../../lib/auth';
import {assignmentRouteOptions,assignmentStops,createTransportAssignment,currentTransportAssignment,revokeTransportAssignment,transportStudentEligibility}
  from '../../../../../../lib/transport-assignment-api';
import {ASSIGNMENT_ROUTE_PAGE,assignmentSelection} from '../../../../../../lib/transport-assignment-contracts';
import {transportId} from '../../../../../../lib/transport-staff-contracts';
import {exactTransportStudent} from './access';

export type TransportAssignmentSave={kind:'idle'|'success'|'error'|'stale';message?:string};
const stale:TransportAssignmentSave={kind:'stale',message:'The student’s assignment, eligibility, or route changed. Reload and review before trying again.'};
const denied:TransportAssignmentSave={kind:'error',message:'You cannot change this exact student’s transport assignment.'};
const origin=async()=> (await headers()).get('origin')===appOrigin();
function failed(error:unknown):TransportAssignmentSave{
  if(error instanceof ApiError){
    if(error.status===401)return {kind:'error',message:'Sign in again before changing an assignment.'};
    if(error.status===403)return denied;
    if(error.status===400||error.status===404||error.status===409)return stale;
  }
  return {kind:'stale',message:'The change could not be confirmed. Reload the exact student’s assignment before trying again.'};
}
export async function assignStudentTransport(rawSchool:string,rawStudent:string,route:string,pathAfter:string|undefined,form:FormData):Promise<TransportAssignmentSave>{
  if(!await origin()||form.get('confirmed')!=='yes')return {kind:'error',message:'Confirm this exact student, published route and stop.'};
  const chosen=assignmentSelection.safeParse({routeId:route,stopId:form.get('stopId')});
  const after=transportId.optional().safeParse(pathAfter);
  if(!chosen.success||!after.success)return denied;
  const access=await exactTransportStudent(rawSchool,rawStudent);
  try {
    const {school,student,token}=access;
    const [eligibility,current]=await Promise.all([
      transportStudentEligibility(token,school.id,student.id),currentTransportAssignment(token,school.id,student.id),
    ]);
    if(!eligibility.eligible||current)return stale;
    const routes=await assignmentRouteOptions(token,school.id,after.data);
    const route=routes.slice(0,ASSIGNMENT_ROUTE_PAGE).find(({id})=>id===chosen.data.routeId);
    if(!route)return stale;
    const stops=await assignmentStops(token,school.id,route.id);
    const stop=stops.find(({id})=>id===chosen.data.stopId);
    if(!stop)return stale;
    const saved=await createTransportAssignment(token,school.id,student.id,chosen.data);
    if(saved.routeLabel!==route.label||saved.stopLabel!==stop.label||saved.pickup!==stop.pickup||saved.dropOff!==stop.dropOff)
      return {kind:'stale',message:'An assignment was recorded, but the displayed details changed. Reload to verify before making another change.'};
    revalidatePath(access.base);
    return {kind:'success',message:'Published route and exact stop assigned to this student. No notification was sent.'};
  }catch(error){return failed(error);}
}
export async function revokeStudentTransport(rawSchool:string,rawStudent:string,rawId:string,form:FormData):Promise<TransportAssignmentSave>{
  if(!await origin()||form.get('confirmed')!=='yes')return {kind:'error',message:'Confirm revocation of this exact assignment.'};
  const id=transportId.safeParse(rawId);
  if(!id.success)return denied;
  const access=await exactTransportStudent(rawSchool,rawStudent);
  try {
    const {school,student,token}=access;
    const current=await currentTransportAssignment(token,school.id,student.id);
    if(current&&current.id!==id.data)return stale;
    await revokeTransportAssignment(token,school.id,student.id,id.data);
    revalidatePath(access.base);
    return {kind:'success',message:'This exact assignment was revoked. No other assignment or route was changed.'};
  }catch(error){return failed(error);}
}
