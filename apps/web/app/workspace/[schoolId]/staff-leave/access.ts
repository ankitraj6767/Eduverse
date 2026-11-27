import 'server-only';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../lib/academic-view';
import {staffLeaveAdminCapabilities} from '../../../../lib/staff-leave-admin-api';
import {LEAVE_ADMIN_GRANTS,leaveAdminGrants} from '../../../../lib/staff-leave-admin-contracts';

export async function staffLeaveAdminAccess(schoolId:string,required?:'canConfigure'|'canReview'){
  const access=await signedSchool(schoolId);
  if(!LEAVE_ADMIN_GRANTS.some(grant=>access.school.permissions.includes(grant)))notFound();
  const caps=await academicView(staffLeaveAdminCapabilities(access.token,access.school.id));
  const grants=leaveAdminGrants(caps,access.school.permissions);
  if(required?!grants[required]:!grants.canConfigure&&!grants.canReview)notFound();
  return {...access,grants,schoolToday:caps.schoolToday};
}
