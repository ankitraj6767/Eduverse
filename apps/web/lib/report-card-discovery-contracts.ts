import { z } from 'zod';

export const REPORT_CARD_COHORT_PAGE = 24;
export const REPORT_CARD_ROSTER_PAGE = 24;
const id = z.uuid();
const label = z.string().trim().min(1).max(120);
const cohortCursor = z.string().length(73).refine((value) => {
  if (value !== value.toLowerCase() || value[36] !== '~') return false;
  return id.safeParse(value.slice(0, 36)).success && id.safeParse(value.slice(37)).success;
});
export const reportCardCohortSchema = z.object({
  cursor: cohortCursor, yearId: id, yearLabel: label, termId: id, termLabel: label,
  classId: id, classLabel: label, section: z.string().trim().min(1).max(80),
}).refine(({ cursor, termId, classId }) => cursor === termId + '~' + classId);
export const reportCardRosterRowSchema = z.object({ studentId: id, studentName: z.string().trim().min(1).max(160) });
export const reportCardDiscoveryQuery = z.object({ cohort: cohortCursor.optional(), cohortAfter: cohortCursor.optional(), after: id.optional() })
  .refine(({ cohort, after }) => !after || !!cohort);

export type ReportCardCohort = z.output<typeof reportCardCohortSchema>;
type DiscoveryQuery = z.output<typeof reportCardDiscoveryQuery>;

export function reportCardDiscoveryUrl(school: string, query: DiscoveryQuery = {}) {
  const values = new URLSearchParams({
    ...(query.cohort ? { cohort: query.cohort } : {}),
    ...(query.cohortAfter ? { cohortAfter: query.cohortAfter } : {}),
    ...(query.after ? { after: query.after } : {}),
  });
  return '/workspace/' + school + '/report-cards' + (values.size ? '?' + values : '');
}

/** Return-only discovery context; never used to authorize or select a draft. */
export function draftRosterSourceForTerm(query: Record<string, string | string[] | undefined>, termId: string) {
  const parsed = reportCardDiscoveryQuery.safeParse({cohort:query.roster, cohortAfter:query.rosterCohortAfter, after:query.rosterAfter});
  return parsed.success && parsed.data.cohort?.startsWith(termId + '~') ? parsed.data : undefined;
}
export function draftRosterSource(query: Record<string, string | string[] | undefined>, termId: string, classId: string) {
  const source = draftRosterSourceForTerm(query, termId);
  return source?.cohort === termId + '~' + classId ? source : undefined;
}

export function withDraftRosterSource(draftPath: string, source?: DiscoveryQuery) {
  if (!source?.cohort) return draftPath;
  const suffix = new URLSearchParams({
    roster: source.cohort,
    ...(source.cohortAfter ? { rosterCohortAfter: source.cohortAfter } : {}),
    ...(source.after ? { rosterAfter: source.after } : {}),
  });
  const fragmentAt = draftPath.indexOf('#');
  const target = fragmentAt === -1 ? draftPath : draftPath.slice(0, fragmentAt);
  const fragment = fragmentAt === -1 ? '' : draftPath.slice(fragmentAt);
  return target + (target.includes('?') ? '&' : '?') + suffix + fragment;
}
