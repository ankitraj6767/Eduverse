import { expect as standardExpect, test, type Page } from '@playwright/test';

const expect = standardExpect.configure({ timeout: 20_000 });
test.describe.configure({ timeout: 130_000 });
const school = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const base = school + '/inventory-stock';
const trace = 'http://127.0.0.1:8024/health/stock-register';
const itemRef = '61e43257-240e-4d4a-ada3-000000000001';
async function login(page: Page) {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
}
async function reviewChange(page: Page, title: string) {
  await page.getByRole('button', { name: 'Review change' }).click();
  const review = page.getByRole('region', { name: title, exact: true });
  await expect(review.getByRole('heading')).toBeFocused();
  await expect(review.getByRole('button', { name: 'Confirm change' })).toBeDisabled();
  return review;
}

test('read-only scope requires explicit actions before inventory or exact school-local ledger loads', async ({ page, request }) => {
  await login(page);
  await request.post(trace, { data: { mode: 'read', reset: true } });
  try {
    await page.goto(school);
    const entry = page.getByRole('link', { name: 'Inventory stock register' });
    await entry.focus();
    expect(await (await request.get(trace)).json()).toEqual([]);
    await entry.press('Enter');
    expect(await (await request.get(trace)).json()).toEqual([]);
    await expect(page.getByRole('link', { name: 'Create stock item' })).toHaveCount(0);
    await page.getByRole('link', { name: 'Browse stock items' }).click();
    const list = page.getByRole('region', { name: 'Stock items' });
    await expect(list.getByRole('listitem')).toHaveCount(24);
    await list.getByRole('link', { name: 'Next page' }).click();
    await expect(list.getByRole('listitem')).toHaveCount(1);
    await list.getByRole('link', { name: 'First page' }).click();
    const link = list.getByRole('link', { name: 'Synthetic stock 1 (KIT-1)', exact: true });
    const href = (await link.getAttribute('href'))!;
    expect(href).not.toContain(itemRef);
    expect((await page.goto(href))?.headers()['cache-control']).toContain('no-store');
    await expect(page.getByRole('form', { name: 'Draft an exact item change' })).toHaveCount(0);
    const history = page.getByRole('link', { name: 'View movement history' });
    await history.focus();
    expect((await (await request.get(trace)).json()).some((row: { action: string }) => row.action === 'ledger')).toBe(false);
    await history.press('Enter');
    const ledger = page.getByRole('region', { name: 'Movement history' });
    await expect(ledger.getByRole('listitem')).toHaveCount(24);
    await ledger.getByRole('link', { name: 'Next page' }).click();
    await expect(ledger.getByRole('listitem')).toHaveCount(1);
    await expect(ledger.getByText('2026-11-27', { exact: true })).toBeVisible();
    await expect(ledger.getByText('Balance: 24 → 25 · Revision 50', { exact: true })).toBeVisible();
    expect(await page.content()).not.toContain('stock-actor-private');
    const check = ledger.getByRole('link', { name: 'Check recorded movement, revision 50' });
    const selected = (await check.getAttribute('href'))!;
    const ledgerReads = async () => (await (await request.get(trace)).json())
      .filter((row: { action: string }) => row.action === 'ledger').length;
    const beforeCheck = await ledgerReads();
    await check.focus();
    expect(await ledgerReads()).toBe(beforeCheck);
    expect(selected).not.toContain(itemRef);
    expect(selected).not.toContain('9f5dd44d-18d3-441f-8006-000000000025');
    await check.press('Enter');
    const movement = page.getByRole('region', { name: 'Exact recorded stock movement' });
    await expect(movement.getByText('24 → 25', { exact: true })).toBeVisible();
    await expect(movement.getByText('50', { exact: true })).toBeVisible();
    await expect(movement.getByText('These are the balances at this recorded movement, not current stock.')).toBeVisible();
    await expect(page.getByRole('region', { name: 'Movement history' })).toHaveCount(0);
    await expect(page.getByRole('link', { name: 'Open current item' })).toHaveCount(0);
    expect(await ledgerReads()).toBe(beforeCheck + 1);
    await movement.getByRole('link', { name: 'Back to movement history' }).click();
    await expect(ledger.getByRole('listitem')).toHaveCount(1);
    await expect(ledger.getByText('Balance: 24 → 25 · Revision 50', { exact: true })).toBeVisible();
    expect(await ledgerReads()).toBe(beforeCheck + 2);
    await page.setViewportSize({ width: 320, height: 760 });
    expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
    const checked = await ledgerReads();
    await request.post(trace, { data: { mode: 'manage' } });
    expect((await page.goto(selected))?.status()).toBe(404);
    expect(await ledgerReads()).toBe(checked);
    expect((await page.goto(href))?.status()).toBe(404);
    expect((await page.goto(base + '?item=' + itemRef))?.status()).toBe(404);
    await request.post(trace, { data: { mode: 'off' } });
    expect((await page.goto(base))?.status()).toBe(404);
  } finally { await request.post(trace, { data: { mode: null } }); }
});

