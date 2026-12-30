import { expect, test } from '@playwright/test';

const orchard = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6/calendar-events';
const maple = '/workspace/343b14d5-3481-46e7-9c0c-3b00ec53d29c/calendar-events';
const instructor = '/workspace/8554818c-eb0d-41af-8c34-e89ed704ac82/calendar-events';
const foreign = '/workspace/18fb5383-c059-4782-b33f-052a73d8f850/calendar-events';
const date = '2025-11-05';
const scope = '?from=' + date + '&to=' + date;
const stats = 'http://127.0.0.1:8024/health/calendar-events';

test('calendar manager explicitly publishes, withdraws and cancels a school-wide closure', async ({ page, context, request }) => {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await page.goto(orchard.replace('/calendar-events', ''));
  await page.getByRole('link', { name: 'School calendar events' }).click();
  const filter = page.getByRole('form', { name: 'Filter calendar dates' });
  await filter.getByLabel('From').fill('2025-11-06');
  await filter.getByLabel('To').fill(date);
  await filter.getByRole('button', { name: 'Filter dates' }).click();
  await expect(page.getByText('Enter a valid start and end date', { exact: false })).toBeVisible();
  const dateError = 'Enter a valid start and end date that are no more than 366 days apart, with the start first.';
  await expect(filter).toHaveAccessibleDescription(dateError);
  await expect(filter.getByLabel('From')).toHaveAccessibleDescription(dateError);
  await expect(filter.getByLabel('To')).toHaveAccessibleDescription(dateError);
  await expect(page.getByRole('form', { name: 'Select calendar month' })).not.toHaveAttribute('aria-describedby', /.*/);
  await page.getByRole('link', { name: 'Create a calendar draft' }).click();
  await page.getByRole('link', { name: 'Choose calendar year 2025–26' }).click();
  const form = page.getByRole('form', { name: 'New calendar draft' });
  await form.getByLabel('Event title').fill('<em>Closure exercise</em>');
  await form.getByLabel('Kind').selectOption('CLOSURE');
  await form.getByLabel('Audience').selectOption('school');
  await form.getByLabel('Starts on').fill(date);
  await form.getByLabel('Ends on').fill(date);
  await form.getByRole('button', { name: 'Save private draft' }).click();
  await expect(form.getByRole('status')).toContainText('It is not published.');
  await form.getByRole('link', { name: 'View calendar for these dates' }).click();
  const card = page.getByRole('listitem').filter({ has: page.getByRole('heading', { name: '<em>Closure exercise</em>' }) });
  await expect(card.getByText('School-wide', { exact: false })).toBeVisible();
  await expect(card.locator('em')).toHaveCount(0);
  const old = await context.newPage();
  await old.goto(page.url());
  const controls = card.getByRole('form');
  await controls.getByLabel('Event action').selectOption('PUBLISHED');
  await expect(controls.getByRole('button', { name: 'Publish' })).toBeDisabled();
  await controls.getByRole('checkbox').check();
  await controls.getByRole('button', { name: 'Publish' }).click();
  await expect(controls.getByRole('status')).toHaveText('Event published.');

  const original = old.getByRole('form', { name: 'Change state for <em>Closure exercise</em>' });
  await original.getByLabel('Event action').selectOption('PUBLISHED');
  await original.getByRole('checkbox').check();
  await original.getByRole('button', { name: 'Publish' }).click();
  await expect(original.getByRole('alert')).toContainText('This event changed');
  await expect(original.getByRole('link', { name: 'Reload calendar' })).toBeVisible();

  await controls.getByLabel('Event action').selectOption('DRAFT');
  await controls.getByRole('checkbox').check();
  await controls.getByRole('button', { name: 'Withdraw publication' }).click();
  await expect(controls.getByRole('status')).toContainText('Publication withdrawn');
  await controls.getByLabel('Event action').selectOption('CANCELLED');
  await controls.getByRole('checkbox').check();
  await controls.getByRole('button', { name: 'Cancel permanently' }).click();
  await expect(controls.getByRole('status')).toHaveText('Event cancelled permanently.');
  await expect(controls.getByLabel('Event action')).toHaveCount(0);
  const writes = (await (await request.get(stats)).json()).states;
  expect(writes.map(({ expectedRevision, state }: { expectedRevision: number; state: string }) => [expectedRevision, state]))
    .toEqual([[0, 'PUBLISHED'], [1, 'DRAFT'], [2, 'CANCELLED']]);
});

