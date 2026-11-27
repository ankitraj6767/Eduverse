import 'server-only';
import {response} from './api';
import {substitutionId,teacherSubstitutionCapabilities} from './teacher-substitution-capability-contracts';
export async function getTeacherSubstitutionCapabilities(token:string,school:string){
  const path='/api/v1/schools/'+substitutionId.parse(school)+'/timetable-substitutions/capabilities';
  return teacherSubstitutionCapabilities.parse(await(await response(path,token)).json());
}
