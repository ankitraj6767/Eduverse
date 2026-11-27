import 'server-only';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../lib/academic-view';
import {staffLibraryReservationCapability} from '../../../../lib/staff-library-reservation-api';
import {RESERVATIONS_STAFF_GRANTS,reservationStaffGrants} from '../../../../lib/staff-library-reservation-contracts';

export async function staffLibraryReservationAccess(schoolId:string,required?:'canRead'|'canManage'){
  const access=await signedSchool(schoolId);
  if(!RESERVATIONS_STAFF_GRANTS.some(grant=>access.school.permissions.includes(grant)))notFound();
  const caps=await academicView(staffLibraryReservationCapability(access.token,access.school.id));
  const grants=reservationStaffGrants(access.school.permissions,caps);
  if(required?!grants[required]:!grants.canRead&&!grants.canManage)notFound();
  return {...access,grants};
}
