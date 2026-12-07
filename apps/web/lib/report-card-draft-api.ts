import 'server-only';
import { ApiError, response } from './api';
import { reportCardContextSchema, reportCardDraftSchema, reportCardScopeSchema, type ReportCardDraftInput, type ReportCardScope } from './report-card-draft-contracts';
import type { ReportTemplate } from './report-template-contracts';

function path(scope: ReportCardScope) {
  const { schoolId, yearId, termId, studentId } = reportCardScopeSchema.parse(scope);
  return '/api/v1/schools/' + schoolId + '/academic-years/' + yearId + '/terms/' + termId + '/students/' + studentId + '/report-card';
}

export class IncompleteDraftResponse extends Error {
  constructor() { super('Incomplete report draft response'); }
}

async function completeDraftJson(result: Response): Promise<unknown> {
  const media = result.headers.get('Content-Type')?.split(';', 1)[0].trim().toLowerCase();
  // A draft context, snapshot or write acknowledgment is one complete response.
  if (result.status !== 200 || result.headers.has('Content-Range') || media !== 'application/json') {
    void result.body?.cancel().catch(() => {});
    throw new IncompleteDraftResponse();
  }
  return result.json();
}

export async function reportCardContext(token: string, scope: ReportCardScope) {
  return reportCardContextSchema.parse(await completeDraftJson(await response(path(scope) + '/context', token)));
}
export async function reportCardDraft(token: string, scope: ReportCardScope, version?: number) {
  try {
    const query = version === undefined ? '' : '?' + new URLSearchParams({ version: String(version) });
    const draft = reportCardDraftSchema.parse(await completeDraftJson(await response(path(scope) + query, token)));
    if ((version !== undefined && draft.version !== version) || (version === undefined && draft.version !== draft.cardRevision)) {
      throw new Error('Unexpected report card version');
    }
    return draft;
  } catch (error) {
    if (error instanceof ApiError && error.status === 404) return null;
    throw error;
  }
}

// A lost write response can be followed by one exact read, never a write or a read of "latest".
export async function checkReportCardDraftVersion(token: string, scope: ReportCardScope, version: number) {
  if (!Number.isSafeInteger(version) || version < 1) return { kind: 'unavailable' as const };
  try {
    const result = await response(path(scope) + '?' + new URLSearchParams({ version: String(version) }), token);
    const read = reportCardDraftSchema.safeParse(await completeDraftJson(result));
    return read.success && read.data.version === version
      ? { kind: 'recorded' as const, draft: read.data }
      : { kind: 'unavailable' as const };
  } catch (error) {
    if (error instanceof ApiError && error.status === 404) return { kind: 'not-returned' as const };
    if (error instanceof IncompleteDraftResponse ||
        (error instanceof ApiError && (error.status === 429 || error.status >= 500)) ||
        error instanceof SyntaxError || error instanceof TypeError ||
        (error instanceof DOMException && (error.name === 'TimeoutError' || error.name === 'AbortError'))) {
      return { kind: 'unavailable' as const };
    }
    throw error;
  }
}

export async function saveReportCardDraft(token: string, scope: ReportCardScope, input: ReportCardDraftInput,
  priorCardId: string | null, template: Pick<ReportTemplate, 'label' | 'sections'>) {
  const result = reportCardDraftSchema.parse(await completeDraftJson(await response(path(scope), token, input, 'PUT')));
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
