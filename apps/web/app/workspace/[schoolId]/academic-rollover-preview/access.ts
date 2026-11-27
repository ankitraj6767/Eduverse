import 'server-only';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../lib/academic-view';
import {getAcademicRolloverCapability} from '../../../../lib/academic-rollover-api';
import {hasAcademicRolloverGrants} from '../../../../lib/academic-rollover-contracts';

export async function academicRolloverAccess(schoolId:string){
  const access=await signedSchool(schoolId);
  if(!hasAcademicRolloverGrants(access.school.permissions))notFound();
  await academicView(getAcademicRolloverCapability(access.token,access.school.id));
  return access;
}
