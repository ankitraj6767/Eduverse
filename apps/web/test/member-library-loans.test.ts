import assert from 'node:assert/strict';
import test from 'node:test';
import {
  MEMBER_LIBRARY_LOAN_PAGE, memberLibraryLoanPageSchema, memberLibraryLoanQuery, memberLibraryLoanSchema,
  memberLibraryLoanUrl, orderedLibraryLoans,
} from '../lib/member-library-loan-contracts.ts';

const id = (n: number) => '78f319f7-0dc6-4608-adab-09' + String(n).padStart(10, '0');
const loan = (n: number) => ({ cursor: id(n), title: 'Synthetic title', author: null,
  issuedOn: '2026-10-31', dueOn: '2026-11-06', returnedOn: n === 1 ? '2026-11-01' : null,
  accessionCode: 'omit', staffNote: 'omit', studentName: 'omit' });

test('links permit history cursors only in an explicitly selected private scope', () => {
  assert.equal(memberLibraryLoanQuery.safeParse({}).success, true);
  assert.equal(memberLibraryLoanQuery.safeParse({ view: 'children', childAfter: id(2) }).success, true);
  assert.equal(memberLibraryLoanQuery.safeParse({ view: 'self', after: id(3) }).success, true);
  assert.equal(memberLibraryLoanQuery.safeParse({ view: 'children', child: id(3), childAfter: id(2), after: id(4) }).success, true);
  for (const invalid of [{ after: id(1) }, { view: 'children', after: id(3) }, { view: 'staff' },
    { view: 'self', child: id(2) }, { view: 'self', after: id(1).toUpperCase() }, { view: 'children', child: [id(3)] }]) {
    assert.equal(memberLibraryLoanQuery.safeParse(invalid).success, false);
  }
  assert.equal(memberLibraryLoanUrl(id(1), { view: 'children', child: id(3), childAfter: id(2), after: id(4) }),
    '/workspace/' + id(1) + '/my-library/loans?view=children&child=' + id(3) + '&childAfter=' + id(2) + '&after=' + id(4));
});
test('only strictly ordered dates and bounded projection enter family loan history', () => {
  const list = memberLibraryLoanPageSchema.parse([loan(1), loan(2)]);
  assert.deepEqual(list[0], { cursor: id(1), title: 'Synthetic title', author: null, issuedOn: '2026-10-31',
    dueOn: '2026-11-06', returnedOn: '2026-11-01' });
  for (const wrong of [{ dueOn: '2026-10-30' }, { returnedOn: '2026-10-01' }, { issuedOn: '2026-10-31T23:50:00Z' },
    { issuedOn: '2026-02-30' }, { title: 'No\tcontrols' }]) {
    assert.equal(memberLibraryLoanSchema.safeParse({ ...loan(1), ...wrong }).success, false);
  }
  assert.equal(orderedLibraryLoans(list), true);
  assert.equal(orderedLibraryLoans(list, id(1)), false);
  assert.equal(orderedLibraryLoans([...list, list[1]]), false);
  assert.equal(memberLibraryLoanPageSchema.safeParse(Array.from({ length: MEMBER_LIBRARY_LOAN_PAGE + 2 }, (_, n) => loan(n + 1))).success, false);
});
