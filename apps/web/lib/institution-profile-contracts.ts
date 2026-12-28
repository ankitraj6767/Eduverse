import {z} from 'zod';
import {schoolIdSchema} from './contracts';

export const PROFILE_CONFIGURE='schools.profile.configure';
export const PROFILE_MODULE='institution_profile';
export const profileCategories=['PRESCHOOL','PRIMARY','SECONDARY','HIGHER_SECONDARY','K12','INTERNATIONAL','RESIDENTIAL','BOARDING','COACHING_TRAINING','OTHER'] as const;
export const profileFrameworks=['CBSE','ICSE','STATE_BOARD','IB','CAMBRIDGE','CUSTOM_INTERNATIONAL','ACTIVITY_BASED','COMPETENCY_BASED','INSTITUTION_DEFINED','OTHER'] as const;
const category=z.enum(profileCategories).nullable(),framework=z.enum(profileFrameworks).nullable();
const school=schoolIdSchema.refine(v=>v===v.toLowerCase());
const revision=z.number().int().min(0).max(Number.MAX_SAFE_INTEGER);
const paired=(v:{institutionCategory:unknown;curriculumFramework:unknown})=>(v.institutionCategory===null)===(v.curriculumFramework===null);
export const profilePair=z.strictObject({institutionCategory:category,curriculumFramework:framework}).refine(paired);
export const profileView=z.strictObject({schoolId:school,revision,institutionCategory:category,curriculumFramework:framework})
  .refine(v=>paired(v)&&(v.revision!==0||v.institutionCategory===null));
export type ProfilePair=z.output<typeof profilePair>;
export type ProfileView=z.output<typeof profileView>;
export const profileSelection=z.strictObject({before:profileView,desired:profilePair})
  .refine(v=>v.before.revision<Number.MAX_SAFE_INTEGER&&!samePair(v.before,v.desired));
export type ProfileSelection=z.output<typeof profileSelection>;
export const profileProposal=z.strictObject({school,selection:profileSelection}).refine(v=>v.school===v.selection.before.schoolId);
export const profileConfirmation=z.strictObject({school,ticket:z.string().min(1).max(5000),confirmed:z.literal(true)});
export const profilePath=(id:string)=>'/workspace/'+school.parse(id)+'/institution-profile';
export const profileApiPath=(id:string)=>'/api/v1/schools/'+school.parse(id)+'/institution-profile';
export const samePair=(a:ProfilePair,b:ProfilePair)=>a.institutionCategory===b.institutionCategory&&a.curriculumFramework===b.curriculumFramework;
export const sameProfile=(a:ProfileView,b:ProfileView)=>a.schoolId===b.schoolId&&a.revision===b.revision&&samePair(a,b);
export function profileChange(raw:ProfileSelection){
  const {before,desired}=profileSelection.parse(raw);
  return {expectedRevision:before.revision,expectedInstitutionCategory:before.institutionCategory,
    expectedCurriculumFramework:before.curriculumFramework,...desired};
}
export function expectedProfile(raw:ProfileSelection):ProfileView{
  const {before,desired}=profileSelection.parse(raw);
  return {schoolId:before.schoolId,revision:before.revision+1,...desired};
}
export type ProfilePrepared={kind:'review';ticket:string;selection:ProfileSelection}|{kind:'unavailable'|'stale'};
export type ProfileOutcome={kind:'recorded';view:ProfileView}|{kind:'unavailable'|'stale'|'uncertain'};
export type ProfileObservation={kind:'matching';view:ProfileView}|{kind:'unavailable'};
