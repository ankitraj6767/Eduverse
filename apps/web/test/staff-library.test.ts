import assert from 'node:assert/strict';
import {test} from 'node:test';
import { canonicalIsbn, changeStaffBook, copyLibraryQuery, librarySearchParams, librarySearchTerm, newStaffBook,
  newStaffCopy, staffBookTransitions, staffLibraryBook, staffLibraryQuery } from '../lib/staff-library-contracts.ts';

test('canonical 10/13 ISBN checksums and optional inputs follow inventory contract', () => {
  assert.equal(canonicalIsbn('0-306-40615-2'), '9780306406157');
  assert.equal(canonicalIsbn('0 8044 2957 x'), '9780804429573');
  assert.equal(canonicalIsbn('978 0-306-40615-7'), '9780306406157');
  assert.equal(canonicalIsbn('  '), null);
  for (const bad of ['9780306406158', '0-306-40615-1', '9000306406157', '---', '978\t0306406157', 'K09876543'])
    assert.equal(canonicalIsbn(bad), undefined);
  assert.equal(librarySearchTerm('0-306-40615-2'), '9780306406157');
  assert.equal(librarySearchTerm('Art of books'), 'Art of books');
  assert.deepEqual(newStaffBook.parse({title:' Book ', author:'', isbn:''}), {title:'Book', author:null, isbn:null});
});
test('plain metadata and staff-only accession code reject controls and malformed values', () => {
  assert.equal(newStaffCopy.parse(' shelF-a.1 '), 'SHELF-A.1');
  for (const bad of ['-A', 'A B', 'A/1', 'ßA', 'A\u200dB']) assert.equal(newStaffCopy.safeParse(bad).success, false);
  assert.equal(newStaffBook.safeParse({title:'B\u200bA', author:'', isbn:''}).success, false);
  const projection = {id:'1bfcfcea-870d-4989-a071-c85d17f2d0f5', title:'Library title', author:null,
    isbn:null, state:'DRAFT', revision:0, activeCopies:0};
  assert.deepEqual(staffLibraryBook.parse({...projection, accessionCode:'must-not-show-on-catalogue', studentId:'private'}), projection);
});
test('archive is terminal and transitions require a valid exact revision', () => {
  assert.deepEqual(staffBookTransitions('DRAFT'), ['PUBLISHED','ARCHIVED']);
  assert.deepEqual(staffBookTransitions('PUBLISHED'), ['DRAFT','ARCHIVED']);
  assert.deepEqual(staffBookTransitions('ARCHIVED'), []);
  assert.deepEqual(changeStaffBook.parse({state:'ARCHIVED', expectedRevision:'0'}), {state:'ARCHIVED', expectedRevision:0});
  for (const expectedRevision of ['01','-1','9007199254740991','1.1'])
    assert.equal(changeStaffBook.safeParse({state:'DRAFT', expectedRevision}).success, false);
});
test('search and pagination accept only the staff catalogue filters and UUID cursor', () => {
  const after = '1bfcfcea-870d-4989-a071-c85d17f2d0f5';
  const row = staffLibraryQuery.parse({search:' Books ', after});
  assert.deepEqual(Object.fromEntries(librarySearchParams(row)), {search:'Books', after});
  assert.equal(staffLibraryQuery.safeParse({search:'x\u0000y'}).success, false);
  assert.equal(staffLibraryQuery.safeParse({search:['a','b']}).success, false);
  assert.equal(copyLibraryQuery.safeParse({after, search:'not permitted'}).success, false);
});
