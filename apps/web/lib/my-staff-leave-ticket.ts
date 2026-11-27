import { createHash } from 'node:crypto';
import { EncryptJWT, jwtDecrypt } from 'jose';
import { z } from 'zod';
import { myStaffLeaveSelection, type MyStaffLeaveSelection } from './my-staff-leave-contracts.ts';

const audience = 'eduverse-my-staff-leave';
const issuer = 'eduverse-web';
const binding = (token: string) => createHash('sha256').update(token).digest('hex');
const claims = z.object({ school: z.uuid(), binding: z.string().regex(/^[a-f0-9]{64}$/), choice: myStaffLeaveSelection });

export async function sealMyStaffLeave(key: Uint8Array, token: string, school: string, choice: MyStaffLeaveSelection) {
  return new EncryptJWT(claims.parse({ school, binding: binding(token), choice }))
    .setProtectedHeader({ alg: 'dir', enc: 'A256GCM' })
    .setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime('10m').encrypt(key);
}
export async function openMyStaffLeave(key: Uint8Array, sealed: string, token: string, school: string) {
  if (sealed.length > 1800) return null;
  try {
    const { payload } = await jwtDecrypt(sealed, key, {
      issuer, audience, keyManagementAlgorithms: ['dir'], contentEncryptionAlgorithms: ['A256GCM'],
      requiredClaims: ['iat', 'exp'], maxTokenAge: '10m',
    });
    const data = claims.parse(payload);
    return data.school === school && data.binding === binding(token) ? data.choice : null;
  } catch { return null; }
}
