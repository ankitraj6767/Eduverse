import 'server-only';
import { createHash } from 'node:crypto';
import { EncryptJWT, jwtDecrypt } from 'jose';
import { z } from 'zod';
import { ApiError } from './api';
import { assignedDraftSelection, readAssignedDraftContent, readAssignedReportJson, type AssignedDraftSelection } from './assigned-report-draft-wire';

export const APPROVE_ASSIGNED_REPORT = 'reports.cards.approve';
const issuer = 'eduverse-web', audience = 'eduverse-assigned-report-draft-preview-v1', ttl = '8m';
const id = z.uuid().refine((value) => value === value.toLowerCase());
const paired = z.string().length(73).refine((value) => value[36] === '~' && id.safeParse(value.slice(0,36)).success && id.safeParse(value.slice(37)).success);
const cohortKey = z.strictObject({schoolId:id, yearId:id, termId:id, classId:id});
const learnerKey = cohortKey.extend({studentId:id});
const cursorState = {cohortsAfter:paired.optional(), learnersAfter:id.optional()};
const states = z.discriminatedUnion('step', [
  z.strictObject({step:z.literal('cohorts'), schoolId:id, cohortsAfter:paired}),
  z.strictObject({step:z.literal('learners'), cohort:cohortKey, ...cursorState}),
  z.strictObject({step:z.literal('status'), learner:learnerKey, ...cursorState}),
  z.strictObject({step:z.literal('preview'), exact:assignedDraftSelection}),
]);
export type AssignedDraftState = z.output<typeof states>;
type CohortKey = z.output<typeof cohortKey>;
type LearnerKey = z.output<typeof learnerKey>;
const tokenWire = z.string().max(1500).regex(/^[A-Za-z0-9_-]+\.\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/);
const digest = (token: string) => createHash('sha256').update(token).digest('hex');
const schoolOf = (state: AssignedDraftState) => {
  switch(state.step) {
    case 'cohorts': return state.schoolId;
    case 'learners': return state.cohort.schoolId;
    case 'status': return state.learner.schoolId;
    case 'preview': return state.exact.schoolId;
  }
};

export function sameAssignedDraftSession(token: string, latest: string, permissions: readonly string[]) {
  return latest === token && permissions.includes(APPROVE_ASSIGNED_REPORT);
}

export async function sealAssignedDraft(key: Uint8Array, token: string, state: AssignedDraftState) {
  return tokenWire.parse(await new EncryptJWT({ binding: digest(token), state: states.parse(state) })
    .setProtectedHeader({alg:'dir', enc:'A256GCM'}).setIssuer(issuer).setAudience(audience)
    .setIssuedAt().setExpirationTime(ttl).encrypt(key));
}

export async function openAssignedDraft(key: Uint8Array, token: string, school: string, raw: unknown) {
  const input = tokenWire.safeParse(raw);
  if (!input.success) return null;
  try {
    const {payload} = await jwtDecrypt(input.data, key, {issuer, audience, keyManagementAlgorithms:['dir'],
      contentEncryptionAlgorithms:['A256GCM'], requiredClaims:['iat','exp'], maxTokenAge:ttl});
    if (payload.binding !== digest(token)) return null;
    const state = states.parse(payload.state);
    return schoolOf(state) === school ? state : null;
  } catch {
    return null;
  }
}

export const assignedDraftPath = (school: string) => '/workspace/' + id.parse(school) + '/assigned-report-drafts';
export function assignedDraftHref(school: string, selected: string) {
  return assignedDraftPath(school) + '?' + new URLSearchParams({selected: tokenWire.parse(selected)});
}

export class IncompleteAssignedReport extends Error {}
const unavailable = () => { throw new IncompleteAssignedReport(); };
const display = (max: number) => z.string().max(max).refine((value) => !!value.trim() &&
  !/[\u0000-\u001f\u007f-\u009f\u061c\u200e\u200f\u202a-\u202e\u2066-\u2069]/u.test(value));
const cohort = cohortKey.extend({cursor:paired, yearLabel:display(160), termLabel:display(160),
  classLabel:display(160), section:z.union([z.literal(''), display(160)])}).refine((value) => value.cursor === value.termId + '~' + value.classId);
const learner = z.strictObject({studentId:id, displayName:display(160)});
const version = z.number().int().min(1).max(Number.MAX_SAFE_INTEGER);
const status = assignedDraftSelection.extend({approvedVersion:version.nullable(), releasedVersion:version.nullable()})
  .refine((value) => (value.approvedVersion ?? 0) <= value.currentDraftVersion && (value.releasedVersion ?? 0) <= value.currentDraftVersion);
const pageCount = 15;
const readLimit = pageCount + 1;
const normalBytes = 128 * 1024;

