import 'server-only';
import { z } from 'zod';
import { response } from './api';
import {
  REPORT_CARD_COHORT_PAGE, REPORT_CARD_ROSTER_PAGE, reportCardCohortSchema, reportCardRosterRowSchema, type ReportCardCohort,
} from './report-card-discovery-contracts';

const schoolPath = (school: string) => '/api/v1/schools/' + z.uuid().parse(school);
const pageParams = (size: number, after?: string) => new URLSearchParams({ limit: String(size + 1), ...(after ? { after } : {}) });

export async function reportCardCohorts(token: string, school: string, after?: string) {
  const path = schoolPath(school) + '/report-card-cohorts?' + pageParams(REPORT_CARD_COHORT_PAGE, after);
  return z.array(reportCardCohortSchema).max(REPORT_CARD_COHORT_PAGE + 1)
    .refine((items) => new Set(items.map(({ cursor }) => cursor)).size === items.length)
    .parse(await (await response(path, token)).json());
}

export async function reportCardRoster(token: string, school: string, cohort: ReportCardCohort, after?: string) {
  const { yearId, termId, classId } = reportCardCohortSchema.parse(cohort);
  const path = schoolPath(school) + '/academic-years/' + yearId + '/terms/' + termId + '/classes/' + classId +
    '/report-card-roster?' + pageParams(REPORT_CARD_ROSTER_PAGE, after);
  return z.array(reportCardRosterRowSchema).max(REPORT_CARD_ROSTER_PAGE + 1)
    .refine((items) => new Set(items.map(({ studentId }) => studentId)).size === items.length)
    .parse(await (await response(path, token)).json());
}
