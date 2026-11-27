import 'server-only';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../lib/academic-view';
import {getObjectiveCapability} from '../../../../lib/curriculum-objective-api';
import {hasObjectiveAccess,objectiveGrants} from '../../../../lib/curriculum-objective-contracts';

export async function schoolObjectiveAccess(schoolId:string,required?:'canRead'|'canDraft'|'canPublish'){
  const access=await signedSchool(schoolId);
  if(!hasObjectiveAccess(access.school.permissions))notFound();
  const caps=await academicView(getObjectiveCapability(access.token,access.school.id));
  const grants=objectiveGrants(access.school.permissions,caps);
  if(required?!grants[required]:!Object.values(grants).some(Boolean))notFound();
  return {...access,grants};
}
