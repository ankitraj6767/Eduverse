import assert from 'node:assert/strict';
import test from 'node:test';
import {
  canCheckOwnCourseExams, ownCourseExamPageInput, ownCoursePublishedExamsApiPath,
  ownCoursePublishedExamsUrl, verifiedOwnCoursePublishedExams,
} from '../lib/own-course-published-exams.ts';

const id = (n: number) => '722f0000-0000-4000-8000-' + String(n).padStart(12, '0');
const school = id(1), course = id(4), cursor = id(2);
const fromSchoolDay = '2090-06-01';
const exam = (n: number) => ({
  id: id(n), title: 'Published school exam ' + n, subjectLabel: 'Science',
  examOn: '2090-06-02', startsAt: '09:05', endsAt: '09:30',
});
const schedule = { courseId: course, fromSchoolDay, exams: [exam(10), exam(11)], truncated: false };
const headers = { 'content-type': 'application/json', 'cache-control': 'no-store' };
const reply = (body: unknown = schedule, options: ResponseInit = {}) =>
  new Response(JSON.stringify(body), { status: 200, headers, ...options });

test('only a verified own exact course entry constructs a deliberately selected path', () => {
  assert.equal(canCheckOwnCourseExams('self', true, course, course), true);
  for (const view of ['children', 'staff', undefined]) assert.equal(canCheckOwnCourseExams(view, true, course, course), false);
  assert.equal(canCheckOwnCourseExams('self', false, course, course), false);
  assert.equal(canCheckOwnCourseExams('self', true, course, id(5)), false);
  assert.equal(canCheckOwnCourseExams('self', true, 'copied course name', 'copied course name'), false);
  assert.equal(ownCoursePublishedExamsUrl(school, course, cursor),
    `/workspace/${school}/my-learning/courses/${course}/published-exams?after=${cursor}`);
  assert.ok(!ownCoursePublishedExamsUrl(school, course, id(5)).includes('?'));
  assert.deepEqual(ownCourseExamPageInput(course, { after: cursor }), { courseId: course, after: cursor });
  for (const selection of [{ child: id(8) }, { view: 'children' }, { after: [cursor, cursor] }, { after: course },
    { after: '/workspace' }]) assert.equal(ownCourseExamPageInput(course, selection), null);
  assert.equal(ownCourseExamPageInput('not-a-course', {}), null);
  assert.equal(ownCoursePublishedExamsApiPath(school, course), `/api/v1/schools/${school}/my-learning/courses/${course}/published-exams`);
  assert.throws(() => ownCoursePublishedExamsApiPath(school, course + '?child=' + id(8)));
  assert.throws(() => ownCoursePublishedExamsApiPath('/workspace', course));
});

test('whole private exact course preserves date, times, valid emptiness and bounded published truncation', async () => {
  assert.deepEqual(await verifiedOwnCoursePublishedExams(reply(), course), schedule);
  const empty = { ...schedule, exams: [] };
  assert.deepEqual(await verifiedOwnCoursePublishedExams(reply(empty), course), empty);
  const truncated = { ...schedule, exams: Array.from({ length: 30 }, (_, i) => exam(i+10)), truncated: true };
  assert.deepEqual(await verifiedOwnCoursePublishedExams(reply(truncated, {
    headers: { 'Content-Type': 'application/json; charset=UTF-8', 'Cache-Control': 'private, no-store' },
  }), course), truncated);
  assert.equal(await verifiedOwnCoursePublishedExams(reply({ ...empty, truncated: true }), course), null);
  assert.equal(await verifiedOwnCoursePublishedExams(reply({
    ...truncated, exams: [...truncated.exams, exam(45)],
  }), course), null);
});

test('matching-shaped partial, asynchronous, ranged or nonprivate envelopes never render exam bytes', async () => {
  for (const options of [
    { status: 206 },
    { status: 202 },
    { headers: { ...headers, 'content-range': 'bytes 0-180/400' } },
    { headers: { ...headers, 'content-range': '' } },
    { headers: { ...headers, 'content-type': 'text/html' } },
    { headers: { ...headers, 'content-type': 'application/jsonp' } },
    { headers: { ...headers, 'cache-control': 'public, no-store' } },
    { headers: { ...headers, 'cache-control': 'x-no-store' } },
    { headers: { 'content-type': 'application/json' } },
  ]) {
    const unsafe = reply(schedule, { headers, ...options });
    assert.equal(await verifiedOwnCoursePublishedExams(unsafe, course), null);
  }
  assert.equal(await verifiedOwnCoursePublishedExams(new Response('not json', { headers }), course), null);
  assert.deepEqual(await verifiedOwnCoursePublishedExams(reply(), course), schedule);
});

test('wrong course or incomplete, unordered or impossible native shape fails closed rather than showing empty', async () => {
  for (const body of [
    { ...schedule, courseId: id(8) }, { ...schedule, studentId: id(8) },
    { ...schedule, fromSchoolDay: '2090-02-29' }, { ...schedule, truncated: 'false' },
    { ...schedule, exams: [exam(10), exam(10)] },
    { ...schedule, exams: [exam(11), exam(10)] },
    { ...schedule, exams: [{ ...exam(10), room: 'Do not expose' }] },
    { ...schedule, exams: [{ ...exam(10), examOn: '2090-05-31' }] },
    { ...schedule, exams: [{ ...exam(10), examOn: '2090-06-31' }] },
    { ...schedule, exams: [{ ...exam(10), startsAt: '09:30' }] },
    { ...schedule, exams: [exam(10), { ...exam(11), subjectLabel: 'Other' }] },
    { ...schedule, exams: [{ ...exam(10), title: '' }] },
  ]) assert.equal(await verifiedOwnCoursePublishedExams(reply(body), course), null);
  assert.equal(await verifiedOwnCoursePublishedExams(reply(), id(5)), null);
});
