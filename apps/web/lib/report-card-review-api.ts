import 'server-only';
import { isDeepStrictEqual } from 'node:util';
import { ApiError, response } from './api';
import { reportCardScopeSchema, type ReportCardScope } from './report-card-draft-contracts';
import { reportReviewReceiptMatches, reviewedReportSchema, type ReviewedReport, type ReportReviewInput } from './report-card-review-contracts';

function path(scope: ReportCardScope) {
  const { schoolId, yearId, termId, studentId } = reportCardScopeSchema.parse(scope);
  return '/api/v1/schools/' + schoolId + '/academic-years/' + yearId + '/terms/' + termId + '/students/' + studentId + '/report-card/review';
}
class IncompleteReviewResponse extends Error {
  constructor() { super('Incomplete report review response'); }
}

export function isReportReviewReadUnavailable(error: unknown) {
  return error instanceof IncompleteReviewResponse ||
    (error instanceof ApiError && error.status >= 500 && error.status < 600) ||
    (error instanceof DOMException && error.name === 'TimeoutError');
}

export async function reviewedReport(token: string, scope: ReportCardScope) {
  const result = await response(path(scope), token);
  // The current draft and review pointers are one synchronous exact snapshot.
  // An accepted or partial envelope cannot establish its read basis.
  if (result.status !== 200 || result.headers.has('Content-Range')) {
    await result.body?.cancel().catch(() => {});
    throw new IncompleteReviewResponse();
  }
  return reviewedReportSchema.parse(await result.json());
}
export async function changeReportReview(token: string, scope: ReportCardScope, input: ReportReviewInput, previous: ReviewedReport) {
  const receipt = await response(path(scope), token, input, 'PUT');
  // The server returns the completed review receipt synchronously. An
  // accepted or partial response leaves the outcome unknown.
  if (receipt.status !== 200 || receipt.headers.has('Content-Range')) {
    await receipt.body?.cancel().catch(() => {});
    throw new Error('Incomplete report review receipt');
  }
  const result = reviewedReportSchema.parse(await receipt.json());
  // Both endpoints read the same immutable stored snapshot for the same
  // version. Only withdrawal may legitimately return a newer private draft.
  const sameVersion = result.current.version === previous.current.version;
  if (result.current.version < previous.current.version ||
      (sameVersion && (result.current.templateId !== previous.current.templateId ||
        !isDeepStrictEqual(result.current.content, previous.current.content))) ||
      !reportReviewReceiptMatches(previous, input, result))
    throw new Error('Unexpected report review status');
  return result;
}
