import { test } from 'node:test';
import assert from 'node:assert/strict';
import { beforeHelpdeskNote, helpdeskMemberCanAppend, helpdeskNote, helpdeskNoteBody, helpdeskNoteQuery,
  matchesHelpdeskNote, orderedHelpdeskNotes } from '../lib/member-helpdesk-note-contracts.ts';
import { openHelpdeskNote, sealHelpdeskNote } from '../lib/member-helpdesk-note-ticket.ts';
import { sealHelpdesk } from '../lib/member-helpdesk-ticket.ts';

const school = '4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const foreign = '18fb5383-c059-4782-b33f-052a73d8f850';
const ticket = '37a3fd1b-c8d9-4f17-ba75-000000000100';
const note = '37a3fd1b-c8d9-4f17-ba75-000000000101';
const operation = '37a3fd1b-c8d9-4f17-ba75-000000000102';
const body = 'A private line\n<em>No markup</em>';
const message = { id: note, sequence: 25, authorKind: 'MEMBER', body, createdAt: '2026-11-27T08:00:00.381Z' };

test('plain notes enforce limits and never project actors', () => {
  assert.equal(helpdeskNoteBody.parse(' A private line\r\n<em>No markup</em> '), body);
  for (const value of [' ', 'Not\rallowed', 'Not\u007fallowed', 'x'.repeat(2401)]) assert.equal(helpdeskNoteBody.safeParse(value).success, false);
  assert.deepEqual(helpdeskNote.parse({ ...message, authorSubject: 'identity', email: 'not projected' }), message);
  assert.equal(helpdeskNote.safeParse({ ...message, authorKind: 'STAFF' }).success, false);
  assert.equal(helpdeskMemberCanAppend('OPEN'), true);
  assert.equal(helpdeskMemberCanAppend('IN_PROGRESS'), true);
  assert.equal(helpdeskMemberCanAppend('RESOLVED'), false);
  assert.equal(helpdeskMemberCanAppend('CANCELLED'), false);
});
test('note review is bound to exact account, school and separate history audience', async () => {
  const key = new Uint8Array(32).fill(15);
  const review = { kind: 'review', ticket, operation, body } as const;
  const sealed = await sealHelpdeskNote(key, 'session one', school, review);
  assert.ok(!sealed.includes(operation) && !sealed.includes(body) && !sealed.includes(ticket));
  assert.deepEqual(await openHelpdeskNote(key, sealed, 'session one', school), review);
  assert.equal(await openHelpdeskNote(key, sealed, 'session two', school), null);
  assert.equal(await openHelpdeskNote(key, sealed, 'session one', foreign), null);
  const otherAudience = await sealHelpdesk(key, 'session one', school, { kind: 'detail', ticket });
  assert.equal(await openHelpdeskNote(key, otherAudience, 'session one', school), null);
  assert.equal(helpdeskNoteQuery.safeParse({ ticket, after: 25 }).success, false);
  assert.equal(matchesHelpdeskNote(review, helpdeskNote.parse(message)), true);
  assert.equal(matchesHelpdeskNote(review, helpdeskNote.parse({ ...message, authorKind: 'SUPPORT' })), false);
  assert.equal(matchesHelpdeskNote(review, helpdeskNote.parse({ ...message, body: 'Different' })), false);
});
test('numbered history cannot repeat IDs or move backward and new receipt resolves into its page', () => {
  const row = helpdeskNote.parse(message);
  assert.equal(orderedHelpdeskNotes([row], 24), true);
  assert.equal(orderedHelpdeskNotes([row], 25), false);
  assert.equal(orderedHelpdeskNotes([row, { ...row, sequence: 26 }], 24), false);
  assert.equal(orderedHelpdeskNotes([row, { ...row, id: ticket, sequence: 24 }], 23), false);
  assert.deepEqual([1, 24, 25, 48, 49, 1000].map(beforeHelpdeskNote), [0, 0, 24, 24, 48, 984]);
});
