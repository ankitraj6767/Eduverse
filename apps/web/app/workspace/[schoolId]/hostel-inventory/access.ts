import 'server-only';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../lib/academic-view';
import {hostelInventoryCapabilities} from '../../../../lib/hostel-inventory-api';
import {HOSTEL_GRANTS,hostelPermissions} from '../../../../lib/hostel-inventory-contracts';

export async function staffHostelAccess(rawSchool:string){
  const access=await signedSchool(rawSchool);
  if(!HOSTEL_GRANTS.some(grant=>access.school.permissions.includes(grant)))notFound();
  const caps=await academicView(hostelInventoryCapabilities(access.token,access.school.id));
  const permissions=hostelPermissions(access.school.permissions,caps);
  if(!permissions.canRead&&!permissions.canManage)notFound();
  return {...access,...permissions};
}
