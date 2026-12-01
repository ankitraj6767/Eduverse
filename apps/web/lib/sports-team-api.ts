import 'server-only';
import { createHash } from 'node:crypto';
import { EncryptJWT, jwtDecrypt } from 'jose';
import { z } from 'zod';
import { ApiError, response } from './api';

export const SPORTS_TEAMS_READ = 'sports.teams.read';
export const SPORTS_TEAMS_MANAGE = 'sports.teams.manage';
export const SPORTS_PAGE_SIZE = 24;
export const sportsUuid = z.string().regex(/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/);
export const sportsQuery = z.strictObject({ after: sportsUuid.optional() });
const teamCode = z.string().regex(/^[A-Z0-9][A-Z0-9_-]{0,31}$/);
const teamLabel = z.string().max(200).refine((value) =>
  value === value.trim() && value === value.normalize('NFC') && [...value].length <= 100 &&
  /^[\p{L}\p{M}\p{N} .,'’()&_–—-]+$/u.test(value) && /[\p{L}\p{Nd}]/u.test(value));
const team = z.strictObject({ code: teamCode, label: teamLabel });
export const teamDraft = z.strictObject({ code: z.string().max(64), label: z.string().max(300) })
  .transform(({ code, label }) => ({ code: code.trim(), label: label.trim().normalize('NFC') }))
  .refine(({ code }) => /^[A-Za-z0-9][A-Za-z0-9_-]{0,31}$/.test(code))
  .transform(({ code, label }) => ({ code: code.toUpperCase(), label })).pipe(team);
const row = team.extend({ id: sportsUuid, revision: z.number().int().nonnegative() });
const receipt = z.strictObject({ id: sportsUuid, revision: z.literal(0) });
export type SportsTeamDraft = z.infer<typeof team>;

const path = (school: string) => '/api/v1/schools/' + sportsUuid.parse(school) + '/sports/teams';
export const sportsTeamsUrl = (school: string, after?: string) =>
  '/workspace/' + sportsUuid.parse(school) + '/sports-teams' + (after ? '?after=' + sportsUuid.parse(after) : '');

export async function getSportsTeams(token: string, school: string, after?: string, probe = false) {
  const limit = probe ? 1 : SPORTS_PAGE_SIZE + 1;
  const search = new URLSearchParams({ limit: String(limit) });
  if (after !== undefined) search.set('after', sportsUuid.parse(after));
  const reply = await response(path(school) + '?' + search, token);
  if (reply.status !== 200) throw new Error('Unexpected sports team collection');
  const rows = z.array(row).max(limit).parse(await reply.json());
  let previous = after;
  for (const item of rows) {
    if (previous !== undefined && item.id <= previous) throw new Error('Unexpected sports team order');
    previous = item.id;
  }
  return rows;
}

export async function sportsTeamsAvailable(token: string, school: string, permissions: readonly string[]) {
  if (!permissions.includes(SPORTS_TEAMS_READ)) return false;
  return getSportsTeams(token, school, undefined, true).then(() => true, () => false);
}

export async function createSportsTeam(token: string, school: string, draft: SportsTeamDraft) {
  const reply = await response(path(school), token, team.parse(draft), 'POST');
  if (reply.status !== 201) throw new Error('Unexpected sports team response');
  return receipt.parse(await reply.json());
}

export function sportsReadUnavailable(error: unknown) {
  return (error instanceof ApiError && [502, 503, 504].includes(error.status)) ||
    (error instanceof DOMException && error.name === 'TimeoutError');
}

const audience = 'eduverse-sports-team-review';
const issuer = 'eduverse-web';
const binding = (token: string) => createHash('sha256').update(token).digest('hex');
const review = z.object({ school: sportsUuid, binding: z.string().regex(/^[a-f0-9]{64}$/), team });

export async function sealSportsReview(key: Uint8Array, token: string, school: string, draft: SportsTeamDraft) {
  return new EncryptJWT(review.parse({ school, binding: binding(token), team: draft }))
    .setProtectedHeader({ alg: 'dir', enc: 'A256GCM' })
    .setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime('10m').encrypt(key);
}

export async function openSportsReview(key: Uint8Array, token: string, school: string, ticket: string) {
  try {
    const { payload } = await jwtDecrypt(ticket, key, {
      issuer, audience, keyManagementAlgorithms: ['dir'], contentEncryptionAlgorithms: ['A256GCM'],
      requiredClaims: ['iat', 'exp'], maxTokenAge: '10m',
    });
    const value = review.parse(payload);
    return value.school === school && value.binding === binding(token) ? value.team : null;
  } catch { return null; }
}
