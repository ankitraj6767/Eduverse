import { expect, test, type Page } from '@playwright/test';

const orchard = '4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const pine = '8554818c-eb0d-41af-8c34-e89ed704ac82';
const reader = 'c39b7dea-600e-4094-93e4-1be402f6bba9';
const oakYear = 'dc8631a2-0982-43d0-aa14-5c945dbfb16b';
const oakClass = '77ffbbe7-bd89-4554-802e-ea34ea4715fa';
const pineYear = '2c4aff88-e3bb-4c7b-a0f3-6edcf7d4c73f';
const pineClass = 'cc7179b4-2e10-4c28-ac76-543144c29a27';
const pineSecondClass = 'a941b6f2-b08c-4f00-8cf7-ee0903108564';
const foreignClass = 'b8dc076a-3966-45a3-8d69-deab7a5d37ea';
const path = (school: string) => '/workspace/' + school;
const staff = (school: string, year: string, cls?: string) => path(school) + '/homework?' + new URLSearchParams({ year, ...(cls ? { class: cls } : {}) });

async function login(page: Page) {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
}
async function draft(page: Page, title: string, text: string) {
  const form = page.getByRole('form', { name: 'New homework draft' });
  await expect(form.getByLabel('Term')).toBeEnabled();
  await expect(form.getByLabel('Due date')).toBeDisabled();
  await form.getByLabel('Term').selectOption({ label: 'Homework Term (2025-07-01 to 2025-09-30)' });
  await expect(form.getByLabel('Due date')).toHaveAttribute('min', '2025-07-01');
  await expect(form.getByLabel('Due date')).toHaveAttribute('max', '2025-09-30');
  await form.getByLabel('Subject').selectOption({ label: 'MAT · Homework Mathematics' });
  await form.getByLabel('Title').fill(title);
  await form.getByLabel('Instructions').fill(text);
  await form.getByLabel('Due date').fill('2025-07-03');
  await form.getByRole('button', { name: 'Save draft' }).click();
  await expect(page.getByRole('status').filter({ hasText: 'Homework draft saved.' })).toBeVisible();
  await expect(page.getByRole('heading', { name: title })).toBeVisible();
}

