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

test('inventory title drill-down retains the staff-only lifecycle scope through pagination and search', async ({ page, request }) => {
  const mode = async (name: string | null) => {
    expect((await request.post(controls, { data: { mode: name } })).ok()).toBe(true);
  };
  try {
    await mode('catalogue');
    await page.goto('/workspace');
    await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
    await page.goto(summary);
    const draftEntry = page.getByRole('link', { name: 'Browse draft titles', exact: true });
    await expect(draftEntry).toHaveAttribute('href', base + '?state=DRAFT');
    expect(await (await request.get(controls)).json()).toEqual([exact(200)]);
    await draftEntry.click();
    const inventory = page.getByRole('region', { name: 'Book records', exact: true });
    const scopes = page.getByRole('navigation', { name: 'Filter books by lifecycle', exact: true });
    await expect(scopes.getByRole('link', { name: 'Draft titles', exact: true })).toHaveAttribute('aria-current', 'page');
    await expect(inventory.getByRole('link', { name: 'Synthetic draft 01', exact: true })).toBeVisible();
    await expect(inventory.getByRole('link', { name: 'Synthetic draft 25', exact: true })).toHaveCount(0);
    await expect(inventory.getByText('Synthetic published record', { exact: true })).toHaveCount(0);
    const cursor = '7bf9be80-e236-4a25-8422-000000000025';
    const next = inventory.getByRole('link', { name: 'Next page', exact: true });
    await expect(next).toHaveAttribute('href', base + '?state=DRAFT&after=' + cursor);
    await next.click();
    await expect(inventory.getByRole('link', { name: 'Synthetic draft 25', exact: true })).toBeVisible();
    await expect(inventory.getByRole('link', { name: 'First page', exact: true })).toHaveAttribute('href', base + '?state=DRAFT');
    await expect(inventory.getByRole('link', { name: 'Next page', exact: true })).toHaveCount(0);
    const search = page.getByRole('form', { name: 'Filter staff library', exact: true });
    await search.getByRole('searchbox').fill('Synthetic draft 25');
    await search.getByRole('button', { name: 'Search books', exact: true }).click();
    await expect(inventory.getByRole('link', { name: 'Synthetic draft 25', exact: true })).toBeVisible();
    expect(await (await request.get(controls)).json()).toEqual([
      exact(200),
      { catalogue: true, state: 'DRAFT', search: '', after: '', method: 'GET' },
      { catalogue: true, state: 'DRAFT', search: '', after: cursor, method: 'GET' },
      { catalogue: true, state: 'DRAFT', search: 'Synthetic draft 25', after: '', method: 'GET' },
    ]);
    await expect(page.getByRole('link', { name: 'Create a book draft' })).toHaveCount(0);
    expect((await page.goto('/workspace/' + circulationOnly + '/library?state=DRAFT'))?.status()).toBe(404);

    await mode('catalogue-mismatch');
    await page.goto(base + '?state=DRAFT');
    await expect(inventory).toHaveCount(0);
    await expect(page.getByText('The selected title state could not be verified. No book records are shown.', { exact: true })).toBeVisible();
    await expect(page.getByText('Synthetic published record', { exact: true })).toHaveCount(0);
  } finally {
    await mode(null);
  }
});
