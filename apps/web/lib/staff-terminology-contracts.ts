import {z} from 'zod';

export const STAFF_TERMINOLOGY_READ='staff_terminology.read';
export const STAFF_TERMINOLOGY_CONFIGURE='staff_terminology.configure';
export const STAFF_TERMINOLOGY_GRANTS=[STAFF_TERMINOLOGY_READ,STAFF_TERMINOLOGY_CONFIGURE];
export const terminologySchoolId=z.uuid().transform(value=>value.toLowerCase());
export const terminologyClassTerm=z.enum(['CLASS','GRADE','YEAR_GROUP','COHORT']);
export const terminologySectionTerm=z.enum(['SECTION','DIVISION','GROUP']);
export const CLASS_TERMINOLOGY={
  CLASS:['Class','Classes'],GRADE:['Grade','Grades'],YEAR_GROUP:['Year group','Year groups'],COHORT:['Cohort','Cohorts'],
} as const;
export const SECTION_TERMINOLOGY={SECTION:['Section','Sections'],DIVISION:['Division','Divisions'],GROUP:['Group','Groups']} as const;
export const terminologyProfile=z.strictObject({classTerm:terminologyClassTerm,sectionTerm:terminologySectionTerm});
const labels=z.strictObject({
  classSingular:z.enum(['Class','Grade','Year group','Cohort']),classPlural:z.enum(['Classes','Grades','Year groups','Cohorts']),
  sectionSingular:z.enum(['Section','Division','Group']),sectionPlural:z.enum(['Sections','Divisions','Groups']),
});
const locale=z.string().min(1).max(35).regex(/^[A-Za-z][A-Za-z0-9]*(?:-[A-Za-z0-9]+)*$/);
const revision=z.number().int().min(0).max(Number.MAX_SAFE_INTEGER);
const expectedRevision=revision.max(Number.MAX_SAFE_INTEGER-1);
export const DEFAULT_STAFF_TERMINOLOGY={classSingular:'Class',classPlural:'Classes',sectionSingular:'Section',sectionPlural:'Sections'} as const;
export type StaffTerminologyProfile=z.output<typeof terminologyProfile>;
export type StaffTerminologyLabels=z.output<typeof labels>;

function englishPrimary(locale:string){
  return /^en(?:-|$)/i.test(locale);
}
export function terminologyPreview(profile:StaffTerminologyProfile,appliesToLocale:boolean):StaffTerminologyLabels{
  if(!appliesToLocale)return DEFAULT_STAFF_TERMINOLOGY;
  const [classSingular,classPlural]=CLASS_TERMINOLOGY[profile.classTerm], [sectionSingular,sectionPlural]=SECTION_TERMINOLOGY[profile.sectionTerm];
  return {classSingular,classPlural,sectionSingular,sectionPlural};
}
function sameLabels(a:StaffTerminologyLabels,b:StaffTerminologyLabels){
  return a.classSingular===b.classSingular&&a.classPlural===b.classPlural&&a.sectionSingular===b.sectionSingular&&a.sectionPlural===b.sectionPlural;
}
export const staffTerminologyView=z.strictObject({
  revision,schoolLocale:locale,appliesToLocale:z.boolean(),profile:terminologyProfile,labels,
}).refine(view=>{
  if(view.appliesToLocale!==englishPrimary(view.schoolLocale))return false;
  if(view.revision===0&&(view.profile.classTerm!=='CLASS'||view.profile.sectionTerm!=='SECTION'))return false;
  return sameLabels(view.labels,terminologyPreview(view.profile,view.appliesToLocale));
});
export const staffTerminologyConfig=terminologyProfile.extend({expectedRevision,expectedSchoolLocale:locale});
export type StaffTerminologyView=z.output<typeof staffTerminologyView>;
export type StaffTerminologyConfig=z.output<typeof staffTerminologyConfig>;

export function canUseStaffTerminology(permissions:string[]){
  return STAFF_TERMINOLOGY_GRANTS.some(grant=>permissions.includes(grant));
}
export function canConfigureStaffTerminology(permissions:string[]){
  return permissions.includes(STAFF_TERMINOLOGY_CONFIGURE);
}
export function sameStaffTerminologyProfile(a:StaffTerminologyProfile,b:StaffTerminologyProfile){
  return a.classTerm===b.classTerm&&a.sectionTerm===b.sectionTerm;
}
export function sameStaffTerminologyReview(a:StaffTerminologyView,b:StaffTerminologyView){
  return a.revision===b.revision&&a.schoolLocale===b.schoolLocale&&a.appliesToLocale===b.appliesToLocale&&
    sameStaffTerminologyProfile(a.profile,b.profile)&&sameLabels(a.labels,b.labels);
}
export function effectiveAcademicTerminology(view:StaffTerminologyView|null):StaffTerminologyLabels{
  return view?.appliesToLocale?view.labels:DEFAULT_STAFF_TERMINOLOGY;
}
export function staffTerminologyPath(school:string){
  return '/workspace/'+terminologySchoolId.parse(school)+'/staff-terminology';
}
