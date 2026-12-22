'use server';

import { headers } from 'next/headers';
import { z } from 'zod';
import { ApiError, memberships, response } from '../../../../lib/api';
import { appOrigin, key, sessionToken } from '../../../../lib/auth';
import { facilityCaps, facilityDay, facilityId } from '../../../../lib/facility-contracts';
import { openFacility, sealFacility } from '../../../../lib/facility-ticket';
import { facilityMovePath } from '../../../../lib/facility-reschedule-contracts';
import { sealFacilityMove,facilityMoveSourceBlocked } from '../../../../lib/facility-reschedule-ticket';
import { ownUpcomingPath, readOwnUpcomingPrivateJson, validOwnUpcomingWindow, verifiedOwnUpcoming,
  type OwnUpcomingResult } from '../../../../lib/facility-own-upcoming';

const exact = z.strictObject({ school:facilityId, category:facilityId, facility:facilityId,
  from:facilityDay, to:facilityDay, selection:z.string().min(80).max(4000) });
const unavailable = { kind:'unavailable' } as const;
export type OwnUpcomingInput = z.output<typeof exact>;
const cancelInput = exact.extend({reservation:facilityId});
type UpcomingRow = Extract<OwnUpcomingResult,{kind:'verified'}>['reservations'][number];
export type OwnUpcomingReview = typeof unavailable | {kind:'ready'; selection:string; row:UpcomingRow};

async function observeOwnUpcoming(input: OwnUpcomingInput): Promise<{token:string;result:OwnUpcomingResult}|undefined> {
  const { selection, ...target } = input;
  const readScope = async (token: string) => {
    if (!(await memberships(token)).some(member => member.id === target.school)) return;
    const wire = await response('/api/v1/schools/' + target.school + '/facilities/capabilities', token);
    const caps = facilityCaps.safeParse(await readOwnUpcomingPrivateJson(wire));
    if (caps.success && caps.data.canBook && validOwnUpcomingWindow(caps.data.schoolToday, target.from, target.to))
      return caps.data;
  };
  try {
    const token = await sessionToken();
    if (!token) return;
    const view = await openFacility(key(), selection, token, target.school);
    if (view?.kind !== 'reservation-form' || view.action !== 'book' ||
        (view.exact && (view.exact.category !== target.category || view.exact.facility !== target.facility))) return;
    const before = await readScope(token);
    if (!before) return;
    let result: OwnUpcomingResult | undefined;
    try {
      const wire = await response(ownUpcomingPath(target), token);
      result = verifiedOwnUpcoming(await readOwnUpcomingPrivateJson(wire), target, before.timezone);
    } catch (error) {
      if (error instanceof ApiError && error.status === 422) result = { kind:'overflow' };
      else return;
    }
    if (!result || token !== await sessionToken()) return;
    const after = await readScope(token);
    return after && before.timezone === after.timezone && token === await sessionToken() ? {token,result} : undefined;
  } catch { return; }
}

export async function checkOwnUpcomingReservations(raw: unknown): Promise<OwnUpcomingResult> {
  const input = exact.safeParse(raw);
  if (!input.success || (await headers()).get('origin') !== appOrigin()) return unavailable;
  return (await observeOwnUpcoming(input.data))?.result ?? unavailable;
}

export async function prepareOwnUpcomingCancellation(raw: unknown): Promise<OwnUpcomingReview> {
  const input = cancelInput.safeParse(raw);
  if (!input.success || (await headers()).get('origin') !== appOrigin()) return unavailable;
  const {reservation, ...target} = input.data;
  try {
    // A selected ID from the browser is not evidence of ownership. Reread this exact own room window.
    const observation = await observeOwnUpcoming(target);
    if (!observation || observation.result.kind !== 'verified') return unavailable;
    const row = observation.result.reservations.find(item => item.id === reservation);
    if (!row || Date.parse(row.startsAt) <= Date.now()) return unavailable;
    const {token} = observation;
    const selection = await sealFacility(key(), token, target.school, {
      kind:'own-cancellation-review',
      change:{kind:'cancel', category:target.category, facility:target.facility, reservation:row.id, expectedRevision:0},
    });
    return token === await sessionToken() ? {kind:'ready', selection, row} : unavailable;
  } catch { return unavailable; }
}

export type OwnUpcomingMove = typeof unavailable | {kind:'ready';href:string};
export async function prepareOwnUpcomingReschedule(raw:unknown):Promise<OwnUpcomingMove>{
  const input=cancelInput.safeParse(raw);
  if(!input.success||(await headers()).get('origin')!==appOrigin())return unavailable;
  const {reservation,...target}=input.data;
  try{
    const observation=await observeOwnUpcoming(target);
    if(!observation||observation.result.kind!=='verified')return unavailable;
    const row=observation.result.reservations.find(item=>item.id===reservation);
    if(!row||Date.parse(row.startsAt)<=Date.now())return unavailable;
    const {token}=observation;
    if(facilityMoveSourceBlocked(token,{school:target.school,category:target.category,facility:target.facility,reservation:row.id}))return unavailable;
    const selection=await sealFacilityMove(key(),token,{kind:'source',
      scope:{school:target.school,category:target.category,facility:target.facility,reservation:row.id},
      source:{startsAt:row.startsAt,endsAt:row.endsAt,timezone:row.timezone}});
    return token===await sessionToken()?{kind:'ready',href:facilityMovePath(target.school,selection)}:unavailable;
  }catch{return unavailable;}
}
