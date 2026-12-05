import 'server-only';
import {z} from 'zod';
import {ApiError,response} from './api';
import {schoolIdSchema as id} from './contracts';
import {HOSTEL_BED_PAGE,hostelAllocationCapability,hostelAllocationEligibility,hostelAvailableBed,
  hostelBedSelection,hostelStaffAllocation,matchesHostelBed,type HostelAvailableBed,type HostelStaffAllocation} from './hostel-allocation-staff-contracts';
import {readPrivateHostelTransferJson as privateJson} from './hostel-transfer-wire';
import {studentRecordSchema} from './student-record-contracts';
const schoolPath=(school:string)=>'/api/v1/schools/'+id.parse(school);
const hostel=(school:string)=>schoolPath(school)+'/hostel';
const allocation=(school:string,student:string)=>hostel(school)+'/students/'+id.parse(student)+'/allocation';

export async function transferCapability(token:string,school:string){
  return hostelAllocationCapability.parse(await privateJson(await response(hostel(school)+'/allocation-capabilities',token),200,512));
}
export async function transferStudent(token:string,school:string,student:string){
  const result=studentRecordSchema.strict().parse(await privateJson(
    await response(schoolPath(school)+'/students/'+id.parse(student),token),200,2048));
  if(result.id!==student)throw new Error('Unexpected exact learner');
  return result;
}
export async function transferEligibility(token:string,school:string,student:string){
  return hostelAllocationEligibility.parse(await privateJson(await response(allocation(school,student)+'-options',token),200,512));
}
export async function transferCurrent(token:string,school:string,student:string){
  try{
    const row=hostelStaffAllocation.parse(await privateJson(await response(allocation(school,student),token),200,4096));
    if(!row.active)throw new Error('No verified current allocation');
    return row;
  }catch(error){
    // A 404 does not prove absence. Callers treat null as no verifiable record.
    if(error instanceof ApiError&&error.status===404)return null;
    throw error;
  }
}
export async function transferBedPage(token:string,school:string,after?:string){
  const query=new URLSearchParams({limit:String(HOSTEL_BED_PAGE+1),...(after?{after:id.parse(after)}:{})});
  const rows=z.array(hostelAvailableBed).max(HOSTEL_BED_PAGE+1).parse(
    await privateJson(await response(hostel(school)+'/available-beds?'+query,token),200,32768));
  if(rows.some((row,index)=>row.bedId<=(index?rows[index-1].bedId:after??'')))throw new Error('Unexpected transfer bed order');
  return rows;
}
export async function transferExactBed(token:string,school:string,student:string,source:HostelStaffAllocation,bed:HostelAvailableBed){
  const {buildingId,roomId,bedId}=bed;
  const selection=hostelBedSelection.parse({buildingId,roomId,bedId});
  if(!source.active||source.bedId===bedId||(source.buildingId===buildingId&&source.roomId===roomId))
    throw new Error('Destination must be in a different room');
  const path=allocation(school,student)+'/'+id.parse(source.id)+'/transfer';
  const result=hostelStaffAllocation.parse(await privateJson(await response(path,token,selection,'POST'),201,4096));
  if(!result.active||result.id===source.id||result.allocatedOn<source.allocatedOn||!matchesHostelBed(result,bed))
    throw new Error('No verified transfer confirmation');
  return result;
}
