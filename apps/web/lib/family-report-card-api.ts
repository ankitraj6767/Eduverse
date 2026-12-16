import 'server-only';
import { z } from 'zod';
import { response } from './api';
import { linkedChildren } from './guardian-api';
import { hasExactPrivatePdfCacheControl } from './family-report-pdf-api';
import { ownStudentSchema } from './student-homework-contracts';
import {
  FAMILY_REPORT_PAGE, InvalidReleasedReportPage, familyReportCard, familyReportSummary, orderedLinkedReportChildren, parseReleasedReportPage, type FamilyReportSummary,
} from './family-report-card-contracts';

const root = (school: string) => '/api/v1/schools/' + z.uuid().parse(school);
const childPath = (child?: string) => child ? '/children/' + z.uuid().parse(child) : '';
function isCompleteReportJson(result: Response) {
  const media = result.headers.get('content-type')?.split(';', 1)[0].trim().toLowerCase();
  return result.status === 200 && !result.headers.has('content-range') && media === 'application/json';
}
export class InvalidReportStudentProof extends Error {
  constructor() { super('Invalid own report student proof'); }
}

export async function reportOwnStudent(token: string, school: string) {
  const result = await response(root(school) + '/my-student', token);
  if (!isCompleteReportJson(result)) {
    void result.body?.cancel().catch(() => {});
    throw new InvalidReportStudentProof();
  }
  const body: unknown = await result.json().catch((error: unknown) => {
    if (error instanceof SyntaxError) throw new InvalidReportStudentProof();
    throw error;
  });
  const own = ownStudentSchema.safeParse(body);
  if (!own.success) throw new InvalidReportStudentProof();
  return own.data;
}

export async function reportLinkedChildren(token: string, school: string, after?: string, size?: number) {
  const rows = await linkedChildren(token, school, after, size, { requireCompleteResponse: true });
  if (!orderedLinkedReportChildren(rows, after)) throw new Error('Unexpected linked report learner page');
  return rows;
}

export async function releasedReportSummaries(token: string, school: string, child?: string, after?: string,
    verification?: {forPdfReproof?: boolean}) {
  const options = new URLSearchParams({ limit: String(FAMILY_REPORT_PAGE + 1), ...(after ? { after: z.uuid().parse(after) } : {}) });
  const result = await response(root(school) + '/my-report-cards' + childPath(child) + '?' + options, token);
  // A cached list is not a current basis for requesting PDF generation.
  if (!isCompleteReportJson(result) || (verification?.forPdfReproof && !hasExactPrivatePdfCacheControl(result.headers))) {
    void result.body?.cancel().catch(() => {});
    throw new InvalidReleasedReportPage();
  }
  const body: unknown = await result.json().catch((error: unknown) => {
    if (error instanceof SyntaxError) throw new InvalidReleasedReportPage();
    throw error;
  });
  return parseReleasedReportPage(body, after);
}
export class InvalidReleasedReportDetail extends Error {
  constructor() { super('Invalid released report detail'); }
}

export async function releasedReport(token: string, school: string, selected: FamilyReportSummary, child?: string) {
  const path = root(school) + '/academic-years/' + z.uuid().parse(selected.yearId) + '/terms/' +
    z.uuid().parse(selected.termId) + '/my-report-card';
  const result = await response(path + childPath(child) + '/exact', token, undefined, 'GET', {
    cursor: z.uuid().parse(selected.cursor).toLowerCase(),
    version: String(familyReportSummary.shape.version.parse(selected.version)),
  });
  const cacheControl = result.headers.get('cache-control');
  // The native exact-read route emits a bare no-store directive. A matching
  // version in a cached body is not a fresh confirmation of this release.
  const noStore = cacheControl !== null && !cacheControl.includes('"') &&
    cacheControl.split(',').some(value => value.trim().toLowerCase() === 'no-store');
  if (!isCompleteReportJson(result) || !noStore) {
    void result.body?.cancel().catch(() => {});
    throw new InvalidReleasedReportDetail();
  }
  const body: unknown = await result.json().catch((error: unknown) => {
    if (error instanceof SyntaxError) throw new InvalidReleasedReportDetail();
    throw error;
  });
  const detail = familyReportCard.safeParse(body);
  if (!detail.success) throw new InvalidReleasedReportDetail();
  return detail.data;
}
