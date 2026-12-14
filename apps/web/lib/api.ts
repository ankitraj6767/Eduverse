import 'server-only';
import { z } from 'zod';
import { MEMBER_PAGE_SIZE, schoolMemberSchema } from './member-contracts';
import { attendanceMarkSchema, AttendanceRosterResponseError, verifiedAttendanceRoster, type attendanceInputSchema } from './attendance-contracts';
import { academicClassSchema, academicYearSchema, brandConfigurationSchema, brandSchema, membershipSchema, roleSchema, studentPlacementSchema, studentSchema } from './contracts';

export class ApiError extends Error {
  constructor(readonly status: number) {
    super('Eduverse API request failed');
  }
}

export async function response(path: string, accessToken?: string, body?: unknown, method: 'GET' | 'POST' | 'PUT' | 'DELETE' = 'GET',
    reportSelection?: { cursor: string; version: string }) {
  const base = new URL(process.env.EDUVERSE_API_ORIGIN ?? 'http://localhost:8080');
  if (!['https:', 'http:'].includes(base.protocol)) throw new Error('Invalid API origin');
  const res = await fetch(new URL(path, base.origin), {
    method,
    headers: {
      Accept: 'application/json',
      ...(accessToken ? { Authorization: 'Bearer ' + accessToken } : {}),
      ...(body ? { 'Content-Type': 'application/json' } : {}),
      ...(reportSelection ? {
        'X-Eduverse-Report-Cursor': reportSelection.cursor, 'X-Eduverse-Report-Version': reportSelection.version,
      } : {}),
    },
    redirect: 'error',
    cache: 'no-store',
    signal: AbortSignal.timeout(8_000),
    body: body ? JSON.stringify(body) : undefined,
  });
  if (!res.ok) throw new ApiError(res.status);
  return res;
}

async function request(...args: Parameters<typeof response>) {
  return (await response(...args)).json();
}

export async function schoolBrand(slug: string) {
  return brandSchema.parse(await request('/api/v1/public/schools/' + encodeURIComponent(slug)));
}
export class IncompleteMembershipResponse extends Error {
  constructor() { super('Incomplete school memberships response'); }
}

export async function memberships(token: string, options?: {requireCompleteResponse?: boolean}) {
  const result = await response('/api/v1/me/schools', token);
  if (options?.requireCompleteResponse && (result.status !== 200 || result.headers.has('Content-Range'))) {
    void result.body?.cancel().catch(() => {});
    throw new IncompleteMembershipResponse();
  }
  return z.array(membershipSchema).parse(await result.json());
}
export const DIRECTORY_LIMIT = 24;
export async function students(token: string, schoolId: string, cursor: string) {
  return z.array(studentSchema).parse(await request(
    '/api/v1/schools/' + schoolId + '/students?' +
    new URLSearchParams({ after: cursor, limit: String(DIRECTORY_LIMIT + 1) }), token));
}
export async function createStudent(token: string, schoolId: string, body: z.infer<typeof import('./contracts').createStudentSchema>) {
  return studentSchema.parse(await request('/api/v1/schools/' + schoolId + '/students', token, body, 'POST'));
}

export async function brandConfiguration(token: string, schoolId: string) {
  return brandConfigurationSchema.parse(await request('/api/v1/schools/' + schoolId + '/branding', token));
}
export async function reviseBranding(token: string, schoolId: string, body: z.output<typeof import('./contracts').reviseBrandSchema>) {
  const saved = await response('/api/v1/schools/' + schoolId + '/branding', token, body, 'PUT');
  if (saved.status !== 200 || saved.headers.has('content-range')) {
    void saved.body?.cancel().catch(() => {});
    throw new Error('Incomplete branding confirmation');
  }
  return brandConfigurationSchema.parse(await saved.json());
}

const schoolRolesPath = (schoolId: string) => '/api/v1/schools/' + schoolId + '/roles';
export async function roles(token: string, schoolId: string) {
  return z.array(roleSchema).max(200).parse(await request(schoolRolesPath(schoolId), token));
}
export async function createRole(token: string, schoolId: string, body: z.output<typeof import('./contracts').createRoleSchema>) {
  return roleSchema.parse(await request(schoolRolesPath(schoolId), token, body, 'POST'));
}
export async function reviseRole(token: string, schoolId: string, roleId: string, body: z.output<typeof import('./contracts').reviseRoleSchema>) {
  return roleSchema.parse(await request(schoolRolesPath(schoolId) + '/' + roleId, token, body, 'PUT'));
}

