'use server';
import {revalidatePath} from 'next/cache';
import {headers} from 'next/headers';
import {ApiError} from '../../../../lib/api';
import {appOrigin} from '../../../../lib/auth';
import {advanceExactStaffMaintenance,readExactStaffMaintenanceRequest} from '../../../../lib/staff-maintenance-api';
import {maintenanceId,maintenanceMatchesRevision,maintenanceReviewedRevision,maintenanceState,maintenanceTarget,nextMaintenanceStates,sameMaintenanceReview,
  staffMaintenanceInput,staffMaintenancePath,staffMaintenanceRequest,staffMaintenanceScope,type StaffMaintenanceReceipt} from '../../../../lib/staff-maintenance-contracts';
import {staffMaintenanceAccess} from './access';

export type MaintenanceSave={kind:'idle'|'error'|'stale'|'uncertain'|'saved';message?:string;receipt?:StaffMaintenanceReceipt};
const denied:MaintenanceSave={kind:'error',message:'This exact facility or request is not available for triage.'};
const stale:MaintenanceSave={kind:'stale',message:'The status or revision changed, or the transition is no longer available. Reload or verify the exact request before trying again.'};
export async function changeReviewedMaintenance(rawScope:unknown,rawReview:unknown,form:FormData):Promise<MaintenanceSave>{
  if((await headers()).get('origin')!==appOrigin()||form.get('confirmed')!=='yes')
    return {kind:'error',message:'Review and confirm the exact request, revision and status change.'};
  const scope=staffMaintenanceScope.safeParse(rawScope),review=staffMaintenanceRequest.nullable().safeParse(rawReview),
    state=maintenanceTarget.safeParse(form.get('state'));
  if(!scope.success||!review.success||!state.success)return denied;
  const id=maintenanceId.safeParse(review.data?.id??form.get('requestId'));
  const revision=maintenanceReviewedRevision.safeParse(review.data?String(review.data.revision):form.get('expectedRevision'));
  const before=maintenanceState.safeParse(review.data?.state??form.get('knownState'));
  if(!id.success||!revision.success||!before.success||!maintenanceMatchesRevision(before.data,revision.data)||!nextMaintenanceStates(before.data).includes(state.data)||
    !staffMaintenanceInput.safeParse({state:state.data,expectedRevision:revision.data}).success)return denied;
  const access=await staffMaintenanceAccess(scope.data.school,'canManage');
  if(access.grants.canRead!==!!review.data)return denied;
  try{
    if(review.data){
      const fresh=await readExactStaffMaintenanceRequest(access.token,scope.data,id.data);
      if(!sameMaintenanceReview(fresh,review.data)||!nextMaintenanceStates(fresh.state).includes(state.data))return stale;
    }
  }catch(cause){
    if(cause instanceof ApiError&&(cause.status===403||cause.status===404))return denied;
    return {kind:'error',message:'The exact request could not be rechecked. Nothing was submitted.'};
  }
  try{
    const receipt=await advanceExactStaffMaintenance(access.token,scope.data,id.data,state.data,revision.data);
    if(review.data){
      revalidatePath(staffMaintenancePath(scope.data));
      revalidatePath(staffMaintenancePath(scope.data,id.data));
    }
    return {kind:'saved',receipt,message:'Maintenance status recorded. No room or booking was changed and no notice was sent.'};
  }catch(cause){
    if(cause instanceof ApiError){
      if(cause.status===401)return {kind:'error',message:'Sign in again before triaging a request.'};
      if(cause.status===403||cause.status===404)return denied;
      if(cause.status===409)return stale;
      if(cause.status===400)return {kind:'error',message:'Check the reviewed status and revision before trying again.'};
    }
    return {kind:'uncertain',message:'The change was not confirmed. Verify the exact request before trying again; no automatic retry was made.'};
  }
}
