'use server';
import {headers} from 'next/headers';
import {signedSchool} from '../../../../../../lib/academic-view';
import {ApiError} from '../../../../../../lib/api';
import {appOrigin,key} from '../../../../../../lib/auth';
import {transportId} from '../../../../../../lib/transport-staff-contracts';
import {activeRouteSupervisorGrants,revokeExactRouteSupervisorGrant} from '../../../../../../lib/transport-supervisor-api';
import {canOpenTransportSupervisorGrants} from '../../../../../../lib/transport-supervisor-contracts';
import {openTransportSupervisorReview} from '../../../../../../lib/transport-supervisor-review';

export type SupervisorRevokeResult={kind:'idle'|'invalid'|'stale'|'uncertain'|'confirmed';message?:string};
const invalid:SupervisorRevokeResult={kind:'invalid',message:'Confirm the reviewed grant before continuing.'};
const stale:SupervisorRevokeResult={kind:'stale',message:'This grant or your access changed. Reload the current grants before continuing.'};
const uncertain:SupervisorRevokeResult={kind:'uncertain',message:'The grant status could not be confirmed. Reload the current grants before deciding what to do. No automatic retry was made.'};

export async function revokeReviewedSupervisorGrant(
  rawSchool:string,rawRoute:string,ticket:string,form:FormData,
):Promise<SupervisorRevokeResult>{
  if((await headers()).get('origin')!==appOrigin()||
      form.getAll('confirmed').length!==1||form.get('confirmed')!=='yes')return invalid;
  const route=transportId.safeParse(rawRoute);
  if(!route.success||typeof ticket!=='string'||ticket.length>4096)return stale;
  const {school,token}=await signedSchool(rawSchool);
  if(!canOpenTransportSupervisorGrants(school.permissions))return stale;
  const review=await openTransportSupervisorReview(key(),token,ticket,school.id,route.data,'revoke');
  if(!review)return stale;

  // Reprove the exact row and subject in the reviewed page before the existing
  // API independently locks, authorizes and revokes this stable grant ID.
  let shown;
  try{
    ({shown}=await activeRouteSupervisorGrants(token,school.id,route.data,review.after));
  }catch(cause){
    if(cause instanceof ApiError&&[400,401,403,404,409].includes(cause.status))return stale;
    return uncertain;
  }
  if(!shown.some((row)=>row.id===review.grant&&row.subject===review.subject))return stale;
  try{
    await revokeExactRouteSupervisorGrant(token,school.id,route.data,review.grant,review.subject);
    return {kind:'confirmed',message:'This route supervisor grant is no longer active.'};
  }catch(cause){
    if(cause instanceof ApiError&&[400,401,403,404,409].includes(cause.status))return stale;
    return uncertain;
  }
}
