'use server';

import { randomUUID } from 'node:crypto';
import { headers } from 'next/headers';
import { ApiError, memberships } from '../../../../../lib/api';
import { appOrigin, key, sessionToken } from '../../../../../lib/auth';
import { readMemberQuizPaper, submitMemberQuiz } from '../../../../../lib/member-quiz-api';
import { confirmMemberQuizInput, exactQuizAnswers, memberQuizUrl, prepareMemberQuizInput, type MemberQuizScore } from '../../../../../lib/member-quiz-contracts';
import { openMemberQuiz, quizFingerprint, sealMemberQuiz } from '../../../../../lib/member-quiz-ticket';
import { ownStudent } from '../../../../../lib/student-homework-api';

type Failure = { kind: 'denied' | 'unknown'; message: string };
export type PreparedQuiz = { kind: 'ready'; href: string } | Failure;
export type ConfirmedQuiz = { kind: 'saved'; score: MemberQuizScore } | Failure;

const deny = (message: string): Failure => ({ kind: 'denied', message });
const block = (error: unknown) => error instanceof ApiError && [400, 401, 403, 404].includes(error.status);
async function verifyOwn(token: string, school: string) {
  if (!(await memberships(token)).some(({ id }) => id === school)) throw new ApiError(404);
  await ownStudent(token, school);
}
export async function prepareQuizReview(untrusted: unknown): Promise<PreparedQuiz> {
  if ((await headers()).get('origin') !== appOrigin()) return deny('This request is not permitted.');
  const input = prepareMemberQuizInput.safeParse(untrusted);
  if (!input.success) return deny('Choose one answer for each question.');
  const { school, selection, picks } = input.data;
  const token = await sessionToken();
  if (!token) return deny('Sign in again before reviewing your quiz.');
  const scope = await openMemberQuiz(key(), selection, token, school);
  if (scope?.kind !== 'student-paper') return deny('This quiz is no longer available. Open it again from your course.');
  try {
    await verifyOwn(token, school);
    const paper = await readMemberQuizPaper(token, school, scope.course, scope.quiz);
    if (!exactQuizAnswers(paper, picks)) return deny('Review your answers against the current quiz.');
    const review = await sealMemberQuiz(key(), token, school, {
      ...scope, kind: 'student-review', picks, operationId: randomUUID(), fingerprint: quizFingerprint(paper),
    });
    return { kind: 'ready', href: memberQuizUrl(school, review) };
  } catch (error) {
    if (block(error)) return deny('This quiz is no longer available. Open it again from your course.');
    return { kind: 'unknown', message: 'We could not prepare your review. Nothing was submitted.' };
  }
}

export async function confirmQuizAttempt(untrusted: unknown): Promise<ConfirmedQuiz> {
  if ((await headers()).get('origin') !== appOrigin()) return deny('This request is not permitted.');
  const input = confirmMemberQuizInput.safeParse(untrusted);
  if (!input.success) return deny('Review and confirm the complete quiz first.');
  const { school, selection } = input.data;
  const token = await sessionToken();
  if (!token) return deny('Sign in again to check your quiz attempt.');
  const review = await openMemberQuiz(key(), selection, token, school);
  if (review?.kind !== 'student-review') return deny('This review has expired. Open the quiz to check whether an attempt was saved.');
  try {
    await verifyOwn(token, school);
    const paper = await readMemberQuizPaper(token, school, review.course, review.quiz);
    const answers = exactQuizAnswers(paper, review.picks);
    if (!answers || quizFingerprint(paper) !== review.fingerprint) return deny('This review no longer matches the published quiz.');
    const score = await submitMemberQuiz(token, school, review.course, review.quiz, review.operationId, answers);
    return { kind: 'saved', score };
  } catch (error) {
    if (block(error)) return deny('This quiz is no longer available for submission.');
    if (error instanceof ApiError && error.status === 409) return deny('An attempt already exists. Open the quiz again to check the saved result.');
    return { kind: 'unknown', message: 'We could not confirm submission. Retry this same review to send the same answers without creating a second attempt.' };
  }
}
