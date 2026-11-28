import 'server-only';
import { response } from './api';
import { reportCardScopeSchema, type ReportCardScope } from './report-card-draft-contracts';
import { reportReviewReceiptMatches, reviewedReportSchema, type ReviewedReport, type ReportReviewInput } from './report-card-review-contracts';

function path(scope: ReportCardScope) {
  const { schoolId, yearId, termId, studentId } = reportCardScopeSchema.parse(scope);
  return '/api/v1/schools/' + schoolId + '/academic-years/' + yearId + '/terms/' + termId + '/students/' + studentId + '/report-card/review';
}
export async function reviewedReport(token: string, scope: ReportCardScope) {
  return reviewedReportSchema.parse(await (await response(path(scope), token)).json());
}
export async function changeReportReview(token: string, scope: ReportCardScope, input: ReportReviewInput, previous: ReviewedReport) {
  const result = reviewedReportSchema.parse(await (await response(path(scope), token, input, 'PUT')).json());
  if (!reportReviewReceiptMatches(previous, input, result))
    throw new Error('Unexpected report review status');
  return result;
}
