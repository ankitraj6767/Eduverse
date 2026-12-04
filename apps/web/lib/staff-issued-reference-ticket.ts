import { createHash } from 'node:crypto';
import { EncryptJWT, jwtDecrypt } from 'jose';
import { z } from 'zod';
import { issuedReferenceProof, type IssuedReferenceProof } from './staff-issued-reference';

const audience = 'eduverse-staff-issued-reference';
const issuer = 'eduverse-web';
const binding = (token: string) => createHash('sha256').update(token).digest('hex');
const claim = z.strictObject({
  school: z.uuid(), session: z.string().regex(/^[a-f0-9]{64}$/), proof: issuedReferenceProof,
  iss: z.literal(issuer), aud: z.literal(audience), iat: z.number().int(), exp: z.number().int(),
});
export function sealIssuedReference(key: Uint8Array, school: string, token: string, proof: IssuedReferenceProof) {
  return new EncryptJWT({ school: z.uuid().parse(school), session: binding(token), proof: issuedReferenceProof.parse(proof) })
    .setProtectedHeader({ alg: 'dir', enc: 'A256GCM' }).setIssuer(issuer).setAudience(audience)
    .setIssuedAt().setExpirationTime('5m').encrypt(key);
}
export async function openIssuedReference(key: Uint8Array, school: string, token: string, selection: string) {
  if (!/^[A-Za-z0-9_-]+\.\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(selection) || selection.length > 1500) return null;
  try {
    const { payload } = await jwtDecrypt(selection, key, { issuer, audience,
      keyManagementAlgorithms: ['dir'], contentEncryptionAlgorithms: ['A256GCM'], maxTokenAge: '5m', requiredClaims: ['iat', 'exp'] });
    const result = claim.parse(payload);
    return result.school === school && result.session === binding(token) ? result.proof : null;
  } catch { return null; }
}
