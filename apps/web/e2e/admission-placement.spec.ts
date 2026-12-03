import { expect, test } from '@playwright/test';
import { ids, labels, placementControl, placementCookie, placementHealth } from './admission-placement-fixture.mjs';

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
