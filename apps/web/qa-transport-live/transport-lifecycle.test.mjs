import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';

const api = 'http://127.0.0.1:8080/api/v1/schools/';
const cedar = 'ab100000-0000-4000-8000-000000000001';
const willow = 'ab100000-0000-4000-8000-000000000002';
const learner = 'ab810000-0000-4000-8000-000000000001';
const otherLearner = 'ab810000-0000-4000-8000-000000000002';
const ownRoute = 'ab840000-0000-4000-8000-000000000001';
const otherRoute = 'ab840000-0000-4000-8000-000000000002';
const foreignRoute = 'ab840000-0000-4000-8000-000000000003';
const ownStop = 'ab850000-0000-4000-8000-000000000001';
const otherStop = 'ab850000-0000-4000-8000-000000000002';
const route = (id) => '/transport/routes/' + id;
const trips = (routeId) => route(routeId) + '/trips';

test('signed exact-route supervision and frozen private trip attendance survive reassignment', {timeout: 90_000}, async () => {
  const path = process.env.EDUVERSE_SMOKE_TRANSPORT_FIXTURE;
  if (!path) throw new Error('Prepare the disposable transport fixture before running.');
  const {tokens, guardianSubject} = JSON.parse(await readFile(path, 'ascii'));
  const jwt = (actor) => {
    const bearer = tokens?.[actor];
    if (typeof bearer !== 'string' || !/^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(bearer)) {
      throw new Error('Missing signed synthetic fixture for ' + actor);
    }
    return bearer;
  };
  const reviewer = JSON.parse(Buffer.from(jwt('reviewer').split('.')[1], 'base64url')).sub;
  for (const subject of [reviewer, guardianSubject]) {
    if (typeof subject !== 'string' || !/^[a-f0-9-]{36}$/.test(subject)) throw new Error('Invalid synthetic subject');
  }
  async function req(actor, school, url, status, method = 'GET', body) {
    const headers = new Headers({Authorization: 'Bearer ' + jwt(actor)});
    if (body) headers.set('Content-Type', 'application/json');
    const response = await fetch(api + school + url, {
      method, headers, body: body ? JSON.stringify(body) : undefined,
      redirect: 'error', signal: AbortSignal.timeout(6_000),
    });
    assert.equal(response.status, status, actor + ' ' + method + ' ' + url);
    if (status >= 200 && status < 300 && status !== 204 && (url.includes('/trip') || url.includes('/assignment'))) {
      assert.equal(response.headers.get('cache-control'), 'no-store');
    }
    return status === 204 || status >= 400 ? null : response.json();
  }
  const change = (state, expectedRevision) => ({state, expectedRevision});
  const mark = (selection, expectedRevision) => ({mark: selection, expectedRevision});
  const assigned = (id) => '/transport/students/' + id + '/assignment';
  const cedarDay = await req('registrar', cedar, '/transport/trip-capabilities', 200);
  const willowDay = await req('publisher', willow, '/transport/trip-capabilities', 200);
  const day = cedarDay.schoolToday;
  assert.match(day, /^\d{4}-\d{2}-\d{2}$/);
  const pickup = (date) => ({serviceOn: date, direction: 'PICKUP'});
  const plain = await req('registrar', cedar, trips(ownRoute), 201, 'POST', pickup(day));
  const sibling = await req('registrar', cedar, trips(otherRoute), 201, 'POST', pickup(day));
  const foreign = await req('publisher', willow, trips(foreignRoute), 201, 'POST', pickup(willowDay.schoolToday));
  const exact = trips(ownRoute) + '/' + plain.id;
  const sameSchoolExact = trips(otherRoute) + '/' + sibling.id;
  const otherSchoolExact = trips(foreignRoute) + '/' + foreign.id;
  const oldAssignment = await req('registrar', cedar, assigned(learner), 201, 'POST', {routeId: ownRoute, stopId: ownStop});
  await req('registrar', cedar, assigned(otherLearner), 201, 'POST', {routeId: otherRoute, stopId: otherStop});

  const grantPath = route(ownRoute) + '/supervisors';
  await req('reviewer', cedar, exact, 404); // scoped permission alone is insufficient
  assert.deepEqual(await req('reviewer', cedar, '/transport/routes', 200), []);
  const supervisorGrant = await req('registrar', cedar, grantPath, 201, 'POST', {subject: reviewer});
  assert.equal(supervisorGrant.active, true);
  assert.deepEqual((await req('reviewer', cedar, '/transport/routes', 200)).map((row) => row.id), [ownRoute]);
  assert.equal((await req('reviewer', cedar, route(ownRoute), 200)).route.id, ownRoute);
  await req('reviewer', cedar, route(otherRoute), 404);
  await req('reviewer', willow, route(foreignRoute), 403);
  assert.deepEqual((await req('reviewer', cedar, '/transport/trip-routes', 200)).map((row) => row.id), [ownRoute]);
  assert.equal((await req('reviewer', cedar, '/transport/trip-capabilities', 200)).canPlan, false);
  const dated = '?from=' + day + '&to=' + day;
  assert.deepEqual((await req('reviewer', cedar, trips(ownRoute) + dated, 200)).map((row) => row.id), [plain.id]);
  await req('reviewer', cedar, '/students', 403);
  await req('reviewer', cedar, assigned(learner), 403);
  await req('reviewer', cedar, trips(ownRoute), 403, 'POST', pickup(day));
  await req('reviewer', cedar, sameSchoolExact, 404);
  await req('reviewer', cedar, sameSchoolExact + '/state', 404, 'PUT', change('STARTED', 0));
  await req('reviewer', cedar, trips(ownRoute) + '/' + sibling.id, 404);
  await req('reviewer', willow, otherSchoolExact, 403);
  await req('reviewer', willow, otherSchoolExact + '/state', 403, 'PUT', change('STARTED', 0));
  await req('reviewer', cedar, exact + '/state', 403, 'PUT', change('CANCELLED', 0));

  const board = exact + '/riders/' + learner + '/mark';
  const ownHistory = '/my-transport/trips?day=' + day;
  const link = '/my-transport/children/' + learner;
  const linkedHistory = link + '/trips?day=' + day;
  assert.deepEqual(await req('guardian', cedar, linkedHistory, 200), []);
  await req('reviewer', cedar, board, 409, 'PUT', mark('BOARDED', 0));
  const begun = await req('reviewer', cedar, exact + '/state', 200, 'PUT', change('STARTED', 0));
  assert.equal(begun.state, 'STARTED');
  assert.equal(begun.revision, 1);
  const roster = {
    studentId: learner, studentName: 'Synthetic Assigned Rider', stopLabel: 'Synthetic Old Stop', mark: 'UNMARKED', revision: 0,
  };
  assert.deepEqual(await req('reviewer', cedar, exact + '/riders', 200), [roster]);

  await req('registrar', cedar, assigned(learner) + '/' + oldAssignment.id + '/revoke', 200, 'PUT');
  await req('registrar', cedar, assigned(learner), 201, 'POST', {routeId: otherRoute, stopId: otherStop});
  assert.equal((await req('guardian', cedar, link + '/assignment', 200)).stopLabel, 'Synthetic Reassigned Stop');
  assert.deepEqual(await req('reviewer', cedar, exact + '/riders', 200), [roster]);

  await req('reviewer', cedar, exact + '/riders/' + otherLearner + '/mark', 404, 'PUT', mark('BOARDED', 0));
  await req('guardian', cedar, board, 403, 'PUT', mark('BOARDED', 0));
  await req('reviewer', cedar, board, 409, 'PUT', mark('DROPPED_OFF', 0));
  const boarded = {...roster, mark: 'BOARDED', revision: 1};
  assert.deepEqual(await req('reviewer', cedar, board, 200, 'PUT', mark('BOARDED', 0)), boarded);
  await req('reviewer', cedar, board, 409, 'PUT', mark('ABSENT', 0));
  assert.deepEqual(await req('reviewer', cedar, board, 200, 'PUT', mark('BOARDED', 1)), boarded);
  assert.deepEqual(await req('reviewer', cedar, exact + '/riders', 200), [boarded]);
  assert.equal((await req('registrar', cedar, sameSchoolExact, 200)).state, 'READY');
  assert.equal((await req('publisher', willow, otherSchoolExact, 200)).state, 'READY');

  const snapshot = {
    serviceOn: day, routeLabel: 'Synthetic Old Route', stopLabel: 'Synthetic Old Stop', scheduledTime: '07:15',
    direction: 'PICKUP', state: 'STARTED', attendance: 'BOARDED', timezone: cedarDay.timezone,
  };
  assert.deepEqual(await req('student', cedar, ownHistory, 200), [snapshot]);
  assert.deepEqual(await req('guardian', cedar, linkedHistory, 200), [snapshot]);
  await req('guardian', cedar, ownHistory, 404);
  await req('student', cedar, linkedHistory, 404);
  await req('guardian', cedar, '/my-transport/children/' + otherLearner + '/trips?day=' + day, 404);
  await req('guardian', willow, linkedHistory, 404);
  await req('reviewer', cedar, exact + '/state', 200, 'PUT', change('ENDED', 1));
  await req('reviewer', cedar, board, 409, 'PUT', mark('ABSENT', 1));
  const ended = [{...snapshot, state: 'ENDED'}];
  assert.deepEqual(await req('guardian', cedar, linkedHistory, 200), ended);

  await req('registrar', cedar, grantPath + '/' + supervisorGrant.id + '/revoke', 200, 'PUT');
  await req('reviewer', cedar, exact, 404);
  await req('reviewer', cedar, route(ownRoute), 404);
  await req('registrar', cedar, '/students/' + learner + '/guardians', 204, 'DELETE', {subject: guardianSubject});
  await req('guardian', cedar, linkedHistory, 404);
  assert.deepEqual(await req('student', cedar, ownHistory, 200), ended);
});
