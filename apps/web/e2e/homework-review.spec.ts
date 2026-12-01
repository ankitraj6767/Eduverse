import { expect, test, type Page } from '@playwright/test';

const admin = '4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const reader = 'c39b7dea-600e-4094-93e4-1be402f6bba9';
const unprivileged = '18fb5383-c059-4782-b33f-052a73d8f850';
const adminYear = 'dc8631a2-0982-43d0-aa14-5c945dbfb16b', adminClass = '6f58fcb6-086d-4bb1-884a-f7f39e5f8f76';
const readerYear = '2c4aff88-e3bb-4c7b-a0f3-6edcf7d4c73f', readerClass = 'cc7179b4-2e10-4c28-ac76-543144c29a27';
const adminHomework = '02f14853-f32d-4eea-ad2a-5466a065bf07';
const readerHomework = '2b193867-ca82-4711-aaaf-68671af0d3e2';
const firstStudent = '10814656-0bd8-4a7d-9b76-64a4c694ab78';
const answerText = '<strong>Fixture answer, shown as text.</strong>';
const feedbackText = '<strong>Give one more example.</strong>';
const reviewPath = (school: string, year: string, cls: string, work: string, student?: string) =>
  '/workspace/' + school + '/homework/' + work + '/submissions?' +
  new URLSearchParams({ year, class: cls, ...(student ? { student } : {}) });
const adminPath = reviewPath(admin, adminYear, adminClass, adminHomework);

async function login(page: Page) {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
}

test('submission review is exact-class scoped, and a reader sees plain text without grading controls', async ({ page }) => {
  await login(page);
  expect((await page.goto(reviewPath(unprivileged, adminYear, adminClass, adminHomework)))?.status()).toBe(404);
  expect((await page.goto(reviewPath(reader, adminYear, adminClass, adminHomework)))?.status()).toBe(404);
  expect((await page.goto(reviewPath(reader, readerYear, readerClass, adminHomework)))?.status()).toBe(404);
  const readonly = reviewPath(reader, readerYear, readerClass, readerHomework);
  await page.goto(readonly);
  await expect(page.getByRole('heading', { name: 'Review homework submissions' })).toBeVisible();
  await expect(page.getByText(answerText, { exact: true })).toHaveCount(0);
  await page.getByRole('link', { name: 'Review submission for Fixture Review Learner' }).click();
  await expect(page.getByText(answerText, { exact: true })).toBeVisible();
  await expect(page.locator('strong').filter({ hasText: 'Fixture answer, shown as text.' })).toHaveCount(0);
  await expect(page.getByText('You have read-only review access.')).toBeVisible();
  await expect(page.getByRole('form', { name: 'Save feedback draft' })).toHaveCount(0);
  await expect(page.getByRole('form', { name: 'Feedback visibility' })).toHaveCount(0);
  await expect(page.locator('body')).not.toContainText('private-review-fixture@example.test');

  const missing = await page.goto(readonly + '&student=1177c54d-8db3-4ad4-8ba8-16fa4114c6ac');
  expect(missing?.status()).toBe(404);
});

test('grade draft, explicit release, stale feedback, and withdrawal remain separate', async ({ page, context, request }) => {
  await login(page);
  const classPath = '/workspace/' + admin + '/homework?' + new URLSearchParams({ year: adminYear, class: adminClass });
  await page.goto(classPath);
  const link = page.getByRole('link', { name: 'Review submissions for Fixture review assignment' });
  await expect(link).toHaveAttribute('href', adminPath);
  await link.click();
  await page.getByRole('link', { name: 'Review submission for Fixture Review Learner' }).click();
  const details = reviewPath(admin, adminYear, adminClass, adminHomework, firstStudent);
  await expect(page).toHaveURL(details);

  const standby = await context.newPage();
  await standby.goto(details);
  const grade = page.getByRole('form', { name: 'Save feedback draft' });
  const oldGrade = standby.getByRole('form', { name: 'Save feedback draft' });
  await expect(grade.getByLabel('Score', { exact: true })).toBeEnabled();
  await expect(page.getByRole('button', { name: 'Release feedback' })).toHaveCount(0);
  await grade.getByLabel('Score', { exact: true }).fill('11');
  await grade.getByLabel('Maximum score').fill('10');
  await grade.getByLabel('Comment (optional)').fill(feedbackText);
  await grade.getByRole('button', { name: 'Save draft feedback' }).click();
  await expect(page.getByRole('alert').filter({ hasText: 'whole-number score' })).toBeVisible();
  await expect(grade.getByLabel('Comment (optional)')).toHaveValue(feedbackText);
  await grade.getByLabel('Score', { exact: true }).fill('8');
  await grade.getByRole('button', { name: 'Save draft feedback' }).click();
  await expect(page.getByRole('status').filter({ hasText: 'Feedback saved as a draft.' })).toBeVisible();
  await expect(page.getByText('Draft, not visible to the student.')).toBeVisible();
  await expect(page.getByRole('paragraph').filter({ hasText: feedbackText })).toBeVisible();
  await expect(page.locator('strong').filter({ hasText: 'Give one more example.' })).toHaveCount(0);

  await oldGrade.getByLabel('Score', { exact: true }).fill('7');
  await oldGrade.getByLabel('Maximum score').fill('10');
  await oldGrade.getByRole('button', { name: 'Save draft feedback' }).click();
  await expect(standby.getByRole('alert').filter({ hasText: 'submission or feedback changed' })).toBeVisible();
  await standby.getByRole('button', { name: 'Reload submission' }).click();
  await expect(oldGrade.getByLabel('Score', { exact: true })).toHaveValue('8');

  const visibility = page.getByRole('form', { name: 'Feedback visibility' });
  await visibility.getByRole('button', { name: 'Release feedback' }).click();
  await expect(page.getByText('Draft, not visible to the student.')).toBeVisible();
  await visibility.getByRole('checkbox').check();
  await visibility.getByRole('button', { name: 'Release feedback' }).click();
  await expect(page.getByRole('status').filter({ hasText: 'Feedback released to this student.' })).toBeVisible();
  await expect(page.getByText('Released for answer version 1.', { exact: true })).toBeVisible();

  await grade.getByLabel('Score', { exact: true }).fill('9');
  await grade.getByRole('button', { name: 'Save draft feedback' }).click();
  await expect(page.getByText('Released for answer version 1.', { exact: true })).toBeVisible();
  await expect(grade.getByRole('checkbox')).toBeVisible();
  await visibility.getByRole('checkbox').check();
  await visibility.getByRole('button', { name: 'Withdraw feedback' }).click();
  await expect(page.getByRole('status').filter({ hasText: 'Feedback withdrawn' })).toBeVisible();
  await expect(page.getByText('Draft, not visible to the student.')).toBeVisible();

  const control = await request.post('http://127.0.0.1:8024/health/homework-review', { data: { advanceFixtureAnswer: true } });
  expect(control.ok()).toBeTruthy();
  await visibility.getByRole('checkbox').check();
  await visibility.getByRole('button', { name: 'Release feedback' }).click();
  await expect(page.getByRole('alert').filter({ hasText: 'submission or feedback changed' })).toBeVisible();
  await page.getByRole('button', { name: 'Reload submission' }).click();
  await expect(page.getByText('This feedback refers to an older answer version', { exact: false })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Release feedback' })).toHaveCount(0);
  await expect(grade.getByLabel('Score', { exact: true })).toHaveValue('');
  await expect(page.getByText('Fixture revised answer.', { exact: true })).toBeVisible();
  await page.setViewportSize({ width: 320, height: 800 });
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
  await standby.close();
});
