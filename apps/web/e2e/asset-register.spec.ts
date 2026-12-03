import { expect as standardExpect, test, type Page } from '@playwright/test';

const expect = standardExpect.configure({ timeout: 20_000 });
test.describe.configure({ timeout: 130_000 });
const school = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const root = school + '/inventory-assets';
const trace = 'http://127.0.0.1:8024/health/asset-register';
const category = '25909dee-69e3-4a74-8111-000000000001';
const asset = '55ac7e20-f66b-4629-9a8e-000000000001';
async function login(page: Page) {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
}

test('private read scope intentionally browses an exact category and school-local history, without any write form', async ({ page, request }) => {
  await login(page);
  await request.post(trace, { data: { mode: 'read', reset: true } });
  try {
    await page.goto(school);
    const entry = page.getByRole('link', { name: 'Physical asset register' });
    await entry.focus();
    expect(await (await request.get(trace)).json()).toEqual([]);
    await entry.press('Enter');
    expect(await (await request.get(trace)).json()).toEqual([]);
    await expect(page.getByRole('link', { name: 'Manage asset records' })).toHaveCount(0);
    await page.getByRole('link', { name: 'Browse asset categories' }).click();
    const categories = page.getByRole('region', { name: 'Asset categories' });
    await expect(categories.getByRole('listitem')).toHaveCount(24);
    await categories.getByRole('link', { name: 'Next page' }).click();
    await expect(categories.getByRole('listitem')).toHaveCount(1);
    await categories.getByRole('link', { name: 'First page' }).click();
    const chosen = categories.getByRole('link', { name: 'Synthetic category 1 (CAT-1)', exact: true });
    expect(await chosen.getAttribute('href')).not.toContain(category);
    await chosen.click();
    const catalogue = page.getByRole('region', { name: 'Assets in this category' });
    const assetLink = catalogue.getByRole('link', { name: 'Synthetic asset 1 (TAG-1)' });
    const href = (await assetLink.getAttribute('href'))!;
    expect(href).not.toContain(asset);
    expect((await page.goto(href))?.headers()['cache-control']).toContain('no-store');
    const exact = page.getByRole('region', { name: 'Asset details' });
    await expect(exact.getByText('Frozen synthetic label')).toBeVisible();
    await expect(exact.getByRole('form')).toHaveCount(0);
    const historyLink = exact.getByRole('link', { name: 'View state history' });
    await historyLink.focus();
    expect((await (await request.get(trace)).json()).some(({ action }: { action: string }) => action === 'history')).toBe(false);
    await historyLink.press('Enter');
    const history = page.getByRole('region', { name: 'Asset state history' });
    await expect(history.getByRole('listitem')).toHaveCount(24);
    await history.getByRole('link', { name: 'Next page' }).click();
    await expect(history.getByRole('listitem')).toHaveCount(1);
    await expect(history.getByText('2026-11-27', { exact: true })).toBeVisible();
    await expect(history.getByText('Available to Out of service', { exact: true })).toBeVisible();
    expect(await page.content()).not.toContain('fixture-asset-actor-private');
    await page.setViewportSize({ width: 320, height: 760 });
    expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
    const laterHistory = page.url();
    await history.getByRole('link', { name: 'Back to asset details', exact: true }).click();
    await expect(exact.getByText('Frozen synthetic label')).toBeVisible();
    await exact.getByRole('link', { name: 'Back to this asset catalogue page', exact: true }).click();
    await expect(catalogue.getByRole('link', { name: 'Synthetic asset 1 (TAG-1)' })).toBeVisible();
    await request.post(trace, { data: { mode: 'manage' } });
    expect((await page.goto(laterHistory))?.status()).toBe(404);
    expect((await page.goto(href))?.status()).toBe(404);
    expect((await page.goto(root + '?category=' + category + '&asset=' + asset))?.status()).toBe(404);
    await request.post(trace, { data: { mode: 'off' } });
    expect((await page.goto(root))?.status()).toBe(404);
  } finally { await request.post(trace, { data: { mode: null } }); }
});

