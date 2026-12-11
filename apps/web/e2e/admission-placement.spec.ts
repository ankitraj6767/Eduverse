import { expect, test } from '@playwright/test';
import { attendanceCursor, attendanceDate, ids, labels, placementControl, placementCookie, placementHealth } from './admission-placement-fixture.mjs';

const origin = 'http://127.0.0.1:3024';
const base = '/workspace/' + ids.school;
const admission = base + '/admissions/' + ids.caseId;
const health = 'http://127.0.0.1:8024' + placementHealth;
type Counts = { enrollment: number; student: number; placement: number; roster: number; scopedAttempts: number; writesAttempted: number };

test('an enrolled admission opens its recorded roster and rejects a stale membership or wrong school', async ({ page, context, request, baseURL }) => {
  expect(baseURL).toBe(origin);
  const headers = { [placementControl]: '1' };
  const set = async (action: 'start' | 'revoke' | 'restore' | 'finish') =>
    expect((await request.post(health, { headers, data: { action } })).ok()).toBe(true);
  const counters = async (): Promise<Counts> => {
    const result = await request.get(health, { headers });
    expect(result.ok()).toBe(true);
    return result.json();
  };
  const neutralDenied = async (path: string) => {
    const response = await page.goto(path);
    expect(response?.status()).toBe(404);
    expect(response?.headers()['cache-control']).toContain('no-store');
    await expect(page.getByRole('heading', { name: 'This page isn’t available.', exact: true })).toBeVisible();
    await expect(page.getByRole('region', { name: 'Exact placement student', exact: true })).toHaveCount(0);
    await expect(page.getByRole('form', { name: 'Place a student', exact: true })).toHaveCount(0);
    const body = await response?.text();
    for (const value of [labels.name, labels.number, labels.original, ids.student])
      expect(body).not.toContain(value);
  };

  await set('start');
  try {
    const [name, value] = placementCookie.split('=');
    await context.addCookies([{ name: name!, value: value!, domain: '127.0.0.1', path: '/authorize', httpOnly: true }]);
    await page.goto('/workspace');
    await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
    await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
    await expect(page.getByRole('link', { name: /Fictional Enrolled Placement School/ })).toBeVisible();
    await expect(page.getByRole('link', { name: /Fictional Other Placement School/ })).toBeVisible();
    const before = await counters();
    const entry = await page.goto(admission);
    expect(entry?.status()).toBe(200);
    expect(entry?.headers()['cache-control']).toContain('no-store');
    await expect(page.getByRole('heading', { name: labels.name, exact: true })).toBeVisible();
    await expect(page.getByRole('link', { name: labels.number, exact: true })).toBeVisible();
    const continuation = page.getByRole('link', { name: 'Continue to class placement', exact: true });
    const href = await continuation.getAttribute('href');
    expect(href).toMatch(new RegExp('^' + base + '/academics\\?placement='));
    const handoff = href!;
    expect(handoff).not.toContain(ids.student);
    expect(handoff).not.toContain(ids.caseId);
    expect((await counters()).enrollment).toBe(before.enrollment + 1);
    await continuation.click();
    const student = page.getByRole('region', { name: 'Exact placement student', exact: true });
    await expect(student).toContainText(labels.name + ' (' + labels.number + ')');
    await expect(student.getByRole('link', { name: 'Back to this admission case', exact: true })).toHaveAttribute('href', admission);
    await page.getByRole('link', { name: 'View classes for ' + labels.year, exact: true }).click();
    const recorded = page.getByRole('region', { name: 'Recorded class for this year', exact: true });
    await expect(recorded).toContainText(labels.original + ' · Section A');
    const original = recorded.getByRole('link', { name: 'Open recorded class roster', exact: true });
    const originalHref = (await original.getAttribute('href'))!;
    await original.click();
    await expect(page.getByRole('region', { name: 'Class roster table', exact: true })
      .getByRole('row', { name: labels.number + ' ' + labels.name, exact: true })).toBeVisible();
    await expect(page.getByRole('region', { name: 'Placement already recorded', exact: true })).toBeVisible();
    await expect(page.getByRole('form', { name: 'Place a student', exact: true })).toHaveCount(0);

    await page.goto(originalHref.replace(ids.original, ids.other));
    await expect(student).toContainText('This is not the student’s recorded class.');
    await expect(page.getByRole('cell', { name: labels.number, exact: true })).toHaveCount(0);
    await expect(page.getByRole('form', { name: 'Place a student', exact: true })).toHaveCount(0);
    await page.getByRole('link', { name: 'Open the recorded class roster', exact: true }).click();
    await expect(page.getByRole('cell', { name: labels.number, exact: true })).toBeVisible();

    const foreign = handoff.replace('/workspace/' + ids.school + '/', '/workspace/' + ids.foreign + '/');
    const authorized = await counters();
    await neutralDenied(foreign);
    expect(await counters()).toEqual(authorized);

    await set('revoke');
    await neutralDenied(handoff);
    expect((await page.goto(admission))?.status()).toBe(404);
    expect(await counters()).toEqual(authorized);

    await set('restore');
    expect((await page.goto(originalHref))?.status()).toBe(200);
    await expect(page.getByRole('region', { name: 'Placement already recorded', exact: true })).toBeVisible();
    await expect(page.getByRole('cell', { name: labels.number, exact: true })).toBeVisible();
    expect((await counters()).writesAttempted).toBe(0);
  } finally {
    await set('finish');
  }
});

