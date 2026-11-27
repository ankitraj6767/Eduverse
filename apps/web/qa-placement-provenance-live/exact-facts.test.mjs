import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';

const base = 'http://127.0.0.1:8080/api/v1/schools/';
const cedar = 'ab100000-0000-4000-8000-000000000001', willow = 'ab100000-0000-4000-8000-000000000002';
const id = (part, seq) => 'ad860000-0000-4000-800' + part + '-' + String(seq).padStart(12, '0');
const [learner, sibling, foreignLearner] = [1, 2, 3].map(n => id(1, n));
const [sourceYear, laterYear, foreignYear] = [1, 2, 3].map(n => id(2, n));
const [sourceClass, laterClass, foreignClass, siblingClass] = [1, 2, 3, 4].map(n => id(3, n));
const exact = (year, cls, student) => '/academic-years/' + year + '/classes/' + cls + '/students/' + student + '/placement-provenance';
const source = exact(sourceYear, sourceClass, learner), later = exact(laterYear, laterClass, learner);
const foreign = exact(foreignYear, foreignClass, foreignLearner);
const toggle = '/modules/placement_provenance';
const uuid = /^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/;
const dateTime = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.(\d{1,9}))?(?:Z|[+-]\d{2}:\d{2})$/;
function localDate(instant, timeZone) {
  const parts = new Intl.DateTimeFormat('en-GB', {year: 'numeric', month: '2-digit', day: '2-digit', timeZone}).formatToParts(instant);
  return ['year', 'month', 'day'].map(kind => parts.find(p => p.type === kind).value).join('-');
}
function preciseMoment(actual, expected, fraction) {
  const parsed = dateTime.exec(actual);
  assert.ok(parsed, 'valid offset timestamp');
  assert.equal(Date.parse(actual), Date.parse(expected), 'same stored timestamp instant');
  if (fraction) assert.equal(parsed[1]?.padEnd(6, '0'), fraction, 'stored fractional precision retained');
}

