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
export async function createSubject(token: string, school: string, year: string, fields: z.output<typeof newSubjectSchema>) {
  return subjectSchema.parse(await post(yearPath(school, year) + '/subjects', token, fields));
}
export async function timetableTerms(token: string, school: string, year: string, cls: string) {
  return z.array(termSchema).max(100).parse(await (await response(classPath(school, year, cls) + '/timetable-terms', token)).json());
}
export async function timetablePeriods(token: string, school: string, year: string, cls: string, term: string) {
  return z.array(periodSchema).max(500).parse(await (await response(timetablePath(school, year, cls, term), token)).json());
}
export async function createTimetablePeriod(token: string, school: string, year: string, cls: string, term: string, fields: z.output<typeof newPeriodSchema>) {
  const period = periodSchema.parse(await post(timetablePath(school, year, cls, term), token, fields));
  if (period.subjectId.toLowerCase() !== fields.subjectId.toLowerCase() || period.weekday !== fields.weekday ||
      period.startsAt !== fields.startsAt || period.endsAt !== fields.endsAt) {
    throw new Error('Unconfirmed timetable period');
  }
  return period;
}
