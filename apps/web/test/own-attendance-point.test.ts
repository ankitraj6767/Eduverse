import { strict as assert } from 'node:assert';
import { test } from 'node:test';
import { isCompleteAttendancePoint, ownAttendancePoint, selectOwnAttendancePoint } from '../lib/own-attendance-point.ts';

const day = '2025-09-30';
const year = 'a70f8897-30dd-4e73-9c61-2204345d5668';
const point = ownAttendancePoint(day, year)!;
test('one-day descending keyset uses the adjacent bytewise UUID and never a different date', () => {
  assert.deepEqual(Object.fromEntries(new URLSearchParams(point.query)), {
    from: day, to: day, limit: '1', after: day + '~a70f8897-30dd-4e73-9c61-2204345d5669',
  });
  assert.equal(new URLSearchParams(ownAttendancePoint(day, '7fffffff-ffff-ffff-ffff-ffffffffffff')!.query).get('after'),
    day + '~80000000-0000-0000-0000-000000000000');
  assert.equal(new URLSearchParams(ownAttendancePoint(day, 'ffffffff-ffff-ffff-ffff-ffffffffffff')!.query).has('after'), false);
  assert.equal(new URLSearchParams(ownAttendancePoint(day, '00000000-0000-0000-0000-000000000000')!.query).get('after'),
    day + '~00000000-0000-0000-0000-000000000001');
  for (const date of ['2025-02-29', '1900-02-29', '1899-12-31', '2025-09-31', '2025-09-00', '10000-01-01', day + '\n']) {
    assert.equal(ownAttendancePoint(date, year), null);
  }
  assert.ok(ownAttendancePoint('2000-02-29', year));
  assert.equal(ownAttendancePoint(day, year.toUpperCase()), null);
  assert.equal(ownAttendancePoint(day, year + '\n'), null);
});

test('another historical year on the same day cannot stand in for the exact selected mark', () => {
  const mark = { date: day, cursor: point.key, status: 'LATE' };
  const otherYear = { ...mark, cursor: day + '~870f8897-30dd-4e73-9c61-2204345d5668' };
  assert.equal(selectOwnAttendancePoint(point, [mark]), mark);
  assert.equal(selectOwnAttendancePoint(point, [otherYear]), null);
  assert.equal(selectOwnAttendancePoint(point, [{ ...mark, date: '2025-09-29' }]), null);
  assert.equal(selectOwnAttendancePoint(point, [mark, otherYear]), null);
  assert.equal(selectOwnAttendancePoint(point, []), null);
});

test('partial or non-JSON success is never a current recorded mark', () => {
  const headers = new Headers({ 'content-type': 'application/json; charset=utf-8' });
  assert.equal(isCompleteAttendancePoint(200, headers), true);
  assert.equal(isCompleteAttendancePoint(206, headers), false);
  headers.set('content-range', 'bytes 0-89/90');
  assert.equal(isCompleteAttendancePoint(200, headers), false);
  headers.delete('content-range');
  headers.set('content-type', 'text/html');
  assert.equal(isCompleteAttendancePoint(200, headers), false);
});
