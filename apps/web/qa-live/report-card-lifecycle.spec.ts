import { readFile } from 'node:fs/promises';
import { expect, test } from '@playwright/test';

const origin = 'http://127.0.0.1:8080';
const cedar = '/api/v1/schools/ab100000-0000-4000-8000-000000000001';
const willow = '/api/v1/schools/ab100000-0000-4000-8000-000000000002';
const year = 'ab720000-0000-4000-8000-000000000001';
const nextYear = 'ab720000-0000-4000-8000-000000000002';
const term = 'ab740000-0000-4000-8000-000000000001';
const cls = 'ab730000-0000-4000-8000-000000000001';
const nextClass = 'ab730000-0000-4000-8000-000000000002';
const student = 'ab710000-0000-4000-8000-000000000001';
const unlinked = 'ab710000-0000-4000-8000-000000000002';
const otherYear = 'ab720000-0000-4000-8000-000000000003';
const otherTerm = 'ab740000-0000-4000-8000-000000000002';
const otherStudent = 'ab710000-0000-4000-8000-000000000003';
type Actor = 'registrar' | 'reviewer' | 'publisher' | 'guardian' | 'student';

test('signed sessions preserve the private published report across corrections and promotion', async () => {
  const fixture = process.env.EDUVERSE_SMOKE_REPORT_CARD_FIXTURE;
  if (!fixture) throw new Error('Run the optional disposable report-card fixture first.');
  const {tokens, guardianSubject} = JSON.parse(await readFile(fixture, 'ascii')) as {
    tokens: Record<Actor, string>; guardianSubject: string;
  };
  async function req(actor: Actor, expected: number, path: string, method = 'GET', payload?: object) {
    const token = tokens[actor];
    if (typeof token !== 'string' || token.split('.').length !== 3) throw new Error('Missing synthetic bearer for ' + actor);
    const headers = new Headers({Authorization: 'Bearer ' + token});
    if (payload) headers.set('Content-Type', 'application/json');
    const result = await fetch(origin + path, {
      method, headers, body: payload ? JSON.stringify(payload) : undefined,
      redirect: 'error', signal: AbortSignal.timeout(5_000),
    });
    expect(result.status, actor + ' ' + method + ' ' + path).toBe(expected);
    return result;
  }

  const scope = cedar + '/academic-years/' + year + '/terms/' + term;
  const report = scope + '/students/' + student + '/report-card';
  const review = report + '/review';
  const own = scope + '/my-report-card';
  const child = own + '/children/' + student;
  const childList = cedar + '/my-report-cards/children/' + student;
  const templates = cedar + '/report-card-templates';
  const source = cedar + '/academic-years/' + year + '/classes/' + cls + '/attendance/';
  const template = {
    key: 'qa-lifecycle', label: 'Synthetic first template', expectedVersion: 0,
    sections: [{kind: 'ATTENDANCE_SUMMARY', heading: 'Attendance'}, {kind: 'TEACHER_REMARKS', heading: 'Remarks'}],
  };
  const cardBody = (templateId: string, expectedRevision: number, teacherRemarks: string) =>
    ({templateId, expectedRevision, teacherRemarks});
  const decision = (action: string, expectedReviewRevision: number, version: number) =>
    ({action, expectedReviewRevision, version});
  async function family(actor: 'student' | 'guardian') {
    const response = await req(actor, 200, actor === 'student' ? own : child);
    expect(response.headers.get('cache-control')).toBe('no-store');
    const card = await response.json();
    expect(card).not.toHaveProperty('studentId');
    expect(card).not.toHaveProperty('cardRevision');
    return card;
  }

  await req('registrar', 200, source + '2025-03-04/' + student, 'PUT', {status: 'PRESENT', expectedRevision: 0});
  await req('registrar', 200, source + '2025-07-20/' + student, 'PUT', {status: 'ABSENT', expectedRevision: 0});
  const firstTemplate = (await (await req('registrar', 201, templates, 'POST', template)).json()).id;
  const drafted = await (await req('registrar', 200, report, 'PUT', cardBody(firstTemplate, 0, 'Original synthetic remarks'))).json();
  expect(drafted).toMatchObject({version: 1, content: {attendance: [{status: 'PRESENT', recordedDays: 1}]}});
  const otherClassReport = report.replace(student, unlinked);
  await req('registrar', 200, otherClassReport, 'PUT', cardBody(firstTemplate, 0, 'Unlinked synthetic remarks'));
  await req('reviewer', 404, otherClassReport + '/review');
  await req('registrar', 403, willow + `/academic-years/${otherYear}/terms/${otherTerm}/students/${otherStudent}/report-card`);
  await req('guardian', 403, report);
  await req('guardian', 404, own);
  await req('student', 404, child);
  await req('guardian', 404, child.replace(student, unlinked));
  await req('guardian', 404, willow + `/academic-years/${otherYear}/terms/${otherTerm}/my-report-card/children/${otherStudent}`);

  await req('registrar', 403, review, 'PUT', decision('APPROVE', 0, 1));
  await req('publisher', 403, review, 'PUT', decision('APPROVE', 0, 1));
  await req('reviewer', 403, review, 'PUT', decision('RELEASE', 0, 1));
  await req('publisher', 409, review, 'PUT', decision('RELEASE', 0, 1));
  await req('reviewer', 200, review, 'PUT', decision('APPROVE', 0, 1));
  await req('guardian', 404, child);
  await req('student', 404, own);
  await req('publisher', 200, review, 'PUT', decision('RELEASE', 1, 1));
  const published = await family('guardian');
  expect(published).toMatchObject({
    version: 1, classLabel: 'QA source class', templateLabel: 'Synthetic first template',
    attendance: [{status: 'PRESENT', recordedDays: 1}], teacherRemarks: 'Original synthetic remarks',
  });
  expect(await family('student')).toEqual(published);

  await req('registrar', 200, source + '2025-03-04/' + student, 'PUT', {status: 'LATE', expectedRevision: 1});
  const revisedTemplate = (await (await req('registrar', 201, templates, 'POST',
    {...template, label: 'Synthetic revised template', expectedVersion: 1})).json()).id;
  expect(await family('guardian')).toEqual(published);
  const correction = await (await req('registrar', 200, report, 'PUT', cardBody(revisedTemplate, 1, 'Corrected synthetic remarks'))).json();
  expect(correction).toMatchObject({version: 2, content: {attendance: [{status: 'LATE', recordedDays: 1}]}});
  expect(await family('guardian')).toEqual(published);
  await req('reviewer', 200, review, 'PUT', decision('APPROVE', 2, 2));
  expect(await family('guardian')).toEqual(published);
  await req('publisher', 409, review, 'PUT', decision('RELEASE', 2, 2));
  await req('publisher', 200, review, 'PUT', decision('RELEASE', 3, 2));
  const updated = await family('guardian');
  expect(updated).toMatchObject({
    version: 2, classLabel: 'QA source class', templateLabel: 'Synthetic revised template',
    attendance: [{status: 'LATE', recordedDays: 1}], teacherRemarks: 'Corrected synthetic remarks',
  });
  const old = await (await req('registrar', 200, report + '?version=1')).json();
  expect(old).toMatchObject({version: 1, content: {
    attendance: [{status: 'PRESENT', recordedDays: 1}], templateLabel: 'Synthetic first template',
  }});

  const placement = cedar + '/students/' + student + '/placements';
  await req('registrar', 200, cedar + `/academic-years/${year}/students/${student}/promotion`, 'PUT',
    {targetYearId: nextYear, targetClassId: nextClass});
  expect(await (await req('registrar', 200, placement)).json()).toEqual(expect.arrayContaining([
    expect.objectContaining({yearId: year, classId: cls}), expect.objectContaining({yearId: nextYear, classId: nextClass}),
  ]));
  expect(await family('guardian')).toEqual(updated);
  expect(await (await req('guardian', 200, childList)).json()).toMatchObject([{termId: term, version: 2}]);

  await req('registrar', 204, cedar + '/students/' + student + '/guardians', 'DELETE', {subject: guardianSubject});
  await req('guardian', 404, child);
  await req('guardian', 404, childList);
  expect(await family('student')).toEqual(updated);
});
