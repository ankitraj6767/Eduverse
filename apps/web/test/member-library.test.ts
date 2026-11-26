import assert from 'node:assert/strict';
import test from 'node:test';
import {
  memberLibraryBookSchema, memberLibraryPageSchema, memberLibrarySelection, memberLibraryUrl, orderedMemberLibraryPage,
} from '../lib/member-library-contracts.ts';

const school = 'e444dc7a-606e-44f3-91d8-7d7f98761ed2';
const id = (n: number) => '9d6746f1-38a4-4c50-be6c-' + String(n).padStart(12, '0');
const row = (n: number) => ({ cursor: id(n), title: 'Synthetic book', author: null, isbn: null, activeCopies: n,
  accessionCode: 'hidden', state: 'PUBLISHED', internalNotes: 'not for members' });

test('landing never implies a catalog query; browse and prefix search are explicit and independently validated', () => {
  assert.deepEqual(memberLibrarySelection({}), { kind: 'landing' });
  assert.deepEqual(memberLibrarySelection({ search: '' }), { kind: 'query', query: { search: '' } });
  assert.deepEqual(memberLibrarySelection({ search: '  Long title ', after: id(2) }), { kind: 'query', query: { search: 'Long title', after: id(2) } });
  for (const invalid of [{ after: id(2) }, { search: 'a'.repeat(81) }, { search: 'Hi\u200F' },
    { search: ['One', 'Two'] }, { search: '', after: id(2).toUpperCase() },
    { search: '', after: ['not a cursor'] }]) {
    assert.equal(memberLibrarySelection(invalid).kind, 'invalid');
  }
  assert.equal(memberLibraryUrl(school, { search: '<Title>&/A', after: id(2) }),
    '/workspace/' + school + '/my-library?search=%3CTitle%3E%26%2FA&after=' + id(2));
});
test('bounded public-to-member projection does not retain inventory details and enforces cursor order', () => {
  const books = memberLibraryPageSchema.parse([row(1), row(2), row(3)]);
  assert.deepEqual(books[0], { cursor: id(1), title: 'Synthetic book', author: null, isbn: null, activeCopies: 1 });
  assert.equal(orderedMemberLibraryPage(books), true);
  assert.equal(orderedMemberLibraryPage(books, id(1)), false);
  assert.equal(orderedMemberLibraryPage([...books, books[2]]), false);
  assert.equal(orderedMemberLibraryPage(books.toReversed()), false);
  assert.equal(memberLibraryPageSchema.safeParse(Array.from({ length: 26 }, (_, n) => row(n))).success, false);
  for (const wrong of [{ activeCopies: -1 }, { activeCopies: 1.1 }, { isbn: 'slot 2' }, { title: '  ' }])
    assert.equal(memberLibraryBookSchema.safeParse({ ...row(1), ...wrong }).success, false);
});
