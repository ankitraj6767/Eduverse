import { createHash } from 'node:crypto';
import { EncryptJWT, jwtDecrypt } from 'jose';
import { z } from 'zod';
import { memberQuizSelection, type MemberQuizPaper, type MemberQuizSelection } from './member-quiz-contracts.ts';

const AUDIENCE = 'eduverse-member-learning-quizzes';
const ISSUER = 'eduverse-web';
const digest = (value: string) => createHash('sha256').update(value).digest('hex');
const claims = z.object({ school: z.uuid(), binding: z.string().regex(/^[a-f0-9]{64}$/), selection: memberQuizSelection });
export const quizFingerprint = (paper: MemberQuizPaper) => digest(JSON.stringify(paper));
export async function sealMemberQuiz(key: Uint8Array, token: string, school: string, selection: MemberQuizSelection) {
  const data = claims.parse({ school, binding: digest(token), selection });
  return new EncryptJWT(data).setProtectedHeader({ alg: 'dir', enc: 'A256GCM' }).setIssuer(ISSUER).setAudience(AUDIENCE)
    .setIssuedAt().setExpirationTime('10m').encrypt(key);
}
export async function openMemberQuiz(key: Uint8Array, value: string, token: string, school: string) {
  if (value.length > 3500) return null;
  try {
    const { payload } = await jwtDecrypt(value, key, {
      issuer: ISSUER, audience: AUDIENCE, keyManagementAlgorithms: ['dir'], contentEncryptionAlgorithms: ['A256GCM'],
      requiredClaims: ['iat', 'exp'], maxTokenAge: '10m',
    });
    const data = claims.parse(payload);
    return data.school === school && data.binding === digest(token) ? data.selection : null;
  } catch { return null; }
}
