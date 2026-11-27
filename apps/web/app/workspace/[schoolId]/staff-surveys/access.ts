import 'server-only';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../lib/academic-view';
import {getStaffSurveyCapabilities} from '../../../../lib/staff-survey-capability-api';
import {STAFF_SURVEY_MANAGE,STAFF_SURVEY_RESULTS,staffSurveyGrants} from '../../../../lib/staff-survey-capability-contracts';

export async function staffSurveyAdminAccess(schoolId:string,required?:'canManage'|'canReadResults'){
  const access=await signedSchool(schoolId);
  if(![STAFF_SURVEY_MANAGE,STAFF_SURVEY_RESULTS].some(grant=>access.school.permissions.includes(grant)))notFound();
  const caps=await academicView(getStaffSurveyCapabilities(access.token,access.school.id));
  const grants=staffSurveyGrants(access.school.permissions,caps);
  if(required?!grants[required]:!grants.canManage&&!grants.canReadResults)notFound();
  return {...access,caps,grants};
}
