import { test } from 'node:test';
import assert from 'node:assert/strict';
import { approvedForSchedule, cancelReportScheduleInput, reportScheduleSchema, reportScheduleTime, saveReportScheduleInput, scheduleAvailabilitySchema, validScheduleWindow } from '../lib/report-card-schedule-contracts.ts';
import type { ReviewedReport } from '../lib/report-card-review-contracts.ts';

test('release time requires an exact explicit offset and maps to a single UTC instant', () => {
  const india = reportScheduleTime.parse('2028-02-29T09:00+05:30');
  assert.equal(new Date(india).toISOString(), '2028-02-29T03:30:00.000Z');
  assert.equal(reportScheduleTime.safeParse('2028-11-05T01:30-04:00').success, true);
  assert.notEqual(Date.parse('2028-11-05T01:30-04:00'), Date.parse('2028-11-05T01:30-05:00'));
  assert.equal(reportScheduleTime.safeParse('2028-02-29T03:30Z').success, true);
  for (const value of [
    '2028-11-05T01:30', '2028-11-05 01:30+05:30', '2027-02-29T09:00Z', '2028-02-29T24:00Z',
    '2028-02-29T09:00-00:00', '2028-02-29T09:00+18:01', '2028-02-29T09:00+0559',
  ]) assert.equal(reportScheduleTime.safeParse(value).success, false, value);
  const now = Date.parse('2028-02-28T03:30Z');
  assert.equal(validScheduleWindow(india, now), true);
  assert.equal(validScheduleWindow(india, Date.parse(india)), false);
  assert.equal(validScheduleWindow(india, Date.parse('2027-02-28T00:00Z')), false);
});

test('report schedules require exact revisions and terminal state timestamps', () => {
  const time = '2028-02-29T09:00+05:30';
  assert.deepEqual(saveReportScheduleInput.parse({ publishAt: time, version: '2', expectedReviewRevision: '1', expectedScheduleRevision: '0' }),
    { publishAt: time, version: 2, expectedReviewRevision: 1, expectedScheduleRevision: 0 });
  assert.equal(cancelReportScheduleInput.safeParse({ expectedScheduleRevision: '0' }).success, false);
  assert.equal(cancelReportScheduleInput.safeParse({ expectedScheduleRevision: '9007199254740991' }).success, false);
  const current = { scheduleRevision: 1, cardVersion: 2, publishAt: time, state: 'PENDING', processedAt: null };
  assert.deepEqual(reportScheduleSchema.parse({ ...current, actor: 'Hidden actor' }), current);
  assert.equal(reportScheduleSchema.safeParse({ ...current, state: 'BLOCKED' }).success, false);
  assert.equal(reportScheduleSchema.safeParse({ ...current, processedAt: time }).success, false);
  assert.equal(scheduleAvailabilitySchema.safeParse({ enabled: false }).success, false);
});

test('scheduling is for the latest approved version only and never an already released version', () => {
  const report = (approvedVersion: number | null, releasedVersion: number | null, reviewRevision = 3) => ({
    current: { version: 2 }, review: { approvedVersion, releasedVersion, reviewRevision },
  } as ReviewedReport);
  assert.equal(approvedForSchedule(report(2, 1)), true);
  assert.equal(approvedForSchedule(report(1, null)), false);
  assert.equal(approvedForSchedule(report(2, 2)), false);
  assert.equal(approvedForSchedule(report(2, null, Number.MAX_SAFE_INTEGER)), false);
});
