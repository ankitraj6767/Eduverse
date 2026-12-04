import { expect, test, type Page } from '@playwright/test';

const web = 'http://127.0.0.1:3024';
const api = 'http://127.0.0.1:8024';
const controls = api + '/health/applicant-verified-status-bookmark';
const status = '/schools/synthetic-status-bookmark/apply/historic-closed-cycle/status';
const login = web + '/auth/login?' + new URLSearchParams({
  applySchool: 'synthetic-status-bookmark', applyForm: 'historic-closed-cycle', applyView: 'verified-status',
});
const heading = 'Verified application status';
const submit = 'Sign in with your verified account';

test.beforeEach(async ({ request }) => {
  const response = await request.put(controls);
  expect(response.ok()).toBe(true);
  expect(await response.json()).toEqual({ enabled: true, events: [] });
});
test.afterEach(async ({ request }) => {
  const response = await request.delete(controls);
  expect(response.ok()).toBe(true);
  expect(await response.json()).toEqual({ enabled: false, events: [] });
});

function formPost(page: Page) {
  return page.waitForResponse((response) => response.url() === login && response.request().method() === 'POST');
}

test('a historic status bookmark submits a real first-party form and returns the original applicant’s exact status', async ({ page, request }) => {
  const response = await page.goto(status);
  expect(response?.ok()).toBe(true);
  await expect(page.locator('meta[name=referrer]')).toHaveAttribute('content', 'same-origin');
  await expect(page.getByRole('heading', { name: heading, exact: true })).toBeVisible();
  await expect(page.getByText('Approved', { exact: true })).toHaveCount(0);
  const [posted] = await Promise.all([
    formPost(page), page.waitForResponse((response) => response.url() === web + status &&
      response.request().method() === 'GET' && response.request().isNavigationRequest()),
    page.getByRole('button', { name: submit, exact: true }).click(),
  ]);
  expect(posted.status()).toBe(303);
  expect(await posted.request().headerValue('origin')).toBe(web);
  await expect(page).toHaveURL(web + status);
  await expect(page.getByRole('heading', { name: heading, exact: true })).toBeVisible();
  await expect(page.getByText('Approved', { exact: true })).toBeVisible();
  await expect(page.locator('time')).toHaveAttribute('datetime', '2026-11-27T08:15:00Z');
  await expect(page.getByRole('button', { name: 'Submit application', exact: true })).toHaveCount(0);
  expect(await (await request.get(controls)).json()).toEqual({
    enabled: true, events: [{ resource: 'verified-status', method: 'GET', actor: 'original' }],
  });
});

test('another signed-in identity cannot see that application from the same bookmark', async ({ page, context, request }) => {
  // Reuse the existing synthetic IdP actor selection; never forge a Web session.
  await context.addCookies([{ name: 'fixture-family', value: 'enabled', url: api }]);
  await page.goto(status);
  const [posted] = await Promise.all([
    formPost(page), page.waitForResponse((response) => response.url() === web + status &&
      response.request().method() === 'GET' && response.request().isNavigationRequest()),
    page.getByRole('button', { name: submit, exact: true }).click(),
  ]);
  expect(posted.status()).toBe(303);
  expect(await posted.request().headerValue('origin')).toBe(web);
  await expect(page).toHaveURL(web + status);
  await expect(page.getByRole('heading', { name: heading, exact: true })).toHaveCount(0);
  await expect(page.getByText('Approved', { exact: true })).toHaveCount(0);
  expect(await (await request.get(controls)).json()).toEqual({
    enabled: true, events: [{ resource: 'verified-status', method: 'GET', actor: 'different' }],
  });
});

test('a real cross-origin form cannot start the bookmarked status sign-in', async ({ page, request }) => {
  await page.goto(controls + '/foreign-form');
  const [denied] = await Promise.all([formPost(page), page.getByRole('button', {
    name: 'Try sign-in from another origin', exact: true,
  }).click()]);
  expect(await denied.request().headerValue('origin')).toBe(api);
  expect(denied.status()).toBe(403);
  expect(denied.headers().location).toBeUndefined();
  await expect(page).toHaveURL(login);
  expect(await (await request.get(controls)).json()).toEqual({ enabled: true, events: [] });
});
