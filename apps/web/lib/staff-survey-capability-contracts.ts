import {z} from 'zod';

export const STAFF_SURVEY_MANAGE='surveys.manage';
export const STAFF_SURVEY_RESPOND='surveys.respond';
export const STAFF_SURVEY_RESULTS='surveys.results.read';
export const STAFF_SURVEY_GRANTS=[STAFF_SURVEY_MANAGE,STAFF_SURVEY_RESPOND,STAFF_SURVEY_RESULTS];
export const staffSurveyId=z.uuid().transform(id=>id.toLowerCase());
export const staffSurveyPolicy=z.string().trim().min(1).max(300);
export const staffSurveyCapabilities=z.object({
  canManage:z.boolean(),canRespond:z.boolean(),canReadResults:z.boolean(),
  privacyNotice:staffSurveyPolicy,authorGuidance:staffSurveyPolicy,
});
export type StaffSurveyCapabilities=z.output<typeof staffSurveyCapabilities>;
export function staffSurveyGrants(permissions:string[],caps:StaffSurveyCapabilities){
  return {
    canManage:caps.canManage&&permissions.includes(STAFF_SURVEY_MANAGE),
    canRespond:caps.canRespond&&permissions.includes(STAFF_SURVEY_RESPOND),
    canReadResults:caps.canReadResults&&permissions.includes(STAFF_SURVEY_RESULTS),
  };
}
