import 'server-only';
import {response} from './api';
import {staffSurveyCapabilities,staffSurveyId} from './staff-survey-capability-contracts';

export const staffSurveyApiPath=(school:string)=>'/api/v1/schools/'+staffSurveyId.parse(school)+'/staff-surveys';
export async function getStaffSurveyCapabilities(token:string,school:string){
  return staffSurveyCapabilities.parse(await(await response(staffSurveyApiPath(school)+'/capabilities',token)).json());
}
