import 'server-only';
import { z } from 'zod';
import { response } from './api';
import { compareOwnMaintenanceStatus } from './my-facility-status-followup';
import { MY_MAINTENANCE_PAGE, myMaintenanceCaps, myMaintenanceItem, myMaintenanceReceipt, orderedMyMaintenance,
  type MyMaintenanceTarget, type MyMaintenanceReview } from './my-facility-maintenance-contracts';

const base=(school:string) => '/api/v1/schools/' + z.uuid().parse(school) + '/facilities';
const own=(school:string, target:MyMaintenanceTarget) => base(school) + '/categories/' + z.uuid().parse(target.category) +
  '/items/' + z.uuid().parse(target.facility) + '/maintenance/my-requests';
const exact=(school:string,target:MyMaintenanceTarget,id:string) => own(school,target) + '/' + z.uuid().parse(id);
export async function getMyMaintenanceCaps(token:string, school:string) {
  return myMaintenanceCaps.parse(await (await response(base(school)+'/maintenance/capabilities',token)).json());
}
export async function getMyMaintenanceHistory(token:string,school:string,target:MyMaintenanceTarget,after?:string) {
  const query=new URLSearchParams({limit:String(MY_MAINTENANCE_PAGE+1),...(after?{after:z.uuid().parse(after)}:{})});
  const rows=z.array(myMaintenanceItem).max(MY_MAINTENANCE_PAGE+1).parse(await (await response(own(school,target)+'?'+query,token)).json());
  if (!orderedMyMaintenance(rows,after)) throw new Error('Unexpected own maintenance page');
  return rows;
}
export async function getMyMaintenanceDetail(token:string,school:string,target:MyMaintenanceTarget,id:string) {
  const row=myMaintenanceItem.parse(await (await response(exact(school,target,id),token)).json());
  if(row.id!==id) throw new Error('Unexpected own maintenance detail');
  return row;
}
export class UnverifiedOwnMaintenanceStatus extends Error {}
export async function readOwnMaintenanceStatus(token:string,school:string,target:MyMaintenanceTarget,id:string) {
  const result=await response(exact(school,target,id),token);
  if(result.status!==200||result.headers.has('Content-Range')) {
    void result.body?.cancel().catch(()=>{});
    throw new UnverifiedOwnMaintenanceStatus();
  }
  const data:unknown=await result.json().catch(()=>{throw new UnverifiedOwnMaintenanceStatus();});
  const parsed=myMaintenanceItem.safeParse(data);
  if(!parsed.success||parsed.data.id!==id||compareOwnMaintenanceStatus(parsed.data,parsed.data)!=='unchanged')
    throw new UnverifiedOwnMaintenanceStatus();
  return parsed.data;
}
export async function changeMyMaintenance(token:string,school:string,review:MyMaintenanceReview) {
  if(review.kind==='review-report') {
    const result=await response(own(school,review),token,{kind:review.issue,summary:review.summary,operationId:review.operation},'POST');
    const receipt=myMaintenanceReceipt.parse(await result.json());
    if (![200,201].includes(result.status) || receipt.state!=='OPEN' || receipt.revision!==0) throw new Error('Unexpected report receipt');
    return {id:receipt.id,replay:result.status===200};
  }
  const result=await response(exact(school,review,review.request)+'/cancellation',token,{expectedRevision:review.revision},'PUT');
  const receipt=myMaintenanceReceipt.parse(await result.json());
  if(result.status!==200 || receipt.id!==review.request || receipt.state!=='CANCELLED' || receipt.revision!==1)
    throw new Error('Unexpected cancellation receipt');
  return {id:receipt.id,replay:false};
}
