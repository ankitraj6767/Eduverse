import {z} from 'zod';

export const OBJECTIVES_READ='curriculum_objectives.read';
export const OBJECTIVES_DRAFT='curriculum_objectives.draft';
export const OBJECTIVES_PUBLISH='curriculum_objectives.publish';
export const OBJECTIVES_BASE='academics.read';
export const OBJECTIVE_GRANTS=[OBJECTIVES_READ,OBJECTIVES_DRAFT,OBJECTIVES_PUBLISH];
export const objectiveId=z.uuid().transform(id=>id.toLowerCase());
export const objectiveTuple=z.object({yearId:objectiveId,termId:objectiveId,classId:objectiveId,subjectId:objectiveId});
export const objectiveScope=objectiveTuple.extend({schoolId:objectiveId});
export const objectiveCapability=z.object({canRead:z.boolean(),canDraft:z.boolean(),canPublish:z.boolean()});
const label=z.string().trim().min(1).max(100);
export const objectiveContext=z.object({academicYearLabel:label,termLabel:label,classLabel:label,section:z.string().max(80),
  subjectCode:z.string().regex(/^[A-Z0-9][A-Z0-9_-]{0,23}$/),subjectLabel:label});
const unsafe=/[\p{Cc}\p{Cf}\p{Zl}\p{Zp}\p{Cs}]/u;
const markup=/<\/?\s*[\p{L}][^>]*>|<!--/u;
const address=/(?:\b[a-z][a-z0-9+.-]*:\/\/|\b(?:mailto|tel|javascript|data):|\bwww\.|[\p{L}0-9._%+-]+@[\p{L}0-9.-]+|\b(?:[\p{L}0-9](?:[\p{L}0-9-]*[\p{L}0-9])?\.)+(?:[\p{L}]{2,24}|xn--[a-z0-9-]{1,59})\b)/iu;
const objectiveText=z.string().max(1024).refine(text=>!unsafe.test(text))
  .transform(text=>text.trim().normalize('NFC')).refine(text=>text.length>0&&[...text].length<=240&&!markup.test(text)&&!address.test(text));
export const objectiveList=z.array(objectiveText).min(1).max(12)
  .refine(rows=>new Set(rows.map(row=>row.toLowerCase())).size===rows.length);
const revision=z.number().int().min(1).max(Number.MAX_SAFE_INTEGER);
const expectedRevision=z.number().int().min(0).max(Number.MAX_SAFE_INTEGER-1);
export const objectivePublished=z.object({snapshotId:objectiveId,objectives:objectiveList});
export const objectiveDraft=objectivePublished.extend({revision,publishedId:objectiveId.nullable(),canPublish:z.boolean(),canWithdraw:z.boolean()})
  .refine(row=>(!row.canPublish||row.snapshotId!==row.publishedId)&&(!row.canWithdraw||row.publishedId!==null));
export const objectiveDraftUpdate=z.object({expectedRevision,objectives:objectiveList});
export const objectivePointerUpdate=z.object({expectedRevision:expectedRevision.min(1),snapshotId:objectiveId});
export const objectiveAction=z.enum(['publish','withdraw']);
export const objectiveReceipt=z.object({revision,snapshotId:objectiveId});
export type ObjectiveCapability=z.output<typeof objectiveCapability>;
export type ObjectiveScope=z.output<typeof objectiveScope>;
export type ObjectiveTuple=z.output<typeof objectiveTuple>;
export type ObjectiveContext=z.output<typeof objectiveContext>;
export type ObjectiveDraft=z.output<typeof objectiveDraft>;
export type ObjectivePublished=z.output<typeof objectivePublished>;
export type ObjectiveReceipt=z.output<typeof objectiveReceipt>;
export type ObjectiveDraftUpdate=z.output<typeof objectiveDraftUpdate>;
export type ObjectivePointerUpdate=z.output<typeof objectivePointerUpdate>;
export type ObjectiveAction=z.output<typeof objectiveAction>;

export function hasObjectiveAccess(permissions:string[]){
  return permissions.includes(OBJECTIVES_BASE)&&OBJECTIVE_GRANTS.some(grant=>permissions.includes(grant));
}
export function objectiveGrants(permissions:string[],caps:ObjectiveCapability){
  const base=permissions.includes(OBJECTIVES_BASE);
  return {canRead:base&&caps.canRead&&permissions.includes(OBJECTIVES_READ),
    canDraft:base&&caps.canDraft&&permissions.includes(OBJECTIVES_DRAFT),
    canPublish:base&&caps.canPublish&&permissions.includes(OBJECTIVES_PUBLISH)};
}
export function canWithdrawObjectivePointerOnly(grants:Pick<ObjectiveCapability,'canRead'|'canPublish'>,draft:ObjectiveDraft){
  return !grants.canRead&&grants.canPublish&&draft.canWithdraw&&draft.publishedId!==null&&draft.publishedId!==draft.snapshotId&&
    draft.revision<Number.MAX_SAFE_INTEGER;
}
export function matchesObjectiveWithdrawalPointer(grants:Pick<ObjectiveCapability,'canRead'|'canPublish'>,draft:ObjectiveDraft,review:ObjectivePointerUpdate){
  return canWithdrawObjectivePointerOnly(grants,draft)&&draft.revision===review.expectedRevision&&draft.publishedId===review.snapshotId;
}
export function objectiveWorkspacePath(schoolId:string,tuple?:ObjectiveTuple){
  const base='/workspace/'+objectiveId.parse(schoolId)+'/curriculum-objectives';
  if(!tuple)return base;
  const {yearId,termId,classId,subjectId}=objectiveTuple.parse(tuple);
  return base+'/'+yearId+'/'+termId+'/'+classId+'/'+subjectId;
}
export function sameObjectiveContext(a:ObjectiveContext,b:ObjectiveContext){
  return a.academicYearLabel===b.academicYearLabel&&a.termLabel===b.termLabel&&a.classLabel===b.classLabel&&
    a.section===b.section&&a.subjectCode===b.subjectCode&&a.subjectLabel===b.subjectLabel;
}
export function sameObjectiveText(a:string[],b:string[]){
  return a.length===b.length&&a.every((value,i)=>value===b[i]);
}
export function sameObjectiveDraft(a:ObjectiveDraft,b:ObjectiveDraft){
  return a.snapshotId===b.snapshotId&&a.revision===b.revision&&a.publishedId===b.publishedId&&sameObjectiveText(a.objectives,b.objectives);
}
export function sameObjectivePublication(a:ObjectivePublished,b:ObjectivePublished){
  return a.snapshotId===b.snapshotId&&sameObjectiveText(a.objectives,b.objectives);
}
