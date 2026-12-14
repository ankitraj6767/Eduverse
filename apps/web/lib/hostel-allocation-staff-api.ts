import 'server-only';
import {z} from 'zod';
import {ApiError,response} from './api';
import {schoolIdSchema as id} from './contracts';
import {HOSTEL_BED_PAGE,hostelAllocationCapability,hostelAllocationEligibility,hostelAvailableBed,
  hostelBedSelection,hostelStaffAllocation,type HostelBedSelection} from './hostel-allocation-staff-contracts';

const base=(school:string)=>'/api/v1/schools/'+id.parse(school)+'/hostel';
const learner=(school:string,student:string)=>base(school)+'/students/'+id.parse(student);
const allocation=(school:string,student:string)=>learner(school,student)+'/allocation';
export async function staffHostelAllocationCapability(token:string,school:string){
  return hostelAllocationCapability.parse(await(await response(base(school)+'/allocation-capabilities',token)).json());
}
export async function hostelStudentEligibility(token:string,school:string,student:string){
  return hostelAllocationEligibility.parse(await(await response(learner(school,student)+'/allocation-options',token)).json());
}
export class IncompleteHostelBedPage extends Error {}

export async function availableHostelBeds(token:string,school:string,after?:string){
  const query=new URLSearchParams({limit:String(HOSTEL_BED_PAGE+1),...(after?{after:id.parse(after)}:{})});
  const result=await response(base(school)+'/available-beds?'+query,token);
  if(result.status!==200||result.headers.has('Content-Range')||
    result.headers.get('Content-Type')?.split(';',1)[0]?.trim().toLowerCase()!=='application/json'){
    void result.body?.cancel().catch(()=>{});
    throw new IncompleteHostelBedPage();
  }
  const rows=z.array(hostelAvailableBed).max(HOSTEL_BED_PAGE+1).parse(await result.json());
  if(rows.some((row,i)=>row.bedId<=(i?rows[i-1].bedId:after??'')))throw new Error('Unexpected available bed order');
  return rows;
}
export class IncompleteCurrentHostelAllocation extends Error {}

async function readCurrentHostelAllocation(token:string,school:string,student:string){
  try{
    const result=await response(allocation(school,student),token);
    if(result.status!==200||result.headers.has('content-range')){
      void result.body?.cancel().catch(()=>{});
      throw new IncompleteCurrentHostelAllocation('Incomplete current hostel allocation');
    }
    const row=hostelStaffAllocation.parse(await result.json());
    if(!row.active)throw new Error('Current allocation is not active');
    // Keep existing allocation outcomes intact. Only the new inventory handoff
    // additionally requires the exact native private JSON envelope.
    const media=result.headers.get('Content-Type');
    const cache=result.headers.get('Cache-Control')?.trim().toLowerCase();
    const canLinkInventory=!!media&&!media.includes(',')&&
      media.split(';',1)[0]?.trim().toLowerCase()==='application/json'&&cache==='no-store';
    return {current:row,canLinkInventory};
  }catch(error){
    if(error instanceof ApiError&&error.status===404)return {current:null,canLinkInventory:false};
    throw error;
  }
}
export async function currentHostelAllocation(token:string,school:string,student:string){
  return (await readCurrentHostelAllocation(token,school,student)).current;
}

export {readCurrentHostelAllocation as currentHostelAllocationForPage};

export async function createHostelAllocation(token:string,school:string,student:string,selection:HostelBedSelection){
  const expected=hostelBedSelection.parse(selection);
  const result=await response(allocation(school,student),token,expected,'POST');
  const row=hostelStaffAllocation.parse(await result.json());
  if(result.status!==201||result.headers.has('content-range')||!row.active||row.buildingId!==expected.buildingId||row.roomId!==expected.roomId||row.bedId!==expected.bedId)
    throw new Error('Exact hostel allocation not confirmed');
  return row;
}
export async function releaseHostelAllocation(token:string,school:string,student:string,assignment:string){
  const result=await response(allocation(school,student)+'/'+id.parse(assignment)+'/release',token,undefined,'PUT');
  const row=hostelStaffAllocation.parse(await result.json());
  if(result.status!==200||result.headers.has('content-range')||row.active||row.id!==assignment)throw new Error('Exact hostel release not confirmed');
  return row;
}
