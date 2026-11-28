import 'server-only';
import { z } from 'zod';
import { response } from './api';
import {
  FAMILY_REPORT_PAGE, InvalidReleasedReportPage, familyReportCard, parseReleasedReportPage, type FamilyReportSummary,
} from './family-report-card-contracts';

const root = (school: string) => '/api/v1/schools/' + z.uuid().parse(school);
const childPath = (child?: string) => child ? '/children/' + z.uuid().parse(child) : '';
export async function releasedReportSummaries(token: string, school: string, child?: string, after?: string) {
  const options = new URLSearchParams({ limit: String(FAMILY_REPORT_PAGE + 1), ...(after ? { after: z.uuid().parse(after) } : {}) });
  const result = await response(root(school) + '/my-report-cards' + childPath(child) + '?' + options, token);
  const body: unknown = await result.json().catch((error: unknown) => {
    if (error instanceof SyntaxError) throw new InvalidReleasedReportPage();
    throw error;
  });
  return parseReleasedReportPage(body, after);
}
export async function releasedReport(token: string, school: string, selected: FamilyReportSummary, child?: string) {
  const path = root(school) + '/academic-years/' + z.uuid().parse(selected.yearId) + '/terms/' +
    z.uuid().parse(selected.termId) + '/my-report-card' + childPath(child);
  return familyReportCard.parse(await (await response(path, token)).json());
}
