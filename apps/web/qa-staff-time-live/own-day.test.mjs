import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';

const api = 'http://127.0.0.1:8080/api/v1/schools/';
const cedar = 'ab100000-0000-4000-8000-000000000001';
const willow = 'ab100000-0000-4000-8000-000000000002';
const feature = '/my-staff-time';
const capability = feature + '/capabilities';
const toggle = '/modules/staff_time';
const uuid = /^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/;
const operation = (ordinal) => ({operationId: 'ad800000-0000-4000-8002-' + String(ordinal).padStart(12, '0')});
const historicalId = 'ad800000-0000-4000-8001-000000000030';
const exactDay = (value) => feature + '/days/' + value;
function calendar(instant, timeZone) {
  const parts = new Intl.DateTimeFormat('en-GB', {timeZone, year: 'numeric', month: '2-digit', day: '2-digit'})
    .formatToParts(instant);
  return ['year', 'month', 'day'].map(type => parts.find(part => part.type === type).value).join('-');
}
function dayOffset(day, offset) {
  return new Date(Date.parse(day + 'T00:00:00Z') + offset * 86_400_000).toISOString().slice(0, 10);
}

test('signed own time uses server school date, exact private day, and one audit per concurrent action', {timeout: 75_000}, async () => {
  const fixture = process.env.EDUVERSE_SMOKE_STAFF_TIME_FIXTURE;
  if (!fixture) throw new Error('Prepare the disposable signed own-time fixture first.');
  const {tokens} = JSON.parse(await readFile(fixture, 'ascii'));
  const slots = {admin: 'registrar', owner: 'reviewer', peer: 'publisher', noGrant: 'guardian', outsider: 'student'};
  function token(actor) {
    const raw = tokens?.[slots[actor]];
    if (typeof raw !== 'string' || !/^[-\w]+\.[-\w]+\.[-\w]+$/.test(raw)) throw new Error('Missing synthetic bearer for ' + actor);
    return raw;
  }
  const subjects = Object.keys(slots).map(actor => JSON.parse(Buffer.from(token(actor).split('.')[1], 'base64url')).sub);
  assert.equal(new Set(subjects).size, 5, 'distinct fixture subjects');
  assert.ok(subjects.every(id => uuid.test(id)), 'synthetic subject shape');

  async function req(actor, path, status, method = 'GET', payload, school = cedar) {
    const headers = new Headers();
    if (actor) headers.set('Authorization', 'Bearer ' + token(actor));
    if (payload) headers.set('Content-Type', 'application/json');
    const reply = await fetch(api + school + path, {
      method, headers, body: payload ? JSON.stringify(payload) : undefined, redirect: 'error', signal: AbortSignal.timeout(8_000),
    });
    const label = (actor ?? 'anonymous') + ' ' + method + ' ' + path.split('?')[0];
    assert.ok((Array.isArray(status) ? status : [status]).includes(reply.status), label + ': unexpected status ' + reply.status);
    if (reply.status >= 400) return null;
    if (path.startsWith(feature + '/')) {
      assert.ok(reply.headers.get('cache-control')?.split(',').some(value => value.trim().toLowerCase() === 'no-store'), label + ': cache');
    }
    return {status: reply.status, row: await reply.json()};
  }
  const row = async (...args) => (await req(...args)).row;
  const moduleState = (enabled, expectedRevision) => ({enabled, expectedRevision});
  for (const [school, expectedZone] of [[cedar, 'Asia/Kolkata'], [willow, 'Europe/London']]) {
    assert.deepEqual((await row('admin', '/modules', 200, 'GET', undefined, school)).find(item => item.key === 'staff_time'),
      {key: 'staff_time', enabled: false, revision: 0});
    await req('peer', capability, 403, 'GET', undefined, school);
    await req('peer', toggle, 403, 'PUT', moduleState(true, 0), school);
    await req('admin', toggle, 200, 'PUT', moduleState(true, 0), school);
    await req('admin', capability, 403, 'GET', undefined, school);
    const before = Date.now();
    const available = await row('peer', capability, 200, 'GET', undefined, school);
    assert.deepEqual(available, {enabled: true, timezone: expectedZone, schoolToday: available.schoolToday});
    assert.ok([calendar(before, expectedZone), calendar(Date.now(), expectedZone)].includes(available.schoolToday));
  }
  await req(null, capability, 401);
  for (const role of ['noGrant', 'outsider']) await req(role, capability, 403);
  await req('owner', capability, 403, 'GET', undefined, willow);
  const available = await row('owner', capability, 200);
  const {schoolToday: day, timezone} = available;
  assert.deepEqual(available, {enabled: true, schoolToday: day, timezone: 'Asia/Kolkata'});
  const dayRoute = exactDay(day), checkIn = dayRoute + '/check-in', checkOut = dayRoute + '/check-out';
  const first = operation(1), last = operation(2);
  const oldDay = dayOffset(day, -30), oldRoute = exactDay(oldDay), expiredRoute = exactDay(dayOffset(day, -31));
  const yesterday = exactDay(dayOffset(day, -1)), tomorrow = exactDay(dayOffset(day, 1));
  await req('owner', dayRoute, 404);
  await req('owner', oldRoute, 404);
  await req('owner', tomorrow, 404);
  const old = await row('peer', oldRoute, 200);
  assert.deepEqual(old, {id: historicalId, day: oldDay, timezone, state: 'OPEN', checkedInAt: old.checkedInAt, checkedOutAt: null});
  assert.equal(Date.parse(old.checkedInAt), Date.parse(oldDay + 'T10:00:00+05:30'));
  await req('peer', expiredRoute, 404);
  await req('peer', oldRoute + '/check-in', 409, 'PUT', operation(30));
  await req('peer', oldRoute + '/check-out', 409, 'PUT', operation(3));
  await req('owner', checkOut, 409, 'PUT', operation(3));
  for (const candidate of [yesterday, tomorrow]) await req('owner', candidate + '/check-in', 409, 'PUT', first);
  for (const role of ['admin', 'noGrant', 'outsider']) await req(role, checkIn, 403, 'PUT', first);
  await req('owner', checkIn, 403, 'PUT', first, willow);
  for (const field of ['occurredAt', 'schoolDay', 'timezone', 'name', 'notes', 'staffSubject', 'longitude', 'device']) {
    await req('owner', checkIn, 400, 'PUT', {...first, [field]: 'Not accepted'});
  }
  await req('owner', checkIn, 400, 'PUT', {});
  await req('owner', checkIn, 400, 'PUT', {operationId: 'not-a-uuid'});
  await req('owner', feature + '/days/not-a-date/check-in', 400, 'PUT', first);
  await req('owner', dayRoute, 404);

  async function doublePunch(path, attempt, action, expectedId) {
    const before = Date.now();
    let release;
    const barrier = new Promise(resolve => {release = resolve;});
    const both = [0, 1].map(() => barrier.then(() => req('owner', path, [200, 201], 'PUT', attempt)));
    release();
    const replies = await Promise.all(both);
    const after = Date.now();
    assert.deepEqual(replies.map(reply => reply.status).sort(), [200, 201], 'one commit and one exact replay');
    const receipt = replies[0].row;
    assert.match(receipt.id, uuid);
    if (expectedId != null) assert.equal(receipt.id, expectedId);
    assert.deepEqual(receipt, {id: receipt.id, operationId: attempt.operationId, day, action, occurredAt: receipt.occurredAt});
    assert.deepEqual(replies[1].row, receipt);
    const recorded = Date.parse(receipt.occurredAt);
    assert.ok(Number.isFinite(recorded), 'valid server instant');
    assert.ok(recorded >= before - 2_000 && recorded <= after + 2_000, 'server instant within local test clock bounds');
    assert.equal(calendar(recorded, timezone), day, 'instant derives the captured school day');
    return receipt;
  }

  const start = await doublePunch(checkIn, first, 'CHECK_IN');
  await req('owner', checkIn, 409, 'PUT', operation(4));
  await req('owner', checkOut, 409, 'PUT', first);
  const open = {id: start.id, day, timezone, state: 'OPEN', checkedInAt: start.occurredAt, checkedOutAt: null};
  assert.deepEqual(await row('owner', dayRoute, 200), open);
  await req('peer', dayRoute + '?subject=' + encodeURIComponent(subjects[1]), 404);
  await req('owner', feature + '/days', 403);
  await req('peer', dayRoute, 404, 'GET', undefined, willow);

  const end = await doublePunch(checkOut, last, 'CHECK_OUT', start.id);
  assert.ok(Date.parse(end.occurredAt) >= Date.parse(start.occurredAt), 'checkout not before check-in');
  const closed = {...open, state: 'CLOSED', checkedOutAt: end.occurredAt};
  await req('owner', checkOut, 409, 'PUT', operation(5));
  await req('owner', checkIn, 409, 'PUT', last);
  assert.deepEqual(await row('owner', checkIn, 200, 'PUT', first), start);
  assert.deepEqual(await row('owner', checkOut, 200, 'PUT', last), end);
  assert.deepEqual(await row('owner', dayRoute, 200), closed);
  await req('peer', dayRoute, 404);
  await req('owner', dayRoute, 403, 'GET', undefined, willow);
  assert.deepEqual(await row('peer', oldRoute, 200), old);

  await req('admin', toggle, 200, 'PUT', moduleState(false, 1));
  await req('owner', capability, 403);
  await req('owner', dayRoute, 403);
  await req('owner', checkOut, 403, 'PUT', last);
  await req('admin', toggle, 200, 'PUT', moduleState(true, 2));
  assert.deepEqual(await row('owner', dayRoute, 200), closed);
  assert.deepEqual(await row('owner', checkOut, 200, 'PUT', last), end);
});
