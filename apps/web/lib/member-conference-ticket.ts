import { createHash } from 'node:crypto';
import { EncryptJWT, jwtDecrypt } from 'jose';
import { z } from 'zod';
import { memberConferenceSelection, type MemberConferenceSelection } from './member-conference-contracts.ts';

const AUDIENCE = 'eduverse-member-conferences';
const ISSUER = 'eduverse-web';
const fingerprint = (token: string) => createHash('sha256').update(token).digest('hex');
const claims = z.object({ school: z.uuid(), binding: z.string().regex(/^[0-9a-f]{64}$/), selection: memberConferenceSelection });

export async function sealMemberConference(key: Uint8Array, token: string, school: string, selection: MemberConferenceSelection) {
  const data = claims.parse({ school, binding: fingerprint(token), selection });
  return new EncryptJWT(data).setProtectedHeader({ alg: 'dir', enc: 'A256GCM' }).setIssuer(ISSUER).setAudience(AUDIENCE)
    .setIssuedAt().setExpirationTime('10m').encrypt(key);
}
export async function openMemberConference(key: Uint8Array, value: string, token: string, school: string) {
  if (value.length > 3000) return null;
  try {
    const { payload } = await jwtDecrypt(value, key, {
      issuer: ISSUER, audience: AUDIENCE, keyManagementAlgorithms: ['dir'], contentEncryptionAlgorithms: ['A256GCM'],
      requiredClaims: ['iat', 'exp'], maxTokenAge: '10m',
    });
    const data = claims.parse(payload);
    return data.school === school && data.binding === fingerprint(token) ? data.selection : null;
  } catch { return null; }
}
