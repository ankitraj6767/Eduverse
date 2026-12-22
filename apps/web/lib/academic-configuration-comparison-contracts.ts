import {z} from 'zod';
import {calendarDay} from './calendar-event-contracts.ts';

export const configurationComparisonId=z.uuid().transform(value=>value.toLowerCase());
const id=configurationComparisonId;
const exactLabel=z.string().min(1).max(100).refine(value=>!/[\u0000\p{Cs}]/u.test(value));
const section=z.string().max(80).refine(value=>!/[\u0000\p{Cs}]/u.test(value));
export const configurationComparisonGrants=['academics.read','academics.manage'] as const;
export function canCompareAcademicConfiguration(permissions:readonly string[]){
  return configurationComparisonGrants.every(grant=>permissions.includes(grant));
}
export const configurationComparisonChoice=z.strictObject({sourceYearId:id,targetYearId:id})
  .refine(value=>value.sourceYearId!==value.targetYearId);
export const configurationComparisonScope=z.strictObject({school:id,sourceYearId:id,targetYearId:id})
  .refine(value=>value.sourceYearId!==value.targetYearId);
export const configurationYear=z.strictObject({id,label:exactLabel,startsOn:calendarDay,endsOn:calendarDay})
  .refine(value=>value.startsOn<=value.endsOn);
export const configurationYearOptions=z.array(configurationYear).max(200)
  .refine(values=>new Set(values.map(value=>value.id)).size===values.length);
const classRow=z.strictObject({label:exactLabel,section,status:z.enum(['MATCHED','SOURCE_ONLY','TARGET_ONLY'])});
const status=z.enum(['MATCHED','SOURCE_ONLY','TARGET_ONLY','DIFFERENT']);
const subjectRow=z.strictObject({code:z.string().regex(/^[A-Z0-9][A-Z0-9_-]{0,23}$/),
  sourceLabel:exactLabel.nullish(),targetLabel:exactLabel.nullish(),status})
  .refine(row=>matchesStatus(row.status,row.sourceLabel!=null,row.targetLabel!=null,row.sourceLabel===row.targetLabel));
const termRow=z.strictObject({label:exactLabel,sourceStartsOn:calendarDay.nullish(),sourceEndsOn:calendarDay.nullish(),
  targetStartsOn:calendarDay.nullish(),targetEndsOn:calendarDay.nullish(),status})
  .refine(row=>validPair(row.sourceStartsOn,row.sourceEndsOn)&&validPair(row.targetStartsOn,row.targetEndsOn)&&
    matchesStatus(row.status,row.sourceStartsOn!=null,row.targetStartsOn!=null,
      row.sourceStartsOn===row.targetStartsOn&&row.sourceEndsOn===row.targetEndsOn));
function validPair(start:string|null|undefined,end:string|null|undefined){
  return start==null?end==null:end!=null&&start<=end;
}
function matchesStatus(value:z.infer<typeof status>,source:boolean,target:boolean,same:boolean){
  if(!source&&!target)return false;
  if(!source)return value==='TARGET_ONLY';
  if(!target)return value==='SOURCE_ONLY';
  return value===(same?'MATCHED':'DIFFERENT');
}
function ordered<T>(rows:T[],compare:(a:T,b:T)=>number){
  return rows.every((row,index)=>index===0||compare(rows[index-1],row)<0);
}
function compareText(a:string,b:string){return a<b?-1:a>b?1:0;}
function boundedSides(rows:{status:'MATCHED'|'SOURCE_ONLY'|'TARGET_ONLY'|'DIFFERENT'}[],limit:number){
  return rows.filter(row=>row.status!=='TARGET_ONLY').length<=limit&&rows.filter(row=>row.status!=='SOURCE_ONLY').length<=limit;
}
export const configurationComparison=z.strictObject({schoolId:id,source:configurationYear,target:configurationYear,
  classes:z.array(classRow).max(800),subjects:z.array(subjectRow).max(800),terms:z.array(termRow).max(200)})
  .refine(result=>result.source.id!==result.target.id&&
    boundedSides(result.classes,400)&&boundedSides(result.subjects,400)&&boundedSides(result.terms,100)&&
    ordered(result.classes,(a,b)=>compareText(a.label,b.label)||compareText(a.section,b.section))&&
    ordered(result.subjects,(a,b)=>compareText(a.code,b.code))&&ordered(result.terms,(a,b)=>compareText(a.label,b.label)));
export type ConfigurationComparison=z.output<typeof configurationComparison>;
export type ConfigurationComparisonScope=z.output<typeof configurationComparisonScope>;
export type ConfigurationComparisonChoice=z.output<typeof configurationComparisonChoice>;
export function matchesConfigurationComparison(scope:ConfigurationComparisonScope,value:ConfigurationComparison){
  return scope.school===value.schoolId&&scope.sourceYearId===value.source.id&&scope.targetYearId===value.target.id;
}
export function academicConfigurationComparisonPath(school:string,choice?:ConfigurationComparisonChoice){
  const path='/workspace/'+id.parse(school)+'/academic-configuration-comparison';
  return choice?path+'?'+new URLSearchParams(configurationComparisonChoice.parse(choice)):path;
}
export const configurationStatusLabels={
  MATCHED:'Matching configuration',
  SOURCE_ONLY:'Source year only',
  TARGET_ONLY:'Target year only',
  DIFFERENT:'Different stored values',
} as const;
