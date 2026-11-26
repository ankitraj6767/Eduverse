import 'server-only';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../lib/academic-view';
import {staffTransportCapability} from '../../../../lib/transport-staff-api';
import {TRANSPORT_ROUTE_MANAGE,TRANSPORT_ROUTE_READ,transportStaffPath} from '../../../../lib/transport-staff-contracts';

export async function transportStaffAccess(raw:string,write=false){
  const access=await signedSchool(raw);
  const mayManage=access.school.permissions.includes(TRANSPORT_ROUTE_MANAGE);
  if(!mayManage&&(write||!access.school.permissions.includes(TRANSPORT_ROUTE_READ)))notFound();
  const caps=await academicView(staffTransportCapability(access.token,access.school.id));
  if(!caps.canRead||(write&&!caps.canManage))notFound();
  return {...access,canManage:mayManage&&caps.canManage,timezone:caps.timezone,base:transportStaffPath(access.school.id)};
}
