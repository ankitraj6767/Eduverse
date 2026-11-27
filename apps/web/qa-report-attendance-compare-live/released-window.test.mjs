import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';

const base = 'http://127.0.0.1:8080/api/v1/schools/';
const cedar = 'ab100000-0000-4000-8000-000000000001', willow = 'ab100000-0000-4000-8000-000000000002';
const id = (part, n = 1) => 'ad940000-0000-4000-800' + part + '-' + String(n).padStart(12, '0');
const [year, term, cls, learner, template, card] = [1, 2, 3, 4, 5, 6].map(part => id(part));
const stem = '/academic-years/' + year + '/terms/' + term;
const path = stem + '/students/' + learner + '/report-card';
const source = (version, compare) => path + '/source-review?version=' + version +
  (compare === undefined ? '' : '&compareAttendance=' + compare);
const review = path + '/review';
const own = stem + '/my-report-card';
const linked = own + '/children/' + learner;
const batch = day => '/academic-years/' + year + '/classes/' + cls + '/attendance/' + day + '/batch';
const identical = [{status: 'ABSENT', recordedDays: 1}, {status: 'PRESENT', recordedDays: 1}];
const remarks = 'Synthetic attendance proof';
const uuid = /^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/;
const sourceMarker = (version, attendanceSources = 'NOT_VERSIONED') => ({version, examSources: 'NOT_INCLUDED', attendanceSources});

