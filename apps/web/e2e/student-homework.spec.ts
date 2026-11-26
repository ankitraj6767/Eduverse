import { expect, test } from '@playwright/test';

const orchard = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const summit = '/workspace/18fb5383-c059-4782-b33f-052a73d8f850';
const base = orchard + '/student';

test('student sees own published homework, saves plain text, and reloads stale revisions', async ({ page, context }) => {
  await context.addCookies([{ name: 'fixture-student', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await page.goto(orchard);
  await page.getByRole('link', { name: 'Student workspace' }).click();
  await expect(page.getByRole('heading', { name: 'Student workspace' })).toBeVisible();
  await expect(page.getByText('Signed in as Fixture Student.')).toBeVisible();
  await expect(page.getByText('Hidden student number')).toHaveCount(0);
  await expect(page.getByRole('link', { name: 'Open Other classroom assignment' })).toHaveCount(0);
  expect((await page.goto(summit + '/student'))?.status()).toBe(404);
  expect((await page.goto(base + '?work=7b10f695-dfdd-4bd4-96c3-132d86027a17'))?.status()).toBe(404);
  await page.goto(base);
  await page.getByRole('link', { name: 'Open Explain the experiment' }).click();
  await expect(page.getByText('<em>Write one paragraph</em>', { exact: true })).toBeVisible();
  await expect(page.locator('em', { hasText: 'Write one paragraph' })).toHaveCount(0);
  const stale = await context.newPage();
  await stale.goto(page.url());
  const answer = page.getByRole('textbox', { name: 'Answer (plain text)' });
  const staleAnswer = stale.getByRole('textbox', { name: 'Answer (plain text)' });
  await expect(staleAnswer).toHaveValue('');
  const sample = '<img src=x onerror=alert(1)>\nThe sample cooled over time.';
  await answer.fill(sample);
  await page.getByRole('button', { name: 'Submit answer', exact: true }).click();
  await expect(page.getByRole('status')).toHaveText('Your answer was submitted.');
  await expect(page.getByRole('button', { name: 'Submit revised answer' })).toBeEnabled();
  await expect(page.locator('img[src="x"]')).toHaveCount(0);
  await staleAnswer.fill('My unsaved draft');
  await stale.getByRole('button', { name: 'Submit answer', exact: true }).click();
  await expect(stale.getByRole('form', { name: 'Your written answer' }).getByRole('alert')).toContainText('A newer answer was already saved');
  await expect(staleAnswer).toHaveValue('My unsaved draft');
  await stale.getByRole('button', { name: 'Reload latest answer' }).click();
  await expect(staleAnswer).toHaveValue(sample);
  await staleAnswer.fill('My revised answer');
  await stale.getByRole('button', { name: 'Submit revised answer' }).click();
  await expect(stale.getByRole('status')).toHaveText('Your answer was submitted.');

  await page.goto(base);
  await page.getByRole('link', { name: 'Open Closed reading exercise' }).click();
  await answer.fill('A late answer');
  await page.getByRole('button', { name: 'Submit answer', exact: true }).click();
  await expect(page.getByRole('form', { name: 'Your written answer' }).getByRole('alert')).toContainText('deadline has passed');
  await expect(page.getByRole('button', { name: 'Submit answer', exact: true })).toBeDisabled();
  await expect(answer).toHaveValue('A late answer');
});

test('staff without an exact student link cannot open the student workspace', async ({ page }) => {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
  await page.goto(orchard);
  await expect(page.getByRole('link', { name: 'Student workspace' })).toHaveCount(0);
  expect((await page.goto(base))?.status()).toBe(404);
  await expect(page.getByRole('heading', { name: 'Student workspace' })).toHaveCount(0);
});
