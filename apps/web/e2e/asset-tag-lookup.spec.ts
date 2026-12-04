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
