import 'server-only';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../lib/academic-view';
import {staffFacilityMaintenanceCapability} from '../../../../lib/staff-maintenance-api';
import {MAINTENANCE_STAFF_GRANTS,maintenanceStaffGrants} from '../../../../lib/staff-maintenance-contracts';

export async function staffMaintenanceAccess(schoolId:string,required?:'canRead'|'canManage'){
  const access=await signedSchool(schoolId);
  if(!MAINTENANCE_STAFF_GRANTS.some(grant=>access.school.permissions.includes(grant)))notFound();
  const capability=await academicView(staffFacilityMaintenanceCapability(access.token,access.school.id));
  const grants=maintenanceStaffGrants(access.school.permissions,capability);
  if(required?!grants[required]:!grants.canRead&&!grants.canManage)notFound();
  return {...access,grants};
}
