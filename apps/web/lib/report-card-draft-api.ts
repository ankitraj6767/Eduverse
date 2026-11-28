import 'server-only';
import { ApiError, response } from './api';
import { reportCardContextSchema, reportCardDraftSchema, reportCardScopeSchema, type ReportCardDraftInput, type ReportCardScope } from './report-card-draft-contracts';
import type { ReportTemplate } from './report-template-contracts';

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
export async function saveReportCardDraft(token: string, scope: ReportCardScope, input: ReportCardDraftInput,
  priorCardId: string | null, template: Pick<ReportTemplate, 'label' | 'sections'>) {
  const result = reportCardDraftSchema.parse(await (await response(path(scope), token, input, 'PUT')).json());
  if (result.version !== input.expectedRevision + 1 || result.version !== result.cardRevision || result.templateId !== input.templateId ||
      (priorCardId !== null && result.id !== priorCardId) ||
      result.content.teacherRemarks !== input.teacherRemarks || result.content.principalRemarks !== input.principalRemarks ||
      result.content.templateLabel !== template.label || result.content.sections.length !== template.sections.length ||
      result.content.sections.some(({kind, heading}, index) =>
        kind !== template.sections[index].kind || heading !== template.sections[index].heading)) {
    throw new Error('Unexpected saved report card receipt');
  }
  return result;
}
