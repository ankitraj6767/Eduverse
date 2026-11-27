import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';

const base = 'http://127.0.0.1:8080/api/v1/schools/';
const cedar = 'ab100000-0000-4000-8000-000000000001', willow = 'ab100000-0000-4000-8000-000000000002';
const id = (part, seq) => 'ad840000-0000-4000-800' + part + '-' + String(seq).padStart(12, '0');
const year = id(1, 1), otherYear = id(1, 2), target = id(2, 1), sibling = id(2, 2), otherClass = id(2, 3);
const path = (y, c) => '/academic-years/' + y + '/classes/' + c + '/agenda';
const exact = path(year, target), foreign = path(id(1, 3), id(2, 4));
const from = '2025-03-10', to = '2025-03-12';
const span = (first = from, last = to) => '?from=' + first + '&to=' + last;
const local = exact + span();
const cal = (id, title, kind, startsOn, endsOn) => ({id, title, kind, startsOn, endsOn});
const exam = (id, title, examOn, startsAt, endsAt) => ({id, title, examOn, startsAt, endsAt});
const source = (items, truncated = false) => ({items, truncated});
const both = (calendar, exams, first = from, last = to, timezone = 'Asia/Kolkata') =>
  ({from: first, to: last, timezone, calendar, exams});
const sameId = id(5, 1), sameTitle = 'QA Shared Agenda Title', board = cal(sameId, sameTitle, 'EVENT', '2025-03-08', '2025-03-11');
const calendar = source([
  board, cal(id(5, 2), 'QA Exact Closure', 'CLOSURE', '2025-03-10', '2025-03-10'),
  cal(id(5, 3), 'QA Exact Event', 'EVENT', '2025-03-12', '2025-03-14'),
]);
const exams = source([
  exam(id(5, 9), 'QA Other Exact Exam', '2025-03-11', '08:30', '08:55'),
  exam(sameId, sameTitle, '2025-03-11', '09:00', '10:00'),
]);
const uuid = /^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/;

