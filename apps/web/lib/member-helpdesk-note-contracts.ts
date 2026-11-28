import { z } from 'zod';

const id = z.uuid().refine((value) => value === value.toLowerCase());
const opaque = (max: number) => z.string().min(80).max(max).regex(/^[A-Za-z0-9_-]+\.\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/);
const cursor = z.number().int().min(0).max(1000);
const location = opaque(1500);
export const MEMBER_HELPDESK_NOTE_PAGE = 24;
export const helpdeskNoteBody = z.string().max(2400).transform((value) => value.replaceAll('\r\n', '\n'))
  .refine((value) => !/\p{Cc}/u.test(value.replaceAll(/[\n\t]/g, ''))).transform((value) => value.trim())
  .pipe(z.string().min(1));
export const helpdeskNote = z.object({
  id, sequence: cursor.min(1), authorKind: z.enum(['MEMBER', 'SUPPORT']), body: helpdeskNoteBody,
  createdAt: z.iso.datetime({ offset: true }),
});
export const helpdeskNotePage = z.array(helpdeskNote).max(MEMBER_HELPDESK_NOTE_PAGE + 1);
export const helpdeskNoteQuery = z.strictObject({ selection: location });
export const helpdeskNoteSelection = z.discriminatedUnion('kind', [
  z.object({ kind: z.literal('history'), ticket: id, after: cursor.optional() }),
  z.object({ kind: z.literal('review'), ticket: id, operation: id, body: helpdeskNoteBody }),
]);
export const prepareHelpdeskNoteInput = z.strictObject({ school: id, selection: location, body: helpdeskNoteBody });
export const confirmHelpdeskNoteInput = z.strictObject({ school: id, selection: opaque(25_000), confirmed: z.literal(true) });
export type HelpdeskNote = z.output<typeof helpdeskNote>;
export type HelpdeskNoteSelection = z.output<typeof helpdeskNoteSelection>;
export type HelpdeskNoteReview = Extract<HelpdeskNoteSelection, { kind: 'review' }>;
export function helpdeskNoteUrl(school: string, selection: string, sequence?: number) {
  return '/workspace/' + school + '/my-helpdesk/notes?' + new URLSearchParams({ selection }) + (sequence ? '#note-' + sequence : '');
}
export function orderedHelpdeskNotes(rows: HelpdeskNote[], after = 0) {
  const ids = new Set<string>();
  return rows.every(({ id, sequence }) => {
    // Exact member history includes all notes; a numbered gap is not a valid page.
    if (sequence !== after + 1 || ids.has(id)) return false;
    after = sequence;
    ids.add(id);
    return true;
  });
}
export function helpdeskMemberCanAppend(state: string) {
  return state === 'OPEN' || state === 'IN_PROGRESS';
}
export function matchesHelpdeskNote(review: HelpdeskNoteReview, note: HelpdeskNote) {
  return note.authorKind === 'MEMBER' && note.body === review.body;
}
export function beforeHelpdeskNote(sequence: number) {
  return Math.floor((sequence - 1) / MEMBER_HELPDESK_NOTE_PAGE) * MEMBER_HELPDESK_NOTE_PAGE;
}