test('teacher gets exact assigned classes, while read-only staff cannot see drafts or controls', async ({ page }) => {
  await login(page);
  await page.goto(path(pine));
  await expect(page.getByRole('link', { name: 'Academic setup' })).toHaveCount(0);
  await page.getByRole('link', { name: 'Class homework' }).click();
  await expect(page.getByRole('heading', { name: 'Select an assigned class' })).toBeVisible();
  expect((await page.goto(staff(pine, pineYear, foreignClass)))?.status()).toBe(404);
  expect((await page.goto(staff(pine, oakYear, pineClass)))?.status()).toBe(404);
  await page.goto(path(pine) + '/my-classes');
  await page.getByRole('link', { name: 'Open homework for Write Class section A' }).click();
  await draft(page, 'Synthetic teacher exercise', 'Complete the practice problems.');
  await page.getByRole('link', { name: 'Review the exact saved draft' }).click();
  await expect(page.getByRole('heading', { name: 'Review saved homework draft' })).toBeVisible();
  await expect(page.getByRole('heading', { name: 'Synthetic teacher exercise' })).toBeVisible();
  await expect(page.getByText('Complete the practice problems.')).toBeVisible();
  await expect(page.getByRole('form', { name: 'Publication for Synthetic teacher exercise' })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Withdraw homework' })).toHaveCount(0);
  const exactDraft = new URL(page.url());
  exactDraft.pathname = path(reader) + '/homework/saved-draft';
  expect((await page.goto(exactDraft.href))?.status()).toBe(404);
  await page.goto(staff(reader, pineYear, pineClass));
  await expect(page.getByRole('heading', { name: 'Reader published work' })).toBeVisible();
  await expect(page.getByRole('heading', { name: 'Hidden reader-tenant draft' })).toHaveCount(0);
  await expect(page.getByRole('heading', { name: 'Synthetic teacher exercise' })).toHaveCount(0);
  await expect(page.getByRole('form')).toHaveCount(0);
  await expect(page.getByText('Your account can view published homework but cannot make changes.')).toBeVisible();
  await page.goto(staff(reader, pineYear, pineSecondClass));
  await expect(page.getByRole('heading', { name: 'Reader page exercise 30' })).toBeVisible();
  await expect(page.getByRole('heading', { name: 'Reader page exercise 31' })).toHaveCount(0);
  const pager = page.getByRole('navigation', { name: 'Homework pages' });
  await pager.getByRole('link', { name: 'Next page' }).click();
  await expect(page.getByRole('heading', { name: 'Reader page exercise 31' })).toBeVisible();
  await expect(page.getByRole('heading', { name: 'Reader page exercise 30' })).toHaveCount(0);
  await pager.getByRole('link', { name: 'First page' }).click();
  await expect(page.getByRole('heading', { name: 'Reader page exercise 01' })).toBeVisible();
});

test('draft, separate publish, stale revision, and withdrawal are reflected in the linked family portal', async ({ page, context, browser, request }) => {
  await login(page);
  await page.goto(path(orchard));
  await page.getByRole('link', { name: 'Class homework' }).click();
  await page.getByRole('link', { name: 'Select year 2025–26' }).click();
  await page.getByRole('link', { name: 'Open homework for Grade 1 section A, 2025–26' }).click();

  const env = await browser.newContext({ baseURL: new URL(page.url()).origin, viewport: { width: 320, height: 760 } });
  try {
    await env.addCookies([{ name: 'fixture-family', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
    const family = await env.newPage();
    await login(family);
    await family.goto(path(orchard));
    await expect(family.getByRole('link', { name: 'Class homework' })).toHaveCount(0);
    await family.getByRole('link', { name: 'My homework' }).click();
    await expect(family.getByText('No published homework is available', { exact: false })).toBeVisible();
    expect((await family.goto(staff(orchard, oakYear, oakClass)))?.status()).toBe(404);
    expect((await family.goto(path(pine) + '/my-homework'))?.status()).toBe(404);
    expect((await family.goto(path(orchard) + '/my-homework?after=not-a-uuid'))?.status()).toBe(404);

    const title = 'Synthetic family-visible homework';
    const instructions = 'Practice fractions.\n' + 'x'.repeat(330);
    await draft(page, title, instructions);
    await family.goto(path(orchard) + '/my-homework');
    await expect(family.getByRole('heading', { name: title })).toHaveCount(0);
    const current = page.getByRole('form', { name: 'Publication for ' + title });
    await current.getByRole('button', { name: 'Publish homework' }).click();
    await expect(page.getByText('Draft', { exact: true })).toBeVisible();

    const stalePage = await context.newPage();
    await stalePage.goto(page.url());
    const stale = stalePage.getByRole('form', { name: 'Publication for ' + title });
    await current.getByRole('checkbox').check();
    await current.getByRole('button', { name: 'Publish homework' }).click();
    await expect(page.getByText('Published for linked families. No notifications were sent.')).toBeVisible();
    await stale.getByRole('checkbox').check();
    await stale.getByRole('button', { name: 'Publish homework' }).click();
    await expect(stalePage.getByRole('alert').filter({ hasText: 'Homework changed.' })).toBeVisible();
    await expect(stale.getByRole('button', { name: 'Publish homework' })).toBeDisabled();
    await stale.getByRole('button', { name: 'Reload homework' }).click();
    await expect(stale.getByRole('button', { name: 'Withdraw homework' })).toBeVisible();

    await family.reload();
    await expect(family.getByRole('heading', { name: title })).toBeVisible();
    await expect(family.getByText('Grade 1 · Section A · Homework Mathematics')).toBeVisible();
    await expect(family.getByText('Fixture private student id')).toHaveCount(0);
    await expect(family.locator('body')).not.toContainText('private-homework-fixture@example.test');
    expect(await family.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
    await current.getByRole('checkbox').check();
    await current.getByRole('button', { name: 'Withdraw homework' }).click();
    await expect(page.getByText('Withdrawn from the family portal. No notifications were sent.')).toBeVisible();
    await family.reload();
    await expect(family.getByRole('heading', { name: title })).toHaveCount(0);
    await expect(family.getByText('No published homework is available', { exact: false })).toBeVisible();

    // The family still belongs to this school, but the last guardian link is now gone.
    const linkFixture = 'http://127.0.0.1:8024/health/family-reports';
    expect((await request.post(linkFixture, { data: { linked: false } })).ok()).toBeTruthy();
    try {
      expect((await family.goto(path(orchard) + '/my-homework'))?.status()).toBe(404);
      await expect(family.getByText('No published homework is available', { exact: false })).toHaveCount(0);
    } finally {
      expect((await request.post(linkFixture, { data: { linked: true } })).ok()).toBeTruthy();
    }
    await stalePage.close();
  } finally { await env.close(); }
});
