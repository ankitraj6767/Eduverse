import 'server-only';

import { z } from 'zod';
import { response } from './api';
import { calendarWindowSchema, type CalendarWindow } from './calendar-event-contracts';
import { inCalendarRange, MY_CALENDAR_PAGE, publishedCalendarEvent } from './my-calendar-contracts';

export class IncompleteMyCalendarPage extends Error {}
export class NonAdvancingMyCalendarPage extends IncompleteMyCalendarPage {}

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
  const page = z.array(publishedCalendarEvent).max(MY_CALENDAR_PAGE + 1).safeParse(wire);
  // The list and signed continuation both rely on the same complete date window and UUID page,
  // including the lookahead that controls whether the next cursor is offered.
  if (!page.success || page.data.some((row) => !inCalendarRange(row, { from, to }))) {
    throw new IncompleteMyCalendarPage();
  }
  if (!page.data.every((row, index, all) => {
    const previous = all[index - 1]?.id ?? after;
    return !previous || row.id.toLowerCase() > previous.toLowerCase();
  })) throw new NonAdvancingMyCalendarPage();
  const rows = page.data;
  const explicitSchoolWideRows = new Set<string>();
  if (Array.isArray(wire)) rows.forEach((row, index) => {
    const raw: unknown = wire[index];
    // Normalized optional labels are not authoritative evidence of school-wide scope.
    if (raw && typeof raw === 'object' &&
        'classLabel' in raw && raw.classLabel === null && 'section' in raw && raw.section === null) {
      explicitSchoolWideRows.add(row.id);
    }
  });
  return { rows, explicitSchoolWideRows };
}

export async function myCalendarEvents(token: string, schoolId: string, window: CalendarWindow) {
  return (await readPersonalCalendarPage(token, schoolId, window)).rows;
}
