import { createHash } from 'node:crypto';
import { EncryptJWT, jwtDecrypt } from 'jose';
import { z } from 'zod';
import { certificateSelection, type CertificateSelection } from './member-certificate-contracts.ts';

const audience = 'eduverse-member-certificates';
const issuer = 'eduverse-web';
const digest = (token: string) => createHash('sha256').update(token).digest('hex');
const claims = z.object({ school: z.uuid(), binding: z.string().regex(/^[0-9a-f]{64}$/), selection: certificateSelection });

export async function sealCertificateSelection(key: Uint8Array, token: string, school: string, selection: CertificateSelection) {
  const data = claims.parse({ school, binding: digest(token), selection });
  return new EncryptJWT(data).setProtectedHeader({ alg: 'dir', enc: 'A256GCM' }).setIssuer(issuer).setAudience(audience)
    .setIssuedAt().setExpirationTime('10m').encrypt(key);
}
export async function openCertificateSelection(key: Uint8Array, value: string, token: string, school: string) {
  if (value.length > 1900) return null;
  try {
    const { payload } = await jwtDecrypt(value, key, {
      issuer, audience, keyManagementAlgorithms: ['dir'], contentEncryptionAlgorithms: ['A256GCM'],
      requiredClaims: ['iat', 'exp'], maxTokenAge: '10m',
    });
    const data = claims.parse(payload);
    return data.school === school && data.binding === digest(token) ? data.selection : null;
  } catch { return null; }
}
