import { expect, test, type APIRequestContext, type Page } from '@playwright/test';

const school = '8554818c-eb0d-41af-8c34-e89ed704ac82';
const otherMemberSchool = '4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const year = '2c4aff88-e3bb-4c7b-a0f3-6edcf7d4c73f';
const classId = 'a941b6f2-b08c-4f00-8cf7-ee0903108564';
const term = '49a2ba43-f560-472a-a6e3-87d6c9e1cb29';
const scopedPath = '/workspace/' + school + '/timetable?' + new URLSearchParams({ year, class: classId, term });
const printPath = scopedPath + '&view=print';
const traceURL = 'http://127.0.0.1:8024/health/timetable-print';
const exactGet = {
  method: 'GET',
  path: `/api/v1/schools/${school}/academic-years/${year}/classes/${classId}/terms/${term}/timetable`,
};

async function signIn(page: Page) {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
}

async function useMode(request: APIRequestContext, mode: 'off' | 'ready' | 'unavailable') {
  const result = await request.post(traceURL, { data: { mode } });
  expect(result.ok()).toBe(true);
  expect(await result.json()).toEqual({ mode });
}

async function expectReads(request: APIRequestContext, count: number) {
  const result = await request.get(traceURL);
  expect(result.ok()).toBe(true);
  expect(await result.json()).toEqual({
    periods: Array.from({ length: count }, () => exactGet),
    writes: [],
  });
}

test('assigned teacher opens the exact class-and-term print view without a write', async ({ page, request }) => {
  await signIn(page);
  await page.addInitScript(() => {
    window.print = () => { document.documentElement.setAttribute('data-fixture-printed', 'true'); };
  });
  await page.goto('/workspace/' + school);
  await page.getByRole('link', { name: 'Timetable', exact: true }).click();
  await page.getByRole('link', { name: 'Select class Read Class section A', exact: true }).click();
  await page.getByRole('link', { name: 'View timetable for Assigned Term', exact: true }).click();
  const open = page.getByRole('link', { name: 'Open print view', exact: true });
  await expect(open).toHaveAttribute('href', printPath);
  try {
    await useMode(request, 'ready');
    await open.click();
    await expect(page).toHaveURL(new URL(printPath, page.url()).href);
    await expect(page.getByRole('heading', { name: 'Weekly class timetable', exact: true })).toBeVisible();
    await expect(page.getByText('Pine Teacher School', { exact: true })).toBeVisible();
    await expect(page.getByText('Read Class · Section A', { exact: true })).toBeVisible();
    await expect(page.getByText('Fixture Year', { exact: false })).toBeVisible();
    await expect(page.getByText('Assigned Term: 2025-07-01 to 2025-09-30, inclusive.', { exact: true })).toBeVisible();
    const table = page.getByRole('table', { name: 'Recurring periods for Assigned Term · Read Class · Section A' });
    await expect(table.getByRole('row')).toHaveCount(2);
    await expect(table.getByRole('cell', { name: 'FIX · Fixture Teacher Subject' })).toBeVisible();
    await expect(table.getByRole('cell', { name: '11:00 to 12:00' })).toBeVisible();
    await expect(page.getByRole('link', { name: 'Back to this timetable', exact: true })).toHaveAttribute('href', scopedPath);
    await expect(page.getByRole('link', { name: 'Check this timetable again', exact: true })).toHaveCount(0);
    await expect(page.getByRole('button', { name: 'Schedule period', exact: true })).toHaveCount(0);
    const print = page.getByRole('button', { name: 'Print this class timetable', exact: true });
    await expect(print).toBeEnabled();
    await expect(page.locator('html')).not.toHaveAttribute('data-fixture-printed', 'true');
    await print.click();
    await expect(page.locator('html')).toHaveAttribute('data-fixture-printed', 'true');
    await expectReads(request, 1);
  } finally {
    await useMode(request, 'off');
  }
});

test('an unavailable exact timetable stays private until manual same-scope retry', async ({ page, request }) => {
  await signIn(page);
  try {
    await useMode(request, 'unavailable');
    await page.goto(printPath);
    await expect(page.getByRole('heading', { name: 'Complete timetable unavailable', exact: true })).toBeVisible();
    const unavailable = page.getByRole('region', { name: 'Complete timetable unavailable', exact: true });
    await expect(unavailable.getByRole('alert')).toHaveText(
      'A complete set of periods could not be verified. No periods are shown in this preview.',
    );
    await expect(page.getByRole('table')).toHaveCount(0);
    await expect(page.getByRole('button', { name: 'Print this class timetable', exact: true })).toHaveCount(0);
    const retry = page.getByRole('link', { name: 'Check this timetable again', exact: true });
    await expect(retry).toHaveAttribute('href', printPath);
    await expect(page.getByRole('link', { name: 'Back to this timetable', exact: true })).toHaveAttribute('href', scopedPath);
    await expectReads(request, 1);

    await useMode(request, 'ready');
    await expect(retry).toBeVisible();
    await expectReads(request, 1);
    await retry.click();
    await expect(page.getByRole('table', { name: 'Recurring periods for Assigned Term · Read Class · Section A' })).toBeVisible();
    await expect(page.getByRole('button', { name: 'Print this class timetable', exact: true })).toBeEnabled();
    await expectReads(request, 2);

    // The same staff fixture normally belongs to both schools. The selected IDs belong only to Pine.
    const otherPrint = printPath.replace('/workspace/' + school + '/', '/workspace/' + otherMemberSchool + '/');
    expect((await page.goto(otherPrint))?.status()).toBe(404);
    await expect(page.getByText('FIX · Fixture Teacher Subject', { exact: true })).toHaveCount(0);
    await expect(page.getByRole('button', { name: 'Print this class timetable', exact: true })).toHaveCount(0);
    await expectReads(request, 2);
  } finally {
    await useMode(request, 'off');
  }
});

