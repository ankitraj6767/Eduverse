import 'server-only';
import { z } from 'zod';
import { ApiError, response } from './api';
import { studentAccountInviteSchema, studentAccountLinkSchema } from './student-account-contracts';

const path = (school: string, student: string) => '/api/v1/schools/' + z.uuid().parse(school) + '/students/' + z.uuid().parse(student);
export async function studentAccount(token: string, school: string, student: string) {
  try {
    return studentAccountLinkSchema.parse(await (await response(path(school, student) + '/account', token)).json());
  } catch (error) {
    if (error instanceof ApiError && error.status === 404) return null;
    throw error;
  }
}
export async function issueStudentAccountInvite(token: string, school: string, student: string, email: string) {
  const result = await response(path(school, student) + '/account-invites', token, { email }, 'POST');
  if (result.status !== 201) throw new ApiError(result.status);
  return studentAccountInviteSchema.parse(await result.json());
}
export async function revokeStudentAccount(token: string, school: string, student: string, invite?: string) {
  const suffix = invite ? '/account-invites/' + z.uuid().parse(invite) : '/account';
  const result = await response(path(school, student) + suffix, token, undefined, 'DELETE');
  if (result.status !== 204) throw new ApiError(result.status);
}
