import 'server-only';
import { z } from 'zod';
import { ApiError, response } from './api';
import { CALENDAR_EVENT_PAGE, calendarEventSchema, calendarWindowSchema, type CalendarEvent, type CalendarStateInput, type CalendarWindow, type NewCalendarEvent } from './calendar-event-contracts';

const path = (school: string) => '/api/v1/schools/' + z.uuid().parse(school) + '/calendar-events';
export async function calendarEvents(token: string, school: string, input: CalendarWindow, limit = CALENDAR_EVENT_PAGE + 1) {
  const { from, to, after } = calendarWindowSchema.parse(input);
  const query = new URLSearchParams({ from, to, limit: String(limit), ...(after ? { after } : {}) });
  return z.array(calendarEventSchema).max(limit).refine((rows) => new Set(rows.map(({ id }) => id)).size === rows.length)
    .parse(await (await response(path(school) + '?' + query, token)).json());
}
export async function createCalendarEvent(token: string, school: string, input: NewCalendarEvent) {
  const result = await response(path(school), token, input, 'POST');
  if (result.status !== 201) throw new ApiError(result.status);
  const event = calendarEventSchema.parse(await result.json());
  if (event.state !== 'DRAFT' || event.revision !== 0 || !sameDefinition(event, input))
    throw new Error('Unexpected calendar draft');
  return event;
}
export class IncompleteClosureConfirmation extends Error {
  constructor() { super('Incomplete closure confirmation'); }
}
export async function changeCalendarEvent(token: string, school: string, previous: CalendarEvent, input: CalendarStateInput) {
  const reply = await response(path(school) + '/' + previous.id + '/state', token, input, 'PUT');
  if (previous.kind === 'CLOSURE' && (reply.status !== 200 || reply.headers.has('Content-Range'))) {
    void reply.body?.cancel().catch(() => {});
    throw new IncompleteClosureConfirmation();
  }
  const result = calendarEventSchema.parse(await reply.json());
  if (result.id !== previous.id || result.state !== input.state || result.revision !== input.expectedRevision + 1 ||
      !sameDefinition(result, previous)) throw new Error('Unexpected calendar state');
  return result;
}
function sameDefinition(event: CalendarEvent, input: NewCalendarEvent) {
  return event.yearId === input.yearId && event.classId === input.classId && event.title === input.title &&
    event.kind === input.kind && event.startsOn === input.startsOn && event.endsOn === input.endsOn;
}
