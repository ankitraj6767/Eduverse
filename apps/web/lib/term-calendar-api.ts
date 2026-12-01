import 'server-only';
import { createHash } from 'node:crypto';
import { EncryptJWT, jwtDecrypt } from 'jose';
import { z } from 'zod';
import { response } from './api.ts';
import { CALENDAR_EVENT_PAGE, calendarEventSchema, calendarWindowSchema } from './calendar-event-contracts.ts';
import { academicYearSchema, schoolIdSchema } from './contracts.ts';
import { termSchema } from './curriculum-contracts.ts';

const TTL = '10m';
const issuer = 'eduverse-web';
const audience = 'eduverse-term-calendar-v1';
const algorithms = { keyManagementAlgorithms: ['dir'], contentEncryptionAlgorithms: ['A256GCM'] };
const cursorScope = z.object({
  school: schoolIdSchema, year: schoolIdSchema, term: schoolIdSchema,
  from: calendarWindowSchema.shape.from, to: calendarWindowSchema.shape.to,
});
const payloadSchema = z.object({
  actor: z.string().regex(/^[0-9a-f]{64}$/), scope: cursorScope, after: schoolIdSchema,
});
type Scope = z.output<typeof cursorScope>;
const actorHash = (token: string) => createHash('sha256').update(token).digest('hex');

export async function termCalendarNext(key: Uint8Array, token: string, scope: Scope, after: string) {
  return new EncryptJWT(payloadSchema.parse({ actor: actorHash(token), scope, after }))
    .setProtectedHeader({ alg: 'dir', enc: 'A256GCM' })
    .setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime(TTL).encrypt(key);
}

export async function openTermCalendarNext(key: Uint8Array, token: string, scope: Scope, value: string) {
  if (value.length > 1900) return null;
  try {
    const { payload } = await jwtDecrypt(value, key, {
      ...algorithms, issuer, audience, requiredClaims: ['iat', 'exp'], maxTokenAge: TTL,
    });
    const { actor, scope: actual, after } = payloadSchema.parse(payload);
    return actor === actorHash(token) && actual.school === scope.school && actual.year === scope.year &&
      actual.term === scope.term && actual.from === scope.from && actual.to === scope.to ? after : null;
  } catch {
    return null;
  }
}

const exactList = async (path: string, token: string): Promise<unknown> => {
  const result = await response(path, token);
  if (result.status !== 200 || result.headers.has('Content-Range')) {
    void result.body?.cancel().catch(() => {});
    throw new Error('Incomplete term calendar source');
  }
  return result.json();
};
const schoolPath = (school: string) => '/api/v1/schools/' + schoolIdSchema.parse(school);
function uniqueId<T extends { id: string }>(items: T[]): boolean {
  return new Set(items.map(({ id }) => id.toLowerCase())).size === items.length;
}

export async function termCalendarBasis(token: string, school: string, yearId: string, termId: string) {
  const tryYear = schoolIdSchema.parse(yearId), tryTerm = schoolIdSchema.parse(termId);
  const root = schoolPath(school) + '/academic-years';
  const years = z.array(academicYearSchema).max(200).refine(uniqueId).parse(await exactList(root, token));
  const year = years.find((candidate) => candidate.id === tryYear);
  if (!year) return null;
  const terms = z.array(termSchema).max(100).refine(uniqueId).parse(await exactList(root + '/' + year.id + '/terms', token));
  const term = terms.find((candidate) => candidate.id === tryTerm);
  return term ? { year, term } : null;
}

export async function termCalendarPage(token: string, scope: Scope, after?: string) {
  const view = calendarWindowSchema.parse({ from: scope.from, to: scope.to, after });
  const p = CALENDAR_EVENT_PAGE;
  const query = new URLSearchParams({ from: view.from, to: view.to, limit: String(p + 1), ...(view.after ? { after: view.after } : {}) });
  const rows = z.array(calendarEventSchema).max(p + 1).refine(uniqueId)
    .parse(await exactList(schoolPath(scope.school) + '/calendar-events?' + query, token));
  let previous = view.after?.toLowerCase() ?? '';
  for (const row of rows) {
    const next = row.id.toLowerCase();
    if (next <= previous || row.startsOn > view.to || row.endsOn < view.from) throw new Error('Invalid term calendar source page');
    previous = next;
  }
  // The native endpoint pages by UUID before academic-year filtering. Always step
  // from the last scanned row, including on a page whose exact-year filter is empty.
  const visible = rows.slice(0, p);
  return {
    events: visible.filter((row) => row.yearId === scope.year),
    nextAfter: rows.length > p ? visible.at(-1)?.id : undefined,
  };
}
