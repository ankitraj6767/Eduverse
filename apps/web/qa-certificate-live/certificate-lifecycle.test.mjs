import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';

const api = 'http://127.0.0.1:8080/api/v1';
const cedar = 'ab100000-0000-4000-8000-000000000001';
const willow = 'ab100000-0000-4000-8000-000000000002';
const learner = 'ab910000-0000-4000-8000-000000000001';
const unlinked = 'ab910000-0000-4000-8000-000000000002';
const foreign = 'ab910000-0000-4000-8000-000000000003';
const year = 'ab920000-0000-4000-8000-000000000001';
const certificate = 'QA-SYNTHETIC-CERT-001';
const school = (id) => '/schools/' + id;
const staffOf = (id) => '/students/' + id + '/certificates';
const member = '/my-certificates';
const childOf = (id) => member + '/children/' + id;

test('three signed staff actors release one exact private certificate and can withdraw its PDF', {timeout: 90_000}, async () => {
  const path = process.env.EDUVERSE_SMOKE_CERTIFICATE_FIXTURE;
  if (!path) throw new Error('Prepare the disposable certificate fixture and local Noto renderer.');
  const {tokens, guardianSubject} = JSON.parse(await readFile(path, 'ascii'));
  const uuid = /^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/;
  function token(actor) {
    const value = tokens?.[actor];
    if (typeof value !== 'string' || !/^[\w-]+\.[\w-]+\.[\w-]+$/.test(value)) {
      throw new Error('Missing synthetic signed token for ' + actor);
    }
    return value;
  }
  const subjects = Object.fromEntries(['registrar','reviewer','publisher','guardian','student'].map((actor) => [
    actor, JSON.parse(Buffer.from(token(actor).split('.')[1], 'base64url')).sub,
  ]));
  assert.equal(new Set(Object.values(subjects)).size, 5);
  assert.ok(Object.values(subjects).every((subject) => uuid.test(subject)));
  assert.equal(subjects.guardian, guardianSubject);
  async function response(actor, route, status, method = 'GET', body) {
    const headers = new Headers();
    if (actor) headers.set('Authorization', 'Bearer ' + token(actor));
    if (body) headers.set('Content-Type', 'application/json');
    const result = await fetch(api + route, {
      method, headers, body: body ? JSON.stringify(body) : undefined,
      redirect: 'error', signal: AbortSignal.timeout(10_000),
    });
    assert.equal(result.status, status, (actor ?? 'anonymous') + ' ' + method + ' ' + route);
    if (status >= 400) assert.ok(!result.headers.get('content-type')?.startsWith('application/pdf'));
    return result;
  }
  async function req(actor, suffix, status, method = 'GET', body, tenant = cedar) {
    const result = await response(actor, school(tenant) + suffix, status, method, body);
    if (status === 204 || status >= 400) return null;
    assert.equal(result.headers.get('cache-control'), 'no-store');
    return result.json();
  }
  const bump = (expectedRevision) => ({expectedRevision});
  const base = staffOf(learner);
  const draft = {academicYearId: year, reference: certificate};
  const publisher = await req('publisher', base + '/capabilities', 200);
  assert.equal(publisher.canDraft, false);
  assert.equal(publisher.canReview, false);
  assert.equal(publisher.canPublish, true);
  assert.deepEqual(publisher.eligibleYears, []);
  const registrar = await req('registrar', base + '/capabilities', 200);
  assert.ok(registrar.canDraft && registrar.canReview && registrar.canPublish);
  assert.equal(registrar.eligibleYears[0].academicYearId, year);
  await req('publisher', base, 403, 'POST', draft);
  await req('guardian', base, 403, 'POST', draft);
  const newRecord = await req('registrar', base, 201, 'POST', draft);
  assert.ok(uuid.test(newRecord.id));
  const exact = base + '/' + newRecord.id;
  const own = member + '/' + newRecord.id;
  const linked = childOf(learner) + '/' + newRecord.id;
  assert.equal(newRecord.kind, 'BONAFIDE');
  assert.equal(newRecord.revision, 0);
  assert.equal(newRecord.state, 'DRAFT');
  assert.equal(newRecord.reference, certificate);
  await req('registrar', base, 409, 'POST', draft);
  await req('registrar', base, 403, 'GET', undefined, willow);
  await req('reviewer', staffOf(unlinked) + '/' + newRecord.id, 404);
  await req('guardian', exact, 403);
  await req('student', own, 404);
  await response('guardian', school(cedar) + linked + '/pdf', 404);

  await req('publisher', exact + '/release', 409, 'PUT', bump(0));
  await req('registrar', exact + '/approval', 403, 'PUT', bump(0));
  await req('publisher', exact + '/approval', 403, 'PUT', bump(0));
  await req('reviewer', exact + '/approval', 409, 'PUT', bump(1));
  const approval = await req('reviewer', exact + '/approval', 200, 'PUT', bump(0));
  assert.equal(approval.state, 'APPROVED');
  assert.equal(approval.revision, 1);
  await req('registrar', exact + '/release', 403, 'PUT', bump(1));
  await req('reviewer', exact + '/release', 403, 'PUT', bump(1));
  await req('publisher', exact + '/release', 409, 'PUT', bump(0));
  assert.deepEqual(await req('student', member, 200), []);
  await response('student', school(cedar) + own + '/pdf', 404);

  const released = await req('publisher', exact + '/release', 200, 'PUT', bump(1));
  assert.equal(released.state, 'RELEASED');
  assert.equal(released.revision, 2);
  assert.match(released.issuedOn, /^\d{4}-\d{2}-\d{2}$/);
  const {revision, state, ...minimal} = released;
  assert.deepEqual(await req('student', member, 200), [minimal]);
  assert.deepEqual(await req('guardian', childOf(learner), 200), [minimal]);
  assert.deepEqual(await req('student', own, 200), minimal);
  assert.deepEqual(await req('guardian', linked, 200), minimal);
  await req('guardian', own, 404);
  await req('student', linked, 404);
  await req('guardian', childOf(unlinked) + '/' + newRecord.id, 404);
  await req('guardian', childOf(foreign) + '/' + newRecord.id, 404, 'GET', undefined, willow);

  const capabilities = await req('student', member + '/capabilities', 200);
  assert.deepEqual(capabilities, {enabled: true, pdfAvailable: true});
  async function pdf(actor, suffix) {
    const download = await response(actor, school(cedar) + suffix + '/pdf', 200);
    assert.equal(download.headers.get('content-type'), 'application/pdf');
    assert.equal(download.headers.get('cache-control'), 'no-store');
    assert.equal(download.headers.get('x-content-type-options'), 'nosniff');
    assert.match(download.headers.get('content-disposition'), /^attachment;\s*filename="?eduverse-bonafide-certificate\.pdf"?$/);
    const bytes = Buffer.from(await download.arrayBuffer());
    assert.equal(bytes.subarray(0,5).toString('ascii'), '%PDF-');
    // Extract synthetic text in memory. Don't write or print a certificate or a bearer.
    const result = spawnSync('pdftotext', ['-', '-'], {input: bytes, encoding: 'utf8', timeout: 8_000, maxBuffer: 256 * 1024});
    assert.equal(result.status, 0, 'synthetic certificate PDF must be readable by Poppler');
    const text = result.stdout.normalize('NFKC').replace(/\s+/g, ' ');
    const fields = ['Bonafide certificate', 'Cedar School', 'Synthetic Certificate Learner', 'Synthetic academic year',
      'Synthetic class / A', certificate, released.issuedOn, 'no digital signature'];
    for (const [index, marker] of fields.entries()) {
      assert.ok(text.includes(marker), 'missing synthetic PDF field #' + (index + 1));
    }
    for (const omitted of ['QA-PRIVATE-001', 'Synthetic Unlinked Learner', 'Synthetic Foreign Learner', subjects.registrar]) {
      assert.ok(!text.includes(omitted), 'unexpected private field in synthetic PDF');
    }
    return text;
  }
  assert.equal(await pdf('student', own), await pdf('guardian', linked));
  await response('guardian', school(cedar) + childOf(unlinked) + '/' + newRecord.id + '/pdf', 404);
  await response('guardian', school(willow) + childOf(foreign) + '/' + newRecord.id + '/pdf', 404);
  await response(null, school(cedar) + own + '/pdf', 401);
  const lookup = '/public/schools/cedar-school/certificates/' + encodeURIComponent(certificate);
  await response(null, lookup, 401);
  // The protected fallback for an unmapped API path denies the signed request too.
  await response('student', lookup, 403);
  assert.ok(!(await (await response(null, '/public/schools/cedar-school', 200)).text()).includes(certificate));

  await req('registrar', '/students/' + learner + '/guardians', 204, 'DELETE', {subject: guardianSubject});
  await response('guardian', school(cedar) + linked + '/pdf', 404);
  await pdf('student', own);
  await req('publisher', exact + '/withdrawal', 409, 'PUT', bump(1));
  const withdrawn = await req('publisher', exact + '/withdrawal', 200, 'PUT', bump(2));
  assert.equal(withdrawn.state, 'WITHDRAWN');
  assert.equal(withdrawn.revision, 3);
  assert.deepEqual(await req('student', member, 200), []);
  await req('student', own, 404);
  await response('student', school(cedar) + own + '/pdf', 404);
  await response('guardian', school(cedar) + linked + '/pdf', 404);
  await req('publisher', exact + '/release', 409, 'PUT', bump(3));
  assert.equal((await req('publisher', exact, 200)).state, 'WITHDRAWN');
});
