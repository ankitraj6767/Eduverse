import assert from 'node:assert/strict';
import test from 'node:test';
import {
  staffLibraryInventorySummaryApiPath, verifiedStaffLibraryInventorySummary,
} from '../lib/staff-library-inventory-summary.ts';

const school = '4ba1155f-bb5e-46bc-ba12-dfc387a85488';
const five = { draftTitles: 105, publishedTitles: 0, archivedTitles: 1, activeCopies: 2, retiredCopies: 3 };
const allZero = { draftTitles: 0, publishedTitles: 0, archivedTitles: 0, activeCopies: 0, retiredCopies: 0 };
const headers = { 'content-type': 'application/json', 'cache-control': 'no-store' };
const wire = (value: string, option: ResponseInit = {}) => new Response(value, { status: 200, headers, ...option });

test('inventory reader accepts five exact native integers, including complete and authorized zeros', async () => {
  assert.equal(staffLibraryInventorySummaryApiPath(school), '/api/v1/schools/' + school + '/library/inventory-summary');
  for (const invalid of ['not-a-school', school.toUpperCase(), school + '?limit=50', '00000000-0000-0000-0000-000000000000'])
    assert.throws(() => staffLibraryInventorySummaryApiPath(invalid));
  assert.deepEqual(await verifiedStaffLibraryInventorySummary(wire(JSON.stringify(five))), five);
  assert.deepEqual(await verifiedStaffLibraryInventorySummary(wire(JSON.stringify(allZero), {
    headers: { 'Content-Type': 'application/json; charset=UTF-8', 'Cache-Control': 'private, no-store' },
  })), allZero);
  assert.deepEqual(await verifiedStaffLibraryInventorySummary(wire(
    '{"retiredCopies":3,\n "activeCopies":2,"archivedTitles":1,"publishedTitles":0,"draftTitles":105}',
  )), five);
  const safeMaximum = { ...five, draftTitles: Number.MAX_SAFE_INTEGER };
  assert.deepEqual(await verifiedStaffLibraryInventorySummary(wire(JSON.stringify(safeMaximum))), safeMaximum);
});

test('private inventory response rejects partial, asynchronous, public, malformed, truncated and oversized transport', async () => {
  const body = JSON.stringify(five);
  for (const option of [
    { status: 206 }, { status: 202 }, { status: 403 }, { status: 404 },
    { headers: { ...headers, 'content-range': 'bytes 0-89/140' } },
    { headers: { ...headers, 'content-range': '' } },
    { headers: { ...headers, 'content-type': 'application/json; charset=latin1' } },
    { headers: { ...headers, 'cache-control': 'public, no-store' } },
    { headers: { ...headers, 'cache-control': 'no-store, public = "x"' } },
    { headers: { ...headers, 'cache-control': 'max-age=0' } },
    { headers: { ...headers, 'content-length': String(body.length + 2) } },
    { headers: { ...headers, 'content-length': '2048' } },
  ]) assert.equal(await verifiedStaffLibraryInventorySummary(wire(body, option)), null);
  assert.equal(await verifiedStaffLibraryInventorySummary(wire(' '.repeat(513) + body)), null);
  assert.equal(await verifiedStaffLibraryInventorySummary(wire(body.slice(0, -1))), null);
  assert.equal(await verifiedStaffLibraryInventorySummary(new Response(Uint8Array.from([123, 0xc3, 0x28, 125]), { headers })), null);
  assert.deepEqual(await verifiedStaffLibraryInventorySummary(wire(body, {
    headers: { ...headers, 'content-length': String(body.length) },
  })), five);
});

test('inventory shape never rounds fractional counters or accepts duplicate, missing, negative or personal fields', async () => {
  const body = JSON.stringify(five);
  for (const invalid of [
    body.replace('105', '9007199254740992'), body.replace('105', '9007199254740991.1'),
    body.replace('105', '-1'), body.replace('105', '1.2'), body.replace('105', '1e3'),
    body.replace('105', '"105"'), body.replace('105', 'true'),
    body.replace('"publishedTitles":0', '"draftTitles":0'),
    body.replace('"publishedTitles":0', '"studentName":"No"'),
    body.replace('"publishedTitles":0,', ''),
    body.replace('"draftTitles"', '"\\u0064raftTitles"'),
    '[' + body + ']', '\ufeff' + body, body + '{}',
  ]) assert.equal(await verifiedStaffLibraryInventorySummary(wire(invalid)), null);
});
