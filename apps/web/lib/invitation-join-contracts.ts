import {z} from 'zod';
import {schoolIdSchema} from './contracts.ts';

export const joinSchoolId=schoolIdSchema.transform(id=>id.toLowerCase());
export const joinSchoolQuery=z.strictObject({school:joinSchoolId.optional()});

export function schoolJoinPath(school?:string){
  return school===undefined?'/join-school':'/join-school?'+new URLSearchParams({school:joinSchoolId.parse(school)});
}
export function schoolJoinSignInPath(school?:string){
  return '/auth/login?'+new URLSearchParams(school===undefined?{join:'1'}:{join:'1',joinSchool:joinSchoolId.parse(school)});
}
