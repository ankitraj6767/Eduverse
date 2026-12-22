import {z} from 'zod';

export const CAMPUS_GRANT_MANAGER='campus_access.grants.manage';
export const campusGrantId=z.string().regex(/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/)
  .refine(value=>value!=='00000000-0000-0000-0000-000000000000');
// Manual FormData can substitute U+FFFD for malformed UTF-16. Never query a
// substituted subject. Do not trim, case-fold, or infer an account identifier.
export const knownCampusGrantSubject=z.string().min(1).max(255).regex(/^[^\p{Cc}\p{Cf}\p{Cs}\uFFFD]+$/u)
  .refine(value=>value===value.trim()&&value.length>0);
export const campusReviewFingerprint=z.string().regex(/^[a-f0-9]{64}$/);
export const campusReviewResponse=z.strictObject({reviewFingerprint:campusReviewFingerprint});
export const campusGrantFlag=z.strictObject({id:campusGrantId,revoked:z.boolean()});
export type CampusGrantFlag=z.output<typeof campusGrantFlag>;
export const campusIssueReview=z.strictObject({school:campusGrantId,campus:campusGrantId,subject:knownCampusGrantSubject,
  operationId:campusGrantId,reviewFingerprint:campusReviewFingerprint});
export type CampusIssueReview=z.output<typeof campusIssueReview>;
export const campusRevokeReview=z.strictObject({school:campusGrantId,campus:campusGrantId,grant:campusGrantId,revoked:z.literal(false)});
export type CampusRevokeReview=z.output<typeof campusRevokeReview>;