test('management-only changes never request protected inventory and replay only the exact movement operation', async ({ page, request }) => {
  await login(page);
  await request.post(trace, { data: { mode: 'manage', reset: true } });
  try {
    await page.goto(base);
    await expect(page.getByRole('link', { name: 'Browse stock items' })).toHaveCount(0);
    await page.getByRole('link', { name: 'Create stock item' }).click();
    await expect(page.getByRole('button', { name: 'Review change' })).toBeEnabled();
    await page.getByLabel('Item code').fill('synthetic-25');
    await page.getByLabel('Unit label').fill('each');
    await page.getByLabel('Item label').fill('Synthetic item');
    const create = await reviewChange(page, 'Create item');
    expect(await (await request.get(trace)).json()).toEqual([]);
    await create.getByRole('checkbox').check();
    await create.getByRole('button', { name: 'Confirm change' }).click();
    const created = create.getByRole('status');
    await expect(created).toContainText('Stock item created.');
    await expect(created.getByRole('link')).toHaveCount(0);
    const ref = (await created.locator('code').textContent())!;
    async function edit(revision: number, action: 'rename' | 'movement' | 'retire', title: string) {
      await page.getByRole('link', { name: 'Change a known item' }).click();
      await expect(page.getByRole('button', { name: 'Review change' })).toBeEnabled();
      await page.getByLabel('Item reference').fill(ref);
      await page.getByLabel('Expected revision').fill(String(revision));
      await page.getByLabel('Change to review').selectOption(action);
      if (action === 'rename') await page.getByLabel('New label').fill('New synthetic label');
      if (action === 'movement') {
        await page.getByLabel('Direction').selectOption(revision === 1 ? 'RECEIPT' : 'USED');
        await page.getByLabel('Whole units').fill('2');
      }
      const review = await reviewChange(page, title);
      await review.getByRole('checkbox').check();
      await review.getByRole('button', { name: 'Confirm change' }).click();
      return review;
    }
    const rename = await edit(0, 'rename', 'Change item label');
    await expect(rename.getByRole('status')).toContainText('Item label changed.');
    const receive = await edit(1, 'movement', 'Record stock movement');
    await expect(receive.getByRole('alert')).toContainText('We could not verify this movement.');
    await receive.getByRole('button', { name: 'Retry same movement' }).click();
    await expect(receive.getByRole('status')).toContainText('Stock movement recorded.');
    const usage = await edit(2, 'movement', 'Record stock movement');
    await expect(usage.getByRole('status')).toContainText('Stock movement recorded.');
    const stale = await edit(2, 'rename', 'Change item label');
    await expect(stale.getByRole('alert')).toContainText('The school rejected this exact revision or change.');
    await expect(stale.getByRole('button', { name: 'Confirm change' })).toHaveCount(0);
    const retirement = await edit(3, 'retire', 'Permanently retire item');
    await expect(retirement.getByRole('status')).toContainText('Stock item retired.');
    await expect(retirement.getByRole('status').getByRole('link')).toHaveCount(0);
    const writes = await (await request.get(trace)).json();
    expect(writes.map(({ action }: { action: string }) => action)).toEqual(['create', 'rename', 'move', 'move', 'move', 'rename', 'retire']);
    expect(writes[2]).toEqual(writes[3]);
    expect(writes[2].input).toMatchObject({ direction: 'RECEIPT', amount: 2, expectedRevision: 1, operationId: expect.stringMatching(/^[0-9a-f-]{36}$/) });
    expect(writes[4].input).toMatchObject({ direction: 'USED', amount: 2, expectedRevision: 2 });
    expect(await page.content()).not.toContain('fixture-balance-private');
  } finally { await request.post(trace, { data: { mode: null } }); }
});