async function request(token: string, path: string, proof?: AssignedDraftSelection) {
  const base = new URL(process.env.EDUVERSE_API_ORIGIN ?? 'http://localhost:8080');
  if (!['https:', 'http:'].includes(base.protocol)) throw new Error('Invalid API origin');
  const result = await fetch(new URL(path, base.origin), {method:'GET',
    headers:{Accept:'application/json', Authorization:'Bearer ' + token, ...(proof ? {
      'X-Eduverse-Report-Card':proof.cardId,'X-Eduverse-Report-Version':String(proof.currentDraftVersion),
      'X-Eduverse-Review-Revision':String(proof.reviewRevision),
    } : {})}, redirect:'error', cache:'no-store', signal:AbortSignal.timeout(8_000)}).catch((error: unknown) => {
    if (error instanceof TypeError || (error instanceof DOMException && ['TimeoutError','AbortError'].includes(error.name)))
      throw new IncompleteAssignedReport();
    throw error;
  });
  if (!result.ok) {
    void result.body?.cancel().catch(() => {});
    throw new ApiError(result.status);
  }
  return result;
}

const schoolPath = (school: string) => '/api/v1/schools/' + id.parse(school);
const cohortsPath = (school: string) => schoolPath(school) + '/assigned-report-review-cohorts';
const pageQuery = (after?: string) => '?' + new URLSearchParams({limit:String(readLimit), ...(after ? {after} : {})});
function verifiedPage<T>(rows: T[], key: (row: T) => string, after: string|undefined) {
  let previous = after ?? '';
  for (const row of rows) {
    const item = key(row);
    if (item <= previous) return unavailable();
    previous = item;
  }
  return {rows:rows.slice(0,pageCount), next: rows.length > pageCount ? key(rows[pageCount - 1]) : null};
}
const sameCohort = (a:CohortKey,b:CohortKey) => a.schoolId===b.schoolId && a.yearId===b.yearId &&
  a.termId===b.termId && a.classId===b.classId;
const statusPath = (x:LearnerKey) => schoolPath(x.schoolId) + '/academic-years/' + x.yearId + '/terms/' +
  x.termId + '/classes/' + x.classId + '/students/' + x.studentId + '/report-review-status';

export async function assignedDraftCohorts(token: string, school:string, after?: string) {
  const result = await request(token,cohortsPath(school) + pageQuery(after));
  const parsed = z.array(cohort).max(readLimit).safeParse(await readAssignedReportJson(result, normalBytes));
  if (!parsed.success || parsed.data.some((row) => row.schoolId !== school)) return unavailable();
  return verifiedPage(parsed.data, (row) => row.cursor, after);
}

export async function assignedDraftLearners(token: string, x:CohortKey, after?: string) {
  const result = await request(token,cohortsPath(x.schoolId) + '/' + x.yearId + '/terms/' + x.termId +
    '/classes/' + x.classId + '/existing-report-learners' + pageQuery(after));
  const parsed = cohortKey.extend({learners:z.array(learner).max(readLimit)}).safeParse(await readAssignedReportJson(result, normalBytes));
  if (!parsed.success || !sameCohort(x,parsed.data)) return unavailable();
  return verifiedPage(parsed.data.learners,(row) => row.studentId,after);
}

export async function assignedDraftStatus(token: string, x:LearnerKey) {
  const result = await request(token,statusPath(x));
  const parsed = status.safeParse(await readAssignedReportJson(result,normalBytes));
  if (!parsed.success || !sameCohort(x,parsed.data) || parsed.data.studentId !== x.studentId) return unavailable();
  const {cardId,currentDraftVersion,reviewRevision,approvedVersion,releasedVersion} = parsed.data;
  // Release records its approved version; approval can advance, withdrawal clears only release.
  const hasRecordedReview = reviewRevision > 0 || (approvedVersion === null && releasedVersion === null);
  const matchesRecordedOrder = releasedVersion === null || (approvedVersion !== null && releasedVersion <= approvedVersion);
  // Keep the same validated preview basis even if these additional pointers are contradictory.
  return {exact:{...x,cardId,currentDraftVersion,reviewRevision},
    recorded:hasRecordedReview && matchesRecordedOrder ? {approvedVersion,releasedVersion} : null};
}

export async function assignedDraftPreview(token: string, raw:AssignedDraftSelection) {
  const exact = assignedDraftSelection.parse(raw);
  const result = await request(token,statusPath(exact) + '/draft-preview',exact);
  return await readAssignedDraftContent(result,exact) ?? unavailable();
}

export function temporaryAssignedDraftRead(error: unknown) {
  return error instanceof IncompleteAssignedReport || (error instanceof ApiError && [429,502,503,504].includes(error.status));
}
