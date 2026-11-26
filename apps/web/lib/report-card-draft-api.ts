import 'server-only';
import { ApiError, response } from './api';
import { reportCardContextSchema, reportCardDraftSchema, reportCardScopeSchema, type ReportCardDraftInput, type ReportCardScope } from './report-card-draft-contracts';

function path(scope: ReportCardScope) {
  const { schoolId, yearId, termId, studentId } = reportCardScopeSchema.parse(scope);
  return '/api/v1/schools/' + schoolId + '/academic-years/' + yearId + '/terms/' + termId + '/students/' + studentId + '/report-card';
}
export async function reportCardContext(token: string, scope: ReportCardScope) {
  return reportCardContextSchema.parse(await (await response(path(scope) + '/context', token)).json());
}
export async function reportCardDraft(token: string, scope: ReportCardScope, version?: number) {
  try {
    const query = version === undefined ? '' : '?' + new URLSearchParams({ version: String(version) });
    const draft = reportCardDraftSchema.parse(await (await response(path(scope) + query, token)).json());
    if ((version !== undefined && draft.version !== version) || (version === undefined && draft.version !== draft.cardRevision)) {
      throw new Error('Unexpected report card version');
    }
    return draft;
  } catch (error) {
    if (error instanceof ApiError && error.status === 404) return null;
    throw error;
  }
}
export async function saveReportCardDraft(token: string, scope: ReportCardScope, input: ReportCardDraftInput) {
  const result = reportCardDraftSchema.parse(await (await response(path(scope), token, input, 'PUT')).json());
  if (result.version !== input.expectedRevision + 1 || result.version !== result.cardRevision || result.templateId !== input.templateId) {
    throw new Error('Unexpected saved report card version');
  }
  return result;
}
