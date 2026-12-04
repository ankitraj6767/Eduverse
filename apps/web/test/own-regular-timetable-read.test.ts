import assert from 'node:assert/strict';
import test from 'node:test';
import {
  ownRegularTermsApiPath, ownRegularTimetableApiPath, ownRegularTimetablePath,
  verifiedOwnRegularTerms, verifiedOwnRegularTimetable,
} from '../lib/own-regular-timetable.ts';

const selected = {
  schoolId: '8554818c-eb0d-41af-8c34-e89ed704ac82', yearId: '2c4aff88-e3bb-4c7b-a0f3-6edcf7d4c73f',
  classId: 'a941b6f2-b08c-4f00-8cf7-ee0903108564', termId: '49a2ba43-f560-472a-a6e3-87d6c9e1cb29',
};
const window = { startsOn: '2025-06-01', endsOn: '2026-12-31' };
const row = {
  id: '406ea8fd-d434-4b51-ab54-4b8e234a2d30', subjectCode: 'OWN', subjectLabel: 'Own recurring mathematics',
  weekday: 3, startsAt: '09:15', endsAt: '10:00',
};
const payload = { ...selected, termStartsOn: '2025-07-01', termEndsOn: '2025-09-30', periods: [row] };
const wire = (shape: unknown, status = 200, headers: Record<string, string> = {}) =>
  Response.json(shape, { status, headers: { 'Cache-Control': 'no-store', ...headers } });

test('exact assigned regular timetable paths and whole response distinguish real zero', async () => {
  const native = '/api/v1/schools/' + selected.schoolId + '/academic-years/' + selected.yearId + '/classes/' + selected.classId;
  assert.equal(ownRegularTimetableApiPath(selected), native + '/terms/' + selected.termId + '/my-regular-timetable');
  assert.equal(ownRegularTermsApiPath(selected), native + '/timetable-terms');
  assert.equal(ownRegularTimetablePath(selected, selected.termId),
    '/workspace/' + selected.schoolId + '/my-regular-timetable?year=' + selected.yearId + '&class=' + selected.classId + '&term=' + selected.termId);
  assert.throws(() => ownRegularTimetableApiPath({ ...selected, termId: selected.termId + '/other' }));
  assert.throws(() => ownRegularTimetablePath({ ...selected, schoolId: selected.schoolId.toUpperCase() }));
  assert.deepEqual(await verifiedOwnRegularTimetable(wire(payload), selected, window), payload);
  assert.deepEqual((await verifiedOwnRegularTimetable(wire({ ...payload, periods: [] }), selected, window))?.periods, []);
});

test('scope mismatch, partial transport, wrong weekdays, duplicates and extra identities fail closed', async () => {
  const other = 'ff1269f9-97cf-44b7-8f31-95bb57648a4f';
  for (const key of ['schoolId', 'yearId', 'classId', 'termId'])
    assert.equal(await verifiedOwnRegularTimetable(wire({ ...payload, [key]: other }), selected, window), null);
  for (const reply of [
    wire(payload, 206), wire(payload, 202), wire(payload, 200, { 'Content-Range': 'bytes 0-89/110' }),
    wire(payload, 200, { 'Content-Range': '' }),
    wire(payload, 200, { 'cache-control': 'public' }), wire(payload, 200, { 'content-length': '5000' }),
    wire(payload, 200, { 'content-type': 'application/json; charset=latin1' }),
    wire({ ...payload, termStartsOn: '2025-02-30' }), wire({ ...payload, termStartsOn: '2025-05-31' }),
    wire({ ...payload, periods: [{ ...row, weekday: 0 }] }), wire({ ...payload, periods: [{ ...row, teacherName: 'hidden' }] }),
    wire({ ...payload, periods: [{ ...row, endsAt: '09:15' }] }),
    wire({ ...payload, periods: [row, { ...row, id: other, weekday: 2 }] }),
    wire({ ...payload, periods: [row, row] }), wire({ ...payload, periods: Array(501).fill(row) }),
    new Response(' '.repeat(525_000) + JSON.stringify(payload), { headers: { 'content-type': 'application/json', 'cache-control': 'no-store' } }),
  ]) assert.equal(await verifiedOwnRegularTimetable(reply, selected, window), null);
});

test('term chooser accepts only bounded, whole in-year records and verified empty lists', async () => {
  const term = { id: selected.termId, label: 'Assigned Term', startsOn: payload.termStartsOn, endsOn: payload.termEndsOn };
  assert.deepEqual(await verifiedOwnRegularTerms(wire([term]), window), [term]);
  assert.deepEqual(await verifiedOwnRegularTerms(wire([]), window), []);
  for (const reply of [wire([term], 206), wire([term, term]), wire(Array(100).fill(term)),
    wire([{ ...term, endsOn: '2027-01-01' }]), wire([{ ...term, classLabel: 'private' }])])
    assert.equal(await verifiedOwnRegularTerms(reply, window), null);
});