export async function changeRoleAssignment(token: string, schoolId: string, roleId: string, input: z.output<typeof import('./contracts').roleAssignmentSchema>) {
  const path = schoolRolesPath(schoolId) + '/' + roleId + '/members';
  const result = await response(path, token, { subject: input.subject }, input.operation === 'grant' ? 'PUT' : 'DELETE');
  if (result.status !== 204 || result.headers.has('content-range')) throw new ApiError(result.status);
}

const academicPath = (schoolId: string) => '/api/v1/schools/' + schoolId + '/academic-years';
const academicClassesPath = (schoolId: string, yearId: string) => academicPath(schoolId) + '/' + yearId + '/classes';
export async function academicYears(token: string, schoolId: string) {
  return z.array(academicYearSchema).max(200).parse(await request(academicPath(schoolId), token));
}
export async function academicClasses(token: string, schoolId: string, yearId: string) {
  return z.array(academicClassSchema).max(400).parse(await request(academicClassesPath(schoolId, yearId), token));
}
export async function createAcademicYear(token: string, schoolId: string, body: z.output<typeof import('./contracts').newAcademicYearSchema>) {
  return academicYearSchema.parse(await request(academicPath(schoolId), token, body, 'POST'));
}
export async function createAcademicClass(token: string, schoolId: string, yearId: string, body: z.output<typeof import('./contracts').newAcademicClassSchema>) {
  return academicClassSchema.parse(await request(academicClassesPath(schoolId, yearId), token, body, 'POST'));
}
export async function placeStudent(token: string, schoolId: string, yearId: string, studentId: string, classId: string) {
  const result = await response(academicPath(schoolId) + '/' + yearId + '/students/' + studentId + '/placement',
    token, { classId }, 'PUT');
  if (result.status !== 200 || result.headers.has('content-range')) {
    void result.body?.cancel().catch(() => {});
    throw new Error('Incomplete placement confirmation');
  }
  return studentPlacementSchema.parse(await result.json());
}
export async function classRoster(token: string, schoolId: string, yearId: string, classId: string, cursor: string) {
  return z.array(studentSchema).max(DIRECTORY_LIMIT + 1).parse(await request(
    academicClassesPath(schoolId, yearId) + '/' + classId + '/students?' +
    new URLSearchParams({ after: cursor, limit: String(DIRECTORY_LIMIT + 1) }), token,
  ));
}

const attendancePath = (schoolId: string, yearId: string, classId: string, date: string) =>
  academicClassesPath(schoolId, yearId) + '/' + classId + '/attendance/' + date;
export async function attendanceRoster(token: string, schoolId: string, yearId: string, classId: string, date: string, cursor: string) {
  const result = await response(attendancePath(schoolId, yearId, classId, date) + '/roster?' +
    new URLSearchParams({ after: cursor, limit: String(DIRECTORY_LIMIT + 1) }), token);
  const media = result.headers.get('content-type')?.split(';', 1)[0]?.trim().toLowerCase();
  if (result.status !== 200 || result.headers.has('content-range') || media !== 'application/json') {
    void result.body?.cancel().catch(() => {});
    throw new AttendanceRosterResponseError();
  }
  let body: unknown;
  try { body = await result.json(); }
  catch { throw new AttendanceRosterResponseError(); }
  return verifiedAttendanceRoster(body, cursor, DIRECTORY_LIMIT + 1);
}

export async function markAttendance(token: string, schoolId: string, yearId: string, classId: string, date: string, studentId: string,
  input: z.output<typeof attendanceInputSchema>) {
  const result = await response(attendancePath(schoolId, yearId, classId, date) + '/' + studentId, token, input, 'PUT');
  const media = result.headers.get('content-type')?.split(';', 1)[0]?.trim().toLowerCase();
  if (result.status !== 200 || result.headers.has('content-range') || media !== 'application/json') {
    void result.body?.cancel().catch(() => {});
    throw new Error('Incomplete attendance mark confirmation');
  }
  return attendanceMarkSchema.parse(await result.json());
}

export async function activeSchoolMembers(token: string, schoolId: string, after?: string) {
  const query = new URLSearchParams({ limit: String(MEMBER_PAGE_SIZE + 1), ...(after ? { after } : {}) });
  return z.array(schoolMemberSchema).max(MEMBER_PAGE_SIZE + 1).parse(await request('/api/v1/schools/' + schoolId + '/members?' + query, token));
}
