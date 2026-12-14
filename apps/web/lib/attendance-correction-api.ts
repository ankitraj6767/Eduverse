import 'server-only';
import { z } from 'zod';
import { ApiError, response } from './api';
import {
  CORRECTION_PAGE, correctionExactCursor, correctionCapabilities, correctionScope, correctionView, officialCorrectionMark, sourceMark, type CorrectionScope, type CorrectionRequest, type CorrectionDecision,
} from './attendance-correction-contracts';

function path(input: CorrectionScope) {
  const { schoolId, yearId, classId, date } = correctionScope.parse(input);
  return '/api/v1/schools/' + schoolId + '/academic-years/' + yearId + '/classes/' + classId + '/attendance/' + date + '/corrections';
}
export async function attendanceCorrectionCapabilities(token: string, scope: CorrectionScope) {
  const result = await response(path(scope) + '/capabilities', token);
  return correctionCapabilities.parse(await result.json());
}
export async function maybeAttendanceCorrectionCapabilities(token: string, scope: CorrectionScope) {
  try { return await attendanceCorrectionCapabilities(token, scope); }
  catch (error) {
    if (error instanceof ApiError && [400, 403, 404].includes(error.status)) return null;
    throw error;
  }
}
// The roster itself has already passed its authorizing read. A transient failure
// of the optional policy lookup must neither blank it nor imply edits are safe.
export async function attendanceCorrectionOptions(token: string, scope: CorrectionScope) {
  try {
    return { kind: 'available', capabilities: await maybeAttendanceCorrectionCapabilities(token, scope) } as const;
  } catch (error) {
    if ((error instanceof ApiError && error.status >= 500 && error.status < 600) ||
        (error instanceof DOMException && error.name === 'TimeoutError')) {
      return { kind: 'temporarily-unavailable' } as const;
    }
    throw error;
  }
}
// Both endpoints page by PostgreSQL's ascending UUID order, exclusive of
// their independent cursors. A replayed page must not select a mark or next link.
function orderedCorrectionPage<T>(rows: T[], after: string | undefined, key: (row: T) => string): T[] {
  let previous = after?.toLowerCase();
  for (const row of rows) {
    const current = key(row).toLowerCase();
    if (previous !== undefined && current <= previous) throw new Error('Unexpected attendance correction page order');
    previous = current;
  }
  return rows;
}
export async function attendanceCorrectionSourceMarks(token: string, scope: CorrectionScope, after?: string) {
  const query = new URLSearchParams({ limit: String(CORRECTION_PAGE + 1), ...(after ? { after: z.uuid().parse(after) } : {}) });
  const rows = z.array(sourceMark).max(CORRECTION_PAGE + 1)
    .parse(await (await response(path(scope) + '/source-marks?' + query, token)).json());
  return orderedCorrectionPage(rows, after, ({ studentId }) => studentId);
}
export async function attendanceCorrections(token: string, scope: CorrectionScope, after?: string) {
  const query = new URLSearchParams({ limit: String(CORRECTION_PAGE + 1), ...(after ? { after: z.uuid().parse(after) } : {}) });
  const rows = z.array(correctionView).max(CORRECTION_PAGE + 1)
    .parse(await (await response(path(scope) + '?' + query, token)).json());
  return orderedCorrectionPage(rows, after, ({ id }) => id);
}
export async function proposeCorrection(token: string, scope: CorrectionScope, body: CorrectionRequest) {
  const result = await response(path(scope), token, body, 'POST');
  const row = correctionView.parse(await result.json());
  if (result.status !== 201 || row.studentId !== body.studentId || row.requestedStatus !== body.requestedStatus ||
      row.originalRevision !== body.expectedMarkRevision || row.reason !== body.reason || row.state !== 'PENDING' || row.canDecide)
    throw new Error('Unexpected attendance request identity');
  return row;
}
export async function decideCorrection(token: string, scope: CorrectionScope, id: string, body: CorrectionDecision) {
  const receipt = await response(path(scope) + '/' + z.uuid().parse(id) + '/decision', token, body, 'PUT');
  const media = receipt.headers.get('Content-Type')?.split(';', 1)[0]?.trim().toLowerCase();
  const directives = (receipt.headers.get('Cache-Control') ?? '').split(',').map((value) => value.trim().toLowerCase());
  const privateDirectives = ['no-store', 'private', 'no-cache', 'max-age=0', 'must-revalidate'];
  if (receipt.status !== 200 || receipt.headers.has('Content-Range') || media !== 'application/json' ||
      !directives.includes('no-store') || !directives.every((directive) => privateDirectives.includes(directive))) {
    void receipt.body?.cancel().catch(() => {});
    throw new Error('Incomplete attendance correction decision receipt');
  }
  const row = correctionView.parse(await receipt.json());
  if (row.id !== id || row.state !== (body.decision === 'APPROVE' ? 'APPROVED' : 'REJECTED') || row.revision !== 1 ||
      row.decisionReason !== body.reason || row.canDecide)
    throw new Error('Unexpected attendance correction decision');
  return row;
}

export class CorrectionReadResponseError extends Error {
  constructor() { super('Exact attendance response could not be verified'); }
}

// Only saved correction rows have the native private JSON receipt envelope.
function isPrivateCorrectionReceipt(result: Response) {
  const rawMedia = result.headers.get('Content-Type');
  const media = rawMedia?.split(';', 1)[0]?.trim().toLowerCase();
  const directives = (result.headers.get('Cache-Control') ?? '').split(',').map((value) => value.trim().toLowerCase());
  const privateDirectives = ['no-store', 'private', 'no-cache', 'max-age=0', 'must-revalidate'];
  return media === 'application/json' && !rawMedia?.includes(',') &&
    directives.includes('no-store') && directives.every((directive) => privateDirectives.includes(directive));
}

async function exactRow<T>(token: string, endpoint: string, rawId: string, schema: z.ZodType<T>, rowId: (row: T) => string,
    envelope?: (result: Response) => boolean) {
  const id = z.uuid().parse(rawId).toLowerCase();
  const after = correctionExactCursor(id);
  const query = new URLSearchParams({ limit: '1', ...(after ? { after } : {}) });
  const result = await response(endpoint + '?' + query, token);
  if (result.status !== 200 || result.headers.has('content-range') || (envelope && !envelope(result))) {
    void result.body?.cancel().catch(() => {});
    throw new CorrectionReadResponseError();
  }
  const [row] = z.array(schema).max(1).parse(await result.json());
  if (!row) return null;
  const actual = rowId(row).toLowerCase();
  if (after !== null && actual <= after) throw new CorrectionReadResponseError();
  return actual === id ? row : null;
}

export function exactAttendanceCorrection(token: string, scope: CorrectionScope, id: string) {
  return exactRow(token, path(scope), id, correctionView, (row) => row.id, isPrivateCorrectionReceipt);
}

export function exactOfficialCorrectionMark(token: string, scope: CorrectionScope, studentId: string) {
  return exactRow(token, path(scope).slice(0, -'/corrections'.length), studentId, officialCorrectionMark, (row) => row.studentId);
}
