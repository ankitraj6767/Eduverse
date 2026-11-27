import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';

const base = 'http://127.0.0.1:8080/api/v1/schools/';
const cedar = 'ab100000-0000-4000-8000-000000000001', willow = 'ab100000-0000-4000-8000-000000000002';
const fixtureId = (part, seq) => 'ad830000-0000-4000-800' + part + '-' + String(seq).padStart(12, '0');
const [year, term, cls, period] = [1, 2, 3, 5].map(part => fixtureId(part, 1));
const course = (selectedYear, selectedClass) => '/academic-years/' + selectedYear + '/classes/' + selectedClass;
const timetable = (y, c, t, p) => course(y, c) + '/terms/' + t + '/timetable/' + p;
const basePeriod = timetable(year, cls, term, period);
const otherPeriod = timetable(fixtureId(1, 2), fixtureId(3, 2), fixtureId(2, 2), fixtureId(5, 2));
const plan = (date, prefix = basePeriod) => prefix + '/lesson-plans/' + date;
const lessonModule = '/modules/lesson_plans', coverModule = '/modules/timetable_substitutions';
const coverCap = '/timetable-substitutions/capabilities', mine = '/my-timetable-substitutions';
const mode = (enabled, expectedRevision) => ({enabled, expectedRevision});
const initialText = {objective: 'Compare café patterns', activities: ['Sort by groups', 'Sketch a repeating pattern'], wrapUp: null};
const changedText = {objective: 'Explain increasing patterns', activities: ['Compare two examples'], wrapUp: 'Summarize the rule'};
const nextText = {objective: 'Compare consecutive examples', activities: ['Identify the rule'], wrapUp: null};
const uuid = /^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/;

