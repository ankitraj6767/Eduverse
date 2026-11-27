import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';

const base = 'http://127.0.0.1:8080/api/v1/schools/';
const cedar = 'ab100000-0000-4000-8000-000000000001', willow = 'ab100000-0000-4000-8000-000000000002';
const id = (part, seq) => 'ad910000-0000-4000-800' + part + '-' + String(seq).padStart(12, '0');
const [year, later, foreignYear] = [1, 2, 3].map(n => id(1, n));
const catalog = (id, code, label) => ({id, code, label});
const rates = catalog(id(4, 1), 'QA-RATES', 'QA Rates'), patterns = catalog(id(4, 2), 'QA-PATTERNS', 'QA Patterns');
const other = catalog(id(4, 4), 'QA-OTHER', 'QA Other Year Subject'), foreign = catalog(id(4, 5), 'QA-FOREIGN', 'QA Willow Subject');
const root = (year) => '/academic-years/' + year + '/subject-groups';
const code = 'RATES-SET', route = root(year) + '/' + code, remoteRoute = root(foreignYear) + '/' + code;
const toggle = '/modules/subject_groups';
const request = (expectedRevision, label, rows) => ({expectedRevision, label, subjectIds: rows.map(row => row.id)});
const head = (label, state, revision) => ({code, label, state, revision});
const detail = (header, subjects) => ({...header, subjects});
const groupLabel = 'QA Café Group';
const mode = (enabled, expectedRevision) => ({enabled, expectedRevision});
const uuid = /^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/;

