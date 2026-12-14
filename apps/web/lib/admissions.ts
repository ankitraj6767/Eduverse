import 'server-only';
import { z } from 'zod';
import { ApiError, response } from './api';
import { admissionCaseSchema, admissionEnrollment, caseHistory, intake, moveInput, enrollmentInput, pipelineSummary, pipelineView } from './admission-contracts';
import { schoolIdSchema } from './contracts';

const base = (school: string) => '/api/v1/schools/' + schoolIdSchema.parse(school);
const item = (school: string, id: string) => base(school) + '/admission-cases/' + schoolIdSchema.parse(id);
export const CASE_PAGE = 24;
export async function pipelines(token: string, school: string) {
  return z.array(pipelineSummary).max(100).parse(await (await response(base(school) + '/admission-pipelines', token)).json());
}
export class IncompleteAdmissionPipelineReceipt extends Error {
  constructor() { super('Incomplete admission pipeline receipt'); }
}
export async function pipeline(token: string, school: string, id: string, requireCompleteResponse = false) {
  const result = await response(base(school) + '/admission-pipelines/' + schoolIdSchema.parse(id), token);
  if (requireCompleteResponse && (result.status !== 200 || result.headers.has('content-range'))) {
    void result.body?.cancel().catch(() => {});
    throw new IncompleteAdmissionPipelineReceipt();
  }
  const value = pipelineView.parse(await result.json());
  if (value.id !== id) throw new Error('Unexpected admission pipeline');
  return value;
}
export class UnverifiedAdmissionQueue extends Error {
  constructor() { super('Unverified admission queue page'); }
}
export async function cases(token: string, school: string, after: string | null) {
  const query = new URLSearchParams({limit: String(CASE_PAGE + 1), ...(after ? {after: schoolIdSchema.parse(after)} : {})});
  const result = await response(base(school) + '/admission-cases?' + query, token);
  if (result.status !== 200 || result.headers.has('content-range')) {
    void result.body?.cancel().catch(() => {});
    throw new UnverifiedAdmissionQueue();
  }
  const rows = z.array(admissionCaseSchema).max(CASE_PAGE + 1).parse(await result.json());
  // All UUIDs, including lookahead, must follow the server's exclusive keyset.
  let previous = after?.toLowerCase() ?? '';
  for (const row of rows) {
    const current = row.id.toLowerCase();
    if (current <= previous) throw new UnverifiedAdmissionQueue();
    previous = current;
  }
  return rows;
}
export class IncompleteAdmissionCaseReceipt extends Error {
  constructor() { super('Incomplete admission case receipt'); }
}

export async function loadCase(token: string, school: string, id: string, requireJson = false) {
  const result = await response(item(school, id), token);
  const media = result.headers.get('content-type')?.split(';', 1)[0]?.trim().toLowerCase();
  if (result.status !== 200 || result.headers.has('content-range') || (requireJson && media !== 'application/json')) {
    void result.body?.cancel().catch(() => {});
    throw new IncompleteAdmissionCaseReceipt();
  }
  const value = admissionCaseSchema.parse(await result.json());
  if (value.id !== id) throw new Error('Unexpected admission case');
  return value;
}
export class IncompleteAdmissionHistoryReceipt extends Error {
  constructor() { super('Incomplete admission history receipt'); }
}

export async function history(token: string, school: string, id: string, after: number) {
  const result = await response(item(school, id) + '/history?limit=' + (CASE_PAGE + 1) + '&after=' + after, token);
  if (result.status !== 200 || result.headers.has('content-range')) {
    void result.body?.cancel().catch(() => {});
    throw new IncompleteAdmissionHistoryReceipt();
  }
  const rows = z.array(caseHistory).max(CASE_PAGE + 1).parse(await result.json());
  // Validate the exclusive cursor and strict revision order, including lookahead.
  let previous = after;
  for (const row of rows) {
    if (row.revision <= previous) throw new IncompleteAdmissionHistoryReceipt();
    previous = row.revision;
  }
  return rows;
}
export class IncompleteEnrollmentReceipt extends Error {
  constructor() { super('Incomplete enrollment receipt'); }
}

async function completeEnrollmentReceipt(receipt: Response, recoverInvalidJson = false) {
  // A queued or partial JSON response does not establish a recorded enrollment.
  if (receipt.status !== 200 || receipt.headers.has('content-range')) {
    void receipt.body?.cancel().catch(() => {});
    throw new IncompleteEnrollmentReceipt();
  }
  let body: unknown;
  try {
    body = await receipt.json();
  } catch (error) {
    // Only decoding this already-selected GET body is eligible. A malformed
    // decoded row, scope mismatch, or error obtaining the response is distinct.
    if (recoverInvalidJson && error instanceof SyntaxError) throw new IncompleteEnrollmentReceipt();
    throw error;
  }
  return admissionEnrollment.parse(body);
}

async function readEnrollment(token: string, school: string, id: string, recoverInvalidJson = false) {
  try {
    const data = await completeEnrollmentReceipt(await response(item(school, id) + '/enrollment', token), recoverInvalidJson);
    if (data.caseId !== id) throw new Error('Unexpected enrollment');
    return data;
  } catch (error) {
    if (error instanceof ApiError && error.status === 404) return null;
    throw error;
  }
}

export function enrollment(token: string, school: string, id: string) {
  return readEnrollment(token, school, id);
}

// The ordinary case page can recheck an undecodable response without
// changing denial or mismatch semantics for other reads and writes.
export function enrollmentForCaseStatus(token: string, school: string, id: string) {
  return readEnrollment(token, school, id, true);
}

export async function createCase(token: string, school: string, input: z.output<typeof intake>) {
  return admissionCaseSchema.parse(await (await response(base(school) + '/admission-cases', token, input, 'POST')).json());
}
export async function moveCase(token: string, school: string, id: string, input: z.output<typeof moveInput>) {
  // Read the same case and reviewer scope the native move requires. The write
  // still owns the revision and transition checks; this read anchors its receipt.
  const previous = await loadCase(token, school, id, true);
  if (previous.revision !== input.expectedRevision) throw new ApiError(409);
  const receipt = await response(item(school, id) + '/moves', token, input, 'POST');
  if (receipt.status !== 200) throw new ApiError(receipt.status);
  const contentType = receipt.headers.get('content-type');
  const media = contentType?.split(';', 1)[0]?.trim().toLowerCase();
  if (receipt.headers.has('content-range') || media !== 'application/json' || contentType?.includes(',')) {
    void receipt.body?.cancel().catch(() => {});
    throw new IncompleteAdmissionCaseReceipt();
  }
  const result = admissionCaseSchema.parse(await receipt.json());
  // Only stage and revision can change. Do not confirm a substituted candidate.
  if (result.id !== id || result.stageKey !== input.targetStage || result.revision !== input.expectedRevision + 1 ||
      result.pipelineId !== previous.pipelineId || result.reference !== previous.reference ||
      result.applicantName !== previous.applicantName)
    throw new Error('Unexpected admission move receipt');
  return result;
}
export async function enrollCase(token: string, school: string, id: string, input: z.output<typeof enrollmentInput>) {
  const receipt = await response(item(school, id) + '/enrollment', token, input, 'PUT');
  const media = receipt.headers.get('content-type')?.split(';', 1)[0]?.trim().toLowerCase();
  if (media !== 'application/json') {
    void receipt.body?.cancel().catch(() => {});
    throw new IncompleteEnrollmentReceipt();
  }
  const result = await completeEnrollmentReceipt(receipt);
  if (result.caseId !== id || result.studentNumber !== input.studentNumber) throw new Error('Unexpected enrollment');
  return result;
}
