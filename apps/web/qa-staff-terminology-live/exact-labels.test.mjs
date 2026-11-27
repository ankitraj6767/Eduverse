import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';

const origin = 'http://127.0.0.1:8080';
const base = origin + '/api/v1/schools/';
const cedar = 'ab100000-0000-4000-8000-000000000001', willow = 'ab100000-0000-4000-8000-000000000002';
const path = '/staff-terminology', module = '/modules/staff_terminology', brand = '/branding';
const original = {classTerm: 'CLASS', sectionTerm: 'SECTION'};
const edited = {classTerm: 'GRADE', sectionTerm: 'DIVISION'};
const final = {classTerm: 'YEAR_GROUP', sectionTerm: 'GROUP'};
const label = (classSingular, classPlural, sectionSingular, sectionPlural) =>
  ({classSingular, classPlural, sectionSingular, sectionPlural});
const builtin = label('Class', 'Classes', 'Section', 'Sections');
const editedLabels = label('Grade', 'Grades', 'Division', 'Divisions');
const finalLabels = label('Year group', 'Year groups', 'Group', 'Groups');
const expectView = (revision, schoolLocale, appliesToLocale, profile, labels) => ({revision, schoolLocale, appliesToLocale, profile, labels});
const request = ({revision, schoolLocale}, profile) => ({expectedRevision: revision, expectedSchoolLocale: schoolLocale, ...profile});
const mode = (enabled, expectedRevision) => ({enabled, expectedRevision});
const uuid = /^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/;