test('signed exact placement distinguishes a later direct placement from a real outgoing V24 event', {timeout: 75_000}, async () => {
  const fixture = process.env.EDUVERSE_SMOKE_PLACEMENT_PROVENANCE_FIXTURE;
  if (!fixture) throw new Error('Prepare the disposable signed placement provenance fixture first.');
  const {tokens} = JSON.parse(await readFile(fixture, 'ascii'));
  const slots = {reader: 'registrar', legacyOperator: 'reviewer', noAcademicManage: 'publisher',
    guardian: 'guardian', learnerMissingStudentRead: 'student'};
  function token(actor) {
    const raw = tokens?.[slots[actor]];
    if (typeof raw !== 'string' || !/^[-\w]+\.[-\w]+\.[-\w]+$/.test(raw)) throw new Error('Missing synthetic bearer for ' + actor);
    return raw;
  }
  const subjects = Object.keys(slots).map(actor => JSON.parse(Buffer.from(token(actor).split('.')[1], 'base64url')).sub);
  assert.equal(new Set(subjects).size, 5, 'different signer subjects');
  assert.ok(subjects.every(value => uuid.test(value)));
  const privateMarkers = [...subjects, learner, sibling, foreignLearner, laterYear, laterClass, 'Synthetic Private Learner',
    'QA-PP-', 'QA-OLD-INVOICE'];

  async function req(actor, path, expected, method = 'GET', payload, school = cedar) {
    const headers = new Headers();
    if (actor) headers.set('Authorization', 'Bearer ' + token(actor));
    if (payload) headers.set('Content-Type', 'application/json');
    const reply = await fetch(base + school + path, {
      method, headers, body: payload ? JSON.stringify(payload) : undefined, redirect: 'error', signal: AbortSignal.timeout(8_000),
    });
    const label = (actor ?? 'anonymous') + ' ' + method + ' ' + (path.endsWith('/placement-provenance') ? 'exact provenance' : path);
    assert.ok((Array.isArray(expected) ? expected : [expected]).includes(reply.status), label + ': unexpected status ' + reply.status);
    const text = await reply.text();
    if (path.endsWith('/placement-provenance')) {
      if (reply.status === 200) {
        assert.ok(!privateMarkers.some(value => text.includes(value)), label + ': includes private details');
        assert.ok(reply.headers.get('cache-control')?.split(',').some(value => value.trim().toLowerCase() === 'no-store'), label + ': cache');
      } else {
        // Framework errors may include the requested URL; never accept populated name or provenance.
        assert.ok(!subjects.some(value => text.includes(value)) && !text.includes('Synthetic Private Learner') &&
          !text.includes('placementRecordedAt'), label + ': private detail');
      }
    }
    return reply.status >= 400 ? null : JSON.parse(text);
  }
  const mode = (enabled, expectedRevision) => ({enabled, expectedRevision});
  for (const [school, path] of [[cedar, source], [willow, foreign]]) {
    assert.deepEqual((await req('reader', '/modules', 200, 'GET', undefined, school)).find(item => item.key === 'placement_provenance'),
      {key: 'placement_provenance', enabled: false, revision: 0});
    await req('reader', path, 403, 'GET', undefined, school);
    await req('reader', toggle, 200, 'PUT', mode(true, 0), school);
  }
  await req(null, source, 401);
  for (const role of ['legacyOperator', 'noAcademicManage', 'guardian', 'learnerMissingStudentRead']) await req(role, source, 403);
  await req('reader', source, 404, 'GET', undefined, willow);
  await req('reader', foreign, 404);
  await req('legacyOperator', foreign, 403, 'GET', undefined, willow);
  await req('reader', exact(sourceYear, siblingClass, learner), 404);
  await req('reader', exact(sourceYear, sourceClass, sibling), 404);
  await req('reader', exact(laterYear, sourceClass, learner), 404);
  await req('reader', later, 404);
  await req('reader', source, [403, 405], 'POST');

  function view(schoolToday, timezone, start, end, placedAt, promotedAt) {
    return {schoolToday, timezone, academicYearStartsOn: start, academicYearEndsOn: end, placementRecordedAt: placedAt,
      outgoingPromotionRecordedAt: promotedAt};
  }
  async function getLocal(path, timezone, school = cedar) {
    const before = Date.now();
    const record = await req('reader', path, 200, 'GET', undefined, school);
    assert.ok([localDate(before, timezone), localDate(Date.now(), timezone)].includes(record.schoolToday));
    return record;
  }
  const before = await getLocal(source, 'Asia/Kolkata');
  assert.deepEqual(before, view(before.schoolToday, 'Asia/Kolkata', '2024-01-01', '2024-12-31', before.placementRecordedAt, null));
  preciseMoment(before.placementRecordedAt, '2024-01-02T09:15:30.123456+05:30', '123456');
  assert.ok(before.schoolToday > before.academicYearEndsOn, 'historical evidence is not current enrollment');
  const willowBefore = await getLocal(foreign, 'Europe/London', willow);
  assert.deepEqual(willowBefore, view(willowBefore.schoolToday, 'Europe/London', '2024-09-01', '2025-07-31',
    willowBefore.placementRecordedAt, null));
  preciseMoment(willowBefore.placementRecordedAt, '2024-10-03T12:31:20.654321+01:00', '654321');

  // Independent legacy placement operator is denied the provenance itself but may
  // add a later existing placement. That alone must not invent an outgoing V24 event.
  const placement = '/academic-years/' + laterYear + '/students/' + learner + '/placement';
  const placed = await req('legacyOperator', placement, 200, 'PUT', {classId: laterClass});
  assert.deepEqual(placed, {studentId: learner, yearId: laterYear, classId: laterClass});
  assert.deepEqual(await getLocal(source, 'Asia/Kolkata'), before);
  const laterBefore = await getLocal(later, 'Asia/Kolkata');
  assert.deepEqual(laterBefore, view(before.schoolToday, 'Asia/Kolkata', '2025-01-01', '2025-12-31', laterBefore.placementRecordedAt, null));
  assert.ok(dateTime.test(laterBefore.placementRecordedAt) && Date.parse(laterBefore.placementRecordedAt) > Date.parse(before.placementRecordedAt));

  // Real V24 uses the exact same already-existing target; it appends only the outgoing event.
  const promotionPath = '/academic-years/' + sourceYear + '/students/' + learner + '/promotion';
  const target = {targetYearId: laterYear, targetClassId: laterClass};
  const promoted = await req('legacyOperator', promotionPath, 200, 'PUT', target);
  assert.deepEqual(promoted, {studentId: learner, sourceYearId: sourceYear, ...target, promotedAt: promoted.promotedAt});
  assert.ok(dateTime.test(promoted.promotedAt) && Date.parse(promoted.promotedAt) >= Date.parse(laterBefore.placementRecordedAt));
  assert.deepEqual(await req('legacyOperator', promotionPath, 200, 'PUT', target), promoted);
  const after = await getLocal(source, 'Asia/Kolkata');
  assert.deepEqual(after, {...before, outgoingPromotionRecordedAt: promoted.promotedAt});
  assert.deepEqual(await getLocal(later, 'Asia/Kolkata'), laterBefore);
  assert.deepEqual(await getLocal(foreign, 'Europe/London', willow), willowBefore);

  await req('reader', toggle, 200, 'PUT', mode(false, 1));
  await req('reader', source, 403);
  assert.deepEqual(await getLocal(foreign, 'Europe/London', willow), willowBefore);
  await req('reader', toggle, 200, 'PUT', mode(true, 2));
  const repeats = await Promise.all([getLocal(source, 'Asia/Kolkata'), getLocal(later, 'Asia/Kolkata')]);
  assert.deepEqual(repeats, [after, laterBefore]);
  await req('guardian', source, 403);
  await req('learnerMissingStudentRead', source, 403);
});
