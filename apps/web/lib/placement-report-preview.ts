import 'server-only';
import { createHash } from 'node:crypto';
import { EncryptJWT, jwtDecrypt } from 'jose';
import { z } from 'zod';
import { canOpenAcademicPlacement } from './academic-placement-entry.ts';
import { exactYearPlacement } from './academic-placement-api.ts';
import { response } from './api.ts';
import { schoolIdSchema } from './contracts.ts';
import { REPORT_CARD_COHORT_PAGE, reportCardCohortSchema, reportCardDiscoveryQuery, reportCardDiscoveryUrl } from './report-card-discovery-contracts.ts';
import { REPORT_CARD_DRAFT, reportCardContextSchema, reportCardScopeSchema } from './report-card-draft-contracts.ts';

const issuer = 'eduverse-web';
const audience = 'eduverse-placement-report-preview';
export const placementReportScope = z.strictObject({ school: schoolIdSchema, year: schoolIdSchema, classId: schoolIdSchema, student: schoolIdSchema });
type PlacementReportScope = z.output<typeof placementReportScope>;
const ticketClaims = placementReportScope.extend({ binding: z.string().regex(/^[a-f0-9]{64}$/) });
const sessionBinding = (token: string) => createHash('sha256').update(token).digest('hex');
export const placementReportToken = z.string().min(80).max(1000)
  .regex(/^[A-Za-z0-9_-]+\.\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/);

export function canPreviewPlacementReport(permissions: readonly string[]) {
  return canOpenAcademicPlacement(permissions) && permissions.includes('admissions.read') && permissions.includes(REPORT_CARD_DRAFT);
}

export async function sealPlacementReport(key: Uint8Array, token: string, scope: PlacementReportScope) {
  return placementReportToken.parse(await new EncryptJWT(ticketClaims.parse({ ...scope, binding: sessionBinding(token) }))
    .setProtectedHeader({ alg: 'dir', enc: 'A256GCM' }).setIssuer(issuer).setAudience(audience)
    .setIssuedAt().setExpirationTime('10m').encrypt(key));
}

export async function openPlacementReport(key: Uint8Array, token: string, school: string, raw: unknown) {
  const selection = placementReportToken.safeParse(raw);
  if (!selection.success) return null;
  try {
    const { payload } = await jwtDecrypt(selection.data, key, { issuer, audience, keyManagementAlgorithms: ['dir'],
      contentEncryptionAlgorithms: ['A256GCM'], requiredClaims: ['iat', 'exp'], maxTokenAge: '10m' });
    const claim = ticketClaims.parse({ school: payload.school, year: payload.year, classId: payload.classId,
      student: payload.student, binding: payload.binding });
    if (claim.school !== school || claim.binding !== sessionBinding(token)) return null;
    return { school: claim.school, year: claim.year, classId: claim.classId, student: claim.student };
  } catch {
    return null;
  }
}

type CohortQuery = Pick<z.output<typeof reportCardDiscoveryQuery>, 'cohort' | 'cohortAfter'>;

export function placementReportUrl(school: string, ticket: string, query: CohortQuery = {}) {
  const href = reportCardDiscoveryUrl(schoolIdSchema.parse(school), query);
  return href + (href.includes('?') ? '&' : '?') + new URLSearchParams({ reportPlacement: placementReportToken.parse(ticket) });
}

export async function hasCurrentReportPlacement(token: string, scope: PlacementReportScope) {
  const current = await exactYearPlacement(token, scope.school, scope.student, scope.year);
  return current.kind === 'placed' && current.placement.yearId === scope.year && current.placement.classId === scope.classId;
}

async function exactJson(result: Response): Promise<unknown> {
  if (result.status !== 200 || result.headers.has('Content-Range')) {
    void result.body?.cancel().catch(() => {});
    return null;
  }
  return result.json();
}

// One existing native keyset page, with a single lookahead; no scan to find a matching term.
export async function placementReportCohorts(token: string, school: string, after?: string) {
  const cursor = reportCardDiscoveryQuery.parse({ cohortAfter: after }).cohortAfter;
  const query = new URLSearchParams({ limit: String(REPORT_CARD_COHORT_PAGE + 1), ...(cursor ? { after: cursor } : {}) });
  const body = await exactJson(await response('/api/v1/schools/' + schoolIdSchema.parse(school) + '/report-card-cohorts?' + query, token));
  const parsed = z.array(reportCardCohortSchema).max(REPORT_CARD_COHORT_PAGE + 1).safeParse(body);
  if (!parsed.success) return null;
  let previous = cursor ?? '';
  for (const { cursor: current } of parsed.data) {
    if (current <= previous) return null;
    previous = current;
  }
  return parsed.data;
}

export function placementReportChoices(scope: PlacementReportScope, page: NonNullable<Awaited<ReturnType<typeof placementReportCohorts>>>) {
  const visible = page.slice(0, REPORT_CARD_COHORT_PAGE);
  const next = page.length > REPORT_CARD_COHORT_PAGE ? visible.at(-1)?.cursor : undefined;
  return { choices: visible.filter((row) => row.yearId === scope.year && row.classId === scope.classId), next };
}

export async function exactPlacementReportContext(token: string, placement: PlacementReportScope, term: string) {
  const { schoolId, yearId, termId, studentId } = reportCardScopeSchema.parse({
    schoolId: placement.school, yearId: placement.year, termId: term, studentId: placement.student,
  });
  const path = '/api/v1/schools/' + schoolId + '/academic-years/' + yearId + '/terms/' + termId + '/students/' + studentId + '/report-card/context';
  const parsed = reportCardContextSchema.safeParse(await exactJson(await response(path, token)));
  return parsed.success && parsed.data.classId === placement.classId ? parsed.data : null;
}
