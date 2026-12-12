import 'server-only';
import { z } from 'zod';
import { ApiError, response } from './api';
import { eventUuidPredecessor, matchPublishedEvent, readEventPublication } from './event-publication-check';
import { CALENDAR_EVENT_PAGE, calendarEventSchema, calendarWindowSchema, type CalendarEvent, type CalendarStateInput, type CalendarWindow, type NewCalendarEvent } from './calendar-event-contracts';

export class IncompleteCalendarEventPage extends Error {
  constructor() { super('Incomplete school calendar page'); }
}

const path = (school: string) => '/api/v1/schools/' + z.uuid().parse(school) + '/calendar-events';
export async function calendarEvents(token: string, school: string, input: CalendarWindow, limit = CALENDAR_EVENT_PAGE + 1) {
  const { from, to, after } = calendarWindowSchema.parse(input);
  const query = new URLSearchParams({ from, to, limit: String(limit), ...(after ? { after } : {}) });
  const reply = await response(path(school) + '?' + query, token);
  if (reply.status !== 200 || reply.headers.has('Content-Range')) {
    void reply.body?.cancel().catch(() => {});
    throw new IncompleteCalendarEventPage();
  }
  let body: unknown;
  try { body = await reply.json(); }
  catch (error) {
    if (error instanceof SyntaxError) throw new IncompleteCalendarEventPage();
    throw error;
  }
  const page = z.array(calendarEventSchema).max(limit).safeParse(body);
  // Native uses an inclusive date overlap and PostgreSQL UUID keyset ordering.
  if (!page.success || !page.data.every((row, index, rows) => {
    const previous = rows[index - 1]?.id ?? after;
    return row.startsOn <= to && row.endsOn >= from && (!previous || row.id.toLowerCase() > previous.toLowerCase());
  })) throw new IncompleteCalendarEventPage();
  return page.data;
}
export async function exactEventPublication(token:string,school:string,expected:{event:string;on:string;revision:number}) {
  const after=eventUuidPredecessor(expected.event);
  const {from,to}=calendarWindowSchema.parse({from:expected.on,to:expected.on});
  const query=new URLSearchParams({from,to,limit:'1',...(after?{after}:{})});
  const rows=await readEventPublication(await response(path(school)+'?'+query,token),
    (raw)=>z.array(calendarEventSchema).max(1).parse(raw));
  return matchPublishedEvent(rows,expected);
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
export class IncompleteEventStateConfirmation extends Error {
  constructor() { super('Incomplete calendar event confirmation'); }
}
function completeEventStateReply(reply: Response) {
  const media = reply.headers.get('Content-Type');
  const cache = reply.headers.get('Cache-Control')?.toLowerCase().split(',').map((value) => value.trim());
  return reply.status === 200 && !reply.headers.has('Content-Range') && media !== null &&
    !media.includes(',') && media.split(';', 1)[0]?.trim().toLowerCase() === 'application/json' &&
    !!cache?.includes('no-store') && !cache.some((value) => /^public(?:\s*=|$)/.test(value));
}
export async function changeCalendarEvent(token: string, school: string, previous: CalendarEvent, input: CalendarStateInput) {
  const reply = await response(path(school) + '/' + previous.id + '/state', token, input, 'PUT');
  if (previous.kind === 'CLOSURE' && (reply.status !== 200 || reply.headers.has('Content-Range'))) {
    void reply.body?.cancel().catch(() => {});
    throw new IncompleteClosureConfirmation();
  }
  // The ordinary-event acknowledgement is authoritative only when it is the complete native private response.
  if (previous.kind === 'EVENT' && !completeEventStateReply(reply)) {
    void reply.body?.cancel().catch(() => {});
    throw new IncompleteEventStateConfirmation();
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
