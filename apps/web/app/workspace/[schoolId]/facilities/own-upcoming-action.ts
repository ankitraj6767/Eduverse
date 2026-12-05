'use server';

import { headers } from 'next/headers';
import { z } from 'zod';
import { ApiError, memberships, response } from '../../../../lib/api';
import { appOrigin, key, sessionToken } from '../../../../lib/auth';
import { facilityCaps, facilityDay, facilityId } from '../../../../lib/facility-contracts';
import { openFacility } from '../../../../lib/facility-ticket';
import { ownUpcomingPath, readOwnUpcomingPrivateJson, validOwnUpcomingWindow, verifiedOwnUpcoming,
  type OwnUpcomingResult } from '../../../../lib/facility-own-upcoming';

const exact = z.strictObject({ school:facilityId, category:facilityId, facility:facilityId,
  from:facilityDay, to:facilityDay, selection:z.string().min(80).max(4000) });
const unavailable = { kind:'unavailable' } as const;

export async function checkOwnUpcomingReservations(raw: unknown): Promise<OwnUpcomingResult> {
  const input = exact.safeParse(raw);
  if (!input.success || (await headers()).get('origin') !== appOrigin()) return unavailable;
  const { selection, ...target } = input.data;
  const readScope = async (token: string) => {
    if (!(await memberships(token)).some(member => member.id === target.school)) return;
    const wire = await response('/api/v1/schools/' + target.school + '/facilities/capabilities', token);
    const caps = facilityCaps.safeParse(await readOwnUpcomingPrivateJson(wire));
    if (caps.success && caps.data.canBook && validOwnUpcomingWindow(caps.data.schoolToday, target.from, target.to))
      return caps.data;
  };
  try {
    const token = await sessionToken();
    if (!token) return unavailable;
    const view = await openFacility(key(), selection, token, target.school);
    if (view?.kind !== 'reservation-form' || view.action !== 'book' ||
        (view.exact && (view.exact.category !== target.category || view.exact.facility !== target.facility))) return unavailable;
    const before = await readScope(token);
    if (!before) return unavailable;
    let result: OwnUpcomingResult | undefined;
    try {
      const wire = await response(ownUpcomingPath(target), token);
      result = verifiedOwnUpcoming(await readOwnUpcomingPrivateJson(wire), target, before.timezone);
    } catch (error) {
      if (error instanceof ApiError && error.status === 422) result = { kind:'overflow' };
      else return unavailable;
    }
    if (!result || token !== await sessionToken()) return unavailable;
    const after = await readScope(token);
    return after && before.timezone === after.timezone && token === await sessionToken() ? result : unavailable;
  } catch { return unavailable; }
}
