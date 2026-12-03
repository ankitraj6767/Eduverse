import 'server-only';

import { createHash } from 'node:crypto';
import { EncryptJWT, jwtDecrypt } from 'jose';
import { cookies } from 'next/headers';
import { z } from 'zod';
import { response } from './api';
import { cookieName, key } from './auth';
import { sessionSchema, unseal } from './session-crypto';
import { readServiceDayBody, UnverifiedServiceDay } from './transport-service-day-policy';
import { transportId } from './transport-staff-contracts';
import { exactTrip, staffTripPath, tripDetailQuery, tripRider } from './transport-trip-contracts';

const issuer = 'eduverse-web';
const audience = 'eduverse-staff-rider-observation';
const selectionSchema = z.strictObject({
  school: transportId, route: transportId, trip: transportId,
  day: exactTrip.shape.serviceOn, direction: exactTrip.shape.direction,
  tripRevision: exactTrip.shape.revision,
  rider: transportId, mark: tripRider.shape.mark, revision: tripRider.shape.revision,
  context: tripDetailQuery,
});
const claims = z.object({
  binding: z.string().regex(/^[0-9a-f]{64}$/u), selection: selectionSchema,
});

export type StaffRiderObservation = z.output<typeof selectionSchema>;

export async function staffRiderObservationSession() {
  if (!process.env.EDUVERSE_WEB_ORIGIN || !process.env.EDUVERSE_SESSION_KEY) return null;
  const sealed = (await cookies()).get(cookieName('session'))?.value;
  if (!sealed) return null;
  const session = await unseal(sealed, 'session', key(), sessionSchema);
  if (!session) return null;
  const binding = createHash('sha256').update('eduverse-staff-rider-cookie:v1\0').update(sealed).digest('hex');
  return { token: session.accessToken, binding };
}

// PostgreSQL's rider keyset uses unsigned UUID byte order and a strict lower
// cursor. Use exactly one adjacent value, or decline if our wire rejects it.
export function staffRiderPointQuery(id: string) {
  const rider = transportId.safeParse(id);
  if (!rider.success) return null;
  const ordinal = BigInt('0x' + rider.data.replaceAll('-', ''));
  const query = new URLSearchParams({ limit: '1' });
  if (ordinal === 0n) return query;
  const value = (ordinal - 1n).toString(16).padStart(32, '0');
  const after = transportId.safeParse(value.replace(/^(.{8})(.{4})(.{4})(.{4})(.{12})$/u, '$1-$2-$3-$4-$5'));
  if (!after.success) return null;
  query.set('after', after.data);
  return query;
}

export async function staffRiderObservationHref(secret: Uint8Array, binding: string, choice: StaffRiderObservation) {
  if (!staffRiderPointQuery(choice.rider)) return null;
  const value = await new EncryptJWT(claims.parse({ binding, selection: choice }))
    .setProtectedHeader({ alg: 'dir', enc: 'A256GCM' }).setIssuer(issuer).setAudience(audience)
    .setIssuedAt().setExpirationTime('10m').encrypt(secret);
  return staffTripPath(choice.school, choice.route, choice.trip) + '/check-rider?' + new URLSearchParams({ selection: value });
}

export async function openStaffRiderObservation(secret: Uint8Array, binding: string, raw: string,
  expected: Pick<StaffRiderObservation, 'school' | 'route' | 'trip'>) {
  if (raw.length > 2200) return null;
  try {
    const { payload } = await jwtDecrypt(raw, secret, {
      issuer, audience, keyManagementAlgorithms: ['dir'], contentEncryptionAlgorithms: ['A256GCM'],
      requiredClaims: ['iat', 'exp'], maxTokenAge: '10m',
    });
    const { binding: bound, selection } = claims.parse(payload);
    return bound === binding && selection.school === expected.school && selection.route === expected.route &&
      selection.trip === expected.trip && staffRiderPointQuery(selection.rider) ? selection : null;
  } catch { return null; }
}

export async function currentStaffRiderObservation(token: string, choice: StaffRiderObservation) {
  const query = staffRiderPointQuery(choice.rider);
  if (!query) return null;
  const path = '/api/v1/schools/' + choice.school + '/transport/routes/' + choice.route +
    '/trips/' + choice.trip + '/riders?' + query;
  const result = await response(path, token);
  return readServiceDayBody(result, (raw) => {
    const rows = z.array(tripRider).max(1).parse(raw);
    const row = rows[0];
    if (!row || row.studentId !== choice.rider) return null;
    if (row.revision < choice.revision ||
        (row.revision === choice.revision && row.mark !== choice.mark) ||
        (choice.direction === 'PICKUP' ? row.mark === 'DROPPED_OFF' : row.mark === 'BOARDED'))
      throw new UnverifiedServiceDay();
    return row;
  });
}