test('signed private terminology preserves closed choices through reversible school locale and module changes', {timeout: 75_000}, async () => {
  const fixture = process.env.EDUVERSE_SMOKE_STAFF_TERMINOLOGY_FIXTURE;
  if (!fixture) throw new Error('Prepare the disposable signed staff terminology fixture first.');
  const {tokens} = JSON.parse(await readFile(fixture, 'ascii'));
  const slots = {branding: 'registrar', configure: 'reviewer', reader: 'publisher', ordinary: 'guardian', learner: 'student'};
  function token(actor) {
    const raw = tokens?.[slots[actor]];
    if (typeof raw !== 'string' || !/^[-\w]+\.[-\w]+\.[-\w]+$/.test(raw)) throw new Error('Missing synthetic bearer for ' + actor);
    return raw;
  }
  const subjects = Object.keys(slots).map(actor => JSON.parse(Buffer.from(token(actor).split('.')[1], 'base64url')).sub);
  assert.equal(new Set(subjects).size, 5, 'different signer subjects');
  assert.ok(subjects.every(value => uuid.test(value)));

  async function req(actor, route, expected, method = 'GET', payload, school = cedar) {
    const headers = new Headers();
    if (actor) headers.set('Authorization', 'Bearer ' + token(actor));
    if (payload) headers.set('Content-Type', 'application/json');
    const reply = await fetch(base + school + route, {
      method, headers, body: payload ? JSON.stringify(payload) : undefined, redirect: 'error', signal: AbortSignal.timeout(8_000),
    });
    const summary = (actor ?? 'anonymous') + ' ' + method + ' ' + route;
    assert.ok((Array.isArray(expected) ? expected : [expected]).includes(reply.status), summary + ': unexpected status ' + reply.status);
    const text = await reply.text();
    if (route === path) {
      assert.ok(!subjects.some(value => text.includes(value)) && !text.includes('Synthetic Private Learner') &&
        !text.includes('QA Original Class Name'), summary + ': includes private detail');
      if (reply.status === 200) {
        assert.ok(reply.headers.get('cache-control')?.split(',').some(value => value.trim().toLowerCase() === 'no-store'), summary + ': cache');
      }
    }
    return {status: reply.status, row: reply.status >= 400 ? null : JSON.parse(text)};
  }
  const json = async (...args) => (await req(...args)).row;
  async function publicBrand(slug) {
    const reply = await fetch(origin + '/api/v1/public/schools/' + slug, {redirect: 'error', signal: AbortSignal.timeout(8_000)});
    assert.equal(reply.status, 200);
    const result = await reply.json();
    assert.deepEqual(Object.keys(result).sort(), ['brandColor', 'displayName', 'locale', 'slug', 'timezone']);
    return result;
  }
  await req(null, path, 401);
  for (const school of [cedar, willow]) {
    assert.deepEqual((await json('branding', '/modules', 200, 'GET', undefined, school)).find(item => item.key === 'staff_terminology'),
      {key: 'staff_terminology', enabled: false, revision: 0});
    await req('reader', path, 403, 'GET', undefined, school);
    await req('reader', module, 403, 'PUT', mode(true, 0), school);
    await req('branding', module, 200, 'PUT', mode(true, 0), school);
  }
  const cedarBrand = await json('branding', brand, 200);
  const willowBrand = await json('branding', brand, 200, 'GET', undefined, willow);
  const cedarPublic = await publicBrand('cedar-school');
  const willowPublic = await publicBrand('willow-school');
  const baseView = expectView(0, 'en-IN', true, original, builtin);
  const remoteView = expectView(0, 'en-GB', true, original, builtin);
  assert.deepEqual(await json('reader', path, 200), baseView);
  assert.deepEqual(await json('configure', path, 200), baseView); // configure-only staff can load its explicit review
  assert.deepEqual(await json('reader', path, 200, 'GET', undefined, willow), remoteView);
  await req('configure', path, 403, 'GET', undefined, willow);
  await req('configure', path, 403, 'PUT', request(remoteView, edited), willow);
  await req('configure', brand, 403);
  for (const actor of ['branding', 'ordinary', 'learner']) {
    await req(actor, path, 403);
    await req(actor, path, 403, 'PUT', request(baseView, edited));
  }
  await req('reader', path, 403, 'PUT', request(baseView, edited));

  const valid = request(baseView, edited);
  for (const body of [
    {...valid, classTerm: 'CUSTOM_LABEL'}, {...valid, sectionTerm: 'division'}, {...valid, expectedRevision: '0'},
    {...valid, expectedSchoolLocale: 'en_IN'}, {...valid, displayName: 'QA Not a Branding Write'}, {expectedRevision: 0, ...edited},
  ]) await req('configure', path, 400, 'PUT', body);
  await req('configure', path, 409, 'PUT', {...request(baseView, original), expectedSchoolLocale: 'en-US'});
  await req('configure', path, 409, 'PUT', {...request(baseView, original), expectedRevision: 1});
  assert.deepEqual(await json('configure', path, 200, 'PUT', request(baseView, original)), baseView);

  async function compete(previous, choices) {
    let release;
    const barrier = new Promise(resolve => {release = resolve;});
    const sameRequest = request(previous, choices);
    const attempts = [0, 1].map(() => barrier.then(() => req('configure', path, [200, 409], 'PUT', sameRequest)));
    release();
    const replies = await Promise.all(attempts);
    assert.deepEqual(replies.map(reply => reply.status).sort(), [200, 409], 'one applied CAS and one stale review');
    return replies.find(reply => reply.status === 200).row;
  }
  const first = await compete(baseView, edited);
  assert.deepEqual(first, expectView(1, 'en-IN', true, edited, editedLabels));
  assert.deepEqual(await json('reader', path, 200), first);
  assert.deepEqual(await json('configure', path, 200, 'PUT', request(first, edited)), first);
  assert.deepEqual(await json('branding', brand, 200), cedarBrand);
  assert.deepEqual(await publicBrand('cedar-school'), cedarPublic);
  const second = await compete(first, final);
  assert.deepEqual(second, expectView(2, 'en-IN', true, final, finalLabels));
  assert.deepEqual(await json('reader', path, 200), second);
  await req('configure', path, 409, 'PUT', request(first, final)); // stale even though requested choices already stored
  assert.deepEqual(await json('reader', path, 200, 'GET', undefined, willow), remoteView);
  assert.deepEqual(await json('branding', brand, 200), cedarBrand);

  // Use the actual independently authorized branding route to persist an unsupported locale.
  const brandRequest = (locale, expectedRevision) => ({displayName: cedarBrand.displayName, brandColor: cedarBrand.brandColor,
    timezone: cedarBrand.timezone, locale, publicEnabled: cedarBrand.publicEnabled, expectedRevision});
  await req('configure', brand, 403, 'PUT', brandRequest('hi-IN', cedarBrand.brandRevision));
  const hindi = await json('branding', brand, 200, 'PUT', brandRequest('hi-IN', cedarBrand.brandRevision));
  assert.deepEqual(hindi, {...cedarBrand, locale: 'hi-IN', brandRevision: cedarBrand.brandRevision + 1});
  const fallback = expectView(2, 'hi-IN', false, final, builtin);
  assert.deepEqual(await json('configure', path, 200), fallback);
  assert.deepEqual(await json('reader', path, 200), fallback);
  await req('configure', path, 409, 'PUT', request(second, final)); // formerly reviewed locale cannot be reused
  assert.deepEqual(await json('configure', path, 200, 'PUT', request(fallback, final)), fallback);
  assert.deepEqual(await json('branding', brand, 200), hindi);
  assert.deepEqual(await publicBrand('cedar-school'), {...cedarPublic, locale: 'hi-IN'});

  const restored = await json('branding', brand, 200, 'PUT', brandRequest('en-IN', hindi.brandRevision));
  assert.deepEqual(restored, {...cedarBrand, brandRevision: cedarBrand.brandRevision + 2});
  assert.deepEqual(await json('reader', path, 200), second);
  assert.deepEqual(await publicBrand('cedar-school'), cedarPublic);
  await req('branding', module, 200, 'PUT', mode(false, 1));
  await req('reader', path, 403);
  await req('configure', path, 403, 'PUT', request(second, final));
  assert.deepEqual(await json('reader', path, 200, 'GET', undefined, willow), remoteView);
  await req('branding', module, 200, 'PUT', mode(true, 2));
  assert.deepEqual(await json('configure', path, 200), second);
  assert.deepEqual(await json('branding', brand, 200), restored);
  assert.deepEqual(await json('branding', brand, 200, 'GET', undefined, willow), willowBrand);
  assert.deepEqual(await publicBrand('willow-school'), willowPublic);
});
