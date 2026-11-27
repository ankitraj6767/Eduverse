import {z} from 'zod';
import {subjectSchema} from './curriculum-contracts.ts';

export const SUBJECT_GROUP_READ='subject_groups.read';
export const SUBJECT_GROUP_MANAGE='subject_groups.manage';
export const SUBJECT_GROUP_PAGE=20;
export const subjectGroupId=z.uuid().transform(id=>id.toLowerCase());
export const subjectGroupCode=z.string().regex(/^[A-Z0-9][A-Z0-9_-]{0,23}$/);
export const subjectGroupCodeInput=z.string().max(24).regex(/^[A-Za-z0-9][A-Za-z0-9_-]{0,23}$/).transform(value=>value.toUpperCase()).pipe(subjectGroupCode);
export const subjectGroupYearScope=z.strictObject({schoolId:subjectGroupId,yearId:subjectGroupId});
export const subjectGroupExactScope=subjectGroupYearScope.extend({groupCode:subjectGroupCode});
export const subjectGroupLabel=z.string().max(256).transform(label=>label.trim().normalize('NFC')).refine(value=>
  [...value].length<=80&&/^[\p{L}\p{N}][\p{L}\p{M}\p{N} .&()/'’+-]*$/u.test(value)&&!value.toLowerCase().includes('www.'));
export const subjectGroupCatalog=z.array(subjectSchema).max(400).refine(rows=>new Set(rows.map(row=>row.id)).size===rows.length);
const subject=z.strictObject(subjectSchema.shape);
const memberList=z.array(subject).min(1).max(16).refine(rows=>new Set(rows.map(row=>row.id)).size===rows.length);
const choiceList=z.array(subjectGroupId).min(1).max(16).refine(ids=>new Set(ids).size===ids.length);
const revision=z.number().int().min(1).max(Number.MAX_SAFE_INTEGER);
const expected=z.number().int().min(0).max(Number.MAX_SAFE_INTEGER-1);
export const subjectGroupHeader=z.strictObject({code:subjectGroupCode,label:subjectGroupLabel,state:z.enum(['ACTIVE','RETIRED']),revision});
export const subjectGroupDetail=subjectGroupHeader.extend({subjects:memberList});
export const subjectGroupEdit=z.strictObject({expectedRevision:expected,label:subjectGroupLabel,subjectIds:choiceList});
export const subjectGroupRetire=z.strictObject({expectedRevision:expected.min(1)});
export const subjectGroupReviewedChoices=memberList;
export type SubjectGroupYearScope=z.output<typeof subjectGroupYearScope>;
export type SubjectGroupExactScope=z.output<typeof subjectGroupExactScope>;
export type SubjectGroupCatalogItem=z.output<typeof subjectSchema>;
export type SubjectGroupHeader=z.output<typeof subjectGroupHeader>;
export type SubjectGroupDetail=z.output<typeof subjectGroupDetail>;
export type SubjectGroupEdit=z.output<typeof subjectGroupEdit>;
export type SubjectGroupRetire=z.output<typeof subjectGroupRetire>;

export function canReadSubjectGroups(permissions:string[]){
  return permissions.includes('academics.read')&&permissions.includes(SUBJECT_GROUP_READ);
}
export function canManageSubjectGroups(permissions:string[]){
  return canReadSubjectGroups(permissions)&&permissions.includes('academics.manage')&&permissions.includes(SUBJECT_GROUP_MANAGE);
}
export function subjectGroupPath(schoolId:string,yearId?:string,groupCode?:string){
  const base='/workspace/'+subjectGroupId.parse(schoolId)+'/subject-groups';
  if(groupCode&&!yearId)throw Error('Exact academic year required');
  return base+(yearId?'/'+subjectGroupId.parse(yearId):'')+(groupCode?'/'+subjectGroupCode.parse(groupCode):'');
}
export function sameOrderedSubjects(a:readonly string[],b:readonly string[]){
  return a.length===b.length&&a.every((value,index)=>value===b[index]);
}
export function projectOrderedSubjects(catalog:readonly SubjectGroupCatalogItem[],ids:readonly string[]){
  const index=new Map(catalog.map(row=>[row.id,row]));
  const rows=ids.map(id=>index.get(id));
  return rows.every(row=>row!==undefined)?rows:null;
}
export function sameReviewedCatalogSubjects(a:readonly SubjectGroupCatalogItem[],b:readonly SubjectGroupCatalogItem[]){
  return a.length===b.length&&a.every((row,index)=>row.id===b[index].id&&row.code===b[index].code&&row.label===b[index].label);
}
export function sameSubjectGroup(a:SubjectGroupDetail,b:SubjectGroupDetail){
  return a.code===b.code&&a.label===b.label&&a.state===b.state&&a.revision===b.revision&&sameReviewedCatalogSubjects(a.subjects,b.subjects);
}
