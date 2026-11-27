import 'server-only';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../lib/academic-view';
import {getStaffTerminology} from '../../../../lib/staff-terminology-api';
import {canConfigureStaffTerminology,canUseStaffTerminology} from '../../../../lib/staff-terminology-contracts';

export async function staffTerminologyAccess(schoolId:string,requireConfigure=false){
  const access=await signedSchool(schoolId),canConfigure=canConfigureStaffTerminology(access.school.permissions);
  if(requireConfigure?!canConfigure:!canUseStaffTerminology(access.school.permissions))notFound();
  const terminology=await academicView(getStaffTerminology(access.token,access.school.id));
  return {...access,terminology,canConfigure};
}
