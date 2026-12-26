import 'server-only';
import {cookies} from 'next/headers';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../lib/academic-view';
import {ApiError,memberships} from '../../../../lib/api';
import {cookieName,key,sessionToken} from '../../../../lib/auth';
import {getCampusDirectoryCapabilities} from '../../../../lib/campus-directory-api';
import {CAMPUS_DIRECTORY_GRANTS,campusGrants,type CampusCapabilities,type CampusRow} from '../../../../lib/campus-directory-contracts';
import {makeCampusReview} from '../../../../lib/campus-directory-review';

const eligible=(permissions:string[])=>CAMPUS_DIRECTORY_GRANTS.some(grant=>permissions.includes(grant));
const available=(grants:CampusCapabilities,required:'either'|'read'|'create'|'edit')=>
  required==='read'?grants.canRead:required==='create'?grants.canManage:required==='edit'?grants.canRead&&grants.canManage:
  grants.canRead||grants.canManage;

export async function campusAccess(schoolId:string,required:'either'|'read'='either'){
  const access=await signedSchool(schoolId);
  if(!eligible(access.school.permissions))notFound();
  const grants=campusGrants(access.school.permissions,
    await academicView(getCampusDirectoryCapabilities(access.token,access.school.id)));
  if(!available(grants,required))notFound();
  return {...access,...grants};
}
export async function campusMutationAccess(schoolId:string,required:'create'|'edit',strictObservation=false){
  // Mutations report revoked/expired access safely; never rely on permissions from the page render.
  const token=await sessionToken();
  if(!token)throw new ApiError(401);
  const members=await memberships(token,strictObservation?{requireCompleteResponse:true}:undefined);
  if(strictObservation&&(members.length>400||new Set(members.map(item=>item.id)).size!==members.length||await sessionToken()!==token))throw new ApiError(403);
  const school=members.find(item=>item.id===schoolId);
  if(!school||!eligible(school.permissions))throw new ApiError(403);
  const grants=campusGrants(school.permissions,await getCampusDirectoryCapabilities(token,schoolId,strictObservation));
  if(strictObservation&&await sessionToken()!==token)throw new ApiError(403);
  if(!available(grants,required))throw new ApiError(403);
  return {school,token,canRead:grants.canRead};
}
export async function campusReviewSession(){
  return (await cookies()).get(cookieName('session'))?.value??'';
}
export async function campusReviewTicket(school:string,schoolLabel:string,prior:CampusRow|null){
  return makeCampusReview(key(),await campusReviewSession(),{school,schoolLabel,prior});
}
