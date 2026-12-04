'use server';

import { headers } from 'next/headers';
import { z } from 'zod';
import { memberships, response } from '../../../../lib/api';
import { appOrigin, sessionToken } from '../../../../lib/auth';
import { facilityCaps, facilityId } from '../../../../lib/facility-contracts';
import { ownCancellationPath, readOwnCancellationPrivateJson, recordedOwnCancellation } from '../../../../lib/facility-own-cancellation';

const exact = z.strictObject({ school: facilityId, category: facilityId, facility: facilityId, reservation: facilityId });
export async function checkOwnFacilityCancellation(raw: unknown): Promise<'recorded' | 'unverified'> {
  const input = exact.safeParse(raw);
  if (!input.success || (await headers()).get('origin') !== appOrigin()) return 'unverified';
  const target = input.data;
  const hasBook = async (token: string) => {
    if (!(await memberships(token)).some(member => member.id === target.school)) return false;
    const capability = await response('/api/v1/schools/' + target.school + '/facilities/capabilities', token);
    const result = facilityCaps.safeParse(await readOwnCancellationPrivateJson(capability));
    return result.success && result.data.canBook;
  };
  try {
    const token = await sessionToken();
    if (!token || !await hasBook(token)) return 'unverified';
    if (!await recordedOwnCancellation(await response(ownCancellationPath(target), token), target.reservation)) return 'unverified';
    if (token !== await sessionToken() || !await hasBook(token)) return 'unverified';
    return token === await sessionToken() ? 'recorded' : 'unverified';
  } catch { return 'unverified'; }
}