test('manage-only category and exact asset changes do not read; state replay keeps one reviewed operation', async ({ page, request }) => {
  await login(page);
  await request.post(trace, { data: { mode: 'manage', reset: true } });
  try {
    await page.goto(root);
    await expect(page.getByRole('link', { name: 'Browse asset categories' })).toHaveCount(0);
    async function draft(operation: string) {
      await page.getByRole('link', { name: 'Manage asset records' }).click();
      await page.getByLabel('Change to review').selectOption(operation);
      await expect(page.getByRole('button', { name: 'Review change' })).toBeEnabled();
    }
    async function confirm(title: string) {
      await page.getByRole('button', { name: 'Review change' }).click();
      const review = page.getByRole('region', { name: title, exact: true });
      await expect(review.getByRole('heading')).toBeFocused();
      await expect(review.getByRole('button', { name: 'Confirm change' })).toBeDisabled();
      await review.getByRole('checkbox').check();
      await review.getByRole('button', { name: 'Confirm change' }).click();
      return review;
    }
    async function receipt(review: ReturnType<Page['getByRole']>, message: string) {
      const status = review.getByRole('status');
      await expect(status).toContainText(message);
      await expect(status.getByRole('link')).toHaveCount(0);
      expect(await status.textContent()).not.toContain('fixture-asset-private-extra');
      return (await status.locator('code').textContent())!;
    }
    await draft('category-new');
    await page.getByLabel('Category code').fill('synthetic-new');
    await page.getByLabel('Label', { exact: true }).fill('New synthetic category');
    const categoryId = await receipt(await confirm('Create asset category'), 'Asset category created.');
    await draft('asset-new');
    await page.getByLabel('Category reference').fill(categoryId);
    await page.getByLabel('Asset tag').fill('sample.26');
    await page.getByLabel('Label', { exact: true }).fill('New synthetic asset');
    const assetId = await receipt(await confirm('Register a physical asset'), 'Physical asset registered.');
    async function exactDraft(operation: string, revision: number) {
      await draft(operation);
      await page.getByLabel('Category reference').fill(categoryId);
      await page.getByLabel('Asset reference').fill(assetId);
      await page.getByLabel('Expected revision').fill(String(revision));
    }
    await exactDraft('asset-label', 0);
    await page.getByLabel('Label', { exact: true }).fill('New synthetic label');
    await receipt(await confirm('Change asset label'), 'Asset label changed.');
    await exactDraft('asset-state', 1);
    await page.getByLabel('Requested state').selectOption('OUT_OF_SERVICE');
    const event = await confirm('Change asset state');
    await expect(event.getByRole('alert')).toContainText('We could not verify the state change.');
    await event.getByRole('button', { name: 'Retry same state change' }).click();
    await receipt(event, 'Asset state change recorded.');
    await exactDraft('asset-state', 2);
    await page.getByLabel('Requested state').selectOption('RETIRED');
    await receipt(await confirm('Change asset state'), 'Asset state change recorded.');
    await exactDraft('asset-label', 3);
    await page.getByLabel('Label', { exact: true }).fill('Should remain retired');
    const retired = await confirm('Change asset label');
    await expect(retired.getByRole('alert')).toContainText('The school could not accept this exact change.');
    await draft('category-edit');
    await page.getByLabel('Category reference').fill(categoryId);
    await page.getByLabel('Expected revision').fill('0');
    await page.getByLabel('Label', { exact: true }).fill('New frozen category label');
    await page.getByLabel('New registrations').selectOption('false');
    await receipt(await confirm('Edit asset category'), 'Asset category updated.');
    const writes = await (await request.get(trace)).json();
    expect(writes.map(({ action }: { action: string }) => action))
      .toEqual(['create-category', 'register', 'rename', 'state', 'state', 'state', 'rename', 'edit-category']);
    expect(writes[4]).toEqual(writes[3]);
    expect(writes[3].input).toEqual({ state: 'OUT_OF_SERVICE', expectedRevision: 1, operationId: expect.stringMatching(/^[0-9a-f-]{36}$/) });
    expect(writes[5].input).toMatchObject({ state: 'RETIRED', expectedRevision: 2 });
  } finally { await request.post(trace, { data: { mode: null } }); }
});
