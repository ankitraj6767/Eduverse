import 'server-only';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../lib/academic-view';
import {getOperationalChecklistCapabilities} from '../../../../lib/operational-checklist-capability-api';
import {CHECKLIST_CLOSE,CHECKLIST_CONFIGURE,operationalChecklistGrants,type OperationalChecklistGrants} from '../../../../lib/operational-checklist-capability-contracts';

export async function checklistAdminAccess(schoolId:string,required?:'canConfigure'|'canClose'){
  const access=await signedSchool(schoolId);
  if(![CHECKLIST_CONFIGURE,CHECKLIST_CLOSE].some(grant=>access.school.permissions.includes(grant)))notFound();
  const caps=await academicView(getOperationalChecklistCapabilities(access.token,access.school.id));
  const grants:OperationalChecklistGrants=operationalChecklistGrants(access.school.permissions,caps);
  if(required?!grants[required]:!grants.canConfigure&&!grants.canClose)notFound();
  return {...access,caps,grants};
}
