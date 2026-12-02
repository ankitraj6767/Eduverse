import { expect, test } from '@playwright/test';

test.use({ javaScriptEnabled: false });

test('staff sign out from a no-referrer shared frame through a private native confirmation', async ({ page, request }) => {
  const route = '/workspace/f410e65c-ac9c-47a8-b6b2-000000000001/my-staff-time';
  const fixture = 'http://127.0.0.1:8024/health/my-staff-time';
  await request.post(fixture, { data: { mode: 'enabled', reset: true } });
  try {
    await page.goto('/workspace');
    await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
    await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
    await page.goto(route);
    await expect(page.getByRole('heading', { name: 'My staff time', exact: true })).toBeVisible();
    await expect(page.locator('meta[name=referrer]')).toHaveAttribute('content', 'no-referrer');
    const entry = page.getByRole('link', { name: 'Sign out', exact: true });
    await expect(entry).toHaveAttribute('href', '/auth/sign-out');
    await expect(entry).toHaveAttribute('rel', 'noreferrer');
    const confirm = page.waitForResponse(response =>
      new URL(response.url()).pathname === '/auth/sign-out' && response.request().method() === 'GET');
    await entry.click();
    const response = await confirm;
    expect(response.status()).toBe(200);
    expect(response.headers()['cache-control']).toContain('no-store');
    expect(response.headers()['x-robots-tag']).toContain('noindex');
    expect(await response.request().headerValue('referer')).toBeNull();
    await expect(page.getByRole('heading', { name: 'Sign out of Eduverse?' })).toBeVisible();
    await expect(page.locator('meta[name=referrer]')).toHaveAttribute('content', 'same-origin');

    await page.getByRole('link', { name: 'Back to school workspaces' }).click();
    await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
    await page.goto(route);
    await page.getByRole('link', { name: 'Sign out', exact: true }).click();
    const post = page.waitForResponse(r =>
      new URL(r.url()).pathname === '/auth/logout' && r.request().method() === 'POST');
    await page.getByRole('button', { name: 'Sign out', exact: true }).click();
    expect((await post).status()).toBe(303);
    await expect(page.getByRole('heading', { name: 'Sign in to Eduverse' })).toBeVisible();
    await page.goto(route);
    await expect(page).toHaveURL(/\/workspace$/);
    await expect(page.getByRole('heading', { name: 'Sign in to Eduverse' })).toBeVisible();
  } finally {
    await request.post(fixture, { data: { mode: 'off', reset: true } });
  }
});
