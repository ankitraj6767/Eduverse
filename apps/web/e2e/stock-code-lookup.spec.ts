import { expect, test } from '@playwright/test';

const base = '/workspace/d01278db-387b-4129-bd91-0d4b405fadd2/inventory-stock';
const trace = 'http://127.0.0.1:8024/health/stock-code-lookup';
const cases = [
  { entered: ' box-kit.01 ', code: 'BOX-KIT.01', id: '0ee03ad7-5f73-4224-92ee-55acf43c989d',
    label: 'Synthetic workshop kit', balance: '7 boxes', status: 'Active' },
  { entered: 'tray-ret.02', code: 'TRAY-RET.02', id: 'bf02c56f-9b5e-415a-8c7e-fae2b337ae34',
    label: 'Synthetic retired tray', balance: '0 trays', status: 'Retired' },
];
type Call = { method: string; resource: string; query: string; code?: string };
type Snapshot = { calls: Call[]; items: unknown[] };

test('hydrated exact-code check opens only a sealed read-only item and rechecks a revoked grant',
  async ({ page, request }) => {
    test.setTimeout(130_000);
    async function mode(value: 'both' | 'manage' | null, reset = false) {
      expect((await request.post(trace, { data: { mode: value, reset } })).ok()).toBeTruthy();
    }
    async function snapshot(): Promise<Snapshot> {
      const response = await request.get(trace);
      expect(response.ok()).toBeTruthy();
      return response.json();
    }
    await mode('both', true);
    try {
      const original = (await snapshot()).items;
      await page.goto('/workspace');
      await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
      await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
      const lookup = page.getByRole('region', { name: 'Find a stock item by code' });
      const input = lookup.getByRole('textbox', { name: 'Stock code' });
      const button = lookup.getByRole('button', { name: 'Check exact stock code' });
      const atRegister = async () => {
        await page.goto(base);
        await expect(button).toBeEnabled(); // This control starts disabled in SSR and enables after hydration.
      };
      const submit = async (code: string) => {
        await input.fill(code);
        const flight = page.waitForRequest(req =>
          req.method() === 'POST' && new URL(req.url()).pathname === base && !!req.headers()['next-action']);
        await button.click();
        expect(new URL((await flight).url()).search).toBe('');
      };
      let sealed = '';
      for (const item of cases) {
        await atRegister();
        await submit(item.entered);
        await expect(lookup.getByRole('status')).toContainText(item.status + ' item verified.');
        const open = lookup.getByRole('link', { name: 'Open the verified stock item' });
        const href = await open.getAttribute('href');
        expect(href).not.toBeNull();
        sealed = href!;
        const url = new URL(sealed, 'http://127.0.0.1:3024');
        expect(url.pathname).toBe(base);
        expect([...url.searchParams.keys()]).toEqual(['selection']);
        expect(url.searchParams.get('selection')).toMatch(/^[-\w]+\.\.[-\w]+\.[-\w]+\.[-\w]+$/);
        expect(sealed.toLowerCase()).not.toContain(item.code.toLowerCase());
        expect(sealed).not.toContain(item.id);
        await expect(open).toHaveAttribute('referrerpolicy', 'no-referrer');
        const landing = page.waitForResponse(res => new URL(res.url()).pathname === base &&
          new URL(res.url()).search === url.search && res.request().isNavigationRequest());
        await open.click();
        const document = await landing;
        expect(document.status()).toBe(200);
        expect(document.headers()['cache-control']).toContain('no-store');
        const detail = page.getByRole('region', { name: 'Stock item details' });
        for (const text of [item.label, item.code, item.balance, item.status]) {
          await expect(detail.getByText(text, { exact: true })).toBeVisible();
        }
        await expect(detail.getByRole('link', { name: 'View movement history' })).toHaveCount(0);
        await expect(detail.getByRole('form')).toHaveCount(0);
      }

      await atRegister();
      await submit('BOX-KIT'); // Prefixes must not return suggestions or nearby rows.
      await expect(lookup.getByRole('alert')).toHaveText('Could not verify this exact stock code. No record was shown.');
      await expect(lookup.getByRole('link')).toHaveCount(0);
      await input.fill(cases[0].entered);
      await expect(lookup.getByRole('alert')).toHaveCount(0);

      const beforeRevocation = (await snapshot()).calls;
      await mode('manage'); // Same school and session, only the read grant changes.
      await submit(cases[0].entered);
      await expect(lookup.getByRole('alert')).toHaveText('Could not verify this exact stock code. No record was shown.');
      await expect(lookup.getByRole('link')).toHaveCount(0);
      expect((await page.goto(sealed))?.status()).toBe(404);
      await expect(page.getByRole('region', { name: 'Stock item details' })).toHaveCount(0);
      await expect(page.getByText(cases[1].label, { exact: true })).toHaveCount(0);
      await page.goto(base);
      await expect(page.getByText('Management-only access.', { exact: false })).toBeVisible();
      await expect(lookup).toHaveCount(0);

      const final = await snapshot();
      expect(final.items).toEqual(original);
      const filtered = (calls: Call[]) => calls.filter(({ resource }) => resource !== 'capabilities');
      expect(filtered(final.calls)).toEqual(filtered(beforeRevocation));
      expect(final.calls.every(({ query }) => query === '')).toBe(true);
      expect(filtered(final.calls)).toEqual([
        ...cases.flatMap(({ code, id }) => [
          { method: 'POST', resource: 'code-lookup', query: '', code },
          { method: 'GET', resource: 'items/' + id, query: '' },
          { method: 'GET', resource: 'items/' + id, query: '' },
        ]),
        { method: 'POST', resource: 'code-lookup', query: '', code: 'BOX-KIT' },
      ]);
    } finally {
      await mode(null);
    }
  });
