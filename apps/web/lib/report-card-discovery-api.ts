import 'server-only';
import { z } from 'zod';
import { response } from './api';
import {
  REPORT_CARD_COHORT_PAGE, REPORT_CARD_ROSTER_PAGE, reportCardCohortSchema, reportCardRosterRowSchema, type ReportCardCohort,
} from './report-card-discovery-contracts';

const schoolPath = (school: string) => '/api/v1/schools/' + z.uuid().parse(school);
const pageParams = (size: number, after?: string) => new URLSearchParams({ limit: String(size + 1), ...(after ? { after } : {}) });

// Fixed-width UUID text in lowercase preserves the API's PostgreSQL UUID
// order, including term~class tuple cursors. Verify the lookahead too.
function advancesPage(keys: readonly string[], after?: string) {
  let prior = after?.toLowerCase();
  for (const key of keys) {
    const next = key.toLowerCase();
    if (prior !== undefined && next <= prior) return false;
    prior = next;
  }
  return true;
}

export class UnverifiedStaffReportPage extends Error {
  constructor() { super('The exact staff report-card page could not be verified'); }
}
async function completeStaffReportPage(token: string, path: string): Promise<unknown> {
  const reply = await response(path, token);
  const mime = reply.headers.get('content-type')?.split(';')[0]?.trim().toLowerCase();
  if (reply.status !== 200 || reply.headers.has('Content-Range') || mime !== 'application/json') {
    void reply.body?.cancel().catch(() => {});
    throw new UnverifiedStaffReportPage();
  }
  try { return await reply.json(); }
  catch { throw new UnverifiedStaffReportPage(); }
}

export async function reportCardCohorts(token: string, school: string, after?: string) {
  const path = schoolPath(school) + '/report-card-cohorts?' + pageParams(REPORT_CARD_COHORT_PAGE, after);
  const page = z.array(reportCardCohortSchema).max(REPORT_CARD_COHORT_PAGE + 1)
    .refine((items) => advancesPage(items.map(({ cursor }) => cursor), after))
    .safeParse(await completeStaffReportPage(token, path));
  if (!page.success) throw new UnverifiedStaffReportPage();
  return page.data;
}

export async function reportCardRoster(token: string, school: string, cohort: ReportCardCohort, after?: string) {
  const { yearId, termId, classId } = reportCardCohortSchema.parse(cohort);
  const path = schoolPath(school) + '/academic-years/' + yearId + '/terms/' + termId + '/classes/' + classId +
    '/report-card-roster?' + pageParams(REPORT_CARD_ROSTER_PAGE, after);
  const page = z.array(reportCardRosterRowSchema).max(REPORT_CARD_ROSTER_PAGE + 1)
    .refine((items) => advancesPage(items.map(({ studentId }) => studentId), after))
    .safeParse(await completeStaffReportPage(token, path));
  if (!page.success) throw new UnverifiedStaffReportPage();
  return page.data;
}
