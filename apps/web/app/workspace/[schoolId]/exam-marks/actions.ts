'use server';

import { headers } from 'next/headers';
import { revalidatePath } from 'next/cache';
import { ApiError, memberships } from '../../../../lib/api';
import { appOrigin, sessionToken } from '../../../../lib/auth';
import { schoolIdSchema } from '../../../../lib/contracts';
import { EXAMS_MANAGE } from '../../../../lib/exam-contracts';
import { gradingScale } from '../../../../lib/grading-scale-api';
import { createMarkPolicy, currentExamMark, saveExamMark, transitionExamMark } from '../../../../lib/exam-mark-api';
import {
  MARKS_APPROVE, MARKS_ENTER, MARKS_PUBLISH, markInputSchema, markPolicyInput, markTransitionInput, unconfirmedMarkPolicy, unconfirmedMarkRecording, unconfirmedMarkTransition,
} from '../../../../lib/exam-mark-contracts';

export type MarkActionReply =
  | { kind: 'idle' | 'error' | 'access-unavailable' | 'conflict'; message?: string }
  | { kind: 'unconfirmed'; message?: string; decisionCheck?: string }
  | { kind: 'success'; message?: string; withdrawal?: { schoolId: string; examId: string; studentId: string; version: number } };
const fail = (message: string): MarkActionReply => ({ kind: 'error', message });
const accessUnavailable = (message: string): MarkActionReply => ({ kind: 'access-unavailable', message });
const markConflict = (): MarkActionReply => ({ kind: 'conflict', message: 'The policy or mark changed, or this action is no longer allowed. Reload and review the current versions.' });
async function access(schoolId: string, examId: string, required: string) {
  if ((await headers()).get('origin') !== appOrigin()) return { error: fail('Request not permitted.') };
  const school = schoolIdSchema.safeParse(schoolId);
  const exam = schoolIdSchema.safeParse(examId);
  if (!school.success || !exam.success) return { error: fail('Select a valid school and exam.') };
  const noAccess = required === EXAMS_MANAGE ? fail : accessUnavailable;
  const token = await sessionToken();
  if (!token) return { error: noAccess('Sign in again before changing an exam mark.') };
  const membership = (await memberships(token)).find(({ id }) => id === school.data);
  if (!membership?.permissions.includes(required)) return { error: noAccess('You do not have permission to make this mark change.') };
  return { school: school.data, exam: exam.data, token };
}
function errors(cause: unknown, unconfirmed?: () => MarkActionReply, onAccessError = fail): MarkActionReply {
  if (cause instanceof ApiError) {
    if (cause.status === 400) return fail('Check the mark status and score against the exam maximum. Use no more than two decimal places.');
    if (cause.status === 401) return onAccessError('Sign in again before changing an exam mark.');
    if (cause.status === 403) return onAccessError('You cannot make this change or the exams module is disabled.');
    if (cause.status === 404) return onAccessError('This exam, policy or student is not available in your assigned scope.');
    if (cause.status === 409) return markConflict();
  }
  return unconfirmed ? unconfirmed() : fail('The change could not be confirmed. Check the latest mark before trying again.');
}
function refresh(school: string) {
  revalidatePath('/workspace/' + school + '/exam-marks');
  revalidatePath('/workspace/' + school + '/my-exams');
}

export async function defineMarkPolicy(schoolId: string, examId: string, chosenScale: string | null, form: FormData): Promise<MarkActionReply> {
  let attempted = false;
  try {
    const auth = await access(schoolId, examId, EXAMS_MANAGE);
    if (auth.error) return auth.error;
    if (form.get('confirm') !== 'on') return fail('Confirm the maximum and grading scale choice are permanent before saving.');
    const input = markPolicyInput.safeParse({ maximumPoints: form.get('maximumPoints'), gradingScaleId: chosenScale });
    if (!input.success) return fail('Enter a maximum between 0.01 and 999999.99 with at most two decimal places and choose a valid scale.');
    // Resolve only the exact immutable ID selected and previewed by the user, never a moving key or latest version.
    const scale = input.data.gradingScaleId ? await gradingScale(auth.token, auth.school, input.data.gradingScaleId) : null;
    attempted = true;
    await createMarkPolicy(auth.token, auth.school, auth.exam, input.data.maximumPoints, scale?.id ?? null);
    refresh(auth.school);
    return { kind: 'success', message: scale ?
      'The permanent mark maximum was set with ' + scale.label + ' · Version ' + scale.version + '.' :
      'The permanent mark maximum was set.' };
  } catch (cause) { return errors(cause, attempted ? unconfirmedMarkPolicy : undefined); }
}

export async function recordMark(schoolId: string, examId: string, rawStudent: string, form: FormData): Promise<MarkActionReply> {
  let attempted = false;
  try {
    const auth = await access(schoolId, examId, MARKS_ENTER);
    if (auth.error) return auth.error;
    const student = schoolIdSchema.safeParse(rawStudent);
    const body = markInputSchema.safeParse({ status: form.get('status'), points: form.get('points'), expectedRevision: form.get('expectedRevision') });
    if (!student.success || !body.success) return fail('Choose a status and enter points only for a scored mark, with at most two decimal places.');
    attempted = true;
    await saveExamMark(auth.token, auth.school, auth.exam, student.data, body.data);
    refresh(auth.school);
    return { kind: 'success', message: 'A new private mark version was saved. Nothing was published.' };
  } catch (cause) { return errors(cause, attempted ? unconfirmedMarkRecording : undefined, accessUnavailable); }
}

export async function changeMark(schoolId: string, examId: string, rawStudent: string, form: FormData): Promise<MarkActionReply> {
  let attempted = false;
  try {
    const student = schoolIdSchema.safeParse(rawStudent);
    const body = markTransitionInput.safeParse({ action: form.get('action'), version: form.get('version'), expectedRevision: form.get('expectedRevision') });
    if (!student.success || !body.success || form.get('confirm') !== 'on') return fail('Review and confirm the exact mark version before changing it.');
    const auth = await access(schoolId, examId, body.data.action === 'APPROVE' ? MARKS_APPROVE : MARKS_PUBLISH);
    if (auth.error) return auth.error;
    const previous = body.data.action !== 'WITHDRAW'
      ? await currentExamMark(auth.token, auth.school, auth.exam, student.data) : undefined;
    if (previous === null) return accessUnavailable('This exam, policy or student is not available in your assigned scope.');
    if (previous && (previous.revision !== body.data.expectedRevision || previous.version !== body.data.version ||
        (body.data.action === 'APPROVE' ? previous.approvedVersion !== null :
          previous.approvedVersion !== body.data.version || previous.releasedVersion === body.data.version))) return markConflict();
    attempted = true;
    await transitionExamMark(auth.token, auth.school, auth.exam, student.data, body.data, previous);
    refresh(auth.school);
    return { kind: 'success', message: body.data.action === 'APPROVE' ? 'This version was approved. It was not released.' :
      body.data.action === 'RELEASE' ? 'This version was released to authorized linked viewers. No notification was sent.' :
      'The previously released version was withdrawn.',
      ...(body.data.action === 'WITHDRAW'
        ? { withdrawal: { schoolId: auth.school, examId: auth.exam, studentId: student.data, version: body.data.version } }
        : {}) };
  } catch (cause) { return errors(cause, attempted ? unconfirmedMarkTransition : undefined, accessUnavailable); }
}
