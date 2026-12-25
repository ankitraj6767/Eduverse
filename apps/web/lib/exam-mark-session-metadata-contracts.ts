import {z} from 'zod';
import {EXAMS_MANAGE} from './exam-contracts';
import {MARK_GRANTS,markSessionSchema} from './exam-mark-contracts';
const uuid=z.uuid().refine(v=>v===v.toLowerCase()&&v!=='00000000-0000-0000-0000-000000000000');
export const exactMarkMetadataScope=z.strictObject({school:uuid,exam:uuid});
export type ExactMarkMetadataScope=z.output<typeof exactMarkMetadataScope>;
export const exactMarkMetadata=markSessionSchema.extend({id:uuid}).strict();
export type ExactMarkMetadata=z.output<typeof exactMarkMetadata>;
export type MarkMetadataObservation={kind:'found';value:ExactMarkMetadata}|{kind:'unavailable'};
export const metadataGrants=(permissions:readonly string[])=>[EXAMS_MANAGE,...MARK_GRANTS].filter(g=>permissions.includes(g));
export const markMetadataPath=(school:string)=>'/workspace/'+uuid.parse(school)+'/exam-marks/session-check';
export const markMetadataApiPath=(raw:ExactMarkMetadataScope)=>{
  const {school,exam}=exactMarkMetadataScope.parse(raw);
  return '/api/v1/schools/'+school+'/exam-mark-sessions/'+exam;
};
