import { expect as standardExpect, test, type Page } from '@playwright/test';

const expect = standardExpect.configure({ timeout: 20_000 });
test.describe.configure({ timeout: 120_000 });
const school = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const foreign = '/workspace/9fcae20e-72b9-49aa-8a9f-df6d53ff84c8';
const path = school + '/my-announcements';
const child = 'f4140406-c255-4030-832e-9e09760a5dbc';
const rawNotice = 'fa1a54ee-304a-4129-b19e-000000000024';
const trace = 'http://127.0.0.1:8024/health/member-announcements';
async function login(page: Page) {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
}

test('ordinary members only see published school notices and private cursors; no external notifications or autolinks', async ({ page, request }) => {
  await page.goto(path);
  await expect(page).toHaveURL(/\/workspace$/);
  await login(page);
  await request.post(trace, { data: { mode: 'off', reset: true } });
  try {
    await page.goto(school);
    await expect(page.getByRole('link', { name: 'School announcements' })).toHaveCount(0);
    expect((await page.goto(path))?.status()).toBe(404);
    await request.post(trace, { data: { mode: 'on' } });
    await page.goto(school);
    const open = page.getByRole('link', { name: 'School announcements' });
    await open.focus();
    expect(await (await request.get(trace)).json()).toEqual([]);
    await open.press('Enter');
    const feed = page.getByRole('region', { name: 'School-wide notices' });
    await expect(feed.getByRole('listitem')).toHaveCount(24);
    await expect(feed.getByRole('heading', { name: 'School notice 01' })).toBeVisible();
    const first = feed.getByRole('listitem').filter({ has: page.getByRole('heading', { name: 'School notice 01' }) });
    await expect(first.getByText('<strong>Read as text</strong>', { exact: false })).toBeVisible();
    await expect(page.locator('meta[name="format-detection"]')).toHaveAttribute('content', /telephone=no/);
    await expect(feed.locator('strong, [href*="example.invalid"]')).toHaveCount(0);
    await expect(feed.locator('time').first()).toHaveAttribute('datetime', '2026-11-26T13:54:19.123456+05:30');
    await expect(feed.getByText('UTC', { exact: false }).first()).toBeVisible();
    await expect(feed.getByText('Own class notice', { exact: false })).toHaveCount(0);
    expect(await page.content()).not.toContain('must-not-expose-notice-fixture');
    expect(await page.content()).not.toContain(rawNotice);
    const next = page.getByRole('navigation', { name: 'Announcement pages' }).getByRole('link', { name: 'Next page' });
    expect(await next.getAttribute('href')).not.toContain(rawNotice);
    await next.click();
    await expect(feed.getByRole('heading', { name: 'School notice 25' })).toBeVisible();
    expect(await (await request.get(trace)).json()).toEqual([{ child: null, after: '' }, { child: null, after: rawNotice }]);
    await page.setViewportSize({ width: 320, height: 760 });
    expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
    expect((await page.goto(path))?.headers()['cache-control']).toContain('no-store');
    expect((await page.goto(path + '?after=' + rawNotice))?.status()).toBe(404);
    expect((await page.goto(foreign + '/my-announcements'))?.status()).toBe(404);
  } finally { await request.post(trace, { data: { mode: null } }); }
});

