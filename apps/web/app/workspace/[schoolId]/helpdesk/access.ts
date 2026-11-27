import 'server-only';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../lib/academic-view';
import {staffHelpdeskCapabilities} from '../../../../lib/staff-helpdesk-api';
import {HELPDESK_GRANTS,helpdeskGrants,type HelpdeskCaps} from '../../../../lib/staff-helpdesk-contracts';

export async function staffHelpdeskAccess(raw:string,required?:keyof HelpdeskCaps){
  const access=await signedSchool(raw);
  if(!HELPDESK_GRANTS.some(grant=>access.school.permissions.includes(grant)))notFound();
  const caps=await academicView(staffHelpdeskCapabilities(access.token,access.school.id));
  const grants=helpdeskGrants(caps,access.school.permissions);
  if(required?!grants[required]:!Object.values(grants).some(Boolean))notFound();
  return {...access,grants};
}
