import { expect as standardExpect, test } from '@playwright/test';

const expect = standardExpect.configure({ timeout: 20_000 });
test.describe.configure({ timeout: 130_000 });
const school = '19d46c90-bb7c-44d2-b15d-af6353df77e1';
const circulationOnly = 'b9d751a8-4961-4c8c-987e-9b6992396f72';
const base = '/workspace/' + school + '/library';
const summary = base + '/inventory-summary';
const controls = 'http://127.0.0.1:8024/health/staff-library-inventory-summary';
const exact = (status: number) => ({ school, method: 'GET', hasQuery: false, staff: true, status });

test('staff deliberately opens a whole-school Library inventory summary and retries only the exact failed read', async ({ page, request }) => {
  const mode = async (next: string | null) => {
    expect((await request.post(controls, { data: { mode: next } })).ok()).toBe(true);
  };
  const trace = async () => {
    const response = await request.get(controls);
    expect(response.ok()).toBe(true);
    return response.json();
  };
  const recorded = page.getByRole('region', { name: 'Recorded inventory', exact: true });
  const unavailable = page.getByRole('heading', { name: 'Inventory summary unavailable', exact: true });
  const retry = page.getByRole('link', { name: 'Check this inventory summary again', exact: true });
  const expected = ['105', '0', '1', '2', '3'];

  try {
    await mode('whole');
    await page.goto('/workspace');
    await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
    await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
    await page.goto(base);
    const open = page.getByRole('link', { name: 'Open inventory summary', exact: true });
    await expect(open).toHaveAttribute('href', summary);
    await open.focus();
    expect(await trace()).toEqual([]);
    await open.press('Enter');
    await expect(page).toHaveURL(summary);
    await expect(page.getByRole('heading', { name: 'Library inventory summary', exact: true })).toBeVisible();
    await expect(recorded.locator('dt')).toHaveText([
      'Draft titles', 'Published titles', 'Archived titles', 'Active physical copies', 'Retired physical copies',
    ]);
    await expect(recorded.locator('dd')).toHaveText(expected);
    expect(await trace()).toEqual([exact(200)]);
    await page.getByRole('link', { name: 'Back to library catalogue', exact: true }).click();
    await expect(page).toHaveURL(base);
    expect(await trace()).toEqual([exact(200)]);

    for (const [fault, status] of [['partial', 206], ['ranged', 200]] as const) {
      await mode(fault);
      await page.goto(summary);
      await expect(unavailable).toBeVisible();
      await expect(recorded).toHaveCount(0);
      await expect(page.locator('dd')).toHaveCount(0);
      await expect(retry).toHaveAttribute('href', summary);
      expect(await trace()).toEqual([exact(status)]);
      await mode('whole');
      await retry.click();
      await expect(page).toHaveURL(summary);
      await expect(recorded.locator('dd')).toHaveText(expected);
      expect(await trace()).toEqual([exact(200)]);
    }

    await mode('zero');
    await page.goto(summary);
    await expect(recorded.locator('dd')).toHaveText(['0', '0', '0', '0', '0']);
    await expect(unavailable).toHaveCount(0);
    expect(await trace()).toEqual([exact(200)]);

    await mode('whole');
    expect((await page.goto('/workspace/' + circulationOnly + '/library/inventory-summary'))?.status()).toBe(404);
    await expect(recorded).toHaveCount(0);
    await expect(retry).toHaveCount(0);
    expect(await trace()).toEqual([]);

    await mode('revoked');
    expect((await page.goto(summary))?.status()).toBe(404);
    await expect(recorded).toHaveCount(0);
    await expect(retry).toHaveCount(0);
    expect(await trace()).toEqual([exact(403)]);
  } finally {
    await mode(null);
  }
});
