import 'server-only';

import { z } from 'zod';
import { ApiError, response } from './api';
import { calendarDay } from './calendar-event-contracts';
import { exactTransportTripDay, memberTransportTrips, memberTripWindow, type MemberTransportTrip } from './member-transport-trip-contracts';

export async function readMemberTripWindow(token: string, school: string) {
  const path = '/api/v1/schools/' + z.uuid().parse(school) + '/my-transport/trip-window';
  try {
    const result = await response(path, token);
    const window = memberTripWindow.parse(await result.json());
    return { ...window, completeEnvelope: result.status === 200 && !result.headers.has('content-range') };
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
    const rows = memberTransportTrips.parse(await (await response(path, token)).json());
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
