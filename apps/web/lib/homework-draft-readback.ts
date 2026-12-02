import 'server-only';
import { createHash } from 'node:crypto';
import { EncryptJWT, jwtDecrypt } from 'jose';
import { z } from 'zod';
import { homeworkReviewScope, type GradeInput, type ReviewScope } from './homework-review-contracts';
import { homeworkDraftDigest } from './homework-draft-digest';

const issuer = 'eduverse-web', audience = 'homework-draft-readback-v1', ttl = '5m';
const digest = z.string().regex(/^[a-f0-9]{64}$/);
const claims = z.strictObject({
  scope: homeworkReviewScope.strict(), student: z.uuid(), session: digest,
  expectedNext: z.number().int().min(1).max(Number.MAX_SAFE_INTEGER), digest,
});
const sessionBinding = (token: string) => createHash('sha256').update(audience + ':session\0').update(token).digest('hex');

export async function sealHomeworkDraftReadback(key: Uint8Array, token: string, scope: ReviewScope, student: string, draft: GradeInput) {
  return new EncryptJWT(claims.parse({ scope, student, session: sessionBinding(token),
    expectedNext: draft.expectedRevision + 1, digest: homeworkDraftDigest(draft) }))
    .setProtectedHeader({ alg: 'dir', enc: 'A256GCM' }).setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime(ttl).encrypt(key);
}

export async function openHomeworkDraftReadback(key: Uint8Array, token: string, scope: ReviewScope, student: string, proof: string) {
  if (typeof proof !== 'string' || proof.length > 1600 || proof.length < 80) return null;
  try {
    const { payload } = await jwtDecrypt(proof, key, { issuer, audience, keyManagementAlgorithms: ['dir'],
      contentEncryptionAlgorithms: ['A256GCM'], requiredClaims: ['iat', 'exp'], maxTokenAge: ttl });
    const data = claims.parse({ scope: payload.scope, student: payload.student, session: payload.session,
      expectedNext: payload.expectedNext, digest: payload.digest });
    if (data.student !== student || data.session !== sessionBinding(token) ||
        data.scope.schoolId !== scope.schoolId || data.scope.yearId !== scope.yearId ||
        data.scope.classId !== scope.classId || data.scope.homeworkId !== scope.homeworkId) return null;
    return { expectedNext: data.expectedNext, digest: data.digest };
  } catch { return null; }
}