test('signed exact released attendance comparison detects same-count row changes without altering family reports', {timeout: 75_000}, async () => {
  const fixture = process.env.EDUVERSE_SMOKE_REPORT_ATTENDANCE_COMPARE_FIXTURE;
  if (!fixture) throw new Error('Prepare the disposable signed attendance comparison fixture first.');
  const {tokens} = JSON.parse(await readFile(fixture, 'ascii'));
  const slots = {author: 'registrar', approver: 'reviewer', publisher: 'publisher', guardian: 'guardian', learner: 'student'};
  function token(actor) {
    const raw = tokens?.[slots[actor]];
    if (typeof raw !== 'string' || !/^[-\w]+\.[-\w]+\.[-\w]+$/.test(raw)) throw new Error('Missing synthetic bearer for ' + actor);
    return raw;
  }
  const subjects = Object.keys(slots).map(actor => JSON.parse(Buffer.from(token(actor).split('.')[1], 'base64url')).sub);
  assert.equal(new Set(subjects).size, 5, 'different signer subjects');
  assert.ok(subjects.every(value => uuid.test(value)));
  const privateFields = /"(?:attendanceEvidence|evidenceDigest|formatVersion|digest|salt|termStart|termEnd|capturedAt|sourceCapturedAt|sessionDate)"\s*:/i;
  const protectedText = /(?:2025-02-0[12]|2025-08-01|Synthetic Unrelated Peer)/;
  const noStore = response => response.headers.get('cache-control')?.split(',').some(value => value.trim().toLowerCase() === 'no-store');

  async function req(actor, route, expected, {method = 'GET', payload, school = cedar, pdf = false} = {}) {
    const headers = new Headers();
    if (actor) headers.set('Authorization', 'Bearer ' + token(actor));
    if (payload) headers.set('Content-Type', 'application/json');
    const reply = await fetch(base + school + route, {
      method, headers, body: payload ? JSON.stringify(payload) : undefined, redirect: 'error', signal: AbortSignal.timeout(8_000),
    });
    const label = (actor ?? 'anonymous') + ' ' + method + (route.includes('/attendance/') ? ' old attendance' : ' exact report');
    assert.ok((Array.isArray(expected) ? expected : [expected]).includes(reply.status), label + ': unexpected status ' + reply.status);
    if (reply.status >= 400) return null;
    if (route.includes('report-card') && method === 'GET') assert.ok(noStore(reply), label + ': cache');
    if (pdf) {
      assert.equal(reply.headers.get('content-type'), 'application/pdf');
      assert.match(reply.headers.get('content-disposition'), /Eduverse-Report-Card\.pdf/);
      assert.equal(reply.headers.get('x-content-type-options'), 'nosniff');
      const bytes = Buffer.from(await reply.arrayBuffer());
      assert.ok(bytes.length > 500 && bytes.length < 2_000_000);
      assert.equal(bytes.subarray(0, 5).toString('ascii'), '%PDF-');
      const extracted = spawnSync('pdftotext', ['-layout', '-', '-'], {input: bytes, encoding: 'utf8', timeout: 5000, maxBuffer: 128 * 1024});
      assert.equal(extracted.status, 0, 'local pdftotext and report font setup required');
      const text = extracted.stdout.normalize('NFKC').replace(/\s+/g, ' ').trim();
      assert.ok(text.includes(remarks) && text.includes('Absent') && text.includes('Present'));
      assert.ok(!protectedText.test(text), 'no individual attendance date or peer in report PDF');
      return text;
    }
    const text = await reply.text();
    if (route.includes('report-card')) {
      assert.ok(!privateFields.test(text) && !protectedText.test(text) && !subjects.some(value => text.includes(value)), label + ': internal evidence leaked');
    }
    return JSON.parse(text);
  }

  const pdf = (actor, version, expected = 200) => req(actor, (actor === 'guardian' ? linked : own) + '/pdf?version=' + version, expected, {pdf: true});
  const save = (actor, expectedRevision, status = 200, school = cedar) =>
    req(actor, path, status, {method: 'PUT', payload: {templateId: template, expectedRevision, teacherRemarks: remarks}, school});
  const decision = (actor, action, expectedReviewRevision, version, status = 200) =>
    req(actor, review, status, {method: 'PUT', payload: {action, expectedReviewRevision, version}});

  await req(null, source(1, 'true'), 401);
  await req('author', source(1, 'true'), 403); // actual attendance staff but no reports.cards.publish
  await req('guardian', source(1, 'true'), 403);
  await req('learner', source(1, 'true'), 403);
  await save('guardian', 1, 403);
  await save('approver', 1, 403);
  await save('author', 1, 404, willow);
  await req('publisher', source(1, 'true'), 404, {school: willow});
  await req('author', path + '/attendance-evidence', [403, 404]);
  const legacy = await req('author', path + '?version=1', 200);
  assert.equal(legacy.id, card);
  assert.equal(legacy.cardRevision, 1);
  assert.deepEqual(legacy.content.attendance, identical);
  const family = await req('guardian', linked, 200);
  assert.equal(family.version, 1);
  assert.deepEqual(family.attendance, identical);
  assert.deepEqual(await req('learner', own, 200), family);
  assert.deepEqual(await req('publisher', source(1, 'true'), 200), sourceMarker(1));
  assert.deepEqual(await req('publisher', source(1), 200), sourceMarker(1));
  const originalPDF = await pdf('guardian', 1);
  assert.match(originalPDF, /Revision 1\b/);
  assert.equal(await pdf('learner', 1), originalPDF);

  const second = await save('author', 1);
  assert.deepEqual(second, {id: card, templateId: template, cardRevision: 2, version: 2, content: legacy.content});
  await save('author', 1, 409);
  await req('publisher', source(2, 'true'), 404);
  assert.deepEqual(await req('guardian', linked, 200), family);
  assert.equal(await pdf('guardian', 1), originalPDF);
  await decision('author', 'APPROVE', 2, 2, 403);
  assert.deepEqual(await decision('approver', 'APPROVE', 2, 2),
    {review: {reviewRevision: 3, approvedVersion: 2, releasedVersion: 1}, current: second});
  assert.deepEqual(await decision('publisher', 'RELEASE', 3, 2),
    {review: {reviewRevision: 4, approvedVersion: 2, releasedVersion: 2}, current: second});

  const compare = (expected, actor = 'publisher') =>
    req(actor, source(2, 'true'), 200).then(row => assert.deepEqual(row, sourceMarker(2, expected)));
  const legacyMarker = async (actor = 'publisher') => {
    for (const flag of [undefined, 'false']) assert.deepEqual(await req(actor, source(2, flag), 200), sourceMarker(2));
  };
  for (const value of ['', 'TRUE', '1', '%20true', 'true%2Cfalse', 'true&compareAttendance=true', 'false&compareAttendance=true']) {
    await req('publisher', source(2, value), 400);
  }
  await req('publisher', source(1, 'true'), 404);
  await compare('CAPTURED_ROWS_MATCH');
  await compare('UNAVAILABLE', 'approver'); // same report authority, but no independent attendance.read
  await legacyMarker();
  await legacyMarker('approver');
  const releasedFamily = {...family, version: 2};
  assert.deepEqual(await req('guardian', linked, 200), releasedFamily);
  assert.deepEqual(await req('learner', own, 200), releasedFamily);
  await pdf('guardian', 1, 404);
  const baselinePDF = await pdf('guardian', 2);
  assert.equal(baselinePDF.replace(/Revision 2\b/, 'Revision 1'), originalPDF);

  // Only the original authorized attendance routes write the exact two source rows.
  // No totals, claims about coverage or delivery, or family content should change here.
  for (const [day, status] of [['2025-02-01', 'ABSENT'], ['2025-02-02', 'PRESENT']]) {
    assert.deepEqual(await req('author', batch(day), 200, {method: 'PUT', payload: {
      marks: [{studentId: learner, status, expectedRevision: 1}],
    }}), {marks: [{studentId: learner, status, revision: 2}]});
  }
  await compare('CAPTURED_ROWS_DIFFER');
  await legacyMarker();
  await compare('UNAVAILABLE', 'approver');
  const third = await save('author', 2);
  assert.deepEqual(third, {...second, cardRevision: 3, version: 3});
  await req('publisher', source(3, 'true'), 404);
  await req('publisher', source(1, 'true'), 404);
  await compare('CAPTURED_ROWS_DIFFER');
  assert.deepEqual(await req('author', path + '?version=1', 200), {...legacy, cardRevision: 3});
  assert.deepEqual(await req('author', path + '?version=2', 200), {...second, cardRevision: 3});
  assert.deepEqual(await req('guardian', linked, 200), releasedFamily);
  assert.equal(await pdf('guardian', 2), baselinePDF);
  await pdf('guardian', 3, 404);

  const toggle = (enabled, expectedRevision) => req('author', '/modules/attendance', 200, {
    method: 'PUT', payload: {enabled, expectedRevision},
  });
  await toggle(false, 0);
  await compare('UNAVAILABLE');
  await legacyMarker();
  await req('guardian', linked, 404); // existing family eligibility, not side effect of compare
  await toggle(true, 1);
  await compare('CAPTURED_ROWS_DIFFER');
  await legacyMarker();
  assert.deepEqual(await req('guardian', linked, 200), releasedFamily);
  assert.deepEqual(await req('learner', own, 200), releasedFamily);
  assert.equal(await pdf('guardian', 2), baselinePDF);
  assert.equal(await pdf('learner', 2), baselinePDF);
});
