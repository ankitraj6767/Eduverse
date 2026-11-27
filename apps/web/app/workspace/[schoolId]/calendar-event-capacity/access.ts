import 'server-only';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../lib/academic-view';
import {getEventCapacityCapability} from '../../../../lib/event-capacity-api';
import {EVENT_CAPACITY_GRANTS,eventCapacityGrants} from '../../../../lib/event-capacity-contracts';

export async function eventCapacityAccess(schoolId:string,manageOnly=false){
  const access=await signedSchool(schoolId);
  if(!EVENT_CAPACITY_GRANTS.some(grant=>access.school.permissions.includes(grant)))notFound();
  const flags=await academicView(getEventCapacityCapability(access.token,access.school.id));
  const grants=eventCapacityGrants(access.school.permissions,flags);
  if(manageOnly?!grants.canManage:!grants.canRead&&!grants.canManage)notFound();
  return {...access,grants,schoolToday:flags.schoolToday};
}
