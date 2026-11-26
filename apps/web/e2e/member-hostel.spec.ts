import { expect as standardExpect, test, type Page } from '@playwright/test';

const expect = standardExpect.configure({ timeout: 20_000 });
test.describe.configure({ timeout: 120_000 });
const school = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const foreign = '/workspace/9fcae20e-72b9-49aa-8a9f-df6d53ff84c8';
const home = school + '/my-hostel';
const child = 'f4140406-c255-4030-832e-9e09760a5dbc';
const childCursor = '19491618-8139-4874-ab3f-000000000024';
const trace = 'http://127.0.0.1:8024/health/member-hostel';
async function login(page: Page) {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
}

test('guardian explicitly selects only a linked child via opaque, paged and session-bound links', async ({ page, context, request, browser, baseURL }) => {
  await context.addCookies([{ name: 'fixture-family', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await login(page);
  await request.post(trace, { data: { mode: 'on', reset: true } });
  const otherSession = await browser.newContext({ baseURL });
  try {
    await page.goto(school);
    const open = page.getByRole('link', { name: 'My boarding bed' });
    await open.focus();
    expect(await (await request.get(trace)).json()).toEqual([]);
    await open.press('Enter');
    await expect(page.getByRole('heading', { name: 'My boarding bed' })).toBeVisible();
    await expect(page.getByText('Synthetic Learner', { exact: true })).toHaveCount(0);
    await page.getByRole('link', { name: 'Choose a linked child' }).click();
    const list = page.getByRole('region', { name: 'Choose a linked child' });
    await expect(list.getByRole('listitem')).toHaveCount(24);
    expect(await page.content()).not.toContain(childCursor);
    await page.getByRole('navigation', { name: 'Linked child pages' }).getByRole('link', { name: 'Next page' }).click();
    await expect(list.getByRole('listitem')).toHaveCount(1);
    const studentLink = list.getByRole('link', { name: 'View boarding bed for Synthetic Learner' });
    const href = await studentLink.getAttribute('href');
    expect(href).toMatch(/view=children&selection=ey/);
    expect(await page.content()).not.toContain(child);
    expect(await (await request.get(trace)).json()).toEqual([]);

    await otherSession.addCookies([{ name: 'fixture-student', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
    const other = await otherSession.newPage();
    await login(other);
    expect((await other.goto(href!))?.status()).toBe(404);
    expect((await page.goto(home + '?view=children&child=' + child))?.status()).toBe(404);
    expect((await page.goto(foreign + '/my-hostel?view=self'))?.status()).toBe(404);
    expect(await (await request.get(trace)).json()).toEqual([]);
    const response = await page.goto(href!);
    expect(response?.headers()['cache-control']).toContain('no-store');
    const assigned = page.getByRole('region', { name: 'Assigned boarding bed for Synthetic Learner' });
    await expect(assigned.getByText('Linked fixture building')).toBeVisible();
    await expect(assigned.getByText('<b>Linked fixture room</b>', { exact: true })).toBeVisible();
    await expect(assigned.locator('b')).toHaveCount(0);
    await expect(assigned.getByText('LINKED_A-2')).toBeVisible();
    await expect(assigned.locator('time')).toHaveAttribute('datetime', '2026-11-26');
    expect(await page.content()).not.toContain('must-not-expose-boarding-fixture');
    expect(await page.content()).not.toContain(child);
    expect(await (await request.get(trace)).json()).toEqual([child]);
    await page.setViewportSize({ width: 320, height: 760 });
    expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
    await request.post(trace, { data: { mode: 'released' } });
    await page.reload({ waitUntil: 'domcontentloaded' });
    await expect(page.getByText('No current boarding assignment is available for this selection.')).toBeVisible();
    await expect(assigned).toHaveCount(0);
    await request.post(trace, { data: { mode: 'revoked' } });
    expect((await page.reload({ waitUntil: 'domcontentloaded' }))?.status()).toBe(404);
  } finally {
    await request.post(trace, { data: { mode: null } });
    await otherSession.close();
  }
});

test('verified student can see only their own current assignment with unavailable and default-off distinct', async ({ page, context, request }) => {
  await page.goto(home + '?view=self');
  await expect(page).toHaveURL(/\/workspace$/);
  await context.addCookies([{ name: 'fixture-student', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await login(page);
  await request.post(trace, { data: { mode: 'off', reset: true } });
  try {
    await page.goto(school);
    await expect(page.getByRole('link', { name: 'My boarding bed' })).toHaveCount(0);
    expect((await page.goto(home + '?view=self'))?.status()).toBe(404);
    await request.post(trace, { data: { mode: 'on' } });
    await page.goto(home);
    await expect(page.getByRole('link', { name: 'Choose a linked child' })).toHaveCount(0);
    expect(await (await request.get(trace)).json()).toEqual([]);
    await page.getByRole('link', { name: 'View my boarding bed' }).click();
    await expect(page.getByText('Own fixture building')).toBeVisible();
    await expect(page.getByText('OWN_BED-1')).toBeVisible();
    await expect(page.getByText('Linked fixture building')).toHaveCount(0);
    expect(await (await request.get(trace)).json()).toEqual([null]);
    await request.post(trace, { data: { mode: 'unavailable' } });
    await page.reload({ waitUntil: 'domcontentloaded' });
    await expect(page.getByText('Boarding details are unavailable right now.', { exact: false })).toBeVisible();
    await expect(page.getByText('No current boarding assignment is available', { exact: false })).toHaveCount(0);
    await expect(page.getByText('OWN_BED-1')).toHaveCount(0);
  } finally { await request.post(trace, { data: { mode: null } }); }
});
