import 'server-only';
import { z } from 'zod';
import { ApiError, response } from './api';
import { newPeriodSchema, newSubjectSchema, newTermSchema, periodSchema, subjectSchema, termSchema } from './curriculum-contracts';

const yearPath = (school: string, year: string) => '/api/v1/schools/' + z.uuid().parse(school) + '/academic-years/' + z.uuid().parse(year);
const classPath = (school: string, year: string, cls: string) => yearPath(school, year) + '/classes/' + z.uuid().parse(cls);
const timetablePath = (school: string, year: string, cls: string, term: string) => classPath(school, year, cls) + '/terms/' + z.uuid().parse(term) + '/timetable';

export async function terms(token: string, school: string, year: string) {
  return z.array(termSchema).max(100).parse(await (await response(yearPath(school, year) + '/terms', token)).json());
}
export async function subjects(token: string, school: string, year: string) {
  return z.array(subjectSchema).max(400).parse(await (await response(yearPath(school, year) + '/subjects', token)).json());
}
async function post(path: string, token: string, fields: unknown) {
  const result = await response(path, token, fields, 'POST');
  if (result.status !== 201) throw new ApiError(result.status);
  return result.json();
}
export async function createTerm(token: string, school: string, year: string, fields: z.output<typeof newTermSchema>) {
  const term = termSchema.parse(await post(yearPath(school, year) + '/terms', token, fields));
  if (term.label !== fields.label || term.startsOn !== fields.startsOn || term.endsOn !== fields.endsOn) {
    throw new Error('Unconfirmed academic term');
  }
  return term;
}
// Curriculum.java persists String.strip() (Java 21 Character.isWhitespace),
// which differs from JS trim() at e.g. U+001C and non-breaking spaces.
const javaSubjectEdgeSpace = /^[\u0009-\u000d\u001c-\u0020\u1680\u2000-\u2006\u2008-\u200a\u2028\u2029\u205f\u3000]+|[\u0009-\u000d\u001c-\u0020\u1680\u2000-\u2006\u2008-\u200a\u2028\u2029\u205f\u3000]+$/gu;
const subjectCreationReceipt = subjectSchema.extend({ label: z.string().min(1).max(100) });

export async function createSubject(token: string, school: string, year: string, fields: z.output<typeof newSubjectSchema>) {
  const subject = subjectCreationReceipt.parse(await post(yearPath(school, year) + '/subjects', token, fields));
  if (subject.code !== fields.code.toUpperCase() || subject.label !== fields.label.replace(javaSubjectEdgeSpace, '')) {
    throw new Error('Unconfirmed academic subject');
  }
  return subject;
}
export async function timetableTerms(token: string, school: string, year: string, cls: string) {
  return z.array(termSchema).max(100).parse(await (await response(classPath(school, year, cls) + '/timetable-terms', token)).json());
}
export async function timetablePeriods(token: string, school: string, year: string, cls: string, term: string) {
  return readVerifiedTimetablePeriods(token, school, year, cls, term, 500);
}
export class IncompletePrintableTimetable extends Error {
  constructor() { super('Complete recurring periods could not be verified'); }
}
const timetablePrintTransportCodes = new Set([
  'UND_ERR_SOCKET','UND_ERR_CONNECT_TIMEOUT','UND_ERR_HEADERS_TIMEOUT','UND_ERR_BODY_TIMEOUT',
  'ECONNREFUSED','ECONNRESET','EPIPE','ETIMEDOUT','ENETUNREACH','EHOSTUNREACH','ENOTFOUND','EAI_AGAIN',
]);
function timetablePrintTransportFailure(error: unknown) {
  if (!(error instanceof TypeError)) return false;
  const cause = error.cause;
  return typeof cause === 'object' && cause !== null && 'code' in cause &&
    typeof cause.code === 'string' && timetablePrintTransportCodes.has(cause.code);
}
export async function printableTimetablePeriods(token: string, school: string, year: string, cls: string, term: string) {
  // At the native 500-row cap, print and assignment-only reads cannot certify completeness.
  return readVerifiedTimetablePeriods(token, school, year, cls, term, 499);
}
async function readVerifiedTimetablePeriods(token: string, school: string, year: string, cls: string, term: string, maxRows: number) {
  const path = timetablePath(school, year, cls, term);
  let result: Response;
  try { result = await response(path, token); }
  catch (error) {
    // Do not change access-denied, invalid scope or other callers of the shared fetch.
    if (timetablePrintTransportFailure(error) || (error instanceof ApiError && error.status === 429))
      throw new IncompletePrintableTimetable();
    throw error;
  }
  if (result.status !== 200 || result.headers.has('content-range')) {
    void result.body?.cancel().catch(() => {});
    throw new IncompletePrintableTimetable();
  }
  let payload: unknown;
  try { payload = await result.json(); }
  catch (error) {
    if (error instanceof SyntaxError || timetablePrintTransportFailure(error)) throw new IncompletePrintableTimetable();
    throw error;
  }
  const rows = z.array(periodSchema).max(maxRows).safeParse(payload);
  if (!rows.success) throw new IncompletePrintableTimetable();
  const unique = new Set<string>();
  let previous = '';
  for (const row of rows.data) {
    const id = row.id.toLowerCase();
    const order = row.weekday + ':' + row.startsAt + ':' + id;
    if (unique.has(id) || order <= previous) throw new IncompletePrintableTimetable();
    unique.add(id);
    previous = order;
  }
  return rows.data;
}
export async function createTimetablePeriod(token: string, school: string, year: string, cls: string, term: string, fields: z.output<typeof newPeriodSchema>) {
  const period = periodSchema.parse(await post(timetablePath(school, year, cls, term), token, fields));
  if (period.subjectId.toLowerCase() !== fields.subjectId.toLowerCase() || period.weekday !== fields.weekday ||
      period.startsAt !== fields.startsAt || period.endsAt !== fields.endsAt) {
    throw new Error('Unconfirmed timetable period');
  }
  return period;
}
