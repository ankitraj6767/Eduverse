import { createHash } from 'node:crypto';
import { EncryptJWT, jwtDecrypt } from 'jose';
import { z } from 'zod';
import { libraryReservationChoice, type LibraryReservationChoice } from './member-library-reservation-contracts.ts';

const audience = 'eduverse-member-library-reservations';
const issuer = 'eduverse-web';
const binding = (token: string) => createHash('sha256').update(token).digest('hex');
const claims = z.object({ school: z.uuid(), fingerprint: z.string().regex(/^[a-f0-9]{64}$/), selection: libraryReservationChoice });
export async function sealLibraryReservation(key: Uint8Array, token: string, school: string, selection: LibraryReservationChoice) {
  return new EncryptJWT(claims.parse({ school, fingerprint: binding(token), selection })).setProtectedHeader({ alg: 'dir', enc: 'A256GCM' })
    .setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime('10m').encrypt(key);
}
export async function openLibraryReservation(key: Uint8Array, sealed: string, token: string, school: string) {
  if (sealed.length > 2600) return null;
  try {
    const { payload } = await jwtDecrypt(sealed, key, {
      issuer, audience, keyManagementAlgorithms: ['dir'], contentEncryptionAlgorithms: ['A256GCM'],
      requiredClaims: ['iat', 'exp'], maxTokenAge: '10m',
    });
    const result = claims.parse(payload);
    return result.school === school && result.fingerprint === binding(token) ? result.selection : null;
  } catch { return null; }
}
