import {z} from 'zod';
import {academicProgramsContent,academicProgramsExpectedRevision} from './academic-programs-draft-contracts';

export const ACADEMIC_PROGRAMS_PUBLISH='website.pages.publish';
export const programsPublicationAction=z.enum(['publish','withdraw']);
export type ProgramsPublicationAction=z.infer<typeof programsPublicationAction>;
const revision=z.number().int().min(1).max(Number.MAX_SAFE_INTEGER);
export const programsPublicationReview=z.strictObject({
  publicationRevision:z.number().int().min(0).max(Number.MAX_SAFE_INTEGER),publishedDraftRevision:revision.nullable(),
  draftRevision:revision.nullable(),draft:academicProgramsContent.nullable(),
  canPublish:z.boolean(),canWithdraw:z.boolean(),
}).refine(view=>
  (view.draftRevision===null)===(view.draft===null)&&
  (view.publishedDraftRevision===null||(view.publicationRevision>0&&view.draftRevision!==null&&view.publishedDraftRevision<=view.draftRevision))&&
  view.canWithdraw===(view.publishedDraftRevision!==null)&&
  (!view.canPublish||(view.draftRevision!==null&&view.draftRevision!==view.publishedDraftRevision)));
export const programsPublicationReceipt=z.strictObject({publicationRevision:revision,publishedDraftRevision:revision.nullable()});
export const programsPublicationSelection=z.strictObject({
  expectedPublicationRevision:academicProgramsExpectedRevision,expectedDraftRevision:revision,
});
export type ProgramsPublicationSelection=z.infer<typeof programsPublicationSelection>;
export function selectProgramsPublication(view:z.infer<typeof programsPublicationReview>,action:ProgramsPublicationAction) {
  if(!(action==='publish'?view.canPublish:view.canWithdraw))return null;
  const selected=programsPublicationSelection.safeParse({expectedPublicationRevision:view.publicationRevision,
    expectedDraftRevision:action==='publish'?view.draftRevision:view.publishedDraftRevision});
  return selected.success?selected.data:null;
}
