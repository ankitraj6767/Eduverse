import { expect as standardExpect, test } from '@playwright/test';

const expect = standardExpect.configure({ timeout: 20_000 });
test.describe.configure({ timeout: 130_000 });
const school = '8554818c-eb0d-41af-8c34-e89ed704ac82';
const year = '2c4aff88-e3bb-4c7b-a0f3-6edcf7d4c73f';
const cls = 'a941b6f2-b08c-4f00-8cf7-ee0903108564';
const term = '49a2ba43-f560-472a-a6e3-87d6c9e1cb29';
const foreign = '19d46c90-bb7c-44d2-b15d-af6353df77e1';
const workspace = '/workspace/' + school;
const selection = '?' + new URLSearchParams({ year, class: cls });
const chooser = workspace + '/my-regular-timetable' + selection;
const exact = chooser + '&term=' + term;
const controls = 'http://127.0.0.1:8024/health/own-regular-timetable';
const hit = (status: number) => ({ school, year, cls, termId: term, method: 'GET', hasQuery: false, isStaff: true, status });

test('an assigned teacher deliberately reads only their own recurring periods for the selected term', async ({ page, request }) => {
  const configure = async (mode: string | null) => {
    expect((await request.post(controls, { data: { mode } })).ok()).toBe(true);
  };
  const calls = async () => {
    const res = await request.get(controls);
    expect(res.ok()).toBe(true);
    return res.json();
  };
  const heading = page.getByRole('heading', { name: 'Your recorded regular periods', exact: true });
  const unavailable = page.getByRole('heading', { name: 'Regular timetable unavailable', exact: true });
  const retry = page.getByRole('link', { name: 'Check this selection again', exact: true });
  const own = page.getByText('Own recurring mathematics (OWN)', { exact: true });
  try {
    await configure('whole');
    await page.goto('/workspace');
    await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
    await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
    await page.goto(workspace + '/my-classes' + selection);
    const open = page.getByRole('link', { name: 'My regular periods', exact: true });
    await expect(open).toHaveAttribute('href', chooser);
    await open.focus();
    expect(await calls()).toEqual([]);
    await open.press('Enter');
    await expect(page).toHaveURL(chooser);
    const selected = page.getByRole('link', { name: 'View my regular periods for Assigned Term', exact: true });
    await expect(selected).toHaveAttribute('href', exact);
    await selected.focus();
    expect(await calls()).toEqual([]);
    await selected.press('Enter');
    await expect(page).toHaveURL(exact);
    await expect(heading).toBeVisible();
    await expect(own).toBeVisible();
    await expect(page.getByText(/Wednesday.*09:15.*10:00/)).toBeVisible();
    await expect(page.getByText(/not a schedule for a specific date/)).toBeVisible();
    expect(await calls()).toEqual([hit(200)]);
    await page.getByRole('link', { name: 'Back to assigned class', exact: true }).click();
    expect(await calls()).toEqual([hit(200)]);

    for (const [mode, status] of [['partial', 206], ['ranged', 200], ['mismatched', 200]] as const) {
      await configure(mode);
      await page.goto(exact);
      await expect(unavailable).toBeVisible();
      await expect(heading).toHaveCount(0);
      await expect(own).toHaveCount(0);
      await expect(retry).toHaveAttribute('href', exact);
      expect(await calls()).toEqual([hit(status)]);
      await configure('whole');
      await retry.click();
      await expect(own).toBeVisible();
      expect(await calls()).toEqual([hit(200)]);
    }

    await configure('empty');
    await page.goto(exact);
    await expect(page.getByText('No regular periods are recorded for you in this class and term.', { exact: true })).toBeVisible();
    await expect(unavailable).toHaveCount(0);
    expect(await calls()).toEqual([hit(200)]);

    await configure('whole');
    expect((await page.goto(exact.replace(school, foreign)))?.status()).toBe(404);
    expect((await page.goto(exact + '&term=' + term))?.status()).toBe(404);
    expect(await calls()).toEqual([]);
    await configure('revoked');
    expect((await page.goto(exact))?.status()).toBe(404);
    await expect(own).toHaveCount(0);
    await expect(retry).toHaveCount(0);
    expect(await calls()).toEqual([hit(403)]);
  } finally {
    await configure(null);
  }
});
