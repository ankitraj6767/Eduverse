import { expect as standardExpect, test, type Page } from '@playwright/test';

const expect = standardExpect.configure({ timeout: 20_000 });
test.describe.configure({ timeout: 120_000 });
const root = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6/my-helpdesk';
const rawTicket = '37a3fd1b-c8d9-4f17-ba75-000000000100';
const trace = 'http://127.0.0.1:8024/health/member-helpdesk-notes';
const helpdeskTrace = 'http://127.0.0.1:8024/health/member-helpdesk';
const text = 'Synthetic follow-up.\n<img src="https://example.net/not-loaded.png">';
async function login(page: Page) {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
}
async function exactTicket(page: Page) {
  await page.goto(root);
  await page.getByRole('link', { name: 'View my tickets' }).click();
  await page.getByRole('link', { name: 'Synthetic own fixture case' }).click();
  await expect(page.getByRole('heading', { name: 'Ticket details' })).toBeVisible();
}

test('own follow-up history only loads intentionally and ambiguous append uses the one reviewed operation', async ({ page, request, browser, baseURL }) => {
  await login(page);
  const other = await browser.newContext({ baseURL });
  await request.post(helpdeskTrace, { data: { mode: 'on', reset: true } });
  await request.post(trace, { data: { mode: 'ambiguous', reset: true } });
  try {
    await exactTicket(page);
    const link = page.getByRole('link', { name: 'View follow-up history' });
    await link.focus();
    expect(await (await request.get(trace)).json()).toEqual([]);
    const href = (await link.getAttribute('href'))!;
    expect(href).not.toContain(rawTicket);
    const reply = await page.goto(href);
    expect(reply?.headers()['cache-control']).toContain('no-store');
    const history = page.getByRole('region', { name: 'Follow-up history' });
    await expect(history.getByRole('listitem')).toHaveCount(24);
    expect(await page.content()).not.toContain('fixture-author-private');
    await history.getByRole('link', { name: 'Next page' }).click();
    await expect(history.getByRole('listitem')).toHaveCount(1);
    await expect(history.getByText('Synthetic note 25.', { exact: true })).toBeVisible();
    await expect(history.getByText('School support', { exact: true })).toBeVisible();
    await expect(history.getByText('(UTC)', { exact: false })).toBeVisible();
    await expect(page.getByRole('button', { name: 'Review note' })).toBeEnabled();
    await page.getByLabel('Note', { exact: true }).fill(text);
    await page.getByRole('button', { name: 'Review note' }).click();
    const review = page.getByRole('region', { name: 'Review your follow-up' });
    await expect(review.getByRole('heading')).toBeFocused();
    await expect(review.locator('img')).toHaveCount(0);
    await expect(review.getByRole('button', { name: 'Confirm and add note' })).toBeDisabled();
    expect((await (await request.get(trace)).json()).filter((event: { action: string }) => event.action === 'append')).toHaveLength(0);
    await review.getByRole('checkbox').check();
    await review.getByRole('button', { name: 'Confirm and add note' }).click();
    await expect(review.getByRole('alert')).toContainText('We could not verify the result.');
    await review.getByRole('button', { name: 'Retry same review' }).click();
    await expect(review.getByRole('status')).toContainText('Note recorded.');
    const append = (await (await request.get(trace)).json()).filter((event: { action: string }) => event.action === 'append');
    expect(append).toHaveLength(2);
    expect(append[0]).toEqual(append[1]);
    expect(append[0].input).toMatchObject({ body: text, operationId: expect.stringMatching(/^[0-9a-f-]{36}$/) });
    await review.getByRole('link', { name: 'View saved note' }).click();
    await expect(history.locator('#note-26')).toContainText('Synthetic follow-up.');
    await expect(history.locator('#note-26 img')).toHaveCount(0);
    expect(await page.evaluate(() => window.location.hash)).toBe('#note-26');
    await page.setViewportSize({ width: 320, height: 760 });
    expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
    expect((await page.goto(root + '/notes?ticket=' + rawTicket))?.status()).toBe(404);

    await other.addCookies([{ name: 'fixture-student', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
    const stranger = await other.newPage();
    await login(stranger);
    expect((await stranger.goto(href))?.status()).toBe(404);
  } finally {
    await request.post(trace, { data: { mode: null } });
    await request.post(helpdeskTrace, { data: { mode: null } });
    await other.close();
  }
});

test('ticket closing during confirmation denies append and preserves immutable read-only visible history', async ({ page, request }) => {
  await login(page);
  await request.post(helpdeskTrace, { data: { mode: 'on', reset: true } });
  await request.post(trace, { data: { mode: 'closing', reset: true } });
  try {
    await exactTicket(page);
    await page.getByRole('link', { name: 'View follow-up history' }).click();
    await expect(page.getByRole('button', { name: 'Review note' })).toBeEnabled();
    await page.getByLabel('Note', { exact: true }).fill('Do not record after closing');
    await page.getByRole('button', { name: 'Review note' }).click();
    const review = page.getByRole('region', { name: 'Review your follow-up' });
    await review.getByRole('checkbox').check();
    await review.getByRole('button', { name: 'Confirm and add note' }).click();
    await expect(review.getByRole('alert')).toContainText('The note could not be confirmed.');
    await expect(review.getByRole('button', { name: 'Retry same review' })).toHaveCount(0);
    await page.reload();
    const section = page.getByRole('region', { name: 'Ticket notes' });
    await expect(section.getByText('This ticket is closed. Its history is read-only.')).toBeVisible();
    await expect(section.getByRole('textbox')).toHaveCount(0);
    const history = page.getByRole('region', { name: 'Follow-up history' });
    await expect(history.getByRole('listitem')).toHaveCount(24);
    await history.getByRole('link', { name: 'Next page' }).click();
    await expect(history.getByRole('listitem')).toHaveCount(1);
    await expect(history.getByText('Do not record after closing')).toHaveCount(0);
  } finally {
    await request.post(trace, { data: { mode: null } });
    await request.post(helpdeskTrace, { data: { mode: null } });
  }
});
