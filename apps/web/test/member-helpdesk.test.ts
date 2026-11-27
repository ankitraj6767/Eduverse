import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
  canReviewHelpdeskCancellation, helpdeskCategory, helpdeskDraft, helpdeskQuery, helpdeskTicket,
  matchesHelpdeskCancellation, matchesHelpdeskOpening, orderedHelpdeskPage,
} from '../lib/member-helpdesk-contracts.ts';
import { openHelpdesk, sealHelpdesk } from '../lib/member-helpdesk-ticket.ts';

const school = '4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const other = '18fb5383-c059-4782-b33f-052a73d8f850';
const category = 'b4a09a24-101c-4359-b22a-000000000001';
const ticket = 'b4a09a24-101c-4359-b22a-000000000002';
const operation = 'b4a09a24-101c-4359-b22a-000000000003';
const createdAt = '2026-11-27T08:00:00.381+00:00';
const row = { id: ticket, categoryId: category, categoryLabel: 'Support', title: 'Plain <b>summary</b>',
  body: 'First row\nSecond row', state: 'OPEN', resolution: null, createdAt, closedAt: null, revision: 0 };

test('helpdesk normalizes the reviewed plain-text body, rejects unsupported controls and ignores actor data', () => {
  assert.deepEqual(helpdeskDraft.parse({ title: '  Help  ', body: '\n Hello\r\nWorld\t  \n' }),
    { title: 'Help', body: 'Hello\nWorld' });
  for (const input of [
    { title: '\nHelp', body: 'Valid' }, { title: 'Help', body: 'Bad\u0001' }, { title: 'Help', body: 'Bad\rline' },
    { title: 'Help', body: '\t\n' }, { title: 'A'.repeat(161), body: 'Valid' }, { title: 'Help', body: 'X'.repeat(5001) },
  ]) assert.equal(helpdeskDraft.safeParse(input).success, false);
  assert.deepEqual(helpdeskTicket.parse({ ...row, creatorSubject: 'private', email: 'ignored' }), row);
  assert.equal(helpdeskCategory.safeParse({ id: category, label: 'Support', code: '../bad' }).success, false);
  assert.equal(orderedHelpdeskPage([{ id: category }], category), false);
  assert.equal(orderedHelpdeskPage([{ id: ticket }, { id: category }]), false);
  assert.equal(orderedHelpdeskPage([{ id: ticket }], category), true);
});

test('helpdesk review seals exact scope and stable retry content without URL plaintext', async () => {
  const key = new Uint8Array(32).fill(37);
  const review = { kind: 'open-review', category, body: row.body, title: row.title, operation } as const;
  const opaque = await sealHelpdesk(key, 'first session token', school, review);
  assert.ok(!opaque.includes(row.title) && !opaque.includes(operation));
  assert.deepEqual(await openHelpdesk(key, opaque, 'first session token', school), review);
  assert.equal(await openHelpdesk(key, opaque, 'second session token', school), null);
  assert.equal(await openHelpdesk(key, opaque, 'first session token', other), null);
  assert.equal(await openHelpdesk(key, 'A' + opaque, 'first session token', school), null);
  assert.equal(helpdeskQuery.safeParse({ ticket }).success, false);
  assert.equal(matchesHelpdeskOpening(review, helpdeskTicket.parse(row)), true);
  assert.equal(matchesHelpdeskOpening(review, helpdeskTicket.parse({ ...row, title: 'Wrong ticket' })), false);
});

test('cancellation only accepts an exact owned revision increment and genuine closed state', () => {
  const review = { kind: 'cancel-review', ticket, revision: 0, state: 'OPEN' } as const;
  assert.equal(canReviewHelpdeskCancellation(helpdeskTicket.parse(row)), true);
  const done = helpdeskTicket.parse({ ...row, state: 'CANCELLED', revision: 1, closedAt: createdAt });
  assert.equal(canReviewHelpdeskCancellation(done), false);
  assert.equal(matchesHelpdeskCancellation(review, done), true);
  assert.equal(matchesHelpdeskCancellation(review, { ...done, revision: 2 }), false);
  assert.equal(matchesHelpdeskCancellation(review, { ...done, id: other }), false);
  assert.equal(helpdeskTicket.safeParse({ ...row, state: 'RESOLVED', resolution: 'Response' }).success, false);
  assert.equal(helpdeskTicket.safeParse({ ...row, state: 'CANCELLED', resolution: 'Response', closedAt: createdAt }).success, false);
});
