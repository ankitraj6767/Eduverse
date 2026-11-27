import { createHash } from 'node:crypto';
import { EncryptJWT, jwtDecrypt } from 'jose';
import { z } from 'zod';
import { facilitySelection, type FacilityChoice } from './facility-contracts.ts';

const audience = 'eduverse-facilities';
const issuer = 'eduverse-web';
const fingerprint = (token: string) => createHash('sha256').update(token).digest('hex');
const claims = z.object({ school: z.uuid(), hash: z.string().regex(/^[a-f0-9]{64}$/), choice: facilitySelection });
export async function sealFacility(key: Uint8Array, token: string, school: string, choice: FacilityChoice) {
  return new EncryptJWT(claims.parse({ school, hash: fingerprint(token), choice })).setProtectedHeader({ alg: 'dir', enc: 'A256GCM' })
    .setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime('10m').encrypt(key);
}
export async function openFacility(key: Uint8Array, sealed: string, token: string, school: string) {
  if (sealed.length > 4000) return null;
  try {
    const { payload } = await jwtDecrypt(sealed, key, {
      issuer, audience, keyManagementAlgorithms: ['dir'], contentEncryptionAlgorithms: ['A256GCM'],
      requiredClaims: ['iat', 'exp'], maxTokenAge: '10m',
    });
    const result = claims.parse(payload);
    return result.school === school && result.hash === fingerprint(token) ? result.choice : null;
  } catch { return null; }
}