test('signed exact class agenda applies two independent private source gates without writing source or audit', {timeout: 75_000}, async () => {
  const fixture = process.env.EDUVERSE_SMOKE_CLASS_AGENDA_FIXTURE;
  if (!fixture) throw new Error('Prepare the disposable signed agenda fixture first.');
  const {tokens} = JSON.parse(await readFile(fixture, 'ascii'));
  const slots = {manager: 'registrar', calendarOnly: 'reviewer', examsOnly: 'publisher', academicOnly: 'guardian', assigned: 'student'};
  function token(actor) {
    const raw = tokens?.[slots[actor]];
    if (typeof raw !== 'string' || !/^[-\w]+\.[-\w]+\.[-\w]+$/.test(raw)) throw new Error('Missing synthetic bearer for ' + actor);
    return raw;
  }
  const subjects = Object.keys(slots).map(actor => JSON.parse(Buffer.from(token(actor).split('.')[1], 'base64url')).sub);
  assert.equal(new Set(subjects).size, 5, 'different signer subjects');
  assert.ok(subjects.every(value => uuid.test(value)));

  async function req(actor, path, expected, method = 'GET', payload, school = cedar) {
    const headers = new Headers();
    if (actor) headers.set('Authorization', 'Bearer ' + token(actor));
    if (payload) headers.set('Content-Type', 'application/json');
    const reply = await fetch(base + school + path, {
      method, headers, body: payload ? JSON.stringify(payload) : undefined, redirect: 'error', signal: AbortSignal.timeout(8_000),
    });
    const label = (actor ?? 'anonymous') + ' ' + method + ' ' + path;
    assert.ok((Array.isArray(expected) ? expected : [expected]).includes(reply.status), label + ': unexpected status ' + reply.status);
    if (reply.status >= 400) {
      const denied = await reply.text();
      assert.ok(!subjects.some(value => denied.includes(value)) &&
        !denied.includes('QA Internal Room') && !denied.includes(sameTitle), label + ': private detail');
      return null;
    }
    if (path.includes('/agenda')) {
      assert.ok(reply.headers.get('cache-control')?.split(',').some(value => value.trim().toLowerCase() === 'no-store'), label + ': cache');
    }
    return reply.json();
  }
  await req(null, local, 401);
  await req('assigned', local, 403);
  assert.deepEqual(await req('academicOnly', local, 200), both(null, null));
  assert.deepEqual(await req('calendarOnly', local, 200), both(calendar, null));
  assert.deepEqual(await req('examsOnly', local, 200), both(null, exams));
  assert.deepEqual(await req('manager', local, 200), both(calendar, exams));
  const omitted = ['?from=' + from, '?to=' + to, ''];
  const invalid = ['?from=2025-02-30&to=' + to, span(to, from), span('2025-04-01', '2025-05-02'), span('2024-12-31', '2025-01-01')];
  for (const query of [...omitted, ...invalid]) await req('manager', exact + query, 400);
  assert.deepEqual(await req('manager', exact + span('2025-04-01', '2025-05-01'), 200),
    both(source([]), source([]), '2025-04-01', '2025-05-01'));
  const exactDay = from;
  assert.deepEqual(await req('manager', exact + span(exactDay, exactDay), 200),
    both(source(calendar.items.slice(0, 2)), source([]), exactDay, exactDay));
  assert.deepEqual(await req('calendarOnly', exact + span('2025-07-10', '2025-07-10'), 200),
    both(source([]), null, '2025-07-10', '2025-07-10'));

  assert.deepEqual(await req('manager', path(year, sibling) + span(), 200), both(
    source([board, cal(id(5, 6), 'QA Sibling Event', 'EVENT', '2025-03-11', '2025-03-11')]),
    source([exam(id(5, 12), 'QA Sibling Exam', '2025-03-11', '10:00', '10:20')]),
  ));
  assert.deepEqual(await req('manager', path(otherYear, otherClass) + span(), 200), both(
    source([cal(id(5, 7), 'QA Other Year Event', 'EVENT', from, to)]),
    source([exam(id(5, 13), 'QA Other Year Exam', '2025-03-11', '10:00', '10:20')]),
  ));
  await req('manager', path(year, otherClass) + span(), 404);
  await req('manager', foreign + span(), 404);
  await req('manager', local, 404, 'GET', undefined, willow);
  await req('calendarOnly', foreign + span(), 403, 'GET', undefined, willow);
  const willowView = both(source([cal(sameId, 'QA Willow Event', 'EVENT', from, from)]),
    source([exam(sameId, 'QA Willow Exam', to, '13:40', '14:30')]), from, to, 'Europe/London');
  assert.deepEqual(await req('manager', foreign + span(), 200, 'GET', undefined, willow), willowView);

  const bound = '2025-03-19', boundPath = exact + span(bound, bound);
  const calendarBound = source(Array.from({length: 50}, (_, i) => cal(id(6, i + 1), 'QA Calendar Bound ' + (i + 1), 'EVENT', bound, bound)), true);
  const examBound = source(Array.from({length: 50}, (_, i) => exam(id(7, i + 1), 'QA Exam Bound ' + (i + 1), bound, '10:00', '10:30')), true);
  assert.deepEqual(await req('manager', boundPath, 200), both(calendarBound, examBound, bound, bound));
  assert.deepEqual(await req('examsOnly', boundPath, 200), both(null, examBound, bound, bound));
  assert.deepEqual(await req('calendarOnly', boundPath, 200), both(calendarBound, null, bound, bound));

  const toggle = (module, enabled, expectedRevision) =>
    req('manager', '/modules/' + module, 200, 'PUT', {enabled, expectedRevision});
  await toggle('calendar', false, 0);
  assert.deepEqual(await req('manager', local, 200), both(null, exams));
  assert.deepEqual(await req('calendarOnly', boundPath, 200), both(null, null, bound, bound));
  assert.deepEqual(await req('examsOnly', local, 200), both(null, exams));
  await toggle('exams', false, 0);
  assert.deepEqual(await req('manager', local, 200), both(null, null));
  assert.deepEqual(await req('manager', foreign + span(), 200, 'GET', undefined, willow), willowView);
  await toggle('calendar', true, 1);
  assert.deepEqual(await req('manager', local, 200), both(calendar, null));
  assert.deepEqual(await req('examsOnly', boundPath, 200), both(null, null, bound, bound));
  await toggle('exams', true, 1);
  assert.deepEqual(await req('manager', local, 200), both(calendar, exams));
  assert.deepEqual(await req('manager', boundPath, 200), both(calendarBound, examBound, bound, bound));
});
