import { createHash } from 'node:crypto';

const javaWhitespace = String.raw`[\u0009-\u000d\u001c-\u0020\u1680\u2000-\u2006\u2008-\u200a\u2028\u2029\u205f\u3000]`;
const stripEdges = new RegExp(`^${javaWhitespace}+|${javaWhitespace}+$`, 'gu');
export const normalizedFeedbackComment = (comment: string) => comment.replace(stripEdges, '');

type Draft = { submissionRevision: number; score: number; maxScore: number; comment: string };
type Feedback = Draft & { revision: number; published: boolean };

export function homeworkDraftDigest(row: Draft) {
  return createHash('sha256').update('eduverse:homework-reviewed-draft-v1\0')
    .update(JSON.stringify([row.submissionRevision, row.score, row.maxScore, normalizedFeedbackComment(row.comment)]))
    .digest('hex');
}
export function sameCurrentHomeworkDraft(review: { expectedNext: number; digest: string }, row: Feedback | null) {
  return row !== null && row.revision === review.expectedNext && !row.published && homeworkDraftDigest(row) === review.digest;
}
