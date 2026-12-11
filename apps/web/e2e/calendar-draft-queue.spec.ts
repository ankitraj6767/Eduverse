import { expect, test } from '@playwright/test';

const calendar = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6/calendar-events';
const yearId = 'dc8631a2-0982-43d0-aa14-5c945dbfb16b';
const title = 'Queued calendar draft fixture';
const from = '2025-10-21', to = '2025-10-22';
const scoped = calendar + '?from=' + from + '&to=' + to;
const write = { yearId, classId: null, kind: 'CLOSURE', title, startsOn: from, endsOn: to };
const control = 'http://127.0.0.1:8024/health/calendar-draft-queue';

for (const reply of ['confirmed', 'unconfirmed'] as const) {
  test('calendar draft queue never replays a staff create after response: ' + reply, async ({ page, request }) => {
    const mode = (value: string) => request.post(control, { data: { mode: value } });
    const state = async () => (await request.get(control)).json();
    expect((await mode(reply)).ok()).toBeTruthy();
    try {
      await page.goto('/workspace');
      await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
      await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
      await page.goto(calendar);
      await page.getByRole('link', { name: 'Create a calendar draft' }).click();
      await page.getByRole('link', { name: 'Choose calendar year 2025–26' }).click();
      const form = page.getByRole('form', { name: 'New calendar draft' });
      const titleField = form.getByLabel('Event title');
      const save = form.getByRole('button', { name: /Save private draft|Saving/ });
      await form.getByLabel('Kind').selectOption('CLOSURE');
      await form.getByLabel('Audience').selectOption('school');
      await form.getByLabel('Starts on').fill(from);
      await form.getByLabel('Ends on').fill(to);
      await expect(save).toBeEnabled();
      await save.click();
      expect(await titleField.evaluate((node) => (node as HTMLInputElement).validity.valueMissing)).toBe(true);
      expect(await state()).toEqual({ writes: [], drafts: 0 });

      await titleField.fill(title);
      // Both native submit events are dispatched in one task, before processing the first reply.
      expect(await form.evaluate((node) => {
        const form = node as HTMLFormElement;
        const button = form.querySelector<HTMLButtonElement>('button[type=submit]')!;
        let submissions = 0;
        form.addEventListener('submit', () => { submissions++; });
        form.requestSubmit(button);
        form.requestSubmit(button);
        return submissions;
      })).toBe(2);
      await expect.poll(state).toEqual({ writes: [write], drafts: 1 });
      await expect(save).toHaveText('Saving…');
      expect((await mode('release')).ok()).toBeTruthy();

      await expect(save).toHaveText('Save private draft');
      const result = form.getByRole('alert').or(form.getByRole('status'));
      await expect(result).toHaveText(reply === 'confirmed' ? 'Private calendar draft saved. It is not published.' :
        'Could not confirm whether the private calendar draft was saved. Check the calendar before creating another draft.');
      expect(await state()).toEqual({ writes: [write], drafts: 1 });
      await expect(save).toBeDisabled();
      await expect(titleField).toBeDisabled();
      await expect(titleField).toHaveValue(title);
      await expect(form.getByLabel('Starts on')).toHaveValue(from);
      await expect(form.getByLabel('Ends on')).toHaveValue(to);

      // Even a further native submission of the disabled form cannot resend it.
      await form.evaluate((node) => (node as HTMLFormElement).requestSubmit());
      const review = form.getByRole('link', {
        name: reply === 'confirmed' ? 'View calendar for these dates' : 'Check calendar for these dates',
      });
      await expect(review).toHaveAttribute('href', scoped);
      await review.click();
      await expect(page).toHaveURL(new RegExp(scoped.replace('?', '\\?') + '$'));
      const records = page.getByRole('listitem').filter({ has: page.getByRole('heading', { name: title, exact: true }) });
      await expect(records).toHaveCount(1);
      await expect(records.getByText('Draft', { exact: true })).toBeVisible();
      expect(await state()).toEqual({ writes: [write], drafts: 1 });
    } finally {
      await mode('off');
    }
  });
}