test('calendar readers are read-only and assigned managers only see their scoped audiences', async ({ page, request }) => {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
  expect((await page.goto(foreign + scope))?.status()).toBe(404);
  await page.goto(maple + scope);
  await expect(page.getByRole('heading', { name: 'Fixture read-only event' })).toBeVisible();
  await expect(page.getByRole('link', { name: 'Create a calendar draft' })).toHaveCount(0);
  await expect(page.getByRole('form', { name: /Change state/ })).toHaveCount(0);
  expect((await page.goto(maple + '/new'))?.status()).toBe(404);

  const before = (await (await request.get(stats)).json()).broadInstructorCalls;
  await page.goto(instructor + '/new');
  await page.getByRole('link', { name: 'Choose calendar year Fixture Year' }).click();
  const form = page.getByRole('form', { name: 'New calendar draft' });
  const audiences = form.getByLabel('Audience');
  await expect(audiences.getByRole('option', { name: 'Whole school' })).toHaveCount(0);
  await expect(audiences.getByRole('option', { name: 'Write Class · Section A' })).toHaveCount(1);
  await expect(audiences.getByRole('option', { name: 'Grade 1 · Section A' })).toHaveCount(0);
  await form.getByLabel('Event title').fill('Exact assigned class event');
  await audiences.selectOption({ label: 'Write Class · Section A' });
  await form.getByLabel('Starts on').fill(date);
  await form.getByLabel('Ends on').fill(date);
  await form.getByRole('button', { name: 'Save private draft' }).click();
  await expect(form.getByRole('status')).toContainText('It is not published.');
  expect((await (await request.get(stats)).json()).broadInstructorCalls).toEqual(before);
  expect((await (await request.get(stats)).json()).creates.at(-1).classId).toBe('cc7179b4-2e10-4c28-ac76-543144c29a27');
  await form.getByRole('link', { name: 'View calendar for these dates' }).click();
  const card = page.getByRole('listitem').filter({ has: page.getByRole('heading', { name: 'Exact assigned class event' }) });
  await expect(card.getByText('Class-specific: Write Class · Section A', { exact: false })).toBeVisible();
});

test('staff month navigation uses the existing read scope and clears cursors across months', async ({ page, request }) => {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
  const before = await (await request.get(stats)).json();
  expect((await page.goto(foreign + '?month=2025-11'))?.status()).toBe(404);
  await page.goto(maple + '?month=2025-11&from=2025-11-05&to=2025-11-05');
  const invalidMonthAlert = page.getByRole('main').getByRole('alert');
  await expect(invalidMonthAlert).toBeVisible();
  const monthError = 'Choose a valid calendar month on its own; changing month starts on its first page.';
  await expect(invalidMonthAlert).toHaveText(monthError);
  const monthForm = page.getByRole('form', { name: 'Select calendar month' });
  await expect(monthForm).toHaveAccessibleDescription(monthError);
  await expect(monthForm.getByLabel('Month')).toHaveAccessibleDescription(monthError);
  await expect(page.getByRole('form', { name: 'Filter calendar dates' })).not.toHaveAttribute('aria-describedby', /.*/);
  await expect(page.getByRole('heading', { name: 'Fixture read-only event' })).toHaveCount(0);

  const cursor = 'cc4a9913-00c8-4eb4-9800-d72258d39ea7';
  await page.goto(maple + '?month=2025-11&after=' + cursor);
  await expect(page.getByRole('heading', { name: 'Calendar records for 2025-11' })).toBeVisible();
  await expect(monthForm).not.toHaveAttribute('aria-describedby', /.*/);
  await expect(monthForm.getByLabel('Month')).not.toHaveAttribute('aria-describedby', /.*/);
  await expect(page.getByText('2025-11-01 to 2025-11-30 · School local dates')).toBeVisible();
  await expect(page.getByRole('heading', { name: 'Fixture read-only event' })).toHaveCount(0);
  await expect(page.getByRole('link', { name: 'First page' })).toHaveAttribute('href', maple + '?month=2025-11');
  await expect(page.getByRole('link', { name: 'Previous month' })).toHaveAttribute('href', maple + '?month=2025-10');
  const nextMonth = page.getByRole('link', { name: 'Next month' });
  await expect(nextMonth).toHaveAttribute('href', maple + '?month=2025-12');
  const neighborReads: string[] = [];
  page.on('request', (outgoing) => {
    const url = new URL(outgoing.url());
    if (outgoing.method() === 'GET' && url.pathname === maple &&
        ['2025-10', '2025-12'].includes(url.searchParams.get('month') ?? '')) neighborReads.push(url.searchParams.get('month')!);
  });
  await nextMonth.hover();
  await nextMonth.focus();
  expect(neighborReads).toEqual([]);
  await page.getByRole('link', { name: 'First page' }).click();
  await expect(page.getByRole('heading', { name: 'Fixture read-only event' })).toBeVisible();
  await expect(page.getByRole('link', { name: 'Create a calendar draft' })).toHaveCount(0);
  await expect(page.getByRole('form', { name: /Change state/ })).toHaveCount(0);
  await page.getByRole('link', { name: 'Next month' }).click();
  await expect(page).toHaveURL(maple + '?month=2025-12');
  expect(neighborReads).toEqual(['2025-12']);
  await expect(page.getByRole('heading', { name: 'Fixture read-only event' })).toHaveCount(0);
  await page.getByRole('link', { name: 'Previous month' }).click();
  await expect(page.getByRole('heading', { name: 'Fixture read-only event' })).toBeVisible();

  await page.goto(orchard + '?month=2025-11');
  await expect(page.getByRole('heading', { name: 'Calendar records for 2025-11' })).toBeVisible();
  await expect(page.getByRole('link', { name: 'Create a calendar draft' })).toHaveAttribute('href', orchard + '/new');
  await expect(page.getByRole('form', { name: 'Filter calendar dates' })).toBeVisible();
  const after = await (await request.get(stats)).json();
  expect(after.states).toEqual(before.states);
  expect(after.creates).toEqual(before.creates);
});
