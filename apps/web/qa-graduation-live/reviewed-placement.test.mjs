import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';

const base = 'http://127.0.0.1:8080/api/v1/schools/';
const cedar = 'ab100000-0000-4000-8000-000000000001';
const willow = 'ab100000-0000-4000-8000-000000000002';
const id = (kind, seq) => 'ad810000-0000-4000-800' + kind + '-' + String(seq).padStart(12, '0');
const main = id(1, 1), promotedFirst = id(1, 2), foreign = id(1, 3);
const year = id(2, 1), next = id(2, 2), foreignYear = id(2, 3);
const cls = id(3, 1), nextClass = id(3, 2), foreignClass = id(3, 3), wrongClass = id(3, 4);
const cap = '/graduation/capabilities', toggle = '/modules/graduation';
const studentPath = student => '/students/' + student;
const graduation = student => studentPath(student) + '/graduation';
const placement = student => studentPath(student) + '/placements';
const review = (student, academicYearId = year, classId = cls) =>
  graduation(student) + '/context?' + new URLSearchParams({academicYearId, classId});
const record = (student, recordId) => graduation(student) + '/' + recordId;
const promotion = student => '/academic-years/' + year + studentPath(student) + '/promotion';
const primaryPlacement = {academicYearId: year, classId: cls};
const reviewedAt = ({schoolToday, timezone}) => ({expectedSchoolDay: schoolToday, expectedTimezone: timezone});
const noActionReview = {schoolToday: null, timezone: null};
const promotionBody = {targetYearId: next, targetClassId: nextClass};
const revision = expectedRevision => ({expectedRevision});
const mode = (enabled, expectedRevision) => ({enabled, expectedRevision});
const receipt = (id, state, revision) => ({id, state, revision});
const uuid = /^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/;

