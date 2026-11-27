import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';

const base = 'http://127.0.0.1:8080/api/v1/schools/';
const cedar = 'ab100000-0000-4000-8000-000000000001', willow = 'ab100000-0000-4000-8000-000000000002';
const id = (part, seq) => 'ad900000-0000-4000-800' + part + '-' + String(seq).padStart(12, '0');
const root = '/staff-followups', cap = root + '/capabilities', mine = root + '/mine';
const toggle = '/modules/staff_followups';
const exact = (id) => mine + '/' + id;
const finish = (id) => exact(id) + '/state';
const mode = (enabled, expectedRevision) => ({enabled, expectedRevision});
const revise = (expectedRevision, state) => ({expectedRevision, state});
const uuid = /^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/;
const old = id(4, 1), oldDay = '2024-01-05';
const checklist = '/operational-checklists/templates/OPENING/days/' + oldDay;
function dayOffset(day, n) {
  return new Date(Date.parse(day + 'T00:00:00Z') + n * 86_400_000).toISOString().slice(0, 10);
}
function localDate(instant, timeZone) {
  const parts = new Intl.DateTimeFormat('en-GB', {year: 'numeric', month: '2-digit', day: '2-digit', timeZone}).formatToParts(instant);
  return ['year', 'month', 'day'].map(kind => parts.find(p => p.type === kind).value).join('-');
}
const verifiedDraft = (review, n, kind, priority, dueOn) => ({operationId: id(3, n), kind, priority, dueOn,
  expectedSchoolDay: review.schoolToday, expectedTimezone: review.timezone});
const record = (id, input, state = 'OPEN', revision = 1) =>
  ({id, kind: input.kind, priority: input.priority, dueOn: input.dueOn, timezone: input.expectedTimezone, state, revision});

