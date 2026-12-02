import {z} from 'zod';
import {ACADEMICS_MANAGE,BRAND_PERMISSION,schoolIdSchema} from './contracts.ts';
import {CAMPUS_DIRECTORY_MANAGE} from './campus-directory-contracts.ts';
import {HOMEPAGE_CMS_GRANTS} from './homepage-cms-contracts.ts';

export const SETUP_MODULES_MANAGE='schools.modules.manage';
const CONFIGURATION_GRANTS=[BRAND_PERMISSION,ACADEMICS_MANAGE,SETUP_MODULES_MANAGE,CAMPUS_DIRECTORY_MANAGE,...HOMEPAGE_CMS_GRANTS];

export const schoolSetupReviewQuery=z.strictObject({year:schoolIdSchema.optional()});
export const canOpenSchoolSetupReview=(permissions:readonly string[])=>CONFIGURATION_GRANTS.some(grant=>permissions.includes(grant));
export function schoolSetupReviewPath(school:string,year?:string){
  const root='/workspace/'+schoolIdSchema.parse(school)+'/setup-review';
  return year===undefined?root:root+'?'+new URLSearchParams({year:schoolIdSchema.parse(year)});
}
