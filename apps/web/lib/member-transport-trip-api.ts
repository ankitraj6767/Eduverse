import 'server-only';

import { z } from 'zod';
import { ApiError, response } from './api';
import { calendarDay } from './calendar-event-contracts';
import { exactTransportTripDay, memberTransportTrips, memberTripWindow, type MemberTransportTrip } from './member-transport-trip-contracts';

function completeDayResponse(result: Response) {
  return result.status === 200 && !result.headers.has('Content-Range');
}

export async function readMemberTripWindow(token: string, school: string) {
  const path = '/api/v1/schools/' + z.uuid().parse(school) + '/my-transport/trip-window';
  try {
    const result = await response(path, token);
    if (!completeDayResponse(result)) {
      await result.body?.cancel().catch(() => {});
      return null;
    }
    return memberTripWindow.parse(await result.json());
  }
  catch (cause) {
    if (cause instanceof ApiError && [401, 403, 404].includes(cause.status)) throw cause;
    return null;
  }
}

export type TransportTripResult = { kind: 'records'; rows: MemberTransportTrip[] } | { kind: 'invalid-day' } | { kind: 'unavailable' };
export async function readMemberTransportTrips(token: string, school: string, day: string, child?: string): Promise<TransportTripResult> {
  const exactDay = calendarDay.parse(day);
  const path = '/api/v1/schools/' + z.uuid().parse(school) + '/my-transport' +
    (child ? '/children/' + z.uuid().parse(child) : '') + '/trips?' + new URLSearchParams({ day: exactDay });
  try {
    const result = await response(path, token);
    // A partial response cannot confirm a learner's trip rows or an empty day.
    if (!completeDayResponse(result)) {
      await result.body?.cancel().catch(() => {});
      return { kind: 'unavailable' };
    }
    const rows = memberTransportTrips.parse(await result.json());
    if (!exactTransportTripDay(rows, exactDay)) return { kind: 'unavailable' };
    return { kind: 'records', rows };
  } catch (cause) {
    if (cause instanceof ApiError) {
      if (cause.status === 400) return { kind: 'invalid-day' };
      if ([401, 403, 404].includes(cause.status)) throw cause;
    }
    return { kind: 'unavailable' };
  }
}
