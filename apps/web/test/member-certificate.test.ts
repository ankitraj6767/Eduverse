import assert from 'node:assert/strict';
import test from 'node:test';
import { orderedCertificatePage, parseCertificateDownload, privateCertificate, memberCertificatePage,
  certificateQuery } from '../lib/member-certificate-contracts.ts';
import { openCertificateSelection, sealCertificateSelection } from '../lib/member-certificate-ticket.ts';

const id = (n: number) => '5e1a54ee-304a-4129-b19e-' + String(n).padStart(12, '0');
const row = { id: id(1), reference: 'FIX/2026-1', kind: 'BONAFIDE', schoolLabel: 'Fixture school',
  studentLabel: 'Fixture learner', academicYearLabel: '2026–27', classLabel: 'Fixture class', section: 'A',
  capturedOn: '2026-11-25', issuedOn: '2026-11-27' };
test('certificate projection admits only released bonafide labels, dates and valid reference; actor/learner IDs stay private', () => {
  assert.deepEqual(privateCertificate.parse({ ...row, studentId: id(2), approvedBy: id(3), actorSubject: id(4) }), row);
  assert.ok(!privateCertificate.safeParse({ ...row, kind: 'CUSTOM' }).success);
  assert.ok(!privateCertificate.safeParse({ ...row, reference: '../path' }).success);
  assert.ok(!privateCertificate.safeParse({ ...row, issuedOn: '2026-11-24' }).success);
  assert.ok(!privateCertificate.safeParse({ ...row, capturedOn: '2026-11-25T00:00:00Z' }).success);
  const list = memberCertificatePage.parse([row, { ...row, id: id(2) }]);
  assert.ok(orderedCertificatePage(list));
  assert.ok(!orderedCertificatePage(list, id(1)));
  assert.ok(!orderedCertificatePage(list.toReversed()));
});
test('opaque detail binds exact account/tenant and download rejects raw, duplicate or extraneous parameters', async () => {
  const key = Buffer.alloc(32, 121), token = 'synthetic certificate token';
  const scope = { kind: 'detail' as const, owner: { mode: 'child' as const, child: id(4), childAfter: id(2) }, certificate: id(7) };
  const ticket = await sealCertificateSelection(key, token, id(1), scope);
  assert.ok(!ticket.includes(id(4)) && !ticket.includes(id(7)));
  assert.deepEqual(await openCertificateSelection(key, ticket, token, id(1)), scope);
  assert.equal(await openCertificateSelection(key, ticket, token+'x', id(1)), null);
  assert.equal(await openCertificateSelection(key, ticket, token, id(2)), null);
  assert.ok(!certificateQuery.safeParse({ child: id(4), certificate: id(7) }).success);
  assert.equal(parseCertificateDownload(new URLSearchParams({ selection: ticket })), ticket);
  assert.equal(parseCertificateDownload(new URLSearchParams('selection=' + ticket + '&selection=' + ticket)), null);
  assert.equal(parseCertificateDownload(new URLSearchParams({ selection: ticket, child: id(4) })), null);
});
