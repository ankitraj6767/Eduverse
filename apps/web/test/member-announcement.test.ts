import assert from 'node:assert/strict';
import test from 'node:test';
import { memberAnnouncement, memberAnnouncementPage, memberAnnouncementsQuery, validAnnouncementPage } from '../lib/member-announcement-contracts.ts';
import { openAnnouncementSelection, sealAnnouncementSelection } from '../lib/member-announcement-ticket.ts';
import { sealTransportSelection } from '../lib/member-transport-ticket.ts';

const id = (n: number) => 'fa1a54ee-304a-4129-b19e-' + String(n).padStart(12, '0');
const example = (n: number, audience: 'SCHOOL' | 'CLASS' = 'SCHOOL') => ({
  cursor: id(n), title: 'Synthetic notice', body: '<strong>Read as text</strong>\nhttps://example.invalid/ remains plain.',
  audience, publishedAt: '2026-11-26T13:54:19.123456+05:30', studentId: id(7), privateState: 'draft',
});
test('notice projection preserves plain text and limits audiences and pages to the authorized exact feed', () => {
  const first = memberAnnouncement.parse(example(1));
  assert.equal(first.body, example(1).body);
  assert.equal(Object.hasOwn(first, 'studentId'), false);
  assert.equal(Object.hasOwn(first, 'privateState'), false);
  assert.ok(validAnnouncementPage([first], false));
  const row = memberAnnouncement.parse(example(2, 'CLASS'));
  assert.ok(!validAnnouncementPage([first, row], false));
  assert.ok(validAnnouncementPage([first, row], true));
  assert.ok(!validAnnouncementPage([row, first], true));
  assert.ok(!validAnnouncementPage([first], true, id(1)));
  assert.ok(!memberAnnouncement.safeParse({ ...example(1), publishedAt: '2026-11-26T20:03:10' }).success);
  assert.ok(!memberAnnouncementPage.safeParse(Array.from({ length: 26 }, (_, n) => example(n))).success);
});
test('selection tokens prevent raw IDs, cross-tenant, cross-session and cross-feature reuse', async () => {
  const key = Buffer.alloc(32, 102), token = 'synthetic-announcement-session';
  const scope = { kind: 'child' as const, child: id(7), childAfter: id(2), after: id(4) };
  const sealed = await sealAnnouncementSelection(key, token, id(1), scope);
  assert.ok(!sealed.includes(id(7)) && !sealed.includes(id(2)) && !sealed.includes(id(4)));
  assert.deepEqual(await openAnnouncementSelection(key, sealed, token, id(1)), scope);
  assert.equal(await openAnnouncementSelection(key, sealed, token + 'x', id(1)), null);
  assert.equal(await openAnnouncementSelection(key, sealed, token, id(3)), null);
  const unrelated = await sealTransportSelection(key, token, id(1), { kind: 'child', studentId: id(7) });
  assert.equal(await openAnnouncementSelection(key, unrelated, token, id(1)), null);
  assert.ok(!memberAnnouncementsQuery.safeParse({ view: 'children', child: id(7) }).success);
  assert.ok(!memberAnnouncementsQuery.safeParse({ after: id(4) }).success);
});
