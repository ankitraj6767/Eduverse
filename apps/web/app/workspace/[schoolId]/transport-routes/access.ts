import 'server-only';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../lib/academic-view';
import {staffTransportCapability} from '../../../../lib/transport-staff-api';
import {staffTransportMode,transportStaffPath} from '../../../../lib/transport-staff-contracts';

export async function transportStaffAccess(raw:string,write=false){
  const access=await signedSchool(raw);
  const mode=staffTransportMode(access.school.permissions);
  if(!mode||(write&&mode!=='manage'))notFound();
  const caps=await academicView(staffTransportCapability(access.token,access.school.id));
  if(!caps.canRead||(write&&!caps.canManage))notFound();
  return {...access,scopedOnly:mode==='assigned',canManage:mode==='manage'&&caps.canManage,
    timezone:caps.timezone,base:transportStaffPath(access.school.id)};
}
