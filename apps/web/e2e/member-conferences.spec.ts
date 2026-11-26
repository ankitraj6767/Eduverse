import { expect as standardExpect, test, type Page } from '@playwright/test';

const expect = standardExpect.configure({ timeout: 20_000 });
test.describe.configure({ timeout: 120_000 });
const school = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const foreign = '/workspace/9fcae20e-72b9-49aa-8a9f-df6d53ff84c8';
const home = school + '/my-conferences';
const child = 'f4140406-c255-4030-832e-9e09760a5dbc';
const trace = 'http://127.0.0.1:8024/health/member-conferences';
const slot = (n: number) => 'fa3eec55-1f4d-48b6-b6e9-' + String(n).padStart(12, '0');
async function login(page: Page) {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
}
async function choose(page: Page) {
  await page.goto(home);
  await page.getByRole('link', { name: 'View conferences for Synthetic Learner' }).click();
}
test('guardian reviews the exact local time, confirms, and safely retries lost booking and cancellation acknowledgments', async ({ page, context, request }) => {
  await context.addCookies([{ name: 'fixture-family', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await login(page);
  await request.post(trace, { data: { mode: 'on', reset: true } });
  try {
    await page.goto(school);
    const enter = page.getByRole('link', { name: 'Parent–teacher conferences' });
    await enter.focus();
    expect((await (await request.get(trace)).json()).reads).toEqual([]);
    await enter.press('Enter');
    const childLink = page.getByRole('link', { name: 'View conferences for Synthetic Learner' });
    expect(await childLink.getAttribute('href')).not.toContain(child);
    expect(await page.content()).not.toContain(child);
    expect((await (await request.get(trace)).json()).reads).toEqual([]);
    await childLink.click();
    const times = page.getByRole('region', { name: 'Available times' });
    await expect(times.getByRole('listitem')).toHaveCount(24);
    await page.getByRole('navigation', { name: 'Available times pages' }).getByRole('link', { name: 'Next page' }).click();
    await expect(times.getByRole('listitem')).toHaveCount(1);
    await expect(times.getByRole('heading', { name: 'Conference slot 25' })).toBeVisible();
    expect(await page.content()).not.toContain(slot(25));
    await page.getByRole('navigation', { name: 'Available times pages' }).getByRole('link', { name: 'First page' }).click();
    await expect(page.getByText('No active reservations on this page.')).toBeVisible();
    await expect(page.getByText('Other guardian meeting')).toHaveCount(0);
    await times.getByRole('link', { name: /Review reservation for Conference slot 01 starting/ }).click();
    await expect(page.getByRole('heading', { name: 'Review conference reservation' })).toBeVisible();
    await expect(page.getByText('<b>Fixture teacher</b>', { exact: true })).toBeVisible();
    await expect(page.locator('time').first()).toContainText('15:30 GMT+5:30');
    expect(await page.content()).not.toContain('fixture-private-conference');
    expect(await page.content()).not.toContain(slot(1));
    expect((await (await request.get(trace)).json()).writes).toEqual([]);
    const confirm = page.getByRole('button', { name: 'Confirm reservation' });
    await expect(confirm).toBeDisabled();
    await request.post(trace, { data: { mode: 'lost-book' } });
    await page.getByLabel('I confirm this child and conference time.').check();
    await confirm.click();
    await expect(page.getByRole('main').getByRole('alert')).toContainText('could not confirm');
    expect((await (await request.get(trace)).json()).active).toBe(true);
    await request.post(trace, { data: { mode: 'on' } });
    await confirm.click();
    await expect(page.getByRole('main').getByRole('status')).toContainText('Conference reserved. No notification was sent.');
    await page.getByRole('link', { name: 'Back to conferences' }).click();
    const own = page.getByRole('region', { name: 'My reservations' });
    await expect(own.getByRole('listitem')).toHaveCount(1);
    await expect(times.getByRole('heading', { name: 'Conference slot 01' })).toHaveCount(0);
    await own.getByRole('link', { name: /Review cancellation for Conference slot 01/ }).click();
    await expect(page.getByRole('heading', { name: 'Review conference cancellation' })).toBeVisible();
    await request.post(trace, { data: { mode: 'lost-cancel' } });
    await page.getByLabel('I confirm cancellation of this exact reservation.').check();
    const cancel = page.getByRole('button', { name: 'Confirm cancellation' });
    await cancel.click();
    await expect(page.getByRole('main').getByRole('alert')).toContainText('could not confirm');
    await request.post(trace, { data: { mode: 'on' } });
    await cancel.click();
    await expect(page.getByRole('main').getByRole('status')).toContainText('Conference reservation cancelled.');
    const result = await (await request.get(trace)).json();
    expect(result.active).toBe(false);
    expect(result.writes).toEqual(['book', 'book', 'cancel', 'cancel']);
    expect(result.transitions).toEqual(['book', 'cancel']);
    await page.setViewportSize({ width: 320, height: 760 });
    expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
  } finally { await request.post(trace, { data: { mode: null } }); }
});

test('default-off, raw/cross-session/revoked selections and conflicting bookings fail closed', async ({ page, context, request, browser, baseURL }) => {
  await page.goto(home);
  await expect(page).toHaveURL(/\/workspace$/);
  await context.addCookies([{ name: 'fixture-family', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await login(page);
  await request.post(trace, { data: { mode: 'off', reset: true } });
  const student = await browser.newContext({ baseURL });
  try {
    await page.goto(school);
    await expect(page.getByRole('link', { name: 'Parent–teacher conferences' })).toHaveCount(0);
    expect((await page.goto(home))?.status()).toBe(404);
    await request.post(trace, { data: { mode: 'on' } });
    const response = await page.goto(home);
    expect(response?.headers()['cache-control']).toContain('no-store');
    const childHref = await page.getByRole('link', { name: 'View conferences for Synthetic Learner' }).getAttribute('href');
    await student.addCookies([{ name: 'fixture-student', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
    const other = await student.newPage();
    await login(other);
    expect((await other.goto(childHref!))?.status()).toBe(404);
    expect((await other.goto(home))?.status()).toBe(404);
    expect((await page.goto(home + '?child=' + child))?.status()).toBe(404);
    expect((await page.goto(foreign + '/my-conferences'))?.status()).toBe(404);
    await choose(page);
    await page.getByRole('link', { name: /Review reservation for Conference slot 01/ }).click();
    await request.post(trace, { data: { mode: 'conflict' } });
    await page.getByLabel('I confirm this child and conference time.').check();
    await page.getByRole('button', { name: 'Confirm reservation' }).click();
    await expect(page.getByRole('main').getByRole('alert')).toContainText('no longer available or overlaps');
    expect((await (await request.get(trace)).json()).transitions).toEqual([]);
    await request.post(trace, { data: { mode: 'revoked' } });
    expect((await page.goto(childHref!))?.status()).toBe(404);
  } finally {
    await request.post(trace, { data: { mode: null } });
    await student.close();
  }
});

test('an ongoing active reservation stays visible without an initial cancellation link', async ({ page, context, request }) => {
  await context.addCookies([{ name: 'fixture-family', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await login(page);
  await request.post(trace, { data: { mode: 'on', reset: true } });
  try {
    await choose(page);
    await page.getByRole('link', { name: /Review reservation for Conference slot 01/ }).click();
    await page.getByLabel('I confirm this child and conference time.').check();
    await page.getByRole('button', { name: 'Confirm reservation' }).click();
    await expect(page.getByRole('main').getByRole('status')).toContainText('Conference reserved.');
    await request.post(trace, { data: { mode: 'ongoing' } });
    await page.getByRole('link', { name: 'Back to conferences' }).click();
    const reservations = page.getByRole('region', { name: 'My reservations' });
    await expect(reservations.getByRole('heading', { name: 'Conference slot 01' })).toBeVisible();
    await expect(reservations.getByText('This reservation can no longer be cancelled here.')).toBeVisible();
    await expect(reservations.getByRole('link', { name: /Review cancellation/ })).toHaveCount(0);
    expect((await (await request.get(trace)).json()).writes).toEqual(['book']);
  } finally { await request.post(trace, { data: { mode: null } }); }
});
