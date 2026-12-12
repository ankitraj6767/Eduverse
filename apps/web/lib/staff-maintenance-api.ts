import 'server-only';
import {z} from 'zod';
import {response} from './api';
import {MAINTENANCE_PAGE,maintenanceId,staffMaintenanceCapability,staffMaintenanceInput,staffMaintenanceReceipt,staffMaintenanceRequest,
  staffMaintenanceScope,type MaintenanceTarget,type StaffMaintenanceScope} from './staff-maintenance-contracts';

const base=(school:string)=>'/api/v1/schools/'+maintenanceId.parse(school)+'/facilities';
function queue(raw:StaffMaintenanceScope){
  const {school,category,facility}=staffMaintenanceScope.parse(raw);
  return base(school)+'/categories/'+category+'/items/'+facility+'/maintenance/requests';
}
const exact=(scope:StaffMaintenanceScope,id:string)=>queue(scope)+'/'+maintenanceId.parse(id);
export async function staffFacilityMaintenanceCapability(token:string,school:string){
  return staffMaintenanceCapability.parse(await(await response(base(school)+'/maintenance/capabilities',token)).json());
}
export class IncompleteMaintenanceHistory extends Error {
  constructor(){super('Incomplete maintenance history');}
}
function requireCompleteMaintenance(result:Response){
  if(result.status!==200||result.headers.has('content-range')||
    result.headers.get('content-type')?.split(';',1)[0]?.trim().toLowerCase()!=='application/json'||
    !result.headers.get('cache-control')?.split(',').some(value=>value.trim().toLowerCase()==='no-store')){
    void result.body?.cancel().catch(()=>{});
    throw new IncompleteMaintenanceHistory();
  }
}
export async function readStaffFacilityMaintenanceQueue(token:string,scope:StaffMaintenanceScope,after?:string,closed=false){
  const query=new URLSearchParams({limit:String(MAINTENANCE_PAGE+1),...(after?{after:maintenanceId.parse(after)}:{})});
  const result=await response(queue(scope)+'?'+query,token);
  if(closed)requireCompleteMaintenance(result);
  const schema=z.array(staffMaintenanceRequest).max(MAINTENANCE_PAGE+1);
  const body=await result.json();
  const parsed=closed?schema.safeParse(body):undefined;
  if(parsed&&!parsed.success)throw new IncompleteMaintenanceHistory();
  const rows=parsed?.data??schema.parse(body);
  if(rows.some((row,index)=>row.id<=(index?rows[index-1].id:after??''))){
    if(closed)throw new IncompleteMaintenanceHistory();
    throw new Error('Unexpected exact facility maintenance order');
  }
  return rows;
}
export async function readExactStaffMaintenanceRequest(token:string,scope:StaffMaintenanceScope,id:string){
  const result=await response(exact(scope,id),token);
  // Active triage uses the same private read as history to recheck a reviewed row.
  requireCompleteMaintenance(result);
  let body:unknown;
  try{body=await result.json();}catch{throw new IncompleteMaintenanceHistory();}
  const parsed=staffMaintenanceRequest.safeParse(body);
  if(!parsed.success||parsed.data.id!==id)throw new IncompleteMaintenanceHistory();
  return parsed.data;
}
export async function advanceExactStaffMaintenance(token:string,scope:StaffMaintenanceScope,id:string,state:MaintenanceTarget,expectedRevision:number){
  const input=staffMaintenanceInput.parse({state,expectedRevision});
  const res=await response(exact(scope,id)+'/state',token,input,'PUT');
  requireCompleteMaintenance(res);
  // A shape-valid state receipt must not confirm this action if the wire
  // describes more than one media type or is also declared publicly cacheable.
  const media=res.headers.get('Content-Type');
  const cache=res.headers.get('Cache-Control')?.toLowerCase().split(',');
  if(media?.includes(',')||cache?.some(value=>/^public(?:\s*=|$)/.test(value.trim()))){
    void res.body?.cancel().catch(()=>{});
    throw new IncompleteMaintenanceHistory();
  }
  const row=staffMaintenanceReceipt.parse(await res.json());
  if(row.id!==id||row.state!==state||row.revision!==expectedRevision+1)throw new Error('Exact maintenance status not confirmed');
  return row;
}
