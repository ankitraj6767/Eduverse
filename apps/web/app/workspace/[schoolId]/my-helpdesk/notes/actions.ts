'use server';

import { randomUUID } from 'node:crypto';
import { headers } from 'next/headers';
import { ApiError, memberships } from '../../../../../lib/api';
import { appOrigin, key, sessionToken } from '../../../../../lib/auth';
import { memberHelpdeskAvailable, memberHelpdeskTicket } from '../../../../../lib/member-helpdesk-api';
import { appendMemberHelpdeskNote } from '../../../../../lib/member-helpdesk-note-api';
import {
  beforeHelpdeskNote, confirmHelpdeskNoteInput, helpdeskMemberCanAppend, helpdeskNoteUrl, prepareHelpdeskNoteInput,
} from '../../../../../lib/member-helpdesk-note-contracts';
import { openHelpdeskNote, sealHelpdeskNote } from '../../../../../lib/member-helpdesk-note-ticket';

type Failure = { kind: 'error' | 'denied'; message: string };
export type PreparedHelpdeskNote = Failure | { kind: 'ready'; body: string; selection: string };
export type SavedHelpdeskNote = Failure | { kind: 'success'; url: string };
const denied = (message: string): Failure => ({ kind: 'denied', message });
const failure = (message: string): Failure => ({ kind: 'error', message });
const unavailable = () => denied('This ticket or follow-up review is no longer available. Reopen your ticket to check its history.');
const deniedOrigin = () => denied('This request is not permitted.');
async function hasAccess(token: string, school: string) {
  return (await memberships(token)).some(({ id }) => id === school) && await memberHelpdeskAvailable(token, school);
}
function accessProblem(cause: unknown) {
  if (!(cause instanceof ApiError)) return null;
  if (cause.status === 401) return denied('Sign in again and reopen your ticket.');
  if ([403, 404].includes(cause.status)) return unavailable();
  return null;
}

export async function prepareMemberHelpdeskNote(raw: unknown): Promise<PreparedHelpdeskNote> {
  if ((await headers()).get('origin') !== appOrigin()) return deniedOrigin();
  const parsed = prepareHelpdeskNoteInput.safeParse(raw);
  if (!parsed.success) return failure('Enter a plain-text note with 1 to 2,400 characters and no unsupported control characters.');
  const { school, selection, body } = parsed.data;
  const token = await sessionToken();
  if (!token) return denied('Sign in again and reopen your ticket.');
  const selected = await openHelpdeskNote(key(), selection, token, school);
  if (selected?.kind !== 'history') return unavailable();
  try {
    if (!await hasAccess(token, school)) return unavailable();
    const exact = await memberHelpdeskTicket(token, school, selected.ticket);
    if (!helpdeskMemberCanAppend(exact.state)) return denied('This ticket is closed. Its history is read-only.');
    const review = await sealHelpdeskNote(key(), token, school, { kind: 'review', ticket: exact.id, operation: randomUUID(), body });
    return { kind: 'ready', selection: review, body };
  } catch (cause) {
    return accessProblem(cause) ?? failure('We could not prepare a review. No note was submitted. Try again.');
  }
}
export async function confirmMemberHelpdeskNote(raw: unknown): Promise<SavedHelpdeskNote> {
  if ((await headers()).get('origin') !== appOrigin()) return deniedOrigin();
  const parsed = confirmHelpdeskNoteInput.safeParse(raw);
  if (!parsed.success) return denied('Review and confirm the exact note before adding it.');
  const { school, selection } = parsed.data;
  const token = await sessionToken();
  if (!token) return denied('Sign in again and reopen your ticket.');
  const review = await openHelpdeskNote(key(), selection, token, school);
  if (review?.kind !== 'review') return unavailable();
  try {
    if (!await hasAccess(token, school)) return unavailable();
    const exact = await memberHelpdeskTicket(token, school, review.ticket);
    if (!helpdeskMemberCanAppend(exact.state)) return denied('This ticket is closed. A previous attempt may have been recorded; check the history.');
    const saved = await appendMemberHelpdeskNote(token, school, review);
    const location = await sealHelpdeskNote(key(), token, school, { kind: 'history', ticket: exact.id, after: beforeHelpdeskNote(saved.sequence) });
    return { kind: 'success', url: helpdeskNoteUrl(school, location, saved.sequence) };
  } catch (cause) {
    return accessProblem(cause) ?? (cause instanceof ApiError && [400, 409].includes(cause.status)
      ? denied('The note could not be confirmed. The ticket may have closed or reached its limit. Check the history before adding another note.')
      : failure('We could not verify the result. Retry this same review or check the history. Do not create a duplicate note.'));
  }
}
