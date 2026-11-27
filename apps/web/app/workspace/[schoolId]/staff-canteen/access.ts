import 'server-only';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../lib/academic-view';
import {getStaffCanteenCapability} from '../../../../lib/staff-canteen-api';
import {canteenGrants,STAFF_CANTEEN_GRANTS,type CanteenGrants} from '../../../../lib/staff-canteen-contracts';

export async function staffCanteenAccess(school:string,required?:keyof CanteenGrants){
  const access=await signedSchool(school);
  if(!STAFF_CANTEEN_GRANTS.some(grant=>access.school.permissions.includes(grant)))notFound();
  const caps=await academicView(getStaffCanteenCapability(access.token,access.school.id));
  const grants=canteenGrants(access.school.permissions,caps);
  if(required?!grants[required]:!Object.values(grants).some(Boolean))notFound();
  return {...access,caps,grants};
}
