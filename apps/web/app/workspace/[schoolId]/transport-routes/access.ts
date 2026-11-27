import 'server-only';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../lib/academic-view';
import {staffTransportCapability} from '../../../../lib/transport-staff-api';
import {staffTransportMode,transportStaffReadPath,type TransportReadScope} from '../../../../lib/transport-staff-contracts';

export async function transportStaffAccess(raw:string,write=false,assignedOnly=false){
  const access=await signedSchool(raw);
  // A marked view can narrow verified membership, never widen it if grants change.
  const mode=staffTransportMode(access.school.permissions,assignedOnly);
  if(!mode||(write&&mode!=='manage'))notFound();
  const scope:TransportReadScope=mode==='assigned'?'assigned':'ordinary';
  const caps=await academicView(staffTransportCapability(access.token,access.school.id,scope));
  if(!caps.canRead||(write&&!caps.canManage))notFound();
  return {...access,scope,canManage:mode==='manage'&&caps.canManage,
    timezone:caps.timezone,base:transportStaffReadPath(access.school.id,scope)};
}
