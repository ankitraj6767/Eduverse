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
export async function readStaffFacilityMaintenanceQueue(token:string,scope:StaffMaintenanceScope,after?:string){
  const query=new URLSearchParams({limit:String(MAINTENANCE_PAGE+1),...(after?{after:maintenanceId.parse(after)}:{})});
  const rows=z.array(staffMaintenanceRequest).max(MAINTENANCE_PAGE+1).parse(await(await response(queue(scope)+'?'+query,token)).json());
  if(rows.some((row,index)=>row.id<=(index?rows[index-1].id:after??'')))throw new Error('Unexpected exact facility maintenance order');
  return rows;
}
export async function readExactStaffMaintenanceRequest(token:string,scope:StaffMaintenanceScope,id:string){
  const row=staffMaintenanceRequest.parse(await(await response(exact(scope,id),token)).json());
  if(row.id!==id)throw new Error('Unexpected exact maintenance request');
  return row;
}
export async function advanceExactStaffMaintenance(token:string,scope:StaffMaintenanceScope,id:string,state:MaintenanceTarget,expectedRevision:number){
  const input=staffMaintenanceInput.parse({state,expectedRevision});
  const res=await response(exact(scope,id)+'/state',token,input,'PUT');
  const row=staffMaintenanceReceipt.parse(await res.json());
  if(res.status!==200||row.id!==id||row.state!==state||row.revision!==expectedRevision+1)throw new Error('Exact maintenance status not confirmed');
  return row;
}
