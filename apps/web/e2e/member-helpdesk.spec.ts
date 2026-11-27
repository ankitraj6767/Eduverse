import { expect as standardExpect, test, type Page } from '@playwright/test';

const expect = standardExpect.configure({ timeout: 20_000 });
test.describe.configure({ timeout: 120_000 });
const school = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const base = school + '/my-helpdesk';
const trace = 'http://127.0.0.1:8024/health/member-helpdesk';
const rawCategory = 'b4a09a24-101c-4359-b22a-000000000025';
const rawTicket = '37a3fd1b-c8d9-4f17-ba75-000000000100';
const description = 'A synthetic multiline request.\n<a href="https://example.net">not a link</a>';
async function login(page: Page) {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
}

test('explicit reviewed opening retains one operation and exact prose after an ambiguous write', async ({ page, request }) => {
  await login(page);
  await request.post(trace, { data: { mode: 'ambiguous-open', reset: true } });
  try {
    await page.goto(school);
    const enter = page.getByRole('link', { name: 'My helpdesk' });
    await enter.focus();
    expect(await (await request.get(trace)).json()).toEqual([]);
    await enter.press('Enter');
    await expect(page.getByRole('heading', { name: 'My helpdesk' })).toBeVisible();
    expect(await (await request.get(trace)).json()).toEqual([]);
    await page.getByRole('link', { name: 'Open a ticket' }).click();
    await expect(page.getByRole('region', { name: 'Choose a support category' }).getByRole('listitem')).toHaveCount(24);
    await page.getByRole('navigation', { name: 'Category pages' }).getByRole('link', { name: 'Next page' }).click();
    const category = page.getByRole('link', { name: 'Synthetic category 25' });
    expect(await category.getAttribute('href')).not.toContain(rawCategory);
    await category.click();
    await expect(page.getByRole('button', { name: 'Review ticket' })).toBeEnabled();
    await page.getByLabel('Subject').fill('Fixture <b>subject</b>');
    await page.getByLabel('Description').fill(description);
    await page.getByRole('button', { name: 'Review ticket' }).click();
    const review = page.getByRole('region', { name: 'Review your ticket' });
    await expect(review).toBeVisible();
    await expect(review.getByRole('heading')).toBeFocused();
    await expect(review.locator('b')).toHaveCount(0);
    await expect(review.locator('a[href^="http"]')).toHaveCount(0);
    await expect(review.getByRole('button', { name: 'Confirm and open ticket' })).toBeDisabled();
    expect((await (await request.get(trace)).json()).filter((row: { action: string }) => row.action === 'open')).toHaveLength(0);
    await review.getByRole('checkbox').check();
    await review.getByRole('button', { name: 'Confirm and open ticket' }).click();
    await expect(review.getByRole('alert')).toContainText('We could not verify the result.');
    await review.getByRole('button', { name: 'Retry same review' }).click();
    await expect(review.getByRole('status')).toContainText('Ticket recorded.');
    const writes = (await (await request.get(trace)).json()).filter((row: { action: string }) => row.action === 'open');
    expect(writes).toHaveLength(2);
    expect(writes[1]).toEqual(writes[0]);
    expect(writes[0].input).toMatchObject({ categoryId: rawCategory, title: 'Fixture <b>subject</b>', body: description,
      operationId: expect.stringMatching(/^[0-9a-f-]{36}$/) });
    const detail = await review.getByRole('link', { name: 'View ticket' }).getAttribute('href');
    expect(detail).not.toContain('37a3fd1b-c8d9-4f17-ba75-000000000101');
    expect(detail).not.toContain('subject');
    const reply = await page.goto(detail!);
    expect(reply?.headers()['cache-control']).toContain('no-store');
    const exact = page.getByRole('region', { name: 'Ticket details' });
    await expect(exact.getByText('Fixture <b>subject</b>', { exact: true })).toBeVisible();
    await expect(exact.locator('a[href^="http"]')).toHaveCount(0);
    expect(await page.content()).not.toContain('fixture-ticket-owner-private');
    await page.setViewportSize({ width: 320, height: 760 });
    expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
  } finally { await request.post(trace, { data: { mode: null } }); }
});

test('ticket detail scope, stale cancellation, and closed-state acknowledgment remain exact', async ({ page, request, browser, baseURL }) => {
  await login(page);
  const other = await browser.newContext({ baseURL });
  try {
    await request.post(trace, { data: { mode: 'off', reset: true } });
    await page.goto(school);
    await expect(page.getByRole('link', { name: 'My helpdesk' })).toHaveCount(0);
    expect((await page.goto(base))?.status()).toBe(404);
    await request.post(trace, { data: { mode: 'stale-cancel' } });
    await page.goto(base);
    await page.getByRole('link', { name: 'View my tickets' }).click();
    const caseLink = page.getByRole('link', { name: 'Synthetic own fixture case' });
    await expect(caseLink).toBeVisible();
    expect(await page.content()).not.toContain('Private fixture details.');
    const detail = await caseLink.getAttribute('href');
    expect((await page.goto(base + '?ticket=' + rawTicket))?.status()).toBe(404);
    await other.addCookies([{ name: 'fixture-student', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
    const stranger = await other.newPage();
    await login(stranger);
    expect((await stranger.goto(detail!))?.status()).toBe(404);
    await page.goto(detail!);
    await expect(page.getByText('Private fixture details.', { exact: true })).toBeVisible();
    await page.getByRole('link', { name: 'Review cancellation' }).click();
    await expect(page.getByRole('button', { name: 'Confirm cancellation' })).toBeDisabled();
    expect((await (await request.get(trace)).json()).filter((row: { action: string }) => row.action === 'cancel')).toHaveLength(0);
    await page.getByRole('checkbox').check();
    await page.getByRole('button', { name: 'Confirm cancellation' }).click();
    const cancellation = page.getByRole('region', { name: 'Review ticket cancellation' });
    await expect(cancellation.getByRole('alert')).toContainText('The ticket changed before cancellation.');
    await page.getByRole('link', { name: 'Back to current ticket' }).click();
    await expect(page.getByText('In progress', { exact: true })).toBeVisible();
    await page.getByRole('link', { name: 'Review cancellation' }).click();
    await page.getByRole('checkbox').check();
    await page.getByRole('button', { name: 'Confirm cancellation' }).click();
    await expect(cancellation.getByRole('status')).toContainText('Ticket cancelled.');
    await page.getByRole('link', { name: 'View ticket' }).click();
    await expect(page.getByText('Cancelled', { exact: true })).toBeVisible();
    await expect(page.getByRole('link', { name: 'Review cancellation' })).toHaveCount(0);
    expect((await (await request.get(trace)).json()).filter((row: { action: string }) => row.action === 'cancel'))
      .toEqual([{ action: 'cancel', input: { expectedRevision: 0 } }, { action: 'cancel', input: { expectedRevision: 1 } }]);
  } finally { await request.post(trace, { data: { mode: null } }); await other.close(); }
});
