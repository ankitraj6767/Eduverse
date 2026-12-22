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

async function completeReview(result: Response): Promise<ReviewedReport> {
  // Both the read basis and the write receipt must prove one complete
  // synchronous snapshot. Invalid content cannot establish review state.
  if (result.status !== 200 || result.headers.has('Content-Range') ||
      result.headers.get('Content-Type')?.split(';', 1)[0]?.trim().toLowerCase() !== 'application/json') {
    await result.body?.cancel().catch(() => {});
    throw new IncompleteReviewResponse();
  }
  const payload: unknown = await result.json().catch(() => {
    throw new IncompleteReviewResponse();
  });
  const parsed = reviewedReportSchema.safeParse(payload);
  if (!parsed.success) throw new IncompleteReviewResponse();
  return parsed.data;
}

export async function reviewedReport(token: string, scope: ReportCardScope) {
  const exactPath = path(scope);
  const result = await response(exactPath, token).catch((error: unknown) => {
    // An interrupted or throttled read is not a missing report. Preserve the
    // exact read-only retry; do not reinterpret authorization denials or PUTs.
    if ((error instanceof ApiError && error.status === 429) || error instanceof TypeError ||
        (error instanceof DOMException && error.name === 'AbortError')) {
      throw new IncompleteReviewResponse();
    }
    throw error;
  });
  return completeReview(result);
}

export async function changeReportReview(token: string, scope: ReportCardScope, input: ReportReviewInput, previous: ReviewedReport) {
  const wire = await response(path(scope), token, input, 'PUT');
  // Accept only the native private cache contract as manual release evidence.
  if (input.action === 'RELEASE') {
    const directives = wire.headers.get('Cache-Control')?.split(',').map(value => value.trim().toLowerCase()) ?? [];
    const allowed = new Set(['no-store', 'private', 'no-cache', 'max-age=0', 'must-revalidate']);
    if (!directives.includes('no-store') || new Set(directives).size !== directives.length ||
        !directives.every(value => allowed.has(value))) {
      await wire.body?.cancel().catch(() => {});
      throw new IncompleteReviewResponse();
    }
  }
  const result = await completeReview(wire);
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
