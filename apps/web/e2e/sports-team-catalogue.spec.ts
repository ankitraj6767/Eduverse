import { expect, test } from '@playwright/test';

const id = (n: number) => '75c78a30-ba28-4554-8325-' + String(n).padStart(12, '0');
const enabled = '/workspace/' + id(100);
const off = '/workspace/' + id(101);
const teamPath = '/sports-teams';
const health = 'http://127.0.0.1:8024/health/sports-team';
type Call = { school: string; method: string; query: string; body?: { code: string; label: string } };

test('sports staff browses, reviews one same-school creation and cannot open the off school catalogue', async ({ page, context, request }) => {
  await context.addCookies([{ name: 'fixture-sports-team', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  const calls = async (): Promise<Call[]> => {
    const reply = await request.get(health);
    expect(reply.ok()).toBeTruthy();
    return reply.json();
  };
  // Unique new code makes the same spec repeatable in the shared process without mutating any authority.
  const code = 'REVIEW_' + (await calls()).filter(({ method }) => method === 'POST').length;
  const label = 'Fictional Reviewed Sports ' + code;
  const writes = async () => (await calls()).filter((call) => call.method === 'POST' && call.body?.code === code);

  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
  await page.goto(enabled);
  await page.getByRole('link', { name: 'Sports teams', exact: true }).click();
  await expect(page.getByRole('heading', { name: 'Sports teams', exact: true })).toBeVisible();
  await expect(page.getByText('Fictional Team 24', { exact: true })).toBeVisible();
  await expect(page.getByText('Fictional Team 25', { exact: true })).toHaveCount(0);
  await page.getByRole('link', { name: 'Next page', exact: true }).click();
  await expect(page).toHaveURL(new RegExp(teamPath + '\\?after=' + id(24) + '$'));
  await expect(page.getByText('Fictional Team 25', { exact: true })).toBeVisible();

  await page.getByRole('textbox', { name: 'Team code' }).fill(' ' + code.toLowerCase() + ' ');
  await page.getByRole('textbox', { name: 'Team label' }).fill(' ' + label + ' ');
  await page.getByRole('button', { name: 'Review team', exact: true }).click();
  const review = page.getByRole('region', { name: 'Review this sports team' });
  await expect(review.getByText(code, { exact: true })).toBeVisible();
  await expect(review.getByText(label, { exact: true })).toBeVisible();
  await expect(review.getByRole('button', { name: 'Create sports team' })).toBeDisabled();
  expect(await writes()).toEqual([]);
  await review.getByRole('checkbox').check();
  await review.getByRole('button', { name: 'Create sports team' }).click();
  await expect(page.getByRole('status').filter({ hasText: 'Sports team created.' })).toBeVisible();
  expect(await writes()).toEqual([{ school: id(100), method: 'POST', query: '', body: { code, label } }]);
  await page.getByRole('link', { name: 'Check team catalogue' }).click();
  await page.getByRole('link', { name: 'Next page', exact: true }).click();
  await expect(page.getByText(label, { exact: true })).toBeVisible();

  await page.goto(off);
  await expect(page.getByRole('heading', { name: 'School workspace', exact: true })).toBeVisible();
  await expect(page.getByRole('link', { name: 'Sports teams', exact: true })).toHaveCount(0);
  expect((await page.goto(off + teamPath))?.status()).toBe(404);
  await expect(page.getByText(label, { exact: true })).toHaveCount(0);
  await expect(page.getByRole('button', { name: 'Review team', exact: true })).toHaveCount(0);
  const trace = await calls();
  expect(trace.filter((call) => call.school === id(101))).toEqual([]);
});
