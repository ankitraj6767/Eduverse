import assert from 'node:assert/strict';
import { test } from 'node:test';
import { staffCalendarMonth, staffCalendarMonthUrl } from '../lib/staff-calendar-month.ts';

test('staff months cover exact school-local dates across leap years, month lengths and year edges', () => {
  for (const [month, first, last, previous, next] of [
    ['2028-02', '2028-02-01', '2028-02-29', '2028-01', '2028-03'],
    ['2100-02', '2100-02-01', '2100-02-28', '2100-01', '2100-03'],
    ['2000-02', '2000-02-01', '2000-02-29', '2000-01', '2000-03'],
    ['2025-04', '2025-04-01', '2025-04-30', '2025-03', '2025-05'],
    ['2025-12', '2025-12-01', '2025-12-31', '2025-11', '2026-01'],
    ['2026-01', '2026-01-01', '2026-01-31', '2025-12', '2026-02'],
    ['1900-01', '1900-01-01', '1900-01-31', undefined, '1900-02'],
    ['9999-12', '9999-12-01', '9999-12-31', '9999-11', undefined],
  ]) assert.deepEqual(staffCalendarMonth(month), { month, from: first, to: last, previous, next });
});

test('mixed-shape and malformed month values cannot become native calendar ranges', () => {
  for (const value of [undefined, '', 202802, ['2028-02'], '2028-2', '1899-12', '10000-01',
    '2028-00', '2028-13', '2028-02-01', ' 2028-02', '2028-02\n']) {
    assert.equal(staffCalendarMonth(value), null);
  }
});

test('only same-month pagination carries its cursor', () => {
  const base = '/workspace/example/calendar-events';
  const cursor = 'cc4a9913-00c8-4eb4-9800-d72258d39ea7';
  const month = staffCalendarMonth('2025-11')!;
  assert.equal(staffCalendarMonthUrl(base, month.month, cursor), base + '?month=2025-11&after=' + cursor);
  assert.equal(staffCalendarMonthUrl(base, month.month), base + '?month=2025-11');
  assert.equal(staffCalendarMonthUrl(base, month.previous!), base + '?month=2025-10');
  assert.equal(staffCalendarMonthUrl(base, month.next!), base + '?month=2025-12');
});
