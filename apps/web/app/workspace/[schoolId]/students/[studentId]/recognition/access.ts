import 'server-only';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../../../lib/academic-view';
import {getStaffRecognitionCapability} from '../../../../../../lib/staff-recognition-api';
import {RECOGNITION_GRANTS,recognitionGrants} from '../../../../../../lib/staff-recognition-contracts';

export async function staffRecognitionAccess(schoolId:string,required?:'canRead'|'canDraft'|'canReview'|'canPublish'){
  const access=await signedSchool(schoolId);
  if(!RECOGNITION_GRANTS.some(grant=>access.school.permissions.includes(grant)))notFound();
  const caps=await academicView(getStaffRecognitionCapability(access.token,access.school.id));
  const grants=recognitionGrants(access.school.permissions,caps);
  if(required?!grants[required]:!Object.values(grants).some(Boolean))notFound();
  return {...access,caps,grants};
}
