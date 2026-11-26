'use server';

import { revalidatePath } from 'next/cache';
import { headers } from 'next/headers';
import { ApiError, memberships } from '../../../../../../lib/api';
import { appOrigin, sessionToken } from '../../../../../../lib/auth';
import { schoolIdSchema } from '../../../../../../lib/contracts';
import { issueStudentAccountInvite, revokeStudentAccount } from '../../../../../../lib/student-account-api';
import { STUDENT_ACCOUNT_MANAGE, studentAccountEmailSchema, studentAccountOperationSchema, type StudentAccountInvite } from '../../../../../../lib/student-account-contracts';
import { STUDENT_READ } from '../../../../../../lib/student-record-contracts';

export type AccountState = { kind: 'idle' | 'error' | 'success'; message?: string; invite?: StudentAccountInvite };

export async function changeStudentAccount(rawSchool: string, rawStudent: string, operation: unknown, form: FormData): Promise<AccountState> {
  if ((await headers()).get('origin') !== appOrigin()) return { kind: 'error', message: 'Request not permitted.' };
  const school = schoolIdSchema.safeParse(rawSchool);
  const student = schoolIdSchema.safeParse(rawStudent);
  const op = studentAccountOperationSchema.safeParse(operation);
  if (!school.success || !student.success || !op.success) return { kind: 'error', message: 'This student account action is unavailable.' };
  if (form.get('confirm') !== 'on') return { kind: 'error', message: 'Confirm before changing this student’s access.' };
  const token = await sessionToken();
  if (!token) return { kind: 'error', message: 'Sign in again before changing access.' };
  const denied: AccountState = { kind: 'error', message: 'You do not have permission to change this student’s access.' };
  try {
    const membership = (await memberships(token)).find(({ id }) => id === school.data);
    if (!membership || ![STUDENT_READ, STUDENT_ACCOUNT_MANAGE].every((key) => membership.permissions.includes(key))) return denied;
    if (op.data.kind === 'invite') {
      const email = studentAccountEmailSchema.safeParse(form.get('email'));
      if (!email.success) return { kind: 'error', message: 'Enter the student’s verified sign-in email.' };
      const invite = await issueStudentAccountInvite(token, school.data, student.data, email.data);
      return { kind: 'success', message: 'Invitation created. No email was sent.', invite };
    }
    await revokeStudentAccount(token, school.data, student.data, op.data.kind === 'revoke-invite' ? op.data.inviteId : undefined);
    revalidatePath('/workspace/' + school.data + '/students/' + student.data + '/account');
    return { kind: 'success', message: op.data.kind === 'revoke-link' ? 'Student access removed.' : 'Pending invitation revoked.' };
  } catch (error) {
    if (error instanceof ApiError) {
      if (error.status === 401) return { kind: 'error', message: 'Sign in again before changing access.' };
      if (error.status === 403) return denied;
      if (error.status === 404) return { kind: 'error', message: 'This student or pending invitation is no longer available.' };
      if (error.status === 400) return { kind: 'error', message: 'Check the account details before trying again.' };
    }
    return { kind: 'error', message: 'We could not confirm this change. Check access before retrying.' };
  }
}