test('signed own follow-ups preserve one exact prior receipt and never touch independent checklists', {timeout: 75_000}, async () => {
  const fixture = process.env.EDUVERSE_SMOKE_STAFF_FOLLOWUPS_FIXTURE;
  if (!fixture) throw new Error('Prepare the disposable signed staff follow-ups fixture first.');
  const {tokens} = JSON.parse(await readFile(fixture, 'ascii'));
  const slots = {operator: 'registrar', owner: 'reviewer', peer: 'publisher', checklistReader: 'guardian', ordinary: 'student'};
  function token(actor) {
    const raw = tokens?.[slots[actor]];
    if (typeof raw !== 'string' || !/^[-\w]+\.[-\w]+\.[-\w]+$/.test(raw)) throw new Error('Missing synthetic bearer for ' + actor);
    return raw;
  }
  const subjects = Object.keys(slots).map(actor => JSON.parse(Buffer.from(token(actor).split('.')[1], 'base64url')).sub);
  assert.equal(new Set(subjects).size, 5, 'different signer subjects');
  assert.ok(subjects.every(value => uuid.test(value)));
  const markers = [...subjects, cedar, willow, ...[1, 2, 3, 4].map(n => id(3, n)),
    'Inert denied text', 'staffSubject', 'operationId', 'assignedSubject', 'createdSchoolDay'];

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
    if (path.startsWith(root) && reply.status < 400) {
      assert.ok(!markers.some(value => text.includes(value)), label + ': projection leaks identity, operation, or text');
      assert.ok(reply.headers.get('cache-control')?.split(',').some(value => value.trim().toLowerCase() === 'no-store'), label + ': cache');
    }
    return {status: reply.status, row: reply.status < 400 ? JSON.parse(text) : null};
  }
  const json = async (...args) => (await req(...args)).row;
  const post = (actor, expected, payload, school = cedar) => req(actor, mine, expected, {method: 'POST', payload, school});
  const change = (actor, id, expected, payload, school = cedar) => req(actor, finish(id), expected, {method: 'PUT', payload, school});

  for (const school of [cedar, willow]) {
    assert.deepEqual((await json('operator', '/modules', 200, {school})).find(item => item.key === 'staff_followups'),
      {key: 'staff_followups', enabled: false, revision: 0});
    await req('owner', cap, 403, {school});
    await req('owner', toggle, 403, {method: 'PUT', payload: mode(true, 0), school});
    await req('operator', toggle, 200, {method: 'PUT', payload: mode(true, 0), school});
  }
  await req(null, mine, 401);
  for (const actor of ['ordinary', 'operator', 'checklistReader']) {
    await req(actor, cap, 403);
    await req(actor, mine, 403);
  }
  await req('peer', cap, 403, {school: willow});
  await req('owner', checklist, 403);
  const fixedCheck = await json('checklistReader', checklist, 200);
  assert.deepEqual(fixedCheck, {id: id(2, 1), kind: 'OPENING', day: oldDay, templateVersion: 1, state: 'CLOSED', revision: 3,
    items: [{code: 'EQUIPMENT_STORED', checked: true}]});

  async function localCapability(actor, school, zone) {
    const before = Date.now();
    const result = await json(actor, cap, 200, {school});
    assert.ok([localDate(before, zone), localDate(Date.now(), zone)].includes(result.schoolToday), 'school day comes from reviewed zone');
    assert.deepEqual(result, {schoolToday: result.schoolToday, timezone: zone, latestDueOn: dayOffset(result.schoolToday, 90)});
    return result;
  }
  const review = await localCapability('owner', cedar, 'Asia/Kolkata');
  const willowReview = await localCapability('owner', willow, 'Europe/London');
  const oldRequest = verifiedDraft({schoolToday: '2024-01-01', timezone: 'Asia/Kolkata'}, 1, 'REVIEW_SUPPLY_LEVEL', 'NORMAL', oldDay);
  const originalOld = record(old, oldRequest);
  assert.deepEqual(await json('owner', mine, 200), [originalOld]);
  assert.deepEqual(await json('peer', mine, 200), []);
  assert.deepEqual(await json('owner', mine, 200, {school: willow}), []);
  assert.deepEqual((await post('owner', 200, oldRequest)).row, originalOld);
  await req('peer', exact(old), 404);
  await req('owner', exact(old), 404, {school: willow});

  const firstRequest = verifiedDraft(review, 2, 'CHECK_SHARED_EQUIPMENT', 'NORMAL', review.schoolToday);
  const secondRequest = verifiedDraft(review, 3, 'PREPARE_SHARED_MATERIALS', 'HIGH', review.latestDueOn);
  for (const candidate of [
    {...firstRequest, expectedSchoolDay: dayOffset(review.schoolToday, -1)},
    {...firstRequest, expectedTimezone: 'Asia/Colombo'},
    {...firstRequest, dueOn: dayOffset(review.schoolToday, -1)},
    {...firstRequest, dueOn: dayOffset(review.latestDueOn, 1)},
  ]) await post('owner', 409, candidate);
  for (const candidate of [
    {...firstRequest, kind: 'AD_HOC'}, {...firstRequest, priority: 'URGENT'}, {...firstRequest, dueOn: '2026-02-30'},
    {...firstRequest, title: 'Inert denied text'}, {...firstRequest, staffSubject: subjects[2]},
    {...firstRequest, details: {text: 'Inert denied text'}}, {...firstRequest, expectedTimezone: null},
  ]) await post('owner', 400, candidate);
  const raw = JSON.stringify(firstRequest).replace('"priority":"NORMAL"', '"priority":"HIGH","priority":"NORMAL"');
  await req('owner', mine, 400, {method: 'POST', wire: raw});
  assert.deepEqual(await json('owner', mine, 200), [originalOld]);

  async function compete(factory, statuses) {
    let release;
    const barrier = new Promise(resolve => {release = resolve;});
    const races = [0, 1].map(() => barrier.then(factory));
    release();
    const responses = await Promise.all(races);
    assert.deepEqual(responses.map(item => item.status).sort(), statuses);
    return responses;
  }
  const created = await compete(() => post('owner', [200, 201], firstRequest), [200, 201]);
  const first = created[0].row;
  assert.match(first.id, uuid);
  assert.deepEqual(first, record(first.id, firstRequest));
  assert.deepEqual(created[1].row, first);
  for (const mismatch of [
    {...firstRequest, kind: 'CHECK_RESOURCE_RETURN'}, {...firstRequest, priority: 'HIGH'},
    {...firstRequest, dueOn: dayOffset(review.schoolToday, 1)}, {...firstRequest, expectedTimezone: 'Asia/Colombo'},
    {...firstRequest, expectedSchoolDay: dayOffset(review.schoolToday, -1)},
  ]) await post('owner', 409, mismatch);
  await req('peer', exact(first.id), 404);
  await change('peer', first.id, 404, revise(1, 'COMPLETED'));
  await req('owner', exact(first.id), 404, {school: willow});
  await change('owner', first.id, 404, revise(1, 'COMPLETED'), willow);

  const second = (await post('owner', 201, secondRequest)).row;
  assert.match(second.id, uuid);
  assert.deepEqual(second, record(second.id, secondRequest));
  const peerRequest = verifiedDraft(review, 2, 'REVIEW_ROOM_SETUP', 'HIGH', dayOffset(review.schoolToday, 1));
  const peer = (await post('peer', 201, peerRequest)).row;
  assert.notEqual(peer.id, first.id);
  assert.deepEqual(peer, record(peer.id, peerRequest));
  const willowRequest = verifiedDraft(willowReview, 2, 'CHECK_RESOURCE_RETURN', 'NORMAL', dayOffset(willowReview.schoolToday, 1));
  const elsewhere = (await post('owner', 201, willowRequest, willow)).row;
  assert.notEqual(elsewhere.id, first.id);
  assert.deepEqual(elsewhere, record(elsewhere.id, willowRequest));
  assert.deepEqual(await json('peer', mine, 200), [peer]);
  assert.deepEqual(await json('owner', mine, 200, {school: willow}), [elsewhere]);
  await req('owner', exact(peer.id), 404);
  await req('owner', exact(elsewhere.id), 404);
  for (const query of ['?afterDueOn=' + oldDay, '?afterId=' + old, '?state=READY']) await req('owner', mine + query, 400);
  assert.deepEqual(await json('owner', mine + '?state=OPEN&limit=1', 200), [originalOld]);
  const after = (row) => '?state=OPEN&afterDueOn=' + row.dueOn + '&afterId=' + row.id;
  assert.deepEqual(await json('owner', mine + after(originalOld), 200), [first, second]);

  await change('owner', first.id, 400, revise(1, 'OPEN'));
  await change('owner', first.id, 409, revise(2, 'COMPLETED'));
  const terminal = await compete(() => change('owner', first.id, [200, 409], revise(1, 'COMPLETED')), [200, 409]);
  assert.deepEqual(terminal.find(item => item.status === 200).row, {id: first.id, state: 'COMPLETED', revision: 2});
  const completed = record(first.id, firstRequest, 'COMPLETED', 2);
  await change('owner', first.id, 409, revise(2, 'DISMISSED'));
  assert.deepEqual((await post('owner', 200, firstRequest)).row, completed);
  assert.deepEqual((await change('owner', old, 200, revise(1, 'DISMISSED'))).row, {id: old, state: 'DISMISSED', revision: 2});
  const dismissed = record(old, oldRequest, 'DISMISSED', 2);
  assert.deepEqual((await post('owner', 200, oldRequest)).row, dismissed);
  assert.deepEqual(await json('owner', mine + '?state=OPEN', 200), [second]);
  assert.deepEqual(await json('owner', mine + '?state=COMPLETED', 200), [completed]);

  // The independently authorized branding route changes the live school zone ID,
  // not the review captured in an accepted private record or replay.
  const brand = await json('operator', '/branding', 200);
  const brandInput = (timezone, expectedRevision) => ({displayName: brand.displayName, brandColor: brand.brandColor,
    timezone, locale: brand.locale, publicEnabled: brand.publicEnabled, expectedRevision});
  const moved = await json('operator', '/branding', 200, {method: 'PUT', payload: brandInput('Asia/Colombo', brand.brandRevision)});
  await localCapability('owner', cedar, 'Asia/Colombo');
  assert.deepEqual((await post('owner', 200, firstRequest)).row, completed);
  assert.deepEqual((await post('owner', 200, oldRequest)).row, dismissed);
  await post('owner', 409, {...firstRequest, expectedTimezone: 'Asia/Colombo'});
  await post('owner', 409, {...firstRequest, operationId: id(3, 4)});
  assert.deepEqual(await json('owner', exact(first.id), 200), completed);
  assert.deepEqual(await json('checklistReader', checklist, 200), fixedCheck);
  assert.deepEqual(await json('operator', '/branding', 200, {method: 'PUT', payload: brandInput(brand.timezone, moved.brandRevision)}),
    {...brand, brandRevision: brand.brandRevision + 2});

  await req('operator', toggle, 200, {method: 'PUT', payload: mode(false, 1)});
  await req('owner', exact(first.id), 403);
  await post('owner', 403, firstRequest); // replay never bypasses current authorization
  assert.deepEqual(await json('owner', mine, 200, {school: willow}), [elsewhere]);
  assert.deepEqual(await json('checklistReader', checklist, 200), fixedCheck);
  await req('operator', toggle, 200, {method: 'PUT', payload: mode(true, 2)});
  assert.deepEqual(await json('owner', mine, 200), [dismissed, completed, second]);
  assert.deepEqual((await post('owner', 200, firstRequest)).row, completed);
  assert.deepEqual(await json('checklistReader', checklist, 200), fixedCheck);
});
