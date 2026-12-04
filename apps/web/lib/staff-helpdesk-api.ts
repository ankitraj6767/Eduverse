import 'server-only';
import {z} from 'zod';
import {response} from './api';
import {HELPDESK_PAGE,helpdeskQueueQuery,helpdeskReceipt,staffHelpdeskCaps,staffHelpdeskCategory,staffHelpdeskId,staffHelpdeskTicket,
  type HelpdeskOperation,type HelpdeskQueueFilter,type newStaffCategory,type saveStaffCategory,type StaffHelpdeskCategory} from './staff-helpdesk-contracts';

const root=(school:string)=>'/api/v1/schools/'+staffHelpdeskId.parse(school)+'/helpdesk';
const categories=(school:string)=>root(school)+'/categories';
const queue=(school:string)=>root(school)+'/queue';
const ticket=(school:string,id:string)=>queue(school)+'/'+staffHelpdeskId.parse(id);
const page=(raw:HelpdeskQueueFilter={})=>{
  const {state,after}=helpdeskQueueQuery.parse(raw);
  return '?'+new URLSearchParams({limit:String(HELPDESK_PAGE+1),...(state?{state}:{}),...(after?{after}:{})});
};
function ordered<T extends {id:string}>(rows:T[],after?:string){
  if(rows.some((row,i)=>row.id<=(i?rows[i-1].id:after??'')))throw new Error('Unexpected helpdesk page order');
  return rows;
}
export async function staffHelpdeskCapabilities(token:string,school:string){
  return staffHelpdeskCaps.parse(await(await response(root(school)+'/capabilities',token)).json());
}
export async function listStaffHelpdeskCategories(token:string,school:string,after?:string){
  const rows=z.array(staffHelpdeskCategory).max(HELPDESK_PAGE+1).parse(await(await response(categories(school)+page({after}),token)).json());
  return ordered(rows,after);
}
export async function openStaffHelpdeskCategory(token:string,school:string,input:z.output<typeof newStaffCategory>){
  const res=await response(categories(school),token,input,'POST');
  const row=staffHelpdeskCategory.parse(await res.json());
  if(res.status!==201||row.code!==input.code||row.label!==input.label||row.revision!==0||!row.enabled)
    throw new Error('Helpdesk category creation not confirmed');
  return row;
}
export async function editStaffHelpdeskCategory(token:string,school:string,before:StaffHelpdeskCategory,input:z.output<typeof saveStaffCategory>){
  const res=await response(categories(school)+'/'+staffHelpdeskId.parse(before.id),token,input,'PUT');
  const row=staffHelpdeskCategory.parse(await res.json());
  if(res.status!==200||row.id!==before.id||row.code!==before.code||row.label!==input.label||row.enabled!==input.enabled||row.revision!==input.expectedRevision+1)
    throw new Error('Exact helpdesk category edit not confirmed');
  return row;
}
export async function listStaffHelpdeskQueue(token:string,school:string,filter:HelpdeskQueueFilter){
  const rows=z.array(staffHelpdeskTicket).max(HELPDESK_PAGE+1).parse(await(await response(queue(school)+page(filter),token)).json());
  if(filter.state&&rows.some(row=>row.state!==filter.state))throw new Error('Unexpected helpdesk state filter');
  return ordered(rows,filter.after);
}
export async function exactStaffHelpdeskTicket(token:string,school:string,id:string){
  const row=staffHelpdeskTicket.parse(await(await response(ticket(school,id),token)).json());
  if(row.id!==id)throw new Error('Unexpected exact helpdesk ticket identity');
  return row;
}
export class UnverifiedHelpdeskResolution extends Error {
  constructor(){super('Cannot verify current helpdesk resolution');}
}
export async function readHelpdeskResolutionTicket(token:string,school:string,id:string){
  const res=await response(ticket(school,id),token).catch((error:unknown)=>{
    if(error instanceof TypeError)throw new UnverifiedHelpdeskResolution();
    throw error;
  });
  if(res.status!==200||res.headers.has('content-range')){
    void res.body?.cancel().catch(()=>{});
    throw new UnverifiedHelpdeskResolution();
  }
  const raw:unknown=await res.json().catch((error:unknown)=>{
    if(error instanceof TypeError)throw new UnverifiedHelpdeskResolution();
    throw error;
  });
  const row=staffHelpdeskTicket.safeParse(raw);
  if(!row.success||row.data.id!==id||row.data.closedAt&&Date.parse(row.data.closedAt)<Date.parse(row.data.createdAt))
    throw new UnverifiedHelpdeskResolution();
  return row.data;
}
export async function actOnStaffHelpdeskTicket(token:string,school:string,id:string,action:HelpdeskOperation,expectedRevision:number,resolution?:string){
  const res=await response(ticket(school,id)+'/'+action,token,action==='claim'?{expectedRevision}:{expectedRevision,resolution},'PUT');
  if(res.status!==200||res.headers.has('Content-Range')){
    void res.body?.cancel().catch(()=>{});
    throw new Error('Exact helpdesk operation not confirmed');
  }
  const receipt=helpdeskReceipt.parse(await res.json());
  if(receipt.id!==id||receipt.state!==(action==='claim'?'IN_PROGRESS':'RESOLVED')||receipt.revision!==expectedRevision+1||!receipt.assignedToMe)
    throw new Error('Exact helpdesk operation not confirmed');
  return receipt;
}

export class UnverifiedHelpdeskClaim extends Error {}
export async function readHelpdeskClaimTicket(token:string,school:string,id:string){
  const res=await response(ticket(school,id),token).catch((error:unknown)=>{
    if(error instanceof TypeError)throw new UnverifiedHelpdeskClaim();
    throw error;
  });
  const mime=res.headers.get('content-type')?.split(';')[0]?.trim().toLowerCase();
  const cache=res.headers.get('cache-control');
  // The native exact response uses a bare directive; a quoted comma is not a separator.
  const noStore=cache!==null&&!cache.includes('"')&&
    cache.split(',').some(value=>value.trim().toLowerCase()==='no-store');
  if(res.status!==200||res.headers.has('content-range')||mime!=='application/json'||!noStore){
    void res.body?.cancel().catch(()=>{});
    throw new UnverifiedHelpdeskClaim();
  }
  const raw:unknown=await res.json().catch((error:unknown)=>{
    if(error instanceof SyntaxError||error instanceof TypeError)throw new UnverifiedHelpdeskClaim();
    throw error;
  });
  const row=staffHelpdeskTicket.safeParse(raw);
  if(!row.success||row.data.id!==id||row.data.closedAt&&Date.parse(row.data.closedAt)<Date.parse(row.data.createdAt))
    throw new UnverifiedHelpdeskClaim();
  return row.data;
}
