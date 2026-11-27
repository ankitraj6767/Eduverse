import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';

const base = 'http://127.0.0.1:8080/api/v1/schools/';
const cedar = 'ab100000-0000-4000-8000-000000000001', willow = 'ab100000-0000-4000-8000-000000000002';
const id = (part, seq) => 'ad920000-0000-4000-800' + part + '-' + String(seq).padStart(12, '0');
const stem = (n = 1, term = id(3, n)) => '/academic-years/' + id(1, n) + '/terms/' + term;
const path = (n, source = 1, term) => stem(source, term) + '/students/' + id(7, n) + '/report-card/source-review';
const release = (n, v = 1, source = 1) => path(n, source) + '?version=' + v;
const own = stem() + '/my-report-card';
const child = n => own + '/children/' + id(7, n);
const result = (version, examSources, attendanceSources = 'NOT_VERSIONED') => ({version, examSources, attendanceSources});
const uuid = /^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/;

test('signed source review observes only exact pinned released references without changing family cards or PDF delivery', {timeout: 75_000}, async () => {
  const fixture = process.env.EDUVERSE_SMOKE_REPORT_CARD_SOURCE_REVIEW_FIXTURE;
  if (!fixture) throw new Error('Prepare the disposable signed report source review fixture first.');
  const {tokens} = JSON.parse(await readFile(fixture, 'ascii'));
  const slots = {operator: 'registrar', reviewer: 'reviewer', noExamPublish: 'publisher', guardian: 'guardian', learner: 'student'};
  function token(actor) {
    const raw = tokens?.[slots[actor]];
    if (typeof raw !== 'string' || !/^[-\w]+\.[-\w]+\.[-\w]+$/.test(raw)) throw new Error('Missing synthetic bearer for ' + actor);
    return raw;
  }
  const subjects = Object.keys(slots).map(actor => JSON.parse(Buffer.from(token(actor).split('.')[1], 'base64url')).sub);
  assert.equal(new Set(subjects).size, 5, 'different signer subjects');
  assert.ok(subjects.every(value => uuid.test(value)));
  const markers = [...subjects, id(7, 1), id(5, 1), id(5, 99), id(8, 1), 'Synthetic Pinned Learner', 'QA Private',
    'Frozen report marker', 'Unreleased synthetic snapshot', 'points', 'recordedDays', 'markVersion'];

  async function req(actor, route, expected, {method = 'GET', payload, school = cedar, pdf = false} = {}) {
    const headers = new Headers();
    if (actor) headers.set('Authorization', 'Bearer ' + token(actor));
    if (payload) headers.set('Content-Type', 'application/json');
    const reply = await fetch(base + school + route, {
      method, headers, body: payload ? JSON.stringify(payload) : undefined, redirect: 'error', signal: AbortSignal.timeout(8_000),
    });
    const label = (actor ?? 'anonymous') + ' ' + method + ' ' + (route.includes('source-review') ? 'exact source review' : 'existing projection');
    assert.ok((Array.isArray(expected) ? expected : [expected]).includes(reply.status), label + ': unexpected status ' + reply.status);
    if (reply.status >= 400) return null;
    if (route.includes('source-review') || pdf) {
      assert.ok(reply.headers.get('cache-control')?.split(',').some(value => value.trim().toLowerCase() === 'no-store'), label + ': cache');
    }
    if (pdf) {
      assert.equal(reply.headers.get('content-type'), 'application/pdf');
      assert.match(reply.headers.get('content-disposition'), /Eduverse-Report-Card\.pdf/);
      assert.equal(reply.headers.get('x-content-type-options'), 'nosniff');
      const bytes = Buffer.from(await reply.arrayBuffer());
      assert.ok(bytes.length > 500 && bytes.length < 2_000_000);
      assert.equal(bytes.subarray(0, 5).toString('ascii'), '%PDF-');
      const extracted = spawnSync('pdftotext', ['-layout', '-', '-'], {input: bytes, encoding: 'utf8', timeout: 5000, maxBuffer: 128 * 1024});
      assert.equal(extracted.status, 0, 'local pdftotext and disposable report font setup required');
      const text = extracted.stdout.normalize('NFKC').replace(/\s+/g, ' ').trim();
      assert.ok(text.includes('Frozen report marker') && text.includes('QA Private Exam'));
      assert.ok(!text.includes('Unreleased synthetic snapshot'));
      return text; // compare rendered content, not volatile generated PDF metadata
    }
    const text = await reply.text();
    if (route.includes('source-review')) {
      assert.ok(!markers.some(value => text.includes(value)), label + ': private content');
    }
    return JSON.parse(text);
  }
  const check = (actor, n, v = 1, school = cedar, source = 1) => req(actor, release(n, v, source), 200, {school});
  const pdfPath = (who, n, version) => (who === 'guardian' ? child(n) : own) + '/pdf?version=' + version;
  const delivery = (who, n, version, expected = 200) => req(who, pdfPath(who, n, version), expected, {pdf: true});
  const toggle = (module, enabled, expectedRevision) =>
    req('operator', '/modules/' + module, 200, {method: 'PUT', payload: {enabled, expectedRevision}});

  // First establish old pinned cards still reach the exact learner and linked guardian.
  const ownBefore = await req('learner', own, 200), childBefore = await req('guardian', child(1), 200);
  assert.deepEqual(ownBefore, childBefore);
  assert.equal(childBefore.version, 1);
  assert.equal(childBefore.teacherRemarks, 'Frozen report marker');
  assert.deepEqual(childBefore.attendance, [{status: 'PRESENT', recordedDays: 1}]); // live attendance fixture is LATE
  const oldPin = {examTitle: 'QA Private Exam', subjectLabel: 'QA Private Subject', status: 'SCORED', points: 64, maximumPoints: 100};
  const frozenPin = (card) => {
    assert.equal(card.exams.length, 1);
    for (const [field, expected] of Object.entries(oldPin)) assert.equal(card.exams[0][field], expected);
    assert.ok(!Object.hasOwn(card.exams[0], 'markVersion'));
  };
  frozenPin(childBefore);
  const newerBefore = await req('guardian', child(2), 200);
  assert.equal(newerBefore.version, 2);
  frozenPin(newerBefore); // newer exam mark 91 was not substituted for the captured 64
  const priorPDF = await delivery('guardian', 1, 1);
  assert.equal(await delivery('learner', 1, 1), priorPDF);
  const newerPDF = await delivery('guardian', 2, 2);

  await req(null, release(1), 401);
  for (const actor of ['operator', 'guardian', 'learner']) await req(actor, release(1), 403);
  for (const suffix of ['', '?version=bogus', '?version=0', '?version=9007199254740992']) {
    await req('reviewer', path(1) + suffix, 400);
  }
  await req('reviewer', release(1), [403, 405], {method: 'POST'});
  await req('reviewer', release(1, 2), 404); // newer report draft is private
  await req('reviewer', release(2, 1), 404); // historical report version is not the current release
  await req('reviewer', release(8), 404); // no released pointer
  await req('reviewer', path(1, 1, id(3, 3)) + '?version=1', 404);
  await req('reviewer', release(1), 404, {school: willow});
  await req('reviewer', release(7, 1, 2), 404);

  assert.deepEqual(await check('reviewer', 1), result(1, 'CAPTURED_REFERENCES_DELIVERABLE'));
  assert.deepEqual(await check('reviewer', 2, 2), result(2, 'NEWER_RELEASED_REFERENCE'));
  assert.deepEqual(await check('reviewer', 3), result(1, 'WITHDRAWN_REFERENCE')); // explicit withdrawal beats missing valid pin
  assert.deepEqual(await check('reviewer', 4), result(1, 'NO_CAPTURED_REFERENCES'));
  assert.deepEqual(await check('reviewer', 5), result(1, 'NOT_INCLUDED', 'NOT_INCLUDED'));
  assert.deepEqual(await check('reviewer', 6), result(1, 'UNAVAILABLE'));
  assert.deepEqual(await check('reviewer', 7, 1, willow, 2), result(1, 'NOT_INCLUDED', 'NOT_INCLUDED'));
  assert.deepEqual(await check('noExamPublish', 1), result(1, 'UNAVAILABLE'));
  assert.deepEqual(await check('noExamPublish', 4), result(1, 'UNAVAILABLE'));
  assert.deepEqual(await check('noExamPublish', 5), result(1, 'NOT_INCLUDED', 'NOT_INCLUDED'));

  // Source review does not bypass existing withdrawal, publication or ownership constraints.
  await req('guardian', child(3), 404);
  await delivery('guardian', 3, 1, 404);
  await delivery('guardian', 2, 1, 404);
  await delivery('reviewer', 1, 1, 404);
  await req('learner', child(2), 404);
  await req('guardian', child(1), 404, {school: willow});

  await toggle('exams', false, 0);
  assert.deepEqual(await check('reviewer', 1), result(1, 'UNAVAILABLE'));
  assert.deepEqual(await check('reviewer', 3), result(1, 'UNAVAILABLE'));
  assert.deepEqual(await check('reviewer', 5), result(1, 'NOT_INCLUDED', 'NOT_INCLUDED'));
  await req('guardian', child(1), 404);
  await toggle('exams', true, 1);
  assert.deepEqual(await check('reviewer', 2, 2), result(2, 'NEWER_RELEASED_REFERENCE'));
  await toggle('attendance', false, 0);
  assert.deepEqual(await check('reviewer', 1), result(1, 'CAPTURED_REFERENCES_DELIVERABLE')); // attendance remains a section marker
  assert.deepEqual(await check('reviewer', 5), result(1, 'NOT_INCLUDED', 'NOT_INCLUDED'));
  await req('guardian', child(1), 404);
  await toggle('attendance', true, 1);

  assert.deepEqual(await req('guardian', child(1), 200), childBefore);
  assert.deepEqual(await req('learner', own, 200), ownBefore);
  assert.deepEqual(await req('guardian', child(2), 200), newerBefore);
  assert.equal(await delivery('guardian', 1, 1), priorPDF);
  assert.equal(await delivery('guardian', 2, 2), newerPDF);
  await delivery('guardian', 3, 1, 404);
});
