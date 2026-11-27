import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';

const base = 'http://127.0.0.1:8080/api/v1/schools/';
const cedar = 'ab100000-0000-4000-8000-000000000001';
const willow = 'ab100000-0000-4000-8000-000000000002';
const catalogId = (part, seq) => 'ad820000-0000-4000-800' + part + '-' + String(seq).padStart(12, '0');
const tuple = (seq) => [1, 2, 3, 4].map(part => catalogId(part, seq));
const feature = '/curriculum-objectives';
const cap = feature + '/capabilities', toggle = '/modules/curriculum_objectives';
const route = ([year, term, cls, subject]) =>
  '/academic-years/' + year + '/terms/' + term + '/classes/' + cls + '/subjects/' + subject + feature;
const exact = route(tuple(1)), otherCedar = route(tuple(2)), exactWillow = route(tuple(3));
const draft = exact + '/draft', published = exact + '/published', publish = exact + '/publish', withdraw = exact + '/withdraw';
const firstRaw = ['  Model a cafe\u0301 inventory  ', 'Compare unit rates'];
const firstBody = ['Model a café inventory', 'Compare unit rates'];
const nextBody = ['Compare weighted averages', 'Explain the chosen units'];
const flags = (canRead, canDraft, canPublish) => ({canRead, canDraft, canPublish});
const mode = (enabled, expectedRevision) => ({enabled, expectedRevision});
const edit = (expectedRevision, objectives) => ({expectedRevision, objectives});
const visibility = (expectedRevision, snapshotId) => ({expectedRevision, snapshotId});
const receipt = (snapshotId, revision) => ({snapshotId, revision});
const uuid = /^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/;

