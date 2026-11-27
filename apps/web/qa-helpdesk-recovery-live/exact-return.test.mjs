import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';

const base = 'http://127.0.0.1:8080/api/v1/schools/';
const cedar = 'ab100000-0000-4000-8000-000000000001', willow = 'ab100000-0000-4000-8000-000000000002';
const id = (part, seq) => 'ad890000-0000-4000-800' + part + '-' + String(seq).padStart(12, '0');
const [ticket, active, settled, cancelled, open, foreign] = [1, 2, 3, 4, 5, 6].map(val => id(2, val));
const staffPath = value => '/helpdesk/queue/' + value;
const recovery = value => staffPath(value) + '/recovery';
const memberPath = value => '/my-helpdesk/tickets/' + value;
const module = '/modules/helpdesk', role = '/roles/' + id(0, 4) + '/members';
const route = recovery(ticket), claim = staffPath(ticket) + '/claim';
const same = {expectedRevision: 3};
const context = (revision, canReturnToQueue) => ({revision, canReturnToQueue});
const uuid = /^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/;

test('signed supervisor returns only a known orphan to open while preserving exact ownership and notes', {timeout: 75_000}, async () => {
  const fixture = process.env.EDUVERSE_SMOKE_HELPDESK_RECOVERY_FIXTURE;
  if (!fixture) throw new Error('Prepare the disposable signed helpdesk recovery fixture first.');
  const {tokens} = JSON.parse(await readFile(fixture, 'ascii'));
  const slots = {operator: 'registrar', supervisor: 'reviewer', former: 'publisher', member: 'guardian', next: 'student'};
  function token(actor) {
    const raw = tokens?.[slots[actor]];
    if (typeof raw !== 'string' || !/^[-\w]+\.[-\w]+\.[-\w]+$/.test(raw)) throw new Error('Missing synthetic bearer for ' + actor);
    return raw;
  }
  const subject = actor => JSON.parse(Buffer.from(token(actor).split('.')[1], 'base64url')).sub;
  const subjects = Object.keys(slots).map(subject);
  assert.equal(new Set(subjects).size, 5, 'different signer subjects');
  assert.ok(subjects.every(value => uuid.test(value)));
  const markers = [...subjects, id(1, 1), id(3, 1), id(4, 1), id(4, 2), id(5, 1), 'QA Private'];

  async function req(actor, path, expected, method = 'GET', payload, school = cedar, rawBody) {
    const headers = new Headers();
    if (actor) headers.set('Authorization', 'Bearer ' + token(actor));
    if (payload || rawBody !== undefined) headers.set('Content-Type', 'application/json');
    const reply = await fetch(base + school + path, {
      method, headers, body: rawBody ?? (payload ? JSON.stringify(payload) : undefined), redirect: 'error', signal: AbortSignal.timeout(8_000),
    });
    const label = (actor ?? 'anonymous') + ' ' + method + ' ' + path;
    assert.ok((Array.isArray(expected) ? expected : [expected]).includes(reply.status), label + ': unexpected status ' + reply.status);
    const text = await reply.text();
    if (path.endsWith('/recovery')) {
      assert.ok(!markers.some(value => text.includes(value)), label + ': private data must not appear in review or receipt');
      if (reply.status === 200) {
        assert.ok(reply.headers.get('cache-control')?.split(',').some(value => value.trim().toLowerCase() === 'no-store'), label + ': cache');
      }
    }
    return {status: reply.status, row: reply.status < 400 && reply.status !== 204 ? JSON.parse(text) : null};
  }
  const json = async (...args) => (await req(...args)).row;
  await req(null, route, 401);
  for (const [school, exact] of [[cedar, ticket], [willow, foreign]]) {
    assert.deepEqual((await json('operator', '/modules', 200, 'GET', undefined, school)).find(item => item.key === 'helpdesk'),
      {key: 'helpdesk', enabled: false, revision: 0});
    await req('supervisor', recovery(exact), 403, 'GET', undefined, school);
    await req('supervisor', module, 403, 'PUT', {enabled: true, expectedRevision: 0}, school);
    await req('operator', module, 200, 'PUT', {enabled: true, expectedRevision: 0}, school);
  }
  for (const actor of ['operator', 'former', 'member', 'next']) {
    await req(actor, route, 403);
    await req(actor, route, 403, 'PUT', same);
  }
  await req('supervisor', '/helpdesk/queue', 403);
  await req('supervisor', staffPath(ticket), 403);
  await req('supervisor', staffPath(ticket) + '/messages', 403);
  await req('supervisor', claim, 403, 'PUT', same);
  await req('supervisor', memberPath(ticket), 404);
  assert.deepEqual(await json('supervisor', route, 200), context(3, false));
  await req('supervisor', route, 409, 'PUT', same);
  const willowBefore = await json('supervisor', recovery(foreign), 200, 'GET', undefined, willow);
  assert.deepEqual(willowBefore, context(1, true));
  await req('supervisor', recovery(foreign), 404);
  await req('supervisor', route, 404, 'GET', undefined, willow);
  await req('supervisor', route, 404, 'PUT', same, willow);
  await req('supervisor', recovery(id(2, 99)), 404);
  for (const body of [{expectedRevision: 3, reason: 'Not a field'}, {expectedRevision: '3'}, {expectedRevision: 3.5},
    {expectedRevision: -1}, {expectedRevision: 9007199254740991}, {}]) await req('supervisor', route, 400, 'PUT', body);

  const before = await json('member', memberPath(ticket), 200);
  assert.equal(before.id, ticket);
  assert.equal(before.state, 'IN_PROGRESS');
  assert.equal(before.revision, 3);
  const notePath = memberPath(ticket) + '/messages';
  const originalNotes = await json('member', notePath, 200);
  assert.deepEqual(originalNotes.map(n => [n.id, n.sequence, n.authorKind]), [[id(4, 1), 1, 'MEMBER'], [id(4, 2), 2, 'SUPPORT']]);
  for (const note of originalNotes) assert.deepEqual(Object.keys(note).sort(), ['authorKind', 'body', 'createdAt', 'id', 'sequence']);
  assert.deepEqual(await json('former', staffPath(ticket), 200), {...before, assignedToMe: true});
  assert.deepEqual(await json('former', staffPath(ticket) + '/messages', 200), originalNotes);
  await req('next', claim, 409, 'PUT', same);
  const assignManage = method => req('operator', role, 204, method, {subject: subject('former')});
  await assignManage('DELETE');
  const reviewed = await json('supervisor', route, 200);
  assert.deepEqual(reviewed, context(3, true));
  assert.deepEqual(await json('former', staffPath(ticket), 200), {...before, assignedToMe: true});
  await req('former', staffPath(ticket) + '/resolution', 403, 'PUT', {...same, resolution: 'Inert denied input'});
  await req('former', staffPath(ticket) + '/messages', 403, 'POST', {operationId: id(5, 3), body: 'Inert denied input'});
  await req('former', claim, 403, 'PUT', same);
  for (const [control, revision] of [[active, 1], [settled, 2], [cancelled, 1], [open, 0]]) {
    assert.deepEqual(await json('supervisor', recovery(control), 200), context(revision, false));
    await req('supervisor', recovery(control), 409, 'PUT', {expectedRevision: revision});
  }
  await req('supervisor', route, 409, 'PUT', {expectedRevision: reviewed.revision - 1});

  // A valid previously reviewed orphan is no longer recoverable while the
  // assignee's independent manage grant has been restored; no revision changed.
  await assignManage('PUT');
  assert.deepEqual(await json('supervisor', route, 200), context(3, false));
  await req('supervisor', route, 409, 'PUT', {expectedRevision: reviewed.revision});
  await assignManage('DELETE');
  assert.deepEqual(await json('supervisor', route, 200), reviewed);
  await req('supervisor', route, 400, 'PUT', undefined, cedar, '{"expectedRevision":2,"expectedRevision":3}');
  assert.deepEqual(await json('supervisor', route, 200), reviewed);

  let release;
  const barrier = new Promise(resolve => {release = resolve;});
  const raced = [0, 1].map(() => barrier.then(() => req('supervisor', route, [200, 409], 'PUT', {expectedRevision: reviewed.revision})));
  release();
  const results = await Promise.all(raced);
  assert.deepEqual(results.map(item => item.status).sort(), [200, 409], 'one exact return, one stale conflict');
  assert.deepEqual(results.find(item => item.status === 200).row, {id: ticket, state: 'OPEN', revision: 4});
  assert.deepEqual(await json('supervisor', route, 200), context(4, false));
  await req('supervisor', route, 409, 'PUT', {expectedRevision: 4});
  const returned = {...before, state: 'OPEN', revision: 4};
  assert.deepEqual(await json('member', memberPath(ticket), 200), returned);
  const history = await json('member', '/my-helpdesk/tickets', 200);
  assert.deepEqual(history.find(item => item.id === ticket), returned);
  assert.deepEqual(await json('member', notePath, 200), originalNotes);
  assert.deepEqual(await json('former', staffPath(ticket), 200), {...returned, assignedToMe: false});
  assert.deepEqual(await json('former', staffPath(ticket) + '/messages', 200), originalNotes);

  // Return-to-open did not grant claim to the supervisor or former assignee.
  await req('supervisor', claim, 403, 'PUT', {expectedRevision: 4});
  await req('former', claim, 403, 'PUT', {expectedRevision: 4});
  await req('next', staffPath(ticket), 403);
  assert.deepEqual(await json('next', claim, 200, 'PUT', {expectedRevision: 4}),
    {id: ticket, state: 'IN_PROGRESS', revision: 5, assignedToMe: true});
  assert.deepEqual(await json('supervisor', route, 200), context(5, false));
  await req('supervisor', route, 409, 'PUT', {expectedRevision: 5});
  assert.deepEqual(await json('member', memberPath(ticket), 200), {...before, revision: 5});
  assert.deepEqual(await json('member', notePath, 200), originalNotes);
  await req('next', memberPath(ticket), 404);
  await req('next', staffPath(ticket) + '/messages', 403);
  assert.deepEqual(await json('supervisor', recovery(foreign), 200, 'GET', undefined, willow), willowBefore);
});
