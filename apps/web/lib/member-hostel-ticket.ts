import { createHash } from 'node:crypto';
import { EncryptJWT, jwtDecrypt } from 'jose';
import { z } from 'zod';
import { hostelSelection, type HostelSelection } from './member-hostel-contracts.ts';

const AUDIENCE = 'eduverse-hostel-member-selection';
const ISSUER = 'eduverse-web';
const digest = (token: string) => createHash('sha256').update(token).digest('hex');
const claims = z.object({ school: z.uuid(), binding: z.string().regex(/^[0-9a-f]{64}$/), selection: hostelSelection });

/** Selector contents are opaque; an exact current guardian link is re-proved on use. */
export async function sealHostelSelection(key: Uint8Array, token: string, school: string, selection: HostelSelection) {
  const data = claims.parse({ school, binding: digest(token), selection });
  return new EncryptJWT(data).setProtectedHeader({ alg: 'dir', enc: 'A256GCM' }).setIssuer(ISSUER).setAudience(AUDIENCE)
    .setIssuedAt().setExpirationTime('10m').encrypt(key);
}
export async function openHostelSelection(key: Uint8Array, raw: string, token: string, school: string) {
  if (raw.length > 1536) return null;
  try {
    const { payload } = await jwtDecrypt(raw, key, {
      issuer: ISSUER, audience: AUDIENCE, keyManagementAlgorithms: ['dir'], contentEncryptionAlgorithms: ['A256GCM'],
      requiredClaims: ['iat', 'exp'], maxTokenAge: '10m',
    });
    const result = claims.parse(payload);
    return result.school === school && result.binding === digest(token) ? result.selection : null;
  } catch { return null; }
}
