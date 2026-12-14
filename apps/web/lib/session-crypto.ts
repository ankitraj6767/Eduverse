import { EncryptJWT, jwtDecrypt } from 'jose';
import { z } from 'zod';
import { applicantSignInView, formRoute } from './applicant-contracts.ts';
import { joinSchoolId } from './invitation-join-contracts.ts';

export const flowSchema = z.object({ verifier: z.string().min(43).max(128), state: z.string().min(20), nonce: z.string().min(20), join:z.boolean().optional(), joinSchool:joinSchoolId.optional(), application:formRoute.extend({view:applicantSignInView.optional()}).optional() })
  .refine(flow=>(flow.joinSchool===undefined||flow.join===true&&!flow.application)&&
    (flow.application?.view===undefined||flow.join!==true));
export const sessionSchema = z.object({ accessToken: z.string().min(1) });

export function sessionKey(secret: string | undefined) {
  if (!secret || !/^[A-Za-z0-9_-]{43}$/.test(secret)) throw new Error('Invalid session key');
  const bytes = Buffer.from(secret, 'base64url');
  if (bytes.length !== 32) throw new Error('Invalid session key');
  return bytes;
}

export async function seal(
  data: Record<string, unknown>,
  purpose: 'flow' | 'session',
  maxAge: number,
  key: Uint8Array,
) {
  return new EncryptJWT(data).setProtectedHeader({ alg: 'dir', enc: 'A256GCM' })
    .setIssuer('eduverse-web').setAudience(purpose).setIssuedAt()
    .setExpirationTime(Math.floor(Date.now() / 1000) + maxAge).encrypt(key);
}

export async function unseal<T>(value: string | undefined, purpose: 'flow' | 'session', key: Uint8Array, schema: z.ZodType<T>) {
  if (!value || value.length > 3800) return null;
  try {
    const { payload } = await jwtDecrypt(value, key, {
      issuer: 'eduverse-web', audience: purpose,
      keyManagementAlgorithms: ['dir'], contentEncryptionAlgorithms: ['A256GCM'],
      requiredClaims: ['iat', 'exp'],
    });
    return schema.parse(payload);
  } catch { return null; }
}