test('the expanded notice index wraps a maximum-length single-line title at 320 pixels', async ({ page, request }) => {
  await page.setViewportSize({ width: 320, height: 760 });
  await login(page);
  await request.post(trace, { data: { mode: 'long-index-title', reset: true } });
  try {
    await page.goto(path);
    const title = 'Q'.repeat(160);
    const feed = page.getByRole('region', { name: 'School-wide notices' });
    const index = feed.getByRole('navigation', { name: 'Notices on this page' });
    await index.getByText('Find a notice on this page', { exact: true }).click();
    const entry = index.getByRole('link', { name: title + ' · School-wide · Notice 1 on this page' });
    await expect(entry).toBeVisible();
    await expect(entry).toHaveText(title);
    await expect(entry).toHaveAttribute('href', '#published-notice-1');
    await expect(feed.getByRole('heading', { name: title, exact: true })).toBeVisible();
    expect(await page.evaluate(() => ({
      viewport: document.documentElement.clientWidth,
      scroll: document.documentElement.scrollWidth,
    }))).toEqual({ viewport: 320, scroll: 320 });
    const wrapped = await entry.evaluate((link) =>
      Array.from(link.getClientRects(), (line) => ({ left: line.left, right: line.right })));
    expect(wrapped.length).toBeGreaterThan(1);
    expect(wrapped.every(({ left, right }) => left >= 0 && right <= 320)).toBe(true);
    await expect(feed.getByText('<strong>Read as text</strong>', { exact: false }).first()).toBeVisible();
    await expect(feed.locator('strong, [href*="example.invalid"]')).toHaveCount(0);
    expect(await page.content()).not.toContain('fa1a54ee-304a-4129-b19e-000000000001');
    expect(await page.content()).not.toContain('must-not-expose-notice-fixture');
    expect(await (await request.get(trace)).json()).toEqual([{ child: null, after: '' }]);
  } finally { await request.post(trace, { data: { mode: null } }); }
});

