import { expect as standardExpect, test, type Page } from '@playwright/test';

const expect = standardExpect.configure({ timeout: 20_000 });
test.describe.configure({ timeout: 120_000 });
const school = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const foreign = '/workspace/9fcae20e-72b9-49aa-8a9f-df6d53ff84c8';
const library = school + '/my-library';
const trace = 'http://127.0.0.1:8024/health/member-library';

async function login(page: Page) {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
}

test('an ordinary guardian can deliberately browse and search the published catalog without staff metadata', async ({ page, context, request }) => {
  await context.addCookies([{ name: 'fixture-family', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await login(page);
  await request.post(trace, { data: { enabled: true, reset: true } });
  try {
    await page.goto(school);
    const enter = page.getByRole('link', { name: 'School library catalog' });
    await expect(enter).toBeVisible();
    await enter.focus();
    expect(await (await request.get(trace)).json()).toEqual([]);
    await enter.press('Enter');
    await expect(page.getByRole('heading', { name: 'School library catalog' })).toBeVisible();
    expect(await (await request.get(trace)).json()).toEqual([]);
    const html = await page.goto(library + '?after=77f319f7-0dc6-4608-adab-090000000001');
    expect(html?.headers()['cache-control']).toContain('no-store');
    await expect(page.getByRole('main').getByRole('alert')).toContainText('search or page link is invalid');
    expect(await (await request.get(trace)).json()).toEqual([]);

    await page.getByRole('link', { name: 'Browse all books' }).click();
    const results = page.getByRole('region', { name: 'Published books' });
    await expect(results.getByRole('listitem')).toHaveCount(24);
    await expect(results.getByRole('heading', { name: 'Synthetic Library Volume 01' })).toBeVisible();
    await expect(results.getByText('<em>Local author</em>', { exact: true })).toBeVisible();
    await expect(results.getByText('9781234567897', { exact: true })).toBeVisible();
    const body = await page.content();
    expect(body).not.toContain('fixture-COPY-STAFF-ONLY');
    expect(body).not.toContain('Synthetic Hidden Draft');
    expect(body).not.toContain('Synthetic Hidden Archived');
    expect(body).not.toContain('Synthetic Other School');

    await page.getByRole('link', { name: 'Next catalog page' }).click();
    await expect(results.getByRole('listitem')).toHaveCount(1);
    await expect(results.getByRole('heading', { name: 'Synthetic Library Volume 25' })).toBeVisible();
    await expect(page.getByRole('link', { name: 'Next catalog page' })).toHaveCount(0);
    const q = page.getByRole('searchbox', { name: 'Title, author, or ISBN' });
    await q.fill('Synthetic Library Volume 2');
    await page.getByRole('button', { name: 'Search catalog' }).click();
    const query = page.getByRole('region', { name: 'Search results' });
    await expect(query.getByRole('listitem')).toHaveCount(6);
    await q.fill('9781234567897');
    await page.getByRole('button', { name: 'Search catalog' }).click();
    await expect(query.getByRole('listitem')).toHaveCount(1);
    await q.fill('%');
    await page.getByRole('button', { name: 'Search catalog' }).click();
    await expect(query.getByText('No published books match this search.')).toBeVisible();

    const calls = await (await request.get(trace)).json();
    expect(calls).toEqual([
      { search: '', after: '', limit: 25 },
      { search: '', after: '77f319f7-0dc6-4608-adab-090000000024', limit: 25 },
      { search: 'Synthetic Library Volume 2', after: '', limit: 25 },
      { search: '9781234567897', after: '', limit: 25 },
      { search: '%', after: '', limit: 25 },
    ]);
    await page.setViewportSize({ width: 320, height: 760 });
    expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
  } finally { await request.post(trace, { data: { enabled: null } }); }
});

test('anonymous, other school, disabled module and revoked catalog capability fail closed', async ({ page, context, request }) => {
  await page.goto(library + '?search=');
  await expect(page).toHaveURL(/\/workspace$/);
  await context.addCookies([{ name: 'fixture-family', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await login(page);
  await request.post(trace, { data: { enabled: false, reset: true } });
  await page.goto(school);
  await expect(page.getByRole('link', { name: 'School library catalog' })).toHaveCount(0);
  expect((await page.goto(library + '?search='))?.status()).toBe(404);
  expect((await page.goto(foreign + '/my-library?search='))?.status()).toBe(404);
  expect(await (await request.get(trace)).json()).toEqual([]);
  await request.post(trace, { data: { enabled: true } });
  try {
    await page.goto(library + '?search=');
    await expect(page.getByRole('heading', { name: 'Published books' })).toBeVisible();
    await request.post(trace, { data: { enabled: false } });
    expect((await page.reload())?.status()).toBe(404);
    await expect(page.getByRole('heading', { name: 'Published books' })).toHaveCount(0);
  } finally { await request.post(trace, { data: { enabled: null } }); }
});
