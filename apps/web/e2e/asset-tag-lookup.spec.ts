import { expect as standardExpect, test } from '@playwright/test';

const expect = standardExpect.configure({ timeout: 20_000 });
test.describe.configure({ timeout: 130_000 });
const ownerSchool = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const root = ownerSchool + '/inventory-assets';
const otherSchool = '/workspace/abeb036a-431a-4f7b-a2e3-ea83c44110a8';
const trace = 'http://127.0.0.1:8024/health/asset-register';

test('staff checks one exact typed asset tag, then deliberately opens the private record', async ({ page, request }) => {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
  const setMode = async (mode: 'tag' | 'tag-partial' | 'manage' | null, reset = false) => {
    expect((await request.post(trace, { data: { mode, reset } })).ok()).toBe(true);
  };
  const recorded = async (): Promise<unknown[]> => (await request.get(trace)).json();
  await setMode('tag', true);
  try {
    await page.goto(ownerSchool);
    await page.getByRole('link', { name: 'Physical asset register' }).click();
    const panel = page.getByRole('region', { name: 'Find an asset by tag' });
    const tag = panel.getByLabel('Physical asset tag'), check = panel.getByRole('button', { name: 'Check exact tag' });
    const verified = panel.getByRole('link', { name: 'Open the verified asset record' });
    await expect(tag).toBeVisible();
    expect(await recorded()).toEqual([]);
    await tag.fill(' tag-1 ');
    await check.click();
    await expect(verified).toBeVisible();
    expect(await recorded()).toEqual([{ action: 'tag-lookup', matched: true }, { action: 'detail' }]);
    expect(await page.content()).not.toContain('Synthetic neighboring asset');
    expect(await page.content()).not.toContain('Synthetic asset 1');
    const href = await verified.getAttribute('href');
    expect(href).toMatch(/^\/workspace\/[^/]+\/inventory-assets\?selection=/);
    expect(href).not.toMatch(/tag-1|tag=|55ac7e20|25909dee/i);
    await verified.click();
    const details = page.getByRole('region', { name: 'Asset details' });
    await expect(details.getByText('Synthetic asset 1 (TAG-1)', { exact: true })).toBeVisible();
    await expect(details.getByRole('form')).toHaveCount(0);
    expect(await recorded()).toEqual([{ action: 'tag-lookup', matched: true }, { action: 'detail' }, { action: 'detail' }]);

    const foreignHref = href!.replace(ownerSchool, otherSchool);
    expect((await page.goto(foreignHref))?.status()).toBe(404);
    await expect(page.getByText('Synthetic asset 1 (TAG-1)', { exact: true })).toHaveCount(0);
    expect(await recorded()).toEqual([{ action: 'tag-lookup', matched: true }, { action: 'detail' }, { action: 'detail' }]);

    await page.goto(root);
    const neutral = panel.getByRole('alert');
    await tag.fill('TAG');  // prefix of the exact asset and neighboring asset: do not search/list
    await check.click();
    await expect(neutral).toHaveText('Could not verify this exact asset tag. No record was shown.');
    await expect(verified).toHaveCount(0);
    expect((await recorded()).slice(3)).toEqual([{ action: 'tag-lookup', matched: false }]);

    await tag.fill('bad://tag');
    await expect(neutral).toHaveCount(0);
    await check.click();
    await expect(neutral).toHaveText('Could not verify this exact asset tag. No record was shown.');
    await expect(verified).toHaveCount(0);
    expect((await recorded()).slice(3)).toEqual([{ action: 'tag-lookup', matched: false }]);
    expect(page.url()).not.toMatch(/bad|tag=|selection=/);

    await setMode('tag-partial');
    await tag.fill('TAG-1');
    await expect(neutral).toHaveCount(0);
    await check.click();
    await expect(neutral).toBeVisible();
    await expect(verified).toHaveCount(0);
    expect((await recorded()).slice(3)).toEqual([{ action: 'tag-lookup', matched: false }, { action: 'tag-lookup', matched: true }]);

    await setMode('manage');
    await tag.fill('TAG-10');
    await expect(neutral).toHaveCount(0);
    await check.click();
    await expect(neutral).toBeVisible();
    await expect(verified).toHaveCount(0);
    expect((await recorded()).slice(3)).toEqual([{ action: 'tag-lookup', matched: false }, { action: 'tag-lookup', matched: true }]);
  } finally { await setMode(null); }
});

test('the private asset tag check stays disabled until its browser code loads', async ({ page, request }) => {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
  const setMode = async (mode: 'tag' | null, reset = false) => {
    expect((await request.post(trace, { data: { mode, reset } })).ok()).toBe(true);
  };
  const recorded = async (): Promise<unknown[]> => (await request.get(trace)).json();
  const origin = new URL(page.url()).origin;
  const isBundle = (url: URL) => url.origin === origin && url.pathname.startsWith('/_next/static/') && url.pathname.endsWith('.js');
  const withheld = new Set<string>();
  const gate = Promise.withResolvers<void>();
  await page.route(isBundle, async (route) => {
    withheld.add(route.request().url());
    await gate.promise;
    await route.continue();
  });
  const submissionNavigations: boolean[] = [];
  page.on('request', (outgoing) => {
    if (outgoing.method() === 'POST' && new URL(outgoing.url()).pathname === root)
      submissionNavigations.push(outgoing.isNavigationRequest());
  });

  try {
    await setMode('tag', true);
    await page.goto(root, { waitUntil: 'commit' });
    const panel = page.getByRole('region', { name: 'Find an asset by tag' });
    const tag = panel.getByLabel('Physical asset tag');
    const check = panel.getByRole('button', { name: 'Check exact tag' });
    // Prove an actual app script is outstanding when we check the server-rendered form.
    await expect.poll(() => withheld.size).toBeGreaterThan(0);
    await expect(tag).toBeDisabled();
    await expect(check).toBeDisabled();
    await check.evaluate((node: HTMLButtonElement) => node.click());
    expect(submissionNavigations).toEqual([]);
    await expect(page).toHaveURL(origin + root);

    const scriptLoaded = page.waitForResponse((response) => withheld.has(response.url()) && response.ok());
    gate.resolve();
    await scriptLoaded;
    await expect(tag).toBeEnabled();
    await expect(check).toBeEnabled();
    expect(submissionNavigations).toEqual([]);
    expect(await recorded()).toEqual([]);
    await tag.fill('TAG-1');
    await check.click();
    await expect(panel.getByRole('link', { name: 'Open the verified asset record' })).toBeVisible();
    expect(submissionNavigations).toEqual([false]);
    expect(await recorded()).toEqual([{ action: 'tag-lookup', matched: true }, { action: 'detail' }]);
    await expect(page).toHaveURL(origin + root);
  } finally {
    gate.resolve();
    await setMode(null);
  }
});