test('signed exact curriculum keeps prior publication immutable during draft races and withdraws without substitution', {timeout: 75_000}, async () => {
  const fixture = process.env.EDUVERSE_SMOKE_CURRICULUM_OBJECTIVES_FIXTURE;
  if (!fixture) throw new Error('Prepare the disposable signed curriculum objectives fixture first.');
  const {tokens} = JSON.parse(await readFile(fixture, 'ascii'));
  const slots = {operator: 'registrar', author: 'reviewer', publisher: 'publisher', reader: 'guardian', academicOnly: 'student'};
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
    const label = (actor ?? 'anonymous') + ' ' + method + ' ' + path;
    assert.ok((Array.isArray(expected) ? expected : [expected]).includes(reply.status), label + ': unexpected status ' + reply.status);
    if (reply.status >= 400) {
      const denied = await reply.text();
      assert.ok(!subjects.some(subject => denied.includes(subject)) &&
        ![...firstBody, ...nextBody].some(text => denied.includes(text)), label + ': private detail');
      return {status: reply.status};
    }
    if (path.includes(feature)) {
      assert.ok(reply.headers.get('cache-control')?.split(',').some(value => value.trim().toLowerCase() === 'no-store'), label + ': cache');
    }
    return {status: reply.status, row: await reply.json()};
  }
  const json = async (...args) => (await req(...args)).row;
  for (const school of [cedar, willow]) {
    assert.deepEqual((await json('operator', '/modules', 200, 'GET', undefined, school)).find(item => item.key === 'curriculum_objectives'),
      {key: 'curriculum_objectives', enabled: false, revision: 0});
    await req('author', cap, 403, 'GET', undefined, school);
    await req('author', toggle, 403, 'PUT', mode(true, 0), school);
    await req('operator', toggle, 200, 'PUT', mode(true, 0), school);
    await req('operator', cap, 403, 'GET', undefined, school);
  }
  await req(null, cap, 401);
  await req('academicOnly', cap, 403);
  assert.deepEqual(await json('reader', cap, 200), flags(true, false, false));
  assert.deepEqual(await json('author', cap, 200), flags(false, true, true));
  assert.deepEqual(await json('publisher', cap, 200), flags(false, false, true));

  const context = {academicYearLabel: 'QA Curriculum Year', termLabel: 'QA Curriculum Term', classLabel: 'QA Cedar Class',
    section: 'A', subjectCode: 'QA-RATES', subjectLabel: 'QA Rates'};
  for (const role of ['reader', 'author', 'publisher']) assert.deepEqual(await json(role, exact + '/context', 200), context);
  assert.deepEqual(await json('reader', otherCedar + '/context', 200), {academicYearLabel: 'QA Other Cedar Year',
    termLabel: 'QA Other Cedar Term', classLabel: 'QA Other Cedar Class', section: 'B', subjectCode: 'QA-OTHER',
    subjectLabel: 'QA Other Cedar Subject'});
  assert.deepEqual(await json('reader', exactWillow + '/context', 200, 'GET', undefined, willow),
    {academicYearLabel: 'QA Other School Year', termLabel: 'QA Other School Term', classLabel: 'QA Willow Class',
      section: 'C', subjectCode: 'QA-SERIES', subjectLabel: 'QA Other School Subject'});
  await req('academicOnly', exact + '/context', 403);
  await req('reader', exact + '/context', 404, 'GET', undefined, willow);
  await req('reader', exactWillow + '/context', 404);
  for (let index = 0; index < 4; index++) {
    const wrongPart = route(tuple(1).map((value, at) => index === at ? tuple(2)[at] : value));
    await req('reader', wrongPart + '/context', 404);
    await req('author', wrongPart + '/draft', 404, 'PUT', edit(0, firstBody));
  }
  await req('author', draft, 404);
  await req('reader', published, 404);
  await req('reader', draft, 403);
  await req('reader', draft, 403, 'PUT', edit(0, firstBody));
  await req('publisher', draft, 403, 'PUT', edit(0, firstBody));
  await req('author', draft, 404, 'PUT', edit(0, firstBody), willow);
  await req('author', draft, 400, 'PUT', {...edit(0, firstBody), names: ['No records']});
  for (const invalid of [[], ['Café goals', ' Cafe\u0301 goals '], ['two\nlines'], ['One <em>markup</em> tag'], ['Read https://example.invalid']]) {
    await req('author', draft, 400, 'PUT', edit(0, invalid));
  }
  await req('author', draft, 404);

  const initial = await json('author', draft, 200, 'PUT', edit(0, firstRaw));
  assert.match(initial.snapshotId, uuid);
  assert.deepEqual(initial, receipt(initial.snapshotId, 1));
  const draftView = (snapshotId, revision, objectives, publishedId, canPublish, canWithdraw) =>
    ({snapshotId, revision, objectives, publishedId, canPublish, canWithdraw});
  assert.deepEqual(await json('author', draft, 200), draftView(initial.snapshotId, 1, firstBody, null, false, false));
  assert.deepEqual(await json('publisher', draft, 200), draftView(initial.snapshotId, 1, firstBody, null, true, false));
  await req('reader', published, 404);
  await req('publisher', published, 403);
  await req('author', publish, 409, 'POST', visibility(1, initial.snapshotId));
  await req('reader', publish, 403, 'POST', visibility(1, initial.snapshotId));
  await req('publisher', publish, 409, 'POST', visibility(1, catalogId(4, 3)));
  await req('publisher', publish, 409, 'POST', visibility(2, initial.snapshotId));

  async function compete(actor, path, method, body, stableRead) {
    let release;
    const barrier = new Promise(resolve => {release = resolve;});
    const contenders = [0, 1].map(() => barrier.then(() => req(actor, path, [200, 409], method, body)));
    const observer = stableRead === undefined ? Promise.resolve() : barrier.then(stableRead);
    release();
    const [updates] = await Promise.all([Promise.all(contenders), observer]);
    assert.deepEqual(updates.map(update => update.status).sort(), [200, 409], 'one pointer mutation and one conflict');
    return updates.find(update => update.status === 200).row;
  }
  assert.deepEqual(await compete('publisher', publish, 'POST', visibility(1, initial.snapshotId)), receipt(initial.snapshotId, 2));
  const released = {snapshotId: initial.snapshotId, objectives: firstBody};
  const stableRead = async () => assert.deepEqual(await json('reader', published, 200), released);
  await stableRead();
  await req('reader', exactWillow + '/published', 404, 'GET', undefined, willow);

  const second = await compete('author', draft, 'PUT', edit(2, nextBody), stableRead);
  assert.match(second.snapshotId, uuid);
  assert.notEqual(second.snapshotId, initial.snapshotId);
  assert.deepEqual(second, receipt(second.snapshotId, 3));
  await stableRead();
  const unpublished = draftView(second.snapshotId, 3, nextBody, initial.snapshotId, true, true);
  assert.deepEqual(await json('publisher', draft, 200), unpublished);
  assert.deepEqual(await json('author', draft, 200), {...unpublished, canPublish: false});
  await req('reader', draft, 403);
  await req('publisher', publish, 409, 'POST', visibility(3, initial.snapshotId));
  await req('publisher', withdraw, 409, 'POST', visibility(3, second.snapshotId));
  await req('publisher', withdraw, 409, 'POST', visibility(2, initial.snapshotId));
  await req('reader', published, 404, 'GET', undefined, willow);
  await req('publisher', exactWillow + '/publish', 404, 'POST', visibility(3, second.snapshotId), willow);

  await req('operator', toggle, 200, 'PUT', mode(false, 1));
  await req('author', draft, 403);
  await req('reader', published, 403);
  await req('publisher', withdraw, 403, 'POST', visibility(3, initial.snapshotId));
  await req('operator', toggle, 200, 'PUT', mode(true, 2));
  assert.deepEqual(await json('publisher', draft, 200), unpublished);
  await stableRead();

  assert.deepEqual(await compete('publisher', withdraw, 'POST', visibility(3, initial.snapshotId)), receipt(initial.snapshotId, 4));
  await req('reader', published, 404);
  await req(null, published, 401);
  await req('academicOnly', published, 403);
  await req('reader', published + '/' + initial.snapshotId, [403, 404]);
  await req('reader', exact, [403, 404]);
  assert.deepEqual(await json('publisher', draft, 200), draftView(second.snapshotId, 4, nextBody, null, true, false));
  await req('reader', exactWillow + '/published', 404, 'GET', undefined, willow);
});