test('signed reviewed graduation stays private and historical through exact release and real promotion', {timeout: 75_000}, async () => {
  const fixture = process.env.EDUVERSE_SMOKE_GRADUATION_FIXTURE;
  if (!fixture) throw new Error('Prepare the disposable signed graduation fixture first.');
  const {tokens} = JSON.parse(await readFile(fixture, 'ascii'));
  const slots = {operator: 'registrar', author: 'reviewer', releaser: 'publisher', family: 'guardian', learner: 'student'};
  function token(actor) {
    const raw = tokens?.[slots[actor]];
    if (typeof raw !== 'string' || !/^[-\w]+\.[-\w]+\.[-\w]+$/.test(raw)) throw new Error('Missing synthetic bearer for ' + actor);
    return raw;
  }
  const subjects = Object.keys(slots).map(actor => JSON.parse(Buffer.from(token(actor).split('.')[1], 'base64url')).sub);
  assert.equal(new Set(subjects).size, 5, 'different signer subjects');
  assert.ok(subjects.every(subject => uuid.test(subject)));

  async function req(actor, path, expected, method = 'GET', payload, school = cedar) {
    const headers = new Headers();
    if (actor) headers.set('Authorization', 'Bearer ' + token(actor));
    if (payload) headers.set('Content-Type', 'application/json');
    const reply = await fetch(base + school + path, {
      method, headers, body: payload ? JSON.stringify(payload) : undefined, redirect: 'error', signal: AbortSignal.timeout(8_000),
    });
    const label = (actor ?? 'anonymous') + ' ' + method + ' ' + path.split('?')[0];
    assert.ok((Array.isArray(expected) ? expected : [expected]).includes(reply.status), label + ': unexpected status ' + reply.status);
    if (reply.status >= 400) {
      // No raw body logged; avoid accidentally making test-only diagnostic text a disclosure channel.
      const denied = await reply.text();
      assert.ok(!subjects.some(subject => denied.includes(subject)) && !denied.includes('Synthetic Graduation Subject'), label + ': private detail');
      return {status: reply.status};
    }
    if (path.includes('/graduation')) {
      assert.ok(reply.headers.get('cache-control')?.split(',').some(value => value.trim().toLowerCase() === 'no-store'), label + ': cache');
    }
    return {status: reply.status, row: await reply.json()};
  }
  const json = async (...args) => (await req(...args)).row;
  for (const school of [cedar, willow]) {
    assert.deepEqual((await json('operator', '/modules', 200, 'GET', undefined, school)).find(item => item.key === 'graduation'),
      {key: 'graduation', enabled: false, revision: 0});
    await req('author', cap, 403, 'GET', undefined, school);
    await req('author', toggle, 403, 'PUT', mode(true, 0), school);
    await req('operator', toggle, 200, 'PUT', mode(true, 0), school);
  }
  await req(null, cap, 401);
  await req(null, graduation(main), 401);
  for (const actor of ['family', 'learner']) {
    await req(actor, cap, 403);
    await req(actor, graduation(main), 403);
  }
  const {schoolToday} = await json('author', cap, 200);
  assert.match(schoolToday, /^\d{4}-\d{2}-\d{2}$/);
  assert.deepEqual(await json('operator', cap, 200), {canRead: true, canDraft: false, canRelease: false, schoolToday});
  assert.deepEqual(await json('author', cap, 200), {canRead: true, canDraft: true, canRelease: true, schoolToday});
  assert.deepEqual(await json('releaser', cap, 200), {canRead: true, canDraft: false, canRelease: true, schoolToday});

  const descriptor = {academicYearId: year, classId: cls, academicYearLabel: 'QA Reviewed Year', classLabel: 'QA Reviewed Class', section: 'A'};
  const source = await json('author', review(main), 200);
  const timezone = 'Asia/Kolkata';
  const startOfYesterday = Date.parse(schoolToday + 'T00:00:00Z') - 86_400_000;
  const staleDay = new Date(startOfYesterday).toISOString().slice(0, 10);
  const sameOffsetWrongZone = 'Asia/Colombo';
  assert.deepEqual(source, {...descriptor, schoolToday, timezone});
  assert.deepEqual(await json('releaser', review(main), 200), source);
  const primaryBody = {...primaryPlacement, ...reviewedAt(source)};
  const willowCap = await json('author', cap, 200, 'GET', undefined, willow);
  const willowSource = await json('author', review(foreign, foreignYear, foreignClass), 200, 'GET', undefined, willow);
  assert.deepEqual(willowSource, {academicYearId: foreignYear, classId: foreignClass, academicYearLabel: 'QA Foreign Year',
    classLabel: 'QA Foreign Class', section: 'C', schoolToday: willowCap.schoolToday, timezone: 'Europe/London'});
  await req('operator', review(main), 403);
  await req('author', review(main, year, wrongClass), 404);
  await req('author', review(main, next, nextClass), 404);
  await req('author', review(foreign, foreignYear, foreignClass), 404);
  await req('author', review(main), 404, 'GET', undefined, willow);
  await req('operator', graduation(main), 404);
  await req('operator', graduation(main), 403, 'POST', primaryBody);
  await req('releaser', graduation(main), 403, 'POST', primaryBody);
  await req('author', graduation(main), 404, 'POST', {...primaryPlacement, ...reviewedAt(willowSource)}, willow);
  await req('author', graduation(main), 400, 'POST', primaryPlacement);
  await req('author', graduation(main), 409, 'POST', {...primaryBody, expectedSchoolDay: staleDay});
  await req('author', graduation(main), 409, 'POST', {...primaryBody, expectedTimezone: sameOffsetWrongZone});
  await req('operator', graduation(main), 404);
  for (const field of ['draftedOn', 'studentName', 'status', 'reason', 'diploma']) {
    await req('author', graduation(main), 400, 'POST', {...primaryBody, [field]: 'Not accepted'});
  }
  await req('author', graduation(main), 404, 'POST', {...primaryBody, classId: wrongClass});

  const initial = await json('operator', placement(main), 200);
  assert.deepEqual(initial.map(row => [row.yearId, row.classId]), [[year, cls]]);
  const oldSource = initial[0];
  const both = async (actor, path, success, body) => {
    let release;
    const barrier = new Promise(resolve => {release = resolve;});
    const concurrency = [0, 1].map(() => barrier.then(() => req(actor, path, [success, 409], 'POST', body)));
    release();
    const results = await Promise.all(concurrency);
    assert.deepEqual(results.map(item => item.status).sort(), [success, 409], 'one winner, no duplicate');
    return results.find(item => item.status === success).row;
  };

  const created = await both('author', graduation(main), 201, primaryBody);
  assert.match(created.id, uuid);
  assert.deepEqual(created, receipt(created.id, 'DRAFT', 1));
  const exact = record(main, created.id);
  const draft = {...created, ...descriptor, draftedOn: schoolToday, releasedOn: null};
  assert.deepEqual(await json('operator', exact, 200), draft);
  assert.deepEqual(await json('author', graduation(main), 200), draft);
  assert.deepEqual(await json('author', exact + '/actions', 200), {canRelease: false, canCancel: true, ...noActionReview});
  const editorialReview = await json('releaser', exact + '/actions', 200);
  assert.deepEqual(editorialReview, {canRelease: true, canCancel: true, schoolToday, timezone});
  const releaseBody = {...revision(1), ...reviewedAt(editorialReview)};
  await req('operator', exact + '/actions', 403);
  await req('author', record(promotedFirst, created.id), 404);
  await req('releaser', exact, 404, 'GET', undefined, willow);
  await req('releaser', exact + '/release', 404, 'POST', {...revision(1), ...reviewedAt(willowSource)}, willow);
  await req('operator', exact + '/release', 403, 'POST', releaseBody);
  await req('author', exact + '/release', 409, 'POST', releaseBody);
  await req('releaser', exact + '/release', 409, 'POST', {...releaseBody, expectedRevision: 2});
  await req('releaser', exact + '/release', 409, 'POST', {...releaseBody, expectedSchoolDay: staleDay});
  await req('releaser', exact + '/release', 409, 'POST', {...releaseBody, expectedTimezone: sameOffsetWrongZone});
  await req('releaser', exact + '/release', 400, 'POST', revision(1));
  await req('releaser', exact + '/release', 400, 'POST', {...releaseBody, expectedRevision: '1'});
  await req('releaser', exact + '/release', 400, 'POST', {...releaseBody, releasedOn: schoolToday});
  assert.deepEqual(await json('operator', placement(main), 200), initial);
  assert.deepEqual(await json('operator', exact, 200), draft);

  const released = await both('releaser', exact + '/release', 200, releaseBody);
  assert.deepEqual(released, receipt(created.id, 'RELEASED', 2));
  const history = {...draft, ...released, releasedOn: schoolToday};
  assert.deepEqual(await json('operator', graduation(main), 200), history);
  assert.deepEqual(await json('operator', exact, 200), history);
  assert.deepEqual(await json('releaser', exact + '/actions', 200), {canRelease: false, canCancel: false, ...noActionReview});
  await req('releaser', exact + '/cancel', 409, 'POST', revision(2));
  await req('author', graduation(main), 409, 'POST', primaryBody);
  assert.deepEqual(await json('operator', placement(main), 200), initial);

  async function promote(student) {
    const result = await json('operator', promotion(student), 200, 'PUT', promotionBody);
    assert.deepEqual(result, {studentId: student, sourceYearId: year, ...promotionBody, promotedAt: result.promotedAt});
    assert.ok(Number.isFinite(Date.parse(result.promotedAt)));
    assert.deepEqual(await json('operator', promotion(student), 200, 'PUT', promotionBody), result);
    const placements = await json('operator', placement(student), 200);
    assert.deepEqual(placements.map(row => [row.yearId, row.classId]), [[next, nextClass], [year, cls]]);
    assert.deepEqual(placements[1], oldSource);
  }
  await promote(main);
  assert.deepEqual(await json('operator', exact, 200), history);
  const nextReview = await json('author', review(promotedFirst), 200);
  assert.deepEqual(nextReview, source);
  const second = await json('author', graduation(promotedFirst), 201, 'POST', {...primaryPlacement, ...reviewedAt(nextReview)});
  assert.match(second.id, uuid);
  assert.deepEqual(second, receipt(second.id, 'DRAFT', 1));
  const secondRecord = record(promotedFirst, second.id);
  const beforePromotion = await json('operator', secondRecord, 200);
  assert.deepEqual(beforePromotion, {...draft, ...second});
  const secondApproval = await json('releaser', secondRecord + '/actions', 200);
  assert.deepEqual(secondApproval, editorialReview);
  await promote(promotedFirst);
  await req('releaser', review(promotedFirst), 409);
  assert.deepEqual(await json('releaser', secondRecord + '/actions', 200), {canRelease: false, canCancel: true, ...noActionReview});
  await req('releaser', secondRecord + '/release', 409, 'POST', {...revision(1), ...reviewedAt(secondApproval)});
  assert.deepEqual(await json('operator', secondRecord, 200), beforePromotion);

  for (const actor of ['family', 'learner']) {
    await req(actor, exact, 403);
    await req(actor, graduation(main), 403);
  }
  await req(null, exact, 401);
  await req('operator', '/graduation', [403, 404]);
  await req('operator', exact + '/diploma', [403, 404]);
  await req('operator', graduation(foreign), 404, 'GET', undefined, willow);

  await req('operator', toggle, 200, 'PUT', mode(false, 1));
  await req('operator', exact, 403);
  await req('author', cap, 403);
  await req('operator', graduation(foreign), 404, 'GET', undefined, willow);
  await req('operator', toggle, 200, 'PUT', mode(true, 2));
  assert.deepEqual(await json('operator', exact, 200), history);
  assert.deepEqual(await json('operator', secondRecord, 200), beforePromotion);
});