test('ordinary assigned weekly timetable requires an explicit exact retry after an unavailable read', async ({ page, request }) => {
  await signIn(page);
  try {
    await useMode(request, 'unavailable');
    await page.goto(scopedPath);
    const unavailable = page.getByRole('region', { name: 'Assigned weekly timetable could not be verified' });
    await expect(unavailable.getByRole('alert')).toBeVisible();
    await expect(page.getByRole('table')).toHaveCount(0);
    await expect(page.getByRole('link', { name: 'Open print view', exact: true })).toHaveCount(0);
    await expect(page.getByRole('button', { name: 'Schedule period', exact: true })).toHaveCount(0);
    const retry = page.getByRole('link', { name: 'Retry this weekly timetable', exact: true });
    await expect(retry).toHaveAttribute('href', scopedPath);
    await expectReads(request, 1);

    await useMode(request, 'ready');
    await expect(retry).toBeVisible();
    await expectReads(request, 1);
    await retry.click();
    await expect(page.getByRole('region', { name: 'Weekly timetable periods', exact: true })).toBeVisible();
    await expect(page.getByRole('cell', { name: 'FIX · Fixture Teacher Subject' })).toBeVisible();
    await expect(page.getByRole('button', { name: 'Schedule period', exact: true })).toHaveCount(0);
    await expectReads(request, 2);

    const wrong = new URL(scopedPath, page.url());
    wrong.searchParams.set('class', '39c4ea4e-76c6-4e60-b310-057cf50cce24');
    expect((await page.goto(wrong.href))?.status()).toBe(404);
    await expect(page.getByText('FIX · Fixture Teacher Subject', { exact: true })).toHaveCount(0);
    await expectReads(request, 2);
  } finally {
    await useMode(request, 'off');
  }
});


test('a partial assignment list never opens the timetable until a same-school retry proves it', async ({ page, request }) => {
  // This other membership shares the class IDs in the synthetic assignments API,
  // but has no timetable authority for them.
  const homeworkSchool = 'c39b7dea-600e-4094-93e4-1be402f6bba9';
  const health = 'http://127.0.0.1:8024/health/timetable-assignment';
  const get = (path: string) => ({ method: 'GET', path });
  const assignment = (tenant: string) => get('/api/v1/schools/' + tenant + '/my-classes');
  const terms = (tenant: string) => get(`/api/v1/schools/${tenant}/academic-years/${year}/classes/${classId}/timetable-terms`);
  async function setMode(mode: 'off' | 'partial' | 'ready') {
    const result = await request.post(health, { data: { mode } });
    expect(result.ok()).toBe(true);
    expect(await result.json()).toEqual({ mode });
  }
  async function reads(expected: { method: string; path: string }[]) {
    const result = await request.get(health);
    expect(result.ok()).toBe(true);
    expect(await result.json()).toEqual({ calls: expected });
  }

  await signIn(page);
  try {
    await setMode('partial');
    await page.goto(scopedPath);
    const unavailable = page.getByRole('region', { name: 'Class assignments could not be verified', exact: true });
    await expect(unavailable.getByRole('alert')).toHaveText('No classes, terms or periods are shown until your assignments can be verified.');
    await expect(page.getByText('Unverified partial class fixture', { exact: false })).toHaveCount(0);
    await expect(page.getByText('FIX · Fixture Teacher Subject', { exact: true })).toHaveCount(0);
    await expect(page.getByRole('region', { name: 'Academic terms', exact: true })).toHaveCount(0);
    await expect(page.getByRole('table')).toHaveCount(0);
    const retry = unavailable.getByRole('link', { name: 'Retry this timetable', exact: true });
    await expect(retry).toHaveAttribute('href', scopedPath);
    await reads([assignment(school)]);

    await setMode('ready');
    await expect(unavailable).toBeVisible();
    await reads([assignment(school)]);
    await retry.click();
    await expect(page).toHaveURL(new URL(scopedPath, page.url()).href);
    await expect(page.getByRole('cell', { name: 'FIX · Fixture Teacher Subject', exact: true })).toBeVisible();
    await expect(unavailable).toHaveCount(0);
    await reads([assignment(school), assignment(school), terms(school), exactGet]);

    const other = scopedPath.replace('/workspace/' + school + '/', '/workspace/' + homeworkSchool + '/');
    expect((await page.goto(other))?.status()).toBe(404);
    await expect(page.getByText('FIX · Fixture Teacher Subject', { exact: true })).toHaveCount(0);
    await expect(page.getByRole('link', { name: 'Open print view', exact: true })).toHaveCount(0);
    await reads([assignment(school), assignment(school), terms(school), exactGet, assignment(homeworkSchool), terms(homeworkSchool)]);
  } finally {
    await setMode('off');
  }
});
