import 'server-only';
import { z } from 'zod';
import { ApiError, response } from './api';
import { CHILD_PAGE_SIZE, GUARDIAN_PAGE_SIZE, childSchema, guardianInviteSchema, guardianLinkSchema } from './guardian-contracts';

const studentPath = (school: string, student: string) => '/api/v1/schools/' + school + '/students/' + student;
export async function linkedChildren(token: string, school: string, after?: string, size = CHILD_PAGE_SIZE + 1,
    options?: { requireCompleteResponse: true }) {
  const query = new URLSearchParams({ limit: String(size), ...(after ? { after } : {}) });
  const result = await response('/api/v1/schools/' + school + '/my-children?' + query, token);
  // The direct link-confirmation page may assert a linked or empty list only
  // after the complete synchronous response for its current school/page.
  if (options?.requireCompleteResponse && (result.status !== 200 || result.headers.has('Content-Range'))) {
    await result.body?.cancel().catch(() => {});
    throw new ApiError(502);
  }
  return z.array(childSchema).max(size).parse(await result.json());
}
export async function studentGuardians(token: string, school: string, student: string, after?: string) {
  const query = new URLSearchParams({ limit: String(GUARDIAN_PAGE_SIZE + 1), ...(after ? { after } : {}) });
  return z.array(guardianLinkSchema).max(GUARDIAN_PAGE_SIZE + 1).parse(
    await (await response(studentPath(school, student) + '/guardians?' + query, token)).json(),
  );
}
export async function issueGuardianInvite(token: string, school: string, student: string, email: string) {
  const result = await response(studentPath(school, student) + '/guardian-invites', token, { email }, 'POST');
  // A complete, explicitly non-cacheable receipt is required before returning the one-time code.
  if (result.status !== 201 || result.headers.has('Content-Range') ||
    result.headers.get('Cache-Control')?.trim().toLowerCase() !== 'no-store') {
    await result.body?.cancel().catch(() => {});
    throw new ApiError(502);
  }
  return guardianInviteSchema.parse(await result.json());
}
export async function revokeGuardian(token: string, school: string, student: string, subject: string) {
  const result = await response(studentPath(school, student) + '/guardians', token, { subject }, 'DELETE');
  if (result.status !== 204) throw new ApiError(result.status);
}
export async function revokeGuardianInvite(token: string, school: string, student: string, invite: string) {
  const result = await response(studentPath(school, student) + '/guardian-invites/' + invite, token, undefined, 'DELETE');
  if (result.status !== 204) throw new ApiError(result.status);
}
