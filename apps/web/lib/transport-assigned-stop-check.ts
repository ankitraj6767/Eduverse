import 'server-only';

import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {response} from './api';
import {readPrivateHostelTransferJson as readCompletePrivateJson} from './hostel-transfer-wire';
import {STUDENT_READ} from './student-record-contracts';
import {TRANSPORT_ASSIGNMENT_MANAGE,staffAssignmentPath,staffAssignmentQuery,type StaffAssignment} from './transport-assignment-contracts';
import {TRANSPORT_ROUTE_MANAGE,TRANSPORT_ROUTE_READ,transportCapability,transportDetail,transportId} from './transport-staff-contracts';

const scopeSchema=z.strictObject({
  school:transportId,student:transportId,assignment:transportId,route:transportId,stop:transportId,origin:staffAssignmentQuery,
});
type StopScope=z.output<typeof scopeSchema>;
const ticket=z.string().min(30).max(1600);
export const assignedStopCheckQuery=z.strictObject({selection:ticket});
const claims=z.object({binding:z.string().regex(/^[0-9a-f]{64}$/),scope:scopeSchema});
const issuer='eduverse-web',audience='eduverse-exact-assigned-published-stop-v1',ttl='8m';
const hash=(token:string)=>createHash('sha256').update(token).digest('hex');
const base=(school:string)=>'/api/v1/schools/'+school+'/transport';

export function canCheckAssignedPublishedStop(grants:readonly string[]){
  return grants.includes(STUDENT_READ)&&grants.includes(TRANSPORT_ASSIGNMENT_MANAGE)&&
    [TRANSPORT_ROUTE_READ,TRANSPORT_ROUTE_MANAGE].some(grant=>grants.includes(grant));
}
export function assignedStopCheckPath(school:string,student:string,selection:string){
  return staffAssignmentPath(school,student)+'/check-stop?'+new URLSearchParams({selection:ticket.parse(selection)});
}
export async function sealAssignedStopCheck(key:Uint8Array,token:string,scope:StopScope){
  return new EncryptJWT(claims.parse({binding:hash(token),scope})).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime(ttl).encrypt(key);
}
export async function openAssignedStopCheck(key:Uint8Array,token:string,school:string,student:string,selection:string){
  try{
    const {payload}=await jwtDecrypt(ticket.parse(selection),key,{issuer,audience,keyManagementAlgorithms:['dir'],
      contentEncryptionAlgorithms:['A256GCM'],requiredClaims:['iat','exp'],maxTokenAge:ttl});
    const decoded=claims.parse(payload);
    return decoded.binding===hash(token)&&decoded.scope.school===school&&decoded.scope.student===student?decoded.scope:null;
  }catch{return null;}
}
export function stillExactAssignedStop(row:StaffAssignment|null,scope:StopScope):row is StaffAssignment{
  return row!==null&&row.active&&row.id===scope.assignment&&row.routeId===scope.route&&row.stopId===scope.stop;
}

export class UnverifiedAssignedStopPlan extends Error {}
async function complete<T>(path:string,token:string,schema:z.ZodType<T>,limit:number):Promise<T>{
  const reply=await response(path,token);
  try{return schema.parse(await readCompletePrivateJson(reply,200,limit));}
  catch{throw new UnverifiedAssignedStopPlan();}
}
export async function readOrdinaryAssignedStopAccess(token:string,school:string,grants:readonly string[]){
  if(!canCheckAssignedPublishedStop(grants))return null;
  const caps=await complete(base(school)+'/route-capabilities',token,transportCapability,1024);
  return caps.canRead&&caps.canManage===grants.includes(TRANSPORT_ROUTE_MANAGE)?caps:null;
}
export async function readExactAssignedStopPlan(token:string,scope:StopScope,known:StaffAssignment){
  const detail=await complete(base(scope.school)+'/routes/'+scope.route,token,transportDetail,64*1024);
  const stop=detail.stops.find(row=>row.id===scope.stop);
  if(detail.route.id!==scope.route||detail.route.state!=='PUBLISHED'||detail.route.label!==known.routeLabel||
    !stop||stop.label!==known.stopLabel||stop.pickup!==known.pickup||stop.dropOff!==known.dropOff)
    throw new UnverifiedAssignedStopPlan();
  return {route:detail.route.label,stop:stop.label,position:stop.position,pickup:stop.pickup,dropOff:stop.dropOff};
}
export function sameAssignedStopSnapshot(initial:StaffAssignment,current:StaffAssignment){
  return initial.id===current.id&&initial.routeId===current.routeId&&initial.stopId===current.stopId&&
    initial.routeLabel===current.routeLabel&&initial.stopLabel===current.stopLabel&&initial.pickup===current.pickup&&
    initial.dropOff===current.dropOff&&initial.timezone===current.timezone&&initial.assignedOn===current.assignedOn;
}
