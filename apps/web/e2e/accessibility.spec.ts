import { expect, test, type Locator, type Page } from '@playwright/test';

const orchard = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const year = 'dc8631a2-0982-43d0-aa14-5c945dbfb16b';
const group = '77ffbbe7-bd89-4554-802e-ea34ea4715fa';
const learner = 'f4140406-c255-4030-832e-9e09760a5dbc';

async function reachByTab(page: Page, target: Locator, max = 16) {
  for (let count = 0; count <= max; count++) {
    if (await target.evaluate((item) => item === item.ownerDocument.activeElement)) return;
    await page.keyboard.press('Tab');
  }
  await expect(target).toBeFocused();
}

async function skipToContent(page: Page) {
  await page.keyboard.press('Tab');
  await expect(page.getByRole('link', { name: 'Skip to content' })).toBeFocused();
  await page.keyboard.press('Enter');
  await expect(page.getByRole('main')).toBeFocused();
}

async function assertReflow(page: Page) {
  await expect.poll(() => page.evaluate(() => ({
    scroll: document.documentElement.scrollWidth, viewport: document.documentElement.clientWidth,
  }))).toEqual({ scroll: 320, viewport: 320 });
}

test('public school discovery and recovery skip navigation and focus the first main control', async ({ page }) => {
  await page.setViewportSize({ width: 320, height: 780 });
  await page.goto('/');
  await expect(page.getByRole('main')).toHaveAttribute('tabindex', '-1');
  await skipToContent(page);
  await page.keyboard.press('Tab');
  await expect(page.getByRole('link', { name: 'Open school workspace', exact: true })).toBeFocused();
  await page.goto('/find-school/invalid-code');
  await expect(page.getByRole('main')).toHaveAttribute('tabindex', '-1');
  await skipToContent(page);
  await page.keyboard.press('Tab');
  await expect(page.getByLabel('School website code', { exact: true })).toBeFocused();
});

test('keyboard can bypass navigation and open the student record at a narrow viewport', async ({ page }) => {
  await page.setViewportSize({ width: 320, height: 780 });
  await page.goto('/workspace');
  await skipToContent(page);
  await reachByTab(page, page.getByRole('button', { name: 'Continue to school sign-in' }));
  await page.keyboard.press('Enter');
  const school = page.getByRole('link', { name: /Orchard Learning School/ });
  await expect(school).toBeVisible();
  await reachByTab(page, school);
  await page.keyboard.press('Enter');
  await expect(page.getByRole('heading', { name: 'Student directory' })).toBeVisible();
  await assertReflow(page);

  await page.goto(orchard);
  await skipToContent(page);
  const directoryRegion = page.getByRole('region', { name: 'Student records table' });
  const jump = page.getByRole('link', { name: 'Jump to student records' });
  await reachByTab(page, jump);
  await page.keyboard.press('Enter');
  await expect(directoryRegion).toBeFocused();
  const student = page.getByRole('link', { name: 'Synthetic Learner', exact: true });
  await reachByTab(page, student);
  await page.keyboard.press('Enter');
  await expect(page.getByRole('heading', { name: 'Synthetic Learner' })).toBeVisible();
  await assertReflow(page);
  await page.goto(orchard + '/students/' + learner);
  await skipToContent(page);
  const edit = page.getByRole('textbox', { name: 'Student display name', exact: true });
  await expect(edit).toBeEnabled();
  await reachByTab(page, edit);
  await page.keyboard.press('Tab');
  await expect(page.getByRole('button', { name: 'Save display name' })).toBeFocused();
  await page.keyboard.press('Shift+Tab');
  await expect(edit).toBeFocused();
});

test('academic and attendance screens reflow and keep named controls keyboard accessible', async ({ page }) => {
  await page.setViewportSize({ width: 320, height: 780 });
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
  await page.goto(orchard + '/academics');
  await assertReflow(page);
  await skipToContent(page);
  const classes = page.getByRole('link', { name: 'View classes for 2025–26' });
  await reachByTab(page, classes);
  await page.keyboard.press('Enter');
  const roster = page.getByRole('link', { name: 'View roster for Grade 1 section A' });
  await expect(roster).toBeVisible();
  await assertReflow(page);
  await reachByTab(page, roster);
  await page.keyboard.press('Enter');
  const attendance = page.getByRole('link', { name: 'Class attendance' });
  await expect(attendance).toBeVisible();
  await assertReflow(page);
  await reachByTab(page, attendance);
  await page.keyboard.press('Enter');

  await page.goto(orchard + '/attendance?' + new URLSearchParams({ year, class: group }));
  await skipToContent(page);
  const date = page.getByLabel('Attendance date', { exact: true });
  await reachByTab(page, date);
  await date.fill('2025-07-03');
  await reachByTab(page, page.getByRole('button', { name: 'View attendance' }));
  await page.keyboard.press('Enter');
  await expect(page.getByRole('heading', { name: 'Attendance for 2025-07-03' })).toBeVisible();
  await assertReflow(page);

  const row = page.getByRole('form', { name: 'Mark attendance for Synthetic Learner (CASE-1)', exact: true });
  const status = row.getByRole('combobox', { name: 'Attendance status for Synthetic Learner (CASE-1)', exact: true });
  await expect(status).toBeEnabled();
  await expect(row.getByRole('button', { name: 'Save mark' })).toBeEnabled();
  await reachByTab(page, status);
  await page.keyboard.press('ArrowDown');
  await expect(status).toHaveValue('PRESENT');
  await page.keyboard.press('Tab');
  await expect(row.getByRole('button', { name: 'Save mark' })).toBeFocused();
});

test('long school-configured class labels wrap in small-screen breadcrumbs and headings', async ({ page }) => {
  await page.setViewportSize({ width: 320, height: 780 });
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
  await page.goto(orchard + '/academics?' + new URLSearchParams({ year }));
  const syntheticLabel = 'FixtureClass' + 'X'.repeat(84);
  const classroom = page.getByRole('form', { name: 'New class' });
  await classroom.getByLabel('Class name').fill(syntheticLabel);
  await classroom.getByLabel('Section').fill('Z');
  await classroom.getByRole('button', { name: 'Create class' }).click();
  const roster = page.getByRole('link', { name: 'View roster for ' + syntheticLabel + ' section Z', exact: true });
  await expect(roster).toBeVisible();
  await assertReflow(page);
  await roster.click();
  await expect(page.getByRole('heading', { name: syntheticLabel + ' · Z', exact: true })).toBeVisible();
  await assertReflow(page);
  await page.getByRole('link', { name: 'Class attendance' }).click();
  const breadcrumb = page.getByRole('navigation', { name: 'Breadcrumb' });
  await expect(breadcrumb.getByRole('link', { name: syntheticLabel + ' · Z', exact: true })).toBeVisible();
  await assertReflow(page);
});
