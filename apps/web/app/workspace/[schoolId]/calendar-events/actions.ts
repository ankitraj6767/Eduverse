'use server';

import { revalidatePath } from 'next/cache';
import { headers } from 'next/headers';
import { ApiError, memberships } from '../../../../lib/api';
import { appOrigin, sessionToken } from '../../../../lib/auth';
import { calendarEvents, changeCalendarEvent, createCalendarEvent, IncompleteClosureConfirmation, IncompleteEventStateConfirmation } from '../../../../lib/calendar-event-api';
import { CALENDAR_EVENT_PAGE, CALENDAR_MANAGE, calendarDraftUnconfirmed, calendarEventUrl, calendarStateInput, calendarTransitions, calendarWindowSchema, newCalendarEventSchema } from '../../../../lib/calendar-event-contracts';
import { calendarEventPicker } from '../../../../lib/calendar-event-picker';
import { schoolIdSchema } from '../../../../lib/contracts';

export type CalendarSaveState = {
  kind: 'idle' | 'error' | 'conflict' | 'success' | 'uncertain';
  message?: string;
  created?: { startsOn: string; endsOn: string };
  verifyWindow?: ReturnType<typeof calendarDraftUnconfirmed>['verifyWindow'];
};
const denied: CalendarSaveState = { kind: 'error', message: 'You cannot make this change in the selected school or class.' };
const stale: CalendarSaveState = { kind: 'conflict', message: 'This event changed or is no longer on the visible page. No change was made. Reload before trying again.' };

function failure(error: unknown): CalendarSaveState {
  if (error instanceof ApiError) {
    if (error.status === 401) return { kind: 'error', message: 'Sign in again before saving.' };
    if (error.status === 403 || error.status === 404) return denied;
    if (error.status === 409) return stale;
    if (error.status === 400) return { kind: 'error', message: 'Check the dates and the exact academic year or class.' };
  }
  return { kind: 'error', message: 'We could not confirm the save. Reload the calendar before trying again.' };
}

export async function createEvent(rawSchool: string, rawYear: string, form: FormData): Promise<CalendarSaveState> {
  if ((await headers()).get('origin') !== appOrigin()) return denied;
  const school = schoolIdSchema.safeParse(rawSchool);
  const classChoice = form.get('audience');
  const input = newCalendarEventSchema.safeParse({
    yearId: rawYear, classId: classChoice === 'school' ? null : classChoice === null ? undefined : classChoice,
    title: form.get('title'), kind: form.get('kind'), startsOn: form.get('startsOn'), endsOn: form.get('endsOn'),
  });
  if (!school.success || !input.success) return { kind: 'error', message: 'Choose an audience and enter a title and a valid date range of no more than 366 days.' };
  const token = await sessionToken();
  if (!token) return failure(new ApiError(401));
  let attempted = false;
  try {
    const membership = (await memberships(token)).find(({ id }) => id === school.data);
    if (!membership?.permissions.includes(CALENDAR_MANAGE)) return denied;
    const { years, classes, schoolWide } = await calendarEventPicker(token, school.data, membership.permissions, input.data.yearId);
    const year = years.find(({ id }) => id === input.data.yearId);
    if (!year || (input.data.classId === null ? !schoolWide : !classes.some(({ id }) => id === input.data.classId))) return denied;
    if (input.data.startsOn < year.startsOn || input.data.endsOn > year.endsOn) return { kind: 'error', message: 'The dates must fall within the selected academic year.' };
    attempted = true;
    const saved = await createCalendarEvent(token, school.data, input.data);
    revalidatePath(calendarEventUrl(school.data));
    return { kind: 'success', message: 'Private calendar draft saved. It is not published.', created: { startsOn: saved.startsOn, endsOn: saved.endsOn } };
  } catch (error) {
    if (attempted && !(error instanceof ApiError && [400, 401, 403, 404, 409].includes(error.status)))
      return calendarDraftUnconfirmed({ from: input.data.startsOn, to: input.data.endsOn });
    return failure(error);
  }
}

export async function changeEvent(rawSchool: string, rawId: string, rawWindow: unknown, form: FormData): Promise<CalendarSaveState> {
  if ((await headers()).get('origin') !== appOrigin()) return denied;
  const school = schoolIdSchema.safeParse(rawSchool);
  const id = schoolIdSchema.safeParse(rawId);
  const view = calendarWindowSchema.safeParse(rawWindow);
  const input = calendarStateInput.safeParse({ state: form.get('state'), expectedRevision: form.get('expectedRevision') });
  if (!school.success || !id.success || !view.success || !input.success || form.get('confirm') !== 'on')
    return { kind: 'error', message: 'Choose and confirm a valid action for this event.' };
  const token = await sessionToken();
  if (!token) return failure(new ApiError(401));
  let attempted = false, acknowledged = false;
  try {
    const membership = (await memberships(token)).find(({ id: key }) => key === school.data);
    if (!membership?.permissions.includes(CALENDAR_MANAGE)) return denied;
    const visible = (await calendarEvents(token, school.data, view.data)).slice(0, CALENDAR_EVENT_PAGE);
    const event = visible.find((option) => option.id === id.data);
    if (!event || event.revision !== input.data.expectedRevision || !calendarTransitions(event).includes(input.data.state)) return stale;
    attempted = true;
    await changeCalendarEvent(token, school.data, event, input.data);
    acknowledged = true;
    revalidatePath(calendarEventUrl(school.data));
    return { kind: 'success', message: input.data.state === 'PUBLISHED' ? 'Event published.' :
      input.data.state === 'DRAFT' ? 'Publication withdrawn. The event is now a draft.' : 'Event cancelled permanently.' };
  } catch (error) {
    if (error instanceof IncompleteClosureConfirmation)
      return { kind: 'uncertain', message: 'Could not confirm the closure state. Reload this calendar page before trying again.' };
    if (error instanceof IncompleteEventStateConfirmation)
      return { kind: 'uncertain', message: 'Could not confirm the calendar event state. Reload this calendar page before trying again.' };
    // A lost or malformed acknowledgement may follow a committed native PUT.
    // Only the existing definite refusals from that call can be treated as
    // such; a failure after the acknowledgement must also remain uncertain.
    if (attempted && (acknowledged || !(error instanceof ApiError && [400, 401, 403, 404, 409].includes(error.status))))
      return { kind: 'uncertain', message: 'Could not confirm the calendar event state. Reload this calendar page before trying again.' };
    return failure(error);
  }
}
