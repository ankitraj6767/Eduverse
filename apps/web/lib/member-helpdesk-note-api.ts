import 'server-only';
import { z } from 'zod';
import { response } from './api';
import { MEMBER_HELPDESK_NOTE_PAGE, helpdeskNote, helpdeskNotePage, matchesHelpdeskNote, orderedHelpdeskNotes, type HelpdeskNoteReview } from './member-helpdesk-note-contracts';

const path = (school: string, ticket: string) =>
  '/api/v1/schools/' + z.uuid().parse(school) + '/my-helpdesk/tickets/' + z.uuid().parse(ticket) + '/messages';
export async function memberHelpdeskNotes(token: string, school: string, ticket: string, after = 0) {
  const query = new URLSearchParams({
    after: String(z.number().int().min(0).max(1000).parse(after)), limit: String(MEMBER_HELPDESK_NOTE_PAGE + 1),
  });
  const rows = helpdeskNotePage.parse(await (await response(path(school, ticket) + '?' + query, token)).json());
  if (!orderedHelpdeskNotes(rows, after)) throw new Error('Unexpected private follow-up page');
  return rows;
}
export async function appendMemberHelpdeskNote(token: string, school: string, review: HelpdeskNoteReview) {
  const receipt = await response(path(school, review.ticket), token, { body: review.body, operationId: review.operation }, 'POST');
  if (![200, 201].includes(receipt.status)) throw new Error('Unexpected follow-up acknowledgment');
  const saved = helpdeskNote.parse(await receipt.json());
  if (!matchesHelpdeskNote(review, saved)) throw new Error('Unexpected follow-up acknowledgment');
  return saved;
}
