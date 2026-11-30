import 'server-only';
import { createHash } from 'node:crypto';
import { EncryptJWT, jwtDecrypt } from 'jose';
import { z } from 'zod';
import { reportCardDiscoveryQuery } from './report-card-discovery-contracts.ts';
import { reportCardScopeSchema, type ReportCardScope } from './report-card-draft-contracts.ts';

const issuer = 'eduverse-web', audience = 'eduverse-report-review-roster-return-v1', ttl = '8m';
const claim = z.object({
  actor: z.string().regex(/^[a-f0-9]{64}$/),
  scope: reportCardScopeSchema,
  roster: reportCardDiscoveryQuery,
}).refine(({scope,roster}) => roster.cohort?.startsWith(scope.termId + '~'));
const hash = (token: string) => createHash('sha256').update(token).digest('hex');

export async function sealReportReviewReturn(key: Uint8Array, token: string, scope: ReportCardScope,
  roster: z.input<typeof reportCardDiscoveryQuery>) {
  return new EncryptJWT(claim.parse({actor:hash(token),scope,roster}))
    .setProtectedHeader({alg:'dir',enc:'A256GCM'}).setIssuer(issuer).setAudience(audience)
    .setIssuedAt().setExpirationTime(ttl).encrypt(key);
}

export async function openReportReviewReturn(key: Uint8Array, token: string, scope: ReportCardScope, value: unknown) {
  if (typeof value !== 'string' || value.length > 1700) return null;
  try {
    const { payload } = await jwtDecrypt(value,key,{issuer,audience,keyManagementAlgorithms:['dir'],
      contentEncryptionAlgorithms:['A256GCM'],requiredClaims:['iat','exp'],maxTokenAge:ttl});
    const result = claim.parse(payload);
    return result.actor === hash(token) && result.scope.schoolId === scope.schoolId && result.scope.yearId === scope.yearId &&
      result.scope.termId === scope.termId && result.scope.studentId === scope.studentId ? result.roster : null;
  } catch {
    return null;
  }
}

/** Attach only the already verified original ticket. This does not reissue or extend it. */
export function withReportReviewReturn(path: string, ticket?: string) {
  if (!ticket) return path;
  const [target, fragment] = path.split('#', 2);
  return target + (target.includes('?') ? '&' : '?') + new URLSearchParams({reviewRoster:ticket}) +
    (fragment === undefined ? '' : '#' + fragment);
}
