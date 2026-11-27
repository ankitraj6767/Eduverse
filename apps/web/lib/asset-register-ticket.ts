import { createHash } from 'node:crypto';
import { EncryptJWT, jwtDecrypt } from 'jose';
import { z } from 'zod';
import { assetSelection, type AssetChoice } from './asset-register-contracts.ts';

const audience = 'eduverse-asset-register';
const issuer = 'eduverse-web';
const fingerprint = (token: string) => createHash('sha256').update(token).digest('hex');
const claims = z.object({ school: z.uuid(), binding: z.string().regex(/^[0-9a-f]{64}$/), choice: assetSelection });
export async function sealAssetRegister(key: Uint8Array, token: string, school: string, choice: AssetChoice) {
  return new EncryptJWT(claims.parse({ school, binding: fingerprint(token), choice }))
    .setProtectedHeader({ alg: 'dir', enc: 'A256GCM' })
    .setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime('10m').encrypt(key);
}
export async function openAssetRegister(key: Uint8Array, sealed: string, token: string, school: string) {
  if (sealed.length > 2800) return null;
  try {
    const { payload } = await jwtDecrypt(sealed, key, {
      issuer, audience, keyManagementAlgorithms: ['dir'], contentEncryptionAlgorithms: ['A256GCM'],
      requiredClaims: ['iat', 'exp'], maxTokenAge: '10m',
    });
    const result = claims.parse(payload);
    return result.school === school && result.binding === fingerprint(token) ? result.choice : null;
  } catch { return null; }
}
