import assert from 'node:assert/strict';
import { test } from 'node:test';
import { learnerDayApiPath, learnerDayPagePath, learnerDaySelection, verifiedLearnerDay } from '../lib/learner-day-timetable.ts';

const schoolId = '4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const date = '2028-02-29';
const period = {
  id: 'a6bc4f31-224b-4970-a096-5645bc5a7431', subjectCode: 'SCIENCE_2',
  subjectLabel: 'Recorded science', startsAt: '08:40', endsAt: '09:25',
};
const body = {
  schoolId, on: date, yearId: 'a6bc4f31-224b-4970-a096-5645bc5a7432',
  classId: 'a6bc4f31-224b-4970-a096-5645bc5a7433', termId: 'a6bc4f31-224b-4970-a096-5645bc5a7434',
  regularPeriods: [period],
};
const json = (data: unknown, status = 200, headers: Record<string, string> = {}) =>
  new Response(JSON.stringify(data), { status, headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store', ...headers } });
const verify = (res: Response) => verifiedLearnerDay(res, schoolId, date);

test('accepts only an explicit bounded civil date and no alternate scope or query', () => {
  assert.deepEqual(learnerDaySelection({}), { kind: 'choose' });
  for (const on of ['1900-01-01', '9999-12-31', date]) assert.deepEqual(learnerDaySelection({ on }), { kind: 'selected', date: on });
  for (const on of [undefined, '', '1899-12-31', '1900-02-29', '2027-02-29', '2028-04-31',
    '2028-02-29\n', '2028-2-29', '2028-02-29+05:30', '2028-02-29T00:00:00Z', '10000-01-01', [date, date]]) {
    assert.deepEqual(learnerDaySelection({ on }), { kind: 'invalid' });
  }
  for (const key of ['child', 'school', 'from', 'term', 'mode']) assert.deepEqual(learnerDaySelection({ on: date, [key]: schoolId }), { kind: 'invalid' });
  assert.equal(learnerDayPagePath(schoolId), '/workspace/' + schoolId + '/student/timetable');
  assert.equal(learnerDayPagePath(schoolId, date), '/workspace/' + schoolId + '/student/timetable?on=' + date);
  assert.equal(learnerDayApiPath(schoolId, date), '/api/v1/schools/' + schoolId + '/my-timetable/day?on=' + date);
  assert.throws(() => learnerDayApiPath(schoolId + '\n', date));
  assert.throws(() => learnerDayApiPath(schoolId, '2028-02-29&child=other'));
});

test('trusts one whole matching private result, including a verified empty response', async () => {
  assert.deepEqual(await verify(json(body)), { regularPeriods: [period] });
  assert.deepEqual(await verify(json({ ...body, regularPeriods: [] })), { regularPeriods: [] });
  assert.deepEqual(await verify(json(body, 200, { 'Cache-Control': 'private, no-store', 'Content-Type': 'application/json; charset=UTF-8' })), { regularPeriods: [period] });
  const second = { ...period, id: body.yearId, endsAt: '10:10' };
  assert.deepEqual(await verify(json({ ...body, regularPeriods: [period, second] })), { regularPeriods: [period, second] });
});

test('does not expose periods from incomplete, non-private, wrong-format or mismatched reply', async () => {
  for (const status of [202, 203, 206, 400, 403, 404, 500]) assert.equal(await verify(json(body, status)), null);
  const badHeaders: Record<string, string>[] = [{ 'Content-Range': 'bytes 0-30/88' }, { 'Content-Type': 'text/plain' },
    { 'Cache-Control': 'private' }, { 'Cache-Control': 'public, no-store' }, { 'Cache-Control': 'no-store=invalid' },
    { 'Content-Length': '20' }, { 'Content-Length': '524289' }];
  for (const headers of badHeaders) assert.equal(await verify(json(body, 200, headers)), null);
  assert.equal(await verify(new Response(new Uint8Array(524_289), { headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' } })), null);
  assert.equal(await verify(new Response('{"schoolId":', { headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' } })), null);
  for (const bad of [{ ...body, schoolId: body.classId }, { ...body, on: '2028-02-28' }, { ...body, termId: '' },
    { ...body, studentId: body.yearId }, { ...body, regularPeriods: null }, { ...body, regularPeriods: Array(501).fill(period) }])
    assert.equal(await verify(json(bad)), null);
});

test('rejects malformed periods, extras, duplicate and out-of-order identifiers, not a partial list', async () => {
  for (const row of [{ ...period, id: period.id.toUpperCase() }, { ...period, subjectCode: 'SCIENCE\n' },
    { ...period, subjectCode: 'SCIENCE\u2028' }, { ...period, subjectLabel: ' ' }, { ...period, subjectLabel: 'a'.repeat(101) },
    { ...period, startsAt: '08:40\n' }, { ...period, endsAt: '8:30' }, { ...period, endsAt: period.startsAt },
    { ...period, endsAt: '07:55' }, { ...period, subjectCode: 'Science' }, { ...period, attendance: 'PRESENT' }]) {
    assert.equal(await verify(json({ ...body, regularPeriods: [row] })), null);
  }
  assert.equal(await verify(json({ ...body, regularPeriods: [period, period] })), null);
  assert.equal(await verify(json({ ...body, regularPeriods: [{ ...period, id: body.yearId, startsAt: '08:45' }, period] })), null);
});