test('signed base lesson drafts seal reviewed day and zone but do not follow exact cover or closure', {timeout: 75_000}, async () => {
  const fixture = process.env.EDUVERSE_SMOKE_LESSON_PLANS_FIXTURE;
  if (!fixture) throw new Error('Prepare the disposable signed lesson plan fixture first.');
  const {tokens} = JSON.parse(await readFile(fixture, 'ascii'));
  const slots = {operator: 'registrar', original: 'reviewer', reader: 'publisher', cover: 'guardian', ungranted: 'student'};
  function token(actor) {
    const raw = tokens?.[slots[actor]];
    if (typeof raw !== 'string' || !/^[-\w]+\.[-\w]+\.[-\w]+$/.test(raw)) throw new Error('Missing synthetic bearer for ' + actor);
    return raw;
  }
  const subject = actor => JSON.parse(Buffer.from(token(actor).split('.')[1], 'base64url')).sub;
  const subjects = Object.keys(slots).map(subject);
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
        ![initialText.objective, changedText.objective, nextText.objective].some(value => denied.includes(value)), label + ': private detail');
      return {status: reply.status};
    }
    if (path.includes('/lesson-plans/')) {
      assert.ok(reply.headers.get('cache-control')?.split(',').some(value => value.trim().toLowerCase() === 'no-store'), label + ': cache');
    }
    return {status: reply.status, row: reply.status === 204 ? null : await reply.json()};
  }
  const json = async (...args) => (await req(...args)).row;
  await req('operator', coverModule, 200, 'PUT', mode(true, 0));
  const {schoolToday, timezone} = await json('operator', coverCap, 200);
  assert.equal(timezone, 'Asia/Kolkata');
  const midnight = Date.parse(schoolToday + 'T00:00:00Z');
  const untilNextTuesday = (2 - new Date(midnight).getUTCDay() + 7) % 7 || 7;
  const day = add => new Date(midnight + add * 86_400_000).toISOString().slice(0, 10);
  const selected = day(untilNextTuesday), following = day(untilNextTuesday + 7);
  const far = day(untilNextTuesday + 35), wrongDay = day(untilNextTuesday + 1);
  const current = plan(selected), next = plan(following), foreign = plan(selected, otherPeriod);
  const context = (lessonOn, closed, canDraft) => ({lessonOn, startsAt: '10:00', endsAt: '11:00',
    timezone, schoolToday, classLabel: 'QA Lesson Class', subjectLabel: 'QA Patterns', closed, canDraft});
  const rev = (review, expectedRevision, text) => ({expectedRevision, expectedSchoolDay: review.schoolToday,
    expectedTimezone: review.timezone, ...text});

  for (const school of [cedar, willow]) {
    const path = school === cedar ? current : foreign;
    assert.deepEqual((await json('operator', '/modules', 200, 'GET', undefined, school)).find(item => item.key === 'lesson_plans'),
      {key: 'lesson_plans', enabled: false, revision: 0});
    await req('reader', path + '/context', 403, 'GET', undefined, school);
    await req('reader', lessonModule, 403, 'PUT', mode(true, 0), school);
    await req('operator', lessonModule, 200, 'PUT', mode(true, 0), school);
  }
  await req(null, current, 401);
  await req('ungranted', plan(selected, timetable(year, cls, term, fixtureId(5, 3))) + '/context', 403);
  await req('original', plan(selected, timetable(year, cls, term, fixtureId(5, 3))) + '/context', 404);
  await req('reader', plan(wrongDay) + '/context', 404);
  await req('reader', plan(selected, timetable(year, fixtureId(3, 3), term, period)) + '/context', 404);
  await req('reader', current + '/context', 404, 'GET', undefined, willow);
  await req('reader', foreign + '/context', 404);
  const willowContext = await json('reader', foreign + '/context', 200, 'GET', undefined, willow);
  assert.deepEqual(willowContext, {lessonOn: selected, startsAt: '13:00', endsAt: '14:00', timezone: 'Europe/London',
    schoolToday: willowContext.schoolToday, classLabel: 'QA Other School Class', subjectLabel: 'QA Forms', closed: false, canDraft: true});
  assert.match(willowContext.schoolToday, /^\d{4}-\d{2}-\d{2}$/);
  // This dual-grant reader is Willow's original, not Cedar's original.
  assert.deepEqual(await json('reader', foreign + '/context?originalAssignmentOnly=true', 200, 'GET', undefined, willow), willowContext);
  await req('reader', foreign, 404, 'GET', undefined, willow);
  assert.deepEqual(await json('reader', current + '/context', 200), context(selected, false, false));
  assert.deepEqual(await json('operator', current + '/context', 200), context(selected, false, true));
  const review = await json('original', current + '/context', 200);
  assert.deepEqual(review, context(selected, false, true));
  const onlyOriginal = '?originalAssignmentOnly=true';
  assert.deepEqual(await json('original', current + '/context' + onlyOriginal, 200), review);
  await req('reader', current + '/context' + onlyOriginal, 404);
  await req('operator', current + '/context' + onlyOriginal, 404);
  for (const query of ['?originalAssignmentOnly=false', onlyOriginal + '&originalAssignmentOnly=true']) {
    await req('original', current + '/context' + query, 400);
  }
  assert.deepEqual(await json('original', plan(far) + '/context', 200), context(far, false, false));
  await req('original', plan(far), 409, 'PUT', rev(review, 0, initialText));
  await req('reader', current, 404);
  await req('reader', current, 403, 'PUT', rev(review, 0, initialText));
  await req('cover', current + '/context', 404);

  // Use actual V73 cover opt-in, creation and distinct publication. The selected
  // cover teacher has class membership AND the lesson assigned grant, but is not base.
  const profile = await json('cover', mine + '/profile', 200, 'PUT', {enabled: true});
  assert.match(profile.id, uuid);
  const exactCover = basePeriod + '/substitutions/' + selected;
  const covering = await json('operator', exactCover, 201, 'POST', {candidateId: profile.id});
  assert.match(covering.id, uuid);
  assert.deepEqual(covering, {id: covering.id, state: 'DRAFT', revision: 0});
  assert.deepEqual(await json('reader', exactCover + '/' + covering.id + '/state', 200, 'PUT', {state: 'ASSIGNED', expectedRevision: 0}),
    {id: covering.id, state: 'ASSIGNED', revision: 1});
  const myCover = (date) => mine + '?from=' + date + '&to=' + date;
  const shifts = await json('cover', myCover(selected), 200);
  assert.deepEqual(shifts, [{id: covering.id, yearId: year, classId: cls, termId: term,
    periodId: period, coverOn: selected, startsAt: '10:00', endsAt: '11:00', timezone,
    subjectLabel: 'QA Patterns', classLabel: 'QA Lesson Class'}]);
  assert.deepEqual(await json('cover', myCover(following), 200), []);
  await req('cover', current + '/context', 404);
  await req('cover', current + '/context' + onlyOriginal, 404);
  await req('cover', current, 404, 'PUT', rev(review, 0, initialText));
  assert.deepEqual(await json('original', current + '/context', 200), review);

  const exactReview = rev(review, 0, initialText);
  await req('original', current, 409, 'PUT', {...exactReview, expectedSchoolDay: day(-1)});
  await req('original', current, 409, 'PUT', {...exactReview, expectedTimezone: 'Asia/Colombo'});
  await req('original', current, 400, 'PUT', {...exactReview, expectedTimezone: '+05:30'});
  await req('original', current, 400, 'PUT', {...initialText, expectedRevision: 0});
  for (const field of ['completedTeaching', 'studentId', 'attendance', 'teacherSubject']) {
    await req('original', current, 400, 'PUT', {...exactReview, [field]: 'Not accepted'});
  }
  await req('original', current, 400, 'PUT', {...exactReview, wrapUp: 'Two\nlines'});
  await req('reader', current, 404);
  const first = await json('original', current, 200, 'PUT', {...exactReview, objective: '  Compare cafe\u0301 patterns  '});
  assert.match(first.snapshotId, uuid);
  assert.deepEqual(first, {snapshotId: first.snapshotId, revision: 1});
  const view = (saved, lessonOn, text) => ({...saved, lessonOn, plannedTimezone: timezone, ...text});
  assert.deepEqual(await json('reader', current, 200), view(first, selected, initialText));
  await req('cover', current, 404);
  await req('reader', next, 404);
  await req('original', current, 409, 'PUT', exactReview);

  let release;
  const barrier = new Promise(resolve => {release = resolve;});
  const racers = [0, 1].map(() => barrier.then(() => req('original', current, [200, 409], 'PUT', rev(review, 1, changedText))));
  release();
  const edits = await Promise.all(racers);
  assert.deepEqual(edits.map(item => item.status).sort(), [200, 409], 'one append and one stale writer');
  const second = edits.find(item => item.status === 200).row;
  assert.match(second.snapshotId, uuid);
  assert.notEqual(second.snapshotId, first.snapshotId);
  assert.deepEqual(second, {snapshotId: second.snapshotId, revision: 2});
  const saved = view(second, selected, changedText);
  assert.deepEqual(await json('reader', current, 200), saved);
  assert.deepEqual(await json('original', current + onlyOriginal, 200), saved);
  await req('reader', current + onlyOriginal, 404);
  await req('operator', current + onlyOriginal, 404);
  await req('cover', current + onlyOriginal, 404);
  await req('original', current + '?originalAssignmentOnly=false', 400);
  await req('reader', current + '/' + first.snapshotId, [403, 404]);
  await req('reader', next, 404);

  const closure = await json('operator', '/calendar-events', 201, 'POST', {yearId: year, classId: cls,
    kind: 'CLOSURE', title: 'QA Exact Lesson Closure', startsOn: selected, endsOn: selected});
  assert.match(closure.id, uuid);
  const closureState = '/calendar-events/' + closure.id + '/state';
  await req('operator', closureState, 200, 'PUT', {state: 'PUBLISHED', expectedRevision: 0});
  assert.deepEqual(await json('original', current + '/context', 200), context(selected, true, false));
  await req('original', current, 423, 'PUT', rev(review, 2, changedText));
  await req('operator', current, 423, 'PUT', rev(review, 2, changedText));
  assert.deepEqual(await json('reader', current, 200), saved);
  const nextReview = await json('operator', next + '/context', 200);
  assert.deepEqual(nextReview, context(following, false, true));
  const nextReceipt = await json('operator', next, 200, 'PUT', rev(nextReview, 0, nextText));
  assert.match(nextReceipt.snapshotId, uuid);
  assert.deepEqual(nextReceipt, {snapshotId: nextReceipt.snapshotId, revision: 1});
  assert.deepEqual(await json('reader', next, 200), view(nextReceipt, following, nextText));

  await req('operator', course(year, cls) + '/staff', 204, 'DELETE', {subject: subject('original')});
  await req('original', current, 404);
  await req('original', current + onlyOriginal, 404);
  await req('original', next + '/context', 404);
  await req('original', next, 404, 'PUT', rev(nextReview, 1, nextText));
  await req('cover', current, 404);
  await req('operator', lessonModule, 200, 'PUT', mode(false, 1));
  await req('reader', current, 403);
  await req('operator', next, 403, 'PUT', rev(nextReview, 1, nextText));
  await req('operator', lessonModule, 200, 'PUT', mode(true, 2));
  assert.deepEqual(await json('reader', current, 200), saved);
  assert.deepEqual(await json('reader', next, 200), view(nextReceipt, following, nextText));
  await req('reader', foreign, 404, 'GET', undefined, willow);
});