test('current class notices distinguish verified self from an explicitly selected child; revoked access fails closed', async ({ page, context, request, browser, baseURL }) => {
  await context.addCookies([{ name: 'fixture-family', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await login(page);
  await request.post(trace, { data: { mode: 'on', reset: true } });
  const student = await browser.newContext({ baseURL });
  try {
    await page.goto(path);
    await expect(page.getByRole('heading', { name: 'School-wide notices' })).toBeVisible();
    await expect(page.getByText('Exact child class notice')).toHaveCount(0);
    await page.getByRole('link', { name: 'Choose a linked child' }).click();
    const choose = page.getByRole('link', { name: 'View announcements for Synthetic Learner' });
    const link = await choose.getAttribute('href');
    expect(link).toMatch(/view=children&selection=ey/);
    expect(await page.content()).not.toContain(child);
    expect(await (await request.get(trace)).json()).toEqual([{ child: null, after: '' }]);

    await student.addCookies([{ name: 'fixture-student', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
    const self = await student.newPage();
    await login(self);
    expect((await self.goto(link!))?.status()).toBe(404);
    await self.goto(path);
    const own = self.getByRole('region', { name: 'School and current class notices' });
    await expect(own.getByRole('heading', { name: 'Own class notice' })).toBeVisible();
    await expect(own.getByText('Exact child class notice')).toHaveCount(0);
    expect((await page.goto(path + '?view=children&child=' + child))?.status()).toBe(404);

    await page.goto(link!);
    const feed = page.getByRole('region', { name: 'Announcements for Synthetic Learner' });
    await expect(feed.getByRole('heading', { name: 'Exact child class notice' })).toBeVisible();
    await expect(feed.getByText('Own class notice')).toHaveCount(0);
    const after = page.getByRole('navigation', { name: 'Announcement pages' }).getByRole('link', { name: 'Next page' });
    expect(await after.getAttribute('href')).not.toContain(child);
    await after.click();
    await expect(feed.getByRole('listitem')).toHaveCount(2);
    await request.post(trace, { data: { mode: 'withdrawn' } });
    await page.goto(link!);
    await expect(feed.getByRole('heading', { name: 'Exact child class notice' })).toHaveCount(0);
    await request.post(trace, { data: { mode: 'revoked' } });
    expect((await page.reload())?.status()).toBe(404);
    await expect(feed).toHaveCount(0);
  } finally {
    await request.post(trace, { data: { mode: null } });
    await student.close();
  }
});

test('a temporary exact child page outage retries only the same sealed page after an explicit click', async ({ page, context, request }) => {
  await context.addCookies([{ name: 'fixture-family', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await login(page);
  await request.post(trace, { data: { mode: 'on', reset: true } });
  try {
    await page.goto(path + '?view=children');
    await page.getByRole('link', { name: 'View announcements for Synthetic Learner' }).click();
    const feed = page.getByRole('region', { name: 'Announcements for Synthetic Learner' });
    await expect(feed.getByRole('heading', { name: 'Exact child class notice' })).toBeVisible();
    const next = feed.getByRole('link', { name: 'Next page' });
    const target = await next.getAttribute('href');
    expect(target).toMatch(/view=children&selection=ey/);
    await request.post(trace, { data: { mode: 'unavailable', reset: true } });

    await next.click();
    const unavailable = page.getByRole('region', { name: 'Announcements are temporarily unavailable' });
    await expect(unavailable.getByRole('alert')).toHaveText('We couldn’t load this announcement page. Try again to check the same view.');
    await expect(feed).toHaveCount(0);
    await expect(page.getByText('There are no published notices for this view.')).toHaveCount(0);
    expect(await page.content()).not.toContain('must-not-expose-temporary-fixture');
    const retry = page.getByRole('link', { name: 'Retry announcements' });
    await expect(retry).toHaveAttribute('href', target!);
    const failedCalls = await (await request.get(trace)).json();
    expect(failedCalls).toHaveLength(1);
    expect(failedCalls[0]).toEqual({ child, after: expect.stringMatching(/^[0-9a-f-]{36}$/) });
    await request.post(trace, { data: { mode: 'on' } });
    await retry.click();
    await expect(feed.getByRole('listitem')).toHaveCount(2);
    await expect(feed.getByText('Exact child class notice')).toHaveCount(0);
    expect(await (await request.get(trace)).json()).toEqual([failedCalls[0], failedCalls[0]]);
  } finally { await request.post(trace, { data: { mode: null } }); }
});

test('unavailable linked roster hides child data and retries only the original linked announcement page', async ({page, context, request}) => {
  await context.addCookies([{ name:'fixture-family', value:'enabled', domain:'127.0.0.1', path:'/authorize' }]);
  await login(page);
  const chooser = path + '?view=children';
  const mode = async (value: 'on' | 'roster-unavailable' | null, reset = false) => {
    expect((await request.post(trace,{data:{mode:value,reset}})).ok()).toBeTruthy();
  };
  const retry = page.getByRole('link',{name:'Check linked child choices again'});
  const assertUnavailable = async (target: string) => {
    await expect(page.getByRole('region',{name:'Linked child choices are temporarily unavailable'})).toBeVisible();
    await expect(retry).toHaveAttribute('href',target);
    await expect(page.getByRole('link',{name:'Back to my announcements'})).toHaveAttribute('href',path);
    await expect(page.getByText(/Synthetic Learner|Exact child class notice|No linked children are available/)).toHaveCount(0);
    expect(await page.content()).not.toContain('must-not-expose-announcement-roster-fixture');
    expect(await page.content()).not.toContain(child);
    expect(await (await request.get(trace)).json()).toEqual([]);
  };
  await mode('roster-unavailable',true);
  try {
    await page.goto(chooser);
    await assertUnavailable(chooser);
    await mode('on');
    await retry.click();
    const selected = page.getByRole('link',{name:'View announcements for Synthetic Learner'});
    await expect(selected).toBeVisible();
    await selected.click();
    const feed = page.getByRole('region',{name:'Announcements for Synthetic Learner'});
    await expect(feed.getByRole('heading',{name:'Exact child class notice'})).toBeVisible();
    const next = feed.getByRole('link',{name:'Next page'});
    const target = await next.getAttribute('href');
    expect(target).toMatch(/view=children&selection=ey/);

    await mode('roster-unavailable',true);
    await next.click();
    await assertUnavailable(target!);
    await mode('on');
    await retry.click();
    await expect(feed.getByRole('listitem')).toHaveCount(2);
    await expect(feed.getByText('Exact child class notice')).toHaveCount(0);
    expect(await (await request.get(trace)).json()).toEqual([{child,after:expect.stringMatching(/^[0-9a-f-]{36}$/)}]);
  } finally { await mode(null); }
});
