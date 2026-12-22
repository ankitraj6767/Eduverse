'use server';

import { headers } from 'next/headers';
import { ApiError, memberships } from '../../../../lib/api';
import { appOrigin, key, sessionToken } from '../../../../lib/auth';
import { CHILD_PAGE_SIZE } from '../../../../lib/guardian-contracts';
import { memberConferenceChildren, memberConferencesEnabled, submitMemberConference } from '../../../../lib/member-conference-api';
import { conferenceConfirmation } from '../../../../lib/member-conference-contracts';
import { openMemberConference } from '../../../../lib/member-conference-ticket';
import { claimConferenceLegacyAction,conferenceMoveBlocked,finishConferenceLegacyAction } from '../../../../lib/conference-reschedule-ticket';

export type ConferenceOutcome = { kind: 'success' | 'error' | 'denied'; message: string };

export async function confirmMemberConference(untrusted: unknown): Promise<ConferenceOutcome> {
  const denied = (message: string): ConferenceOutcome => ({ kind: 'denied', message });
  if ((await headers()).get('origin') !== appOrigin()) return denied('This request is not permitted.');
  const input = conferenceConfirmation.safeParse(untrusted);
  if (!input.success) return denied('Choose and confirm an exact conference first.');
  const { school, selection } = input.data;
  const token = await sessionToken();
  if (!token) return denied('Sign in again before confirming a conference.');
  const review = await openMemberConference(key(), selection, token, school);
  if (review?.kind !== 'review') return denied('This review has expired or is not available. Return to your conferences.');
  let claim:ReturnType<typeof claimConferenceLegacyAction>=null;
  try {
    if(conferenceMoveBlocked(token,school,review.child,review.operation,review.item.id))
      return denied('An exact conference change is unresolved for this time. Check your reservations; do not resend.');
    if (!(await memberships(token)).some(({ id }) => id === school) || !await memberConferencesEnabled(token, school))
      return denied('Conferences are no longer available in this school workspace.');
    if (!(await memberConferenceChildren(token, school, review.childAfter)).slice(0, CHILD_PAGE_SIZE).some(({ studentId }) => studentId === review.child))
      return denied('This child is no longer available for conference reservations.');
    if(await sessionToken()!==token)return denied('Sign in again before confirming a conference.');
    claim=claimConferenceLegacyAction(token,school,review.child,review.operation,review.item.id);
    if(!claim)return denied('An exact conference change is unresolved for this time. Check your reservations; do not resend.');
    await submitMemberConference(token, school, review);
    return review.operation === 'book'
      ? { kind: 'success', message: 'Conference reserved. No notification was sent.' }
      : { kind: 'success', message: 'Conference reservation cancelled. No notification was sent.' };
  } catch (cause) {
    if (cause instanceof ApiError) {
      if (cause.status === 401) return denied('Sign in again before confirming a conference.');
      if ([400, 403, 404].includes(cause.status)) return denied('This conference is no longer available for this selection.');
      if (cause.status === 409) return { kind: 'denied', message: review.operation === 'book'
        ? 'This time is no longer available or overlaps another reservation. Return to conferences to check available times.'
        : 'This reservation can no longer be cancelled here. Return to conferences to check its status.' };
    }
    return { kind: 'error', message: 'We could not confirm the change. Retry this same review or return to conferences to check your reservations.' };
  } finally { if(claim)finishConferenceLegacyAction(claim); }
}