test('temporary attendance scope ambiguity keeps the exact admitted learner’s date and roster page on explicit retry', async ({page, context, request}) => {
  const headers = { [placementControl]: '1' };
  const set = async (action: 'start' | 'ambiguous' | 'clear-scope' | 'finish') =>
    expect((await request.post(health, { headers, data: { action } })).ok()).toBe(true);
  const counters = async () => (await request.get(health, { headers })).json();
  await set('start');
  try {
    const [name, value] = placementCookie.split('=');
    await context.addCookies([{ name: name!, value: value!, domain: '127.0.0.1', path: '/authorize', httpOnly: true }]);
    await page.goto('/workspace');
    await page.getByRole('button', {name:'Continue to school sign-in'}).click();
    await expect(page.getByRole('heading', {name:'Choose a school'})).toBeVisible();
    await page.goto(admission);
    await page.getByRole('link', {name:'Continue to class placement', exact:true}).click();
    await page.getByRole('link', {name:'View classes for ' + labels.year, exact:true}).click();
    await page.getByRole('link', {name:'Open recorded class attendance', exact:true}).click();
    await page.getByLabel('Attendance date', {exact:true}).fill(attendanceDate);
    await page.getByRole('button', {name:'View attendance', exact:true}).click();
    await expect(page.getByText('The student from placement is not on this roster page.')).toBeVisible();
    const next = await page.getByRole('link', {name:'Next roster page', exact:true}).getAttribute('href');
    expect(next).not.toBeNull();
    const nextUrl = new URL(next!, origin);
    expect(nextUrl.searchParams.get('after')).toBe(attendanceCursor);
    const ticket = nextUrl.searchParams.get('fromPlacement');
    expect(ticket).toBeTruthy();
    const firstRead = {date:attendanceDate, after:'', limit:'25'};
    expect((await counters()).attendanceReads).toEqual([firstRead]);

    await set('ambiguous');
    const tampered = new URL(nextUrl);
    tampered.searchParams.set('fromPlacement', ticket!.replace(/\.([A-Za-z0-9_-])([A-Za-z0-9_-]*)$/, (_match, first, rest) =>
      '.' + (first === 'A' ? 'B' : 'A') + rest));
    expect(tampered.searchParams.get('fromPlacement') === ticket).toBe(false);
    await page.goto(tampered.href);
    const genericRetry = await page.getByRole('link', {name:'Reload attendance', exact:true}).getAttribute('href');
    expect(new URL(genericRetry!, origin).searchParams.has('fromPlacement')).toBe(false);

    const failed = await page.goto(nextUrl.href);
    expect(failed?.status()).toBe(200);
    expect(failed?.headers()['cache-control']).toContain('no-store');
    await expect(page.getByRole('heading', {name:'Attendance scope could not be verified', exact:true})).toBeVisible();
    const retryHref = await page.getByRole('link', {name:'Reload attendance', exact:true}).getAttribute('href');
    expect(retryHref).not.toBeNull();
    const retry = new URL(retryHref!, origin);
    expect(retry.searchParams.get('date')).toBe(attendanceDate);
    expect(retry.searchParams.get('after')).toBe(attendanceCursor);
    expect(retry.searchParams.get('fromPlacement') === ticket).toBe(true);
    expect((await counters()).attendanceReads).toEqual([firstRead]);
    const failedBody = (await failed?.text()) ?? '';
    for (const hidden of [labels.name, labels.number, ids.student, 'Synthetic conflicting attendance scope'])
      expect(failedBody).not.toContain(hidden);
    await expect(page.getByRole('link', {name:'Jump to student from placement'})).toHaveCount(0);

    await set('clear-scope');
    await page.getByRole('link', {name:'Reload attendance', exact:true}).click();
    await expect(page.getByRole('heading', {name:'Attendance for ' + attendanceDate, exact:true})).toBeVisible();
    await expect(page.getByRole('link', {name:'Jump to student from placement', exact:true})).toHaveAttribute('href','#student-from-placement');
    const target = page.locator('#student-from-placement');
    await expect(target).toContainText(labels.name);
    await expect(target).toContainText(labels.number);
    await expect(target).toContainText('Present');
    const final = await counters();
    expect(final.attendanceReads).toEqual([firstRead, {date:attendanceDate, after:attendanceCursor, limit:'25'}]);
    expect(final.writesAttempted).toBe(0);
  } finally {
    await set('finish');
  }
});
