import 'server-only';

import { z } from 'zod';
import { response } from './api';
import { calendarWindowSchema, type CalendarWindow } from './calendar-event-contracts';
import { inCalendarRange, MY_CALENDAR_PAGE, publishedCalendarEvent } from './my-calendar-contracts';

export async function myCalendarEvents(token: string, schoolId: string, window: CalendarWindow) {
  const { from, to, after } = calendarWindowSchema.parse(window);
  const query = new URLSearchParams({ from, to, limit: String(MY_CALENDAR_PAGE + 1), ...(after ? { after } : {}) });
  const path = '/api/v1/schools/' + z.uuid().parse(schoolId) + '/my-calendar?' + query;
  const rows = z.array(publishedCalendarEvent).max(MY_CALENDAR_PAGE + 1).parse(await (await response(path, token)).json());
  if (rows.some((row) => !inCalendarRange(row, { from, to }))) throw new Error('Unexpected calendar range');
  return rows;
}
