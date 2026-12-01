import { expect, test, type Page } from '@playwright/test';

const school = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const base = school + '/student';
const feedbackAssignment = '6f42badb-3d23-4f62-889c-b5b24620419c';
const foreignAssignment = '7b10f695-dfdd-4bd4-96c3-132d86027a17';
const stats = 'http://127.0.0.1:8024/health/student-homework-feedback';

async function login(page: Page) {
  await page.goto('/workspace');
  await page.getByRole('button', {name: 'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading', {name: 'Choose a school'})).toBeVisible();
}
test('student explicitly reads exact released plain-text feedback; stale/unreleased versions stay private', async ({page, context, request}) => {
  await context.addCookies([{ name: 'fixture-student', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await login(page);
  await page.goto(base);
  const initial = await (await request.get(stats)).json();
  await page.getByRole('link', {name: 'Open Describe a fictional landmark'}).click();
  const view = page.getByRole('link', {name: 'View feedback', exact: true});
  await expect(view).toHaveCount(0);
  await page.getByRole('textbox', {name: 'Answer (plain text)'}).fill('Fictional homework text');
  await page.getByRole('button', {name: 'Submit answer', exact: true}).click();
  await expect(page.getByRole('status')).toHaveText('Your answer was submitted.');
  await expect(view).toBeVisible();
  await view.hover();
  expect(await (await request.get(stats)).json()).toEqual(initial);

  const first = await view.getAttribute('href');
  expect(first).toContain('revision=1');
  const navigate = page.waitForResponse((response) => response.url().includes('/feedback?') && response.request().isNavigationRequest());
  await view.click();
  expect((await navigate).headers()['cache-control']).toContain('no-store');
  await expect(page.getByText('0 / 10', {exact: false})).toBeVisible();
  await expect(page.getByText('<em>Fictional teacher feedback</em>', {exact: false})).toBeVisible();
  await expect(page.locator('em', {hasText: 'Fictional teacher feedback'})).toHaveCount(0);
  expect(await page.content()).not.toContain('never-expose-fixture-staff-identity');
  const runCount = async () => (await (await request.get(stats)).json()).length as number;

  await page.getByRole('link', {name: 'Back to assignment'}).click();
  await page.getByRole('textbox', {name: 'Answer (plain text)'}).fill('Revised fictional text');
  await page.getByRole('button', {name: 'Submit revised answer', exact: true}).click();
  await expect(view).toHaveAttribute('href', /revision=2/);
  const second = await view.getAttribute('href');
  const beforeStale = await runCount();
  await page.goto(first!);
  await expect(page.getByText('The assignment or answer changed', {exact: false})).toBeVisible();
  await page.goto(second!.replace(/assignment=[a-f0-9]{64}/, 'assignment=' + '0'.repeat(64)));
  await expect(page.getByText('The assignment or answer changed', {exact: false})).toBeVisible();
  expect((await page.goto(second!.replace(feedbackAssignment, foreignAssignment)))?.status()).toBe(404);
  expect(await runCount()).toBe(beforeStale);

  try {
    const absent = page.getByText('No feedback has been released for this version of your answer.', {exact: true});
    const changed = page.getByText('The assignment or answer changed. Return to the assignment to view its current feedback.', {exact: true});
    for (const mode of ['absent', 'mismatch', 'unpublished'] as const) {
      expect((await request.post(stats, {data: {mode}})).ok()).toBeTruthy();
      await page.goto(second!);
      // The mismatch fixture returns published feedback for a newer revision, not an absence.
      await expect(mode === 'mismatch' ? changed : absent, mode).toBeVisible();
      await expect(mode === 'mismatch' ? absent : changed, mode).toHaveCount(0);
      await expect(page.getByText('Score:', {exact: true})).toHaveCount(0);
      await expect(page.getByText('Fictional teacher feedback', {exact: false})).toHaveCount(0);
    }
    await request.post(stats, {data: {mode: 'denied'}});
    await page.goto(second!);
    await expect(page.getByText('Feedback is not available with your current access.')).toBeVisible();
    await request.post(stats, {data: {mode: 'blank'}});
    await page.goto(second!);
    await expect(page.getByText('No written comment was released.')).toBeVisible();
    await expect(page.getByText('0 / 10', {exact: false})).toBeVisible();
  } finally { await request.post(stats, {data: {mode: 'released'}}); }
});

test('a staff member without a student link cannot trigger a feedback API request', async ({page, request}) => {
  await login(page);
  const before = await (await request.get(stats)).json();
  expect((await page.goto(base + '/' + feedbackAssignment + '/feedback?assignment=' + 'a'.repeat(64) + '&revision=1'))?.status()).toBe(404);
  expect(await (await request.get(stats)).json()).toEqual(before);
});