test('signed subject group scope and retired order stay exact without mutating curriculum, timetable or learners', {timeout: 75_000}, async () => {
  const fixture = process.env.EDUVERSE_SMOKE_SUBJECT_GROUPS_FIXTURE;
  if (!fixture) throw new Error('Prepare the disposable signed subject group fixture first.');
  const {tokens} = JSON.parse(await readFile(fixture, 'ascii'));
  const slots = {operator: 'registrar', manager: 'reviewer', reader: 'publisher', noAcademicManage: 'guardian', noAcademicRead: 'student'};
  function token(actor) {
    const raw = tokens?.[slots[actor]];
    if (typeof raw !== 'string' || !/^[-\w]+\.[-\w]+\.[-\w]+$/.test(raw)) throw new Error('Missing synthetic bearer for ' + actor);
    return raw;
  }
  const subjects = Object.keys(slots).map(actor => JSON.parse(Buffer.from(token(actor).split('.')[1], 'base64url')).sub);
  assert.equal(new Set(subjects).size, 5, 'different signer subjects');
  assert.ok(subjects.every(value => uuid.test(value)));
  const privateMarkers = [...subjects, id(6, 1), id(2, 1), id(3, 1), id(5, 1), 'Synthetic Private Learner',
    'QA Private Class', 'QA Private Term', 'QA Private Room'];

  async function req(actor, path, expected, {method = 'GET', payload, school = cedar, wire} = {}) {
    const headers = new Headers();
    if (actor) headers.set('Authorization', 'Bearer ' + token(actor));
    if (payload || wire !== undefined) headers.set('Content-Type', 'application/json');
    const reply = await fetch(base + school + path, {
      method, headers, body: wire ?? (payload ? JSON.stringify(payload) : undefined), redirect: 'error', signal: AbortSignal.timeout(8_000),
    });
    const label = (actor ?? 'anonymous') + ' ' + method + ' ' + path.split('?')[0];
    assert.ok((Array.isArray(expected) ? expected : [expected]).includes(reply.status), label + ': unexpected status ' + reply.status);
    const text = await reply.text();
    if (path.includes('/subject-groups')) {
      assert.ok(!privateMarkers.some(value => text.includes(value)), label + ': unexpected private field');
      if (reply.status < 400) {
        assert.ok(reply.headers.get('cache-control')?.split(',').some(value => value.trim().toLowerCase() === 'no-store'), label + ': cache');
      } else {
        for (const row of [rates, patterns, other, foreign]) {
          assert.ok(!text.includes(row.id) && !text.includes(row.label), label + ': discloses mismatch subject');
        }
      }
    }
    return {status: reply.status, row: reply.status < 400 ? JSON.parse(text) : null};
  }
  const json = async (...args) => (await req(...args)).row;
  const put = (actor, path, expected, payload, school = cedar) => req(actor, path, expected, {method: 'PUT', payload, school});
  const retire = (actor, path, expected, revision, school = cedar) =>
    req(actor, path + '/retire', expected, {method: 'POST', payload: {expectedRevision: revision}, school});
  for (const [school, exactYear] of [[cedar, year], [willow, foreignYear]]) {
    assert.deepEqual((await json('operator', '/modules', 200, {school})).find(item => item.key === 'subject_groups'),
      {key: 'subject_groups', enabled: false, revision: 0});
    await req('manager', root(exactYear), 403, {school});
    await req('manager', toggle, 403, {method: 'PUT', payload: mode(true, 0), school});
    await req('operator', toggle, 200, {method: 'PUT', payload: mode(true, 0), school});
  }
  await req(null, root(year), 401);
  for (const actor of ['operator', 'noAcademicRead']) {
    await req(actor, root(year), 403);
    await put(actor, route, 403, request(0, groupLabel, [patterns, rates]));
  }
  assert.deepEqual(await json('reader', root(year), 200), []);
  assert.deepEqual(await json('noAcademicManage', root(year), 200), []);
  assert.deepEqual(await json('reader', root(later), 200), []);
  assert.deepEqual(await json('reader', root(foreignYear), 200, {school: willow}), []);
  await req('reader', root(foreignYear), 404);
  await req('reader', root(year), 404, {school: willow});
  await req('reader', root(id(1, 99)), 404);
  await req('reader', root(year) + '?after=lowercase', 400);
  await req('reader', root(year) + '/lowercase', 400);
  await req('reader', route, 404);
  for (const actor of ['reader', 'noAcademicManage']) {
    await put(actor, route, 403, request(0, groupLabel, [patterns, rates]));
    await retire(actor, route, 403, 1);
  }
  await retire('manager', route, 404, 1);
  await put('manager', route, 409, request(1, groupLabel, [other]));
  for (const row of [other, foreign, {id: id(4, 99)}]) await put('manager', route, 404, request(0, groupLabel, [row]));
  await put('manager', route, 404, request(0, groupLabel, [patterns, rates]), willow);
  for (const body of [
    request(0, 'https://example.invalid', [rates]), request(0, groupLabel, [rates, rates]),
    request(0, groupLabel, []), {expectedRevision: '0', label: groupLabel, subjectIds: [rates.id]},
    {...request(0, groupLabel, [rates]), learnerId: id(6, 1)},
  ]) await put('manager', route, 400, body);

  async function compete(factory, statuses) {
    let release;
    const barrier = new Promise(resolve => {release = resolve;});
    const group = [0, 1].map(() => barrier.then(factory));
    release();
    const responses = await Promise.all(group);
    assert.deepEqual(responses.map(item => item.status).sort(), statuses);
    return responses.find(item => item.status !== 409).row;
  }
  const first = await compete(() => put('manager', route, [201, 409], request(0, '  QA Cafe\u0301 Group  ', [patterns, rates])), [201, 409]);
  assert.deepEqual(first, head(groupLabel, 'ACTIVE', 1));
  assert.deepEqual(await json('reader', root(year), 200), [first]);
  assert.deepEqual(await json('reader', route, 200), detail(first, [patterns, rates]));
  assert.deepEqual((await put('manager', route, 200, request(1, 'QA Cafe\u0301 Group', [patterns, rates]))).row, first);
  await put('manager', route, 409, request(0, groupLabel, [other]));
  await put('manager', route, 404, request(1, groupLabel, [other]));
  await put('manager', route, 404, request(1, groupLabel, [foreign]));
  assert.deepEqual(await json('reader', route, 200), detail(first, [patterns, rates]));

  const second = await compete(() => put('manager', route, [200, 409], request(1, groupLabel, [rates, patterns])), [200, 409]);
  assert.deepEqual(second, head(groupLabel, 'ACTIVE', 2));
  assert.deepEqual(await json('reader', route, 200), detail(second, [rates, patterns]));
  assert.deepEqual((await put('manager', route, 200, request(2, groupLabel, [rates, patterns]))).row, second);
  await put('manager', route, 409, request(1, groupLabel, [rates, patterns]));
  await retire('manager', route, 409, 1);
  const duplicate = '{"expectedRevision":1,"expectedRevision":2}';
  await req('manager', route + '/retire', 400, {method: 'POST', wire: duplicate});

  const final = await compete(() => retire('manager', route, [200, 409], 2), [200, 409]);
  assert.deepEqual(final, head(groupLabel, 'RETIRED', 3));
  const frozen = detail(final, [rates, patterns]);
  assert.deepEqual(await json('reader', route, 200), frozen);
  assert.deepEqual(await json('reader', root(year) + '?after=RATES&limit=1', 200), [final]);
  assert.deepEqual(await json('reader', root(year) + '?after=' + code + '&limit=1', 200), []);
  assert.deepEqual(await json('reader', root(later), 200), []);
  await req('reader', root(later) + '/' + code, 404);
  await retire('manager', route, 409, 3);
  await put('manager', route, 409, request(0, groupLabel, [patterns, rates]));
  await put('manager', route, 409, request(3, groupLabel, [other]));
  await req('reader', route + '/versions/1', [403, 404]);

  const remote = (await put('manager', remoteRoute, 201, request(0, 'QA Willow Group', [foreign]), willow)).row;
  assert.deepEqual(remote, head('QA Willow Group', 'ACTIVE', 1));
  assert.deepEqual(await json('reader', remoteRoute, 200, {school: willow}), detail(remote, [foreign]));
  assert.deepEqual(await json('reader', route, 200), frozen);
  await req('operator', toggle, 200, {method: 'PUT', payload: mode(false, 1)});
  await req('reader', route, 403);
  await put('manager', route, 403, request(3, groupLabel, [rates, patterns]));
  assert.deepEqual(await json('reader', remoteRoute, 200, {school: willow}), detail(remote, [foreign]));
  await req('operator', toggle, 200, {method: 'PUT', payload: mode(true, 2)});
  assert.deepEqual(await json('reader', route, 200), frozen);
  assert.deepEqual(await json('reader', root(year), 200), [final]);
});
