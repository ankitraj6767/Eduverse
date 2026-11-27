import 'server-only';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../lib/academic-view';
import {getTeacherSubstitutionCapabilities} from '../../../../lib/teacher-substitution-capability-api';
import {SUBSTITUTIONS_DRAFT,SUBSTITUTIONS_PUBLISH,SUBSTITUTIONS_READ,teacherSubstitutionGrants,type TeacherSubstitutionGrants}
  from '../../../../lib/teacher-substitution-capability-contracts';
export async function staffSubstitutionAccess(school:string,required?:Exclude<keyof TeacherSubstitutionGrants,'canCover'>){
  const access=await signedSchool(school);
  if(![SUBSTITUTIONS_READ,SUBSTITUTIONS_DRAFT,SUBSTITUTIONS_PUBLISH].some(grant=>access.school.permissions.includes(grant)))notFound();
  const caps=await academicView(getTeacherSubstitutionCapabilities(access.token,access.school.id));
  const grants=teacherSubstitutionGrants(access.school.permissions,caps);
  if(required?!grants[required]:!grants.canRead&&!grants.canDraft&&!grants.canPublish)notFound();
  return {...access,caps,grants};
}
