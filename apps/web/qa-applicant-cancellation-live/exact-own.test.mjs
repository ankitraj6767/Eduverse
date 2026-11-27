import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';

const api = 'http://127.0.0.1:8080/api/v1';
const cedar = 'ab100000-0000-4000-8000-000000000001', willow = 'ab100000-0000-4000-8000-000000000002';
const id = (prefix, n) => 'ad950000-0000-4000-800' + prefix + '-' + String(n).padStart(12, '0');
const form = (key, slug = 'cedar-school') => '/public/schools/' + slug + '/admission-forms/' + key;
const legacy = (key, slug) => form(key, slug) + '/my-application';
const cancel = (key, slug) => legacy(key, slug) + '/cancellation';
const staff = (n, school = cedar) => '/schools/' + school + '/admission-cases/' + id(3, n);
const toggle = school => '/schools/' + school + '/modules/applicant_cancellation';
const route = cancel('closed-application'), race = cancel('race-application');
const revision = expectedRevision => ({expectedRevision});
const context = (outcome, revision, canCancel) => ({outcome, revision, canCancel});
const uuid = /^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/;

test('signed original applicant cancels one configured terminal edge without altering submission or custody', {timeout: 75_000}, async (t) => {
  const fixture = process.env.EDUVERSE_SMOKE_APPLICANT_CANCELLATION_FIXTURE;
  if (!fixture) throw new Error('Prepare the disposable signed applicant cancellation fixture first.');
  const {tokens} = JSON.parse(await readFile(fixture, 'ascii'));
  const slots = {staff: 'registrar', unverifiedOwner: 'reviewer', otherTenantOwner: 'publisher',
    owner: 'guardian', otherApplicant: 'student'};
  function token(actor) {
    const raw = tokens?.[slots[actor]];
    if (typeof raw !== 'string' || !/^[-\w]+\.[-\w]+\.[-\w]+$/.test(raw)) throw new Error('Missing synthetic bearer for ' + actor);
    return raw;
  }
  const claims = Object.keys(slots).map(actor => JSON.parse(Buffer.from(token(actor).split('.')[1], 'base64url')));
  const subjects = claims.map(claim => claim.sub);
  assert.equal(new Set(subjects).size, 5, 'different signer subjects');
  assert.ok(subjects.every(value => uuid.test(value)));
  assert.deepEqual(claims.map(claim => claim.email_verified), [true, false, true, true, true], 'verified and unverified disposable actors');
  assert.ok(claims.every(claim => typeof claim.email === 'string' && claim.email.endsWith('@example.test')));
  const privateMarkers = [...subjects, ...[1, 2, 3, 4, 5, 6, 7].map(n => id(3, n)), id(2, 1), id(4, 1),
    'qa-cancel-fixture', 'qa-inert-version', 'QA-REF-APPLICANT', 'Synthetic Private Applicant', 'Morning', 'QA Private',
    'pipelineId', 'stageKey', 'applicantSubject', 'formId', 'objectKey', 'reason'];
  async function req(actor, path, expected, {method = 'GET', body, raw} = {}) {
    const headers = new Headers();
    if (actor) headers.set('Authorization', 'Bearer ' + token(actor));
    if (body || raw !== undefined) headers.set('Content-Type', 'application/json');
    const response = await fetch(api + path, {
      method, headers, body: raw ?? (body ? JSON.stringify(body) : undefined), redirect: 'error', signal: AbortSignal.timeout(8_000),
    });
    const label = (actor ?? 'anonymous') + ' ' + method + ' ' + (path.endsWith('/cancellation') ? 'exact cancellation' : 'existing route');
    assert.ok((Array.isArray(expected) ? expected : [expected]).includes(response.status), label + ': unexpected status ' + response.status);
    const text = await response.text();
    if (path.endsWith('/cancellation')) {
      assert.ok(!privateMarkers.some(value => text.includes(value)), label + ': private workflow or applicant detail leaked');
      if (response.status === 200) assert.ok(response.headers.get('cache-control')?.split(',')
        .some(value => value.trim().toLowerCase() === 'no-store'), label + ': cache');
    }
    return {status: response.status, data: response.status < 400 && text ? JSON.parse(text) : null};
  }
  const get = async (...args) => (await req(...args)).data;
  const put = (actor, path, expected, rev) => req(actor, path, expected, {method: 'PUT', body: revision(rev)});
  const move = (n, expected, rev = 0) => req('staff', staff(n) + '/moves', expected,
    {method: 'POST', body: {targetStage: 'declined', expectedRevision: rev}});
  const module = (school, enabled, expectedRevision) => req('staff', toggle(school), 200,
    {method: 'PUT', body: {enabled, expectedRevision}});

  await req(null, route, 401);
  await put(null, route, 401, 0);
  await req(null, form('closed-application'), 404); // existing form is closed
  await req('owner', form('closed-application') + '/applications', 404, {
    method: 'POST', body: {applicantName: 'Synthetic Closed Form Control', answers: {slot: 'Morning'}},
  });
  const receipt = await get('owner', legacy('closed-application'), 200);
  assert.deepEqual(Object.keys(receipt).sort(), ['outcome', 'reference', 'submittedAt']);
  assert.equal(receipt.outcome, 'OPEN');
  assert.equal(receipt.reference, 'QA-REF-APPLICANT-1');
  await req('owner', route, 403);
  await put('owner', route, 403, 0);
  await req('unverifiedOwner', cancel('unverified-application'), 403);
  await put('unverifiedOwner', cancel('unverified-application'), 403, 0);
  // Identity exists and owns a historical submission, but current email is not verified.
  assert.equal((await get('unverifiedOwner', legacy('unverified-application'), 200)).outcome, 'OPEN');
  for (const school of [cedar, willow]) {
    const modules = await get('staff', '/schools/' + school + '/modules', 200);
    assert.deepEqual(modules.find(m => m.key === 'applicant_cancellation'), {key: 'applicant_cancellation', revision: 0, enabled: false});
    await module(school, true, 0);
  }

  for (const actor of ['staff', 'otherApplicant', 'otherTenantOwner']) {
    await req(actor, route, 404);
    await put(actor, route, 404, 0);
  }
  const willowRoute = cancel('closed-application', 'willow-school');
  const willowBefore = await get('otherTenantOwner', willowRoute, 200);
  assert.deepEqual(willowBefore, context('OPEN', 0, true));
  await req('owner', willowRoute, 404);
  await put('owner', willowRoute, 404, 0);
  await req('owner', cancel('not-our-form'), 404);
  await req('unverifiedOwner', cancel('unverified-application'), 403);
  await put('unverifiedOwner', cancel('unverified-application'), 403, 0);
  for (const [key, outcome, rev] of [['ambiguous-application', 'OPEN', 1], ['blocked-application', 'OPEN', 1],
    ['terminal-application', 'REJECTED', 1]]) {
    assert.deepEqual(await get('owner', cancel(key), 200), context(outcome, rev, false));
    await put('owner', cancel(key), 409, rev);
  }
  assert.deepEqual(await get('owner', route, 200), context('OPEN', 0, true));
  await put('owner', route, 409, 1);
  for (const raw of ['{"expectedRevision":"0"}', '{"expectedRevision":0.0}', '{"expectedRevision":-1}',
    '{"expectedRevision":0,"expectedRevision":0}', '{"expectedRevision":1,"expectedRevision":0}', '{}',
    '{"expectedRevision":0,"reason":"Not accepted"}', '{"expectedRevision":0} {}']) {
    await req('owner', route, 400, {method: 'PUT', raw});
  }
  assert.deepEqual(await get('owner', route, 200), context('OPEN', 0, true));

  async function overlap(first, second) {
    let release;
    const barrier = new Promise(resolve => {release = resolve;});
    const running = [first, second].map(action => barrier.then(action));
    release();
    const outcomes = await Promise.all(running);
    assert.deepEqual(outcomes.map(item => item.status).sort(), [200, 409], 'one accepted exact revision and one conflict');
    return outcomes;
  }
  const main = await overlap(() => put('owner', route, [200, 409], 0), () => put('owner', route, [200, 409], 0));
  assert.deepEqual(main.find(item => item.status === 200).data, {outcome: 'WITHDRAWN', revision: 1});
  assert.deepEqual(await get('owner', route, 200), context('WITHDRAWN', 1, false));
  assert.deepEqual(await get('owner', legacy('closed-application'), 200), {...receipt, outcome: 'WITHDRAWN'});
  await put('owner', route, 409, 0);
  await put('owner', route, 409, 1);
  await move(1, 409);
  await move(1, 422, 1);
  await req('staff', staff(1) + '/enrollment', 422, {method: 'PUT', body: {...revision(1), studentNumber: 'QA-NOT-ENROLLED'}});
  await req('staff', staff(1) + '/enrollment', 404);
  assert.deepEqual(await get('staff', staff(1) + '/form-answers', 200), [{label: 'Intake slot', selected: 'Morning'}]);

  const started = await get('owner', race, 200);
  assert.deepEqual(started, context('OPEN', 0, true));
  const [applicant, disposition] = await overlap(() => put('owner', race, [200, 409], started.revision), () => move(2, [200, 409], started.revision));
  const raceOutcome = applicant.status === 200 ? 'WITHDRAWN' : 'REJECTED';
  t.diagnostic('Synthetic competing accepted outcome: ' + raceOutcome);
  if (applicant.status === 200) assert.deepEqual(applicant.data, {outcome: 'WITHDRAWN', revision: 1});
  else assert.equal(disposition.data.outcome, 'REJECTED');
  assert.deepEqual(await get('owner', race, 200), context(raceOutcome, 1, false));
  assert.equal((await get('owner', legacy('race-application'), 200)).outcome, raceOutcome);
  assert.deepEqual(await get('staff', staff(2) + '/form-answers', 200), [{label: 'Intake slot', selected: 'Morning'}]);
  await put('owner', race, 409, 0);
  await put('owner', race, 409, 1);
  await req('staff', staff(2) + '/enrollment', 404);
  assert.deepEqual(await get('otherTenantOwner', willowRoute, 200), willowBefore);
  await module(cedar, false, 1);
  await req('owner', route, 403);
  assert.deepEqual(await get('owner', legacy('closed-application'), 200), {...receipt, outcome: 'WITHDRAWN'});
  assert.deepEqual(await get('otherTenantOwner', willowRoute, 200), willowBefore);
  await module(cedar, true, 2);
  assert.deepEqual(await get('owner', route, 200), context('WITHDRAWN', 1, false));
});
