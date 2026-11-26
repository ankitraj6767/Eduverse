import 'server-only';
import { z } from 'zod';
import { brandConfigurationSchema, brandSchema, membershipSchema, roleSchema, studentSchema } from './contracts';

export class ApiError extends Error {
  constructor(readonly status: number) {
    super('Eduverse API request failed');
  }
}

async function request(path: string, accessToken?: string, body?: unknown, method: 'GET' | 'POST' | 'PUT' = 'GET') {
  const base = new URL(process.env.EDUVERSE_API_ORIGIN ?? 'http://localhost:8080');
  if (!['https:', 'http:'].includes(base.protocol)) throw new Error('Invalid API origin');
  const res = await fetch(new URL(path, base.origin), {
    method,
    headers: {
      Accept: 'application/json',
      ...(accessToken ? { Authorization: 'Bearer ' + accessToken } : {}),
      ...(body ? { 'Content-Type': 'application/json' } : {}),
    },
    redirect: 'error',
    cache: 'no-store',
    signal: AbortSignal.timeout(8_000),
    body: body ? JSON.stringify(body) : undefined,
  });
  if (!res.ok) throw new ApiError(res.status);
  return res.json();
}

export async function schoolBrand(slug: string) {
  return brandSchema.parse(await request('/api/v1/public/schools/' + encodeURIComponent(slug)));
}
export async function memberships(token: string) {
  return z.array(membershipSchema).parse(await request('/api/v1/me/schools', token));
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
  return brandConfigurationSchema.parse(await request('/api/v1/schools/' + schoolId + '/branding', token, body, 'PUT'));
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
