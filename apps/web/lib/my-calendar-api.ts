import 'server-only';

import { z } from 'zod';
import { response } from './api';
import { calendarWindowSchema, type CalendarWindow } from './calendar-event-contracts';
import { inCalendarRange, MY_CALENDAR_PAGE, publishedCalendarEvent } from './my-calendar-contracts';

export class IncompleteMyCalendarPage extends Error {}

export async function readPersonalCalendarPage(token: string, schoolId: string, window: CalendarWindow) {
  const { from, to, after } = calendarWindowSchema.parse(window);
  const query = new URLSearchParams({ from, to, limit: String(MY_CALENDAR_PAGE + 1), ...(after ? { after } : {}) });
  const path = '/api/v1/schools/' + z.uuid().parse(schoolId) + '/my-calendar?' + query;
  const reply = await response(path, token);
  if (reply.status !== 200 || reply.headers.has('Content-Range') ||
      reply.headers.get('Content-Type')?.split(';', 1)[0]?.trim().toLowerCase() !== 'application/json') {
    void reply.body?.cancel().catch(() => {});
    throw new IncompleteMyCalendarPage();
  }
  const wire: unknown = await reply.json();
  const rows = z.array(publishedCalendarEvent).max(MY_CALENDAR_PAGE + 1).parse(wire);
  if (rows.some((row) => !inCalendarRange(row, { from, to }))) throw new Error('Unexpected calendar range');
  const explicitSchoolWideClosures = new Set<string>();
  if (Array.isArray(wire)) rows.forEach((row, index) => {
    const raw: unknown = wire[index];
    if (row.kind === 'CLOSURE' && raw && typeof raw === 'object' &&
        'classLabel' in raw && raw.classLabel === null && 'section' in raw && raw.section === null) {
      explicitSchoolWideClosures.add(row.id);
    }
  });
  return { rows, explicitSchoolWideClosures };
}

export async function myCalendarEvents(token: string, schoolId: string, window: CalendarWindow) {
  return (await readPersonalCalendarPage(token, schoolId, window)).rows;
}
