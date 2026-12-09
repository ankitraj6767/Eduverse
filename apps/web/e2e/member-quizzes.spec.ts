import { expect as standardExpect, test, type Page } from '@playwright/test';

const expect = standardExpect.configure({ timeout: 20_000 });
test.describe.configure({ timeout: 120_000 });
const school = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const base = school + '/my-learning/quizzes';
const learning = school + '/my-learning';
const child = 'f4140406-c255-4030-832e-9e09760a5dbc';
const course = (n: number) => '3aac953d-f0d0-4d26-b7f4-' + String(n).padStart(12, '0');
const quiz = '7c1a54ee-304a-4129-b19e-000000000001';
const quizTrace = 'http://127.0.0.1:8024/health/member-quizzes';
const learningMode = 'http://127.0.0.1:8024/health/member-learning';
async function login(page: Page) {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
}

test('verified student reviews exactly one complete attempt, retries same answers and operation, and sees only acknowledged scores', async ({ page, context, request }) => {
  await context.addCookies([{ name: 'fixture-student', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await login(page);
  await request.post(learningMode, { data: { mode: 'normal' } });
  await request.post(quizTrace, { data: { mode: 'on', reset: true } });
  try {
    await page.goto(learning + '?view=self&course=' + course(40));
    const entry = page.getByRole('link', { name: 'Open course quizzes' });
    await entry.focus();
    expect((await (await request.get(quizTrace)).json()).reads).toEqual([]);
    await entry.press('Enter');
    await page.getByRole('link', { name: 'Open quiz Fixture single attempt' }).click();
    const form = page.getByRole('form', { name: 'Answer quiz questions' });
    await expect(form.getByText('<b>Fixture question one</b>', { exact: false })).toBeVisible();
    await expect(form.locator('b')).toHaveCount(0);
    expect(await page.content()).not.toContain('must-not-expose-quiz-key');
    await expect(form.getByRole('button', { name: 'Review answers' })).toBeDisabled();
    await form.getByRole('radio', { name: 'Choice one A' }).check();
    await form.getByRole('radio', { name: 'Choice two B' }).check();
    await form.getByRole('button', { name: 'Review answers' }).click();
    await expect(page.getByRole('heading', { name: 'Review exact answers' })).toBeVisible();
    await expect(page.getByText('Selected: Choice one A')).toBeVisible();
    await expect(page.getByText('Selected: Choice two B')).toBeVisible();
    const submit = page.getByRole('button', { name: 'Submit quiz' });
    await expect(submit).toBeDisabled();
    expect((await (await request.get(quizTrace)).json()).attempts).toEqual([]);
    const reviewUrl = page.url();
    await request.post(quizTrace, { data: { mode: 'lost' } });
    const confirmation = page.getByLabel('I confirm these exact answers and understand they cannot be changed after submission.');
    await expect(confirmation).toBeEnabled();
    await confirmation.focus();
    await page.keyboard.press('Space');
    await expect(confirmation).toBeChecked();
    await page.keyboard.press('Tab');
    await expect(submit).toBeFocused();
    await page.keyboard.press('Enter');
    await expect(page.getByRole('main').getByRole('alert')).toContainText('could not confirm submission');
    const retry = page.getByRole('button', { name: 'Retry same submission' });
    await expect(retry).toBeFocused();
    await expect(retry).toHaveAccessibleDescription(/could not confirm submission/i);
    await expect(page.getByText('Score:', { exact: false })).toHaveCount(0);
    expect(page.url()).toBe(reviewUrl);
    await request.post(quizTrace, { data: { mode: 'on' } });
    await page.keyboard.press('Enter');
    const status = page.getByRole('main').getByRole('status');
    await expect(status).toContainText('Quiz submitted. Score: 1 out of 2.');
    await expect(status).toBeFocused();
    const trace = await (await request.get(quizTrace)).json();
    expect(trace.attempts).toHaveLength(2);
    expect(trace.attempts[0]).toEqual(trace.attempts[1]);
    expect(trace.persisted).toBe(1);
    await page.reload({ waitUntil: 'domcontentloaded' });
    await expect(page.getByRole('heading', { name: 'Saved quiz result' })).toBeVisible();
    await expect(page.getByText('Score: 1 out of 2.')).toBeVisible();
    await expect(page.getByRole('form', { name: 'Answer quiz questions' })).toHaveCount(0);
    await page.setViewportSize({ width: 320, height: 760 });
    expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
  } finally {
    await request.post(quizTrace, { data: { mode: null } });
    await request.post(learningMode, { data: { mode: null } });
  }
});

test('guardian uses exact score-only endpoints for selected linked child; stolen selectors or raw inputs do not work', async ({ page, context, request, browser, baseURL }) => {
  await context.addCookies([{ name: 'fixture-family', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await login(page);
  await request.post(learningMode, { data: { mode: 'normal' } });
  await request.post(quizTrace, { data: { mode: 'on', reset: true } });
  const student = await browser.newContext({ baseURL });
  try {
    await page.goto(learning + '?view=children&child=' + child + '&course=' + course(1));
    const route = page.getByRole('link', { name: 'View quiz scores' });
    const href = await route.getAttribute('href');
    expect(href).not.toContain(child);
    expect(href).not.toContain(course(1));
    await route.click();
    await expect(page.getByRole('heading', { name: 'Quiz scores for Synthetic Learner' })).toBeVisible();
    const score = page.getByRole('link', { name: 'View score for Fixture linked quiz' });
    const scoreHref = await score.getAttribute('href');
    expect(scoreHref).not.toContain(child);
    expect(scoreHref).not.toContain(quiz);
    await score.click();
    await expect(page.getByText('Score: 2 out of 2.')).toBeVisible();
    expect(await page.content()).not.toContain('must-not-expose-quiz-key');
    expect(await page.content()).not.toContain('Fixture question one');
    expect(await page.getByRole('radio').count()).toBe(0);
    expect((await (await request.get(quizTrace)).json()).reads).toEqual(['guardian-list', 'guardian-score']);
    expect((await page.goto(base + '?child=' + child + '&quiz=' + quiz))?.status()).toBe(404);
    await student.addCookies([{ name: 'fixture-student', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
    const other = await student.newPage();
    await login(other);
    expect((await other.goto(scoreHref!))?.status()).toBe(404);
    await request.post(quizTrace, { data: { mode: 'revoked' } });
    expect((await page.goto(scoreHref!))?.status()).toBe(404);
    expect((await (await request.get(quizTrace)).json()).attempts).toEqual([]);
  } finally {
    await request.post(quizTrace, { data: { mode: null } });
    await request.post(learningMode, { data: { mode: null } });
    await student.close();
  }
});
