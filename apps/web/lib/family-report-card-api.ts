import 'server-only';
import { z } from 'zod';
import { response } from './api';
import { linkedChildren } from './guardian-api';
import {
  FAMILY_REPORT_PAGE, InvalidReleasedReportPage, familyReportCard, familyReportSummary, parseReleasedReportPage, type FamilyReportSummary,
} from './family-report-card-contracts';

const root = (school: string) => '/api/v1/schools/' + z.uuid().parse(school);
const childPath = (child?: string) => child ? '/children/' + z.uuid().parse(child) : '';
export async function reportLinkedChildren(token: string, school: string, after?: string, size?: number) {
  const rows = await linkedChildren(token, school, after, size);
  // Match the existing database's after-exclusive UUID order, including the lookahead.
  let previous = after?.toLowerCase();
  for (const { studentId } of rows) {
    const id = studentId.toLowerCase();
    if (previous !== undefined && id <= previous) throw new Error('Unexpected linked report learner page');
    previous = id;
  }
  return rows;
}

export async function releasedReportSummaries(token: string, school: string, child?: string, after?: string) {
  const options = new URLSearchParams({ limit: String(FAMILY_REPORT_PAGE + 1), ...(after ? { after: z.uuid().parse(after) } : {}) });
  const result = await response(root(school) + '/my-report-cards' + childPath(child) + '?' + options, token);
  if (result.status !== 200 || result.headers.has('content-range')) throw new InvalidReleasedReportPage();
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
  const result = child
    ? await response(path + childPath(child), token)
    : await response(path + '/exact', token, undefined, 'GET', {
      cursor: z.uuid().parse(selected.cursor).toLowerCase(),
      version: String(familyReportSummary.shape.version.parse(selected.version)),
    });
  if (result.status !== 200 || result.headers.has('content-range')) {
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
